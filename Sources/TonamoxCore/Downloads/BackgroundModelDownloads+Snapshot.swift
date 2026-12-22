import Foundation

/// MLX snapshots as download groups: one background task per file, `.complete` only after the last file is in place.
extension BackgroundModelDownloads {

    /// Lists the snapshot, marks its folder as this app's, and creates one task per file not already in place, all
    /// before returning: a task created later, with the app in the background, would be discretionary.
    func startSnapshot(_ model: Model, key: String, allowsCellular: Bool) async throws -> BackgroundStartOutcome {
        let roots = roots()
        let directory = ModelDownloads.snapshotDirectory(repoID: model.repoID, root: roots.storageRoot)
        if let finished = ModelDownloads.completedSnapshot(repoID: model.repoID,
                                                           roots: [roots.storageRoot] + fallbackRoots()) {
            return .finished(finished)
        }
        guard let relativeDirectory = BackgroundDownloadTicket.relativePath(of: directory, under: roots.storageRoot)
        else {
            throw ModelDownloadError.unsupported("\(directory.lastPathComponent) is outside the download roots.")
        }
        let transfer = makeTransfer()
        let owner = markerOwner
        return try await DownloadGate.shared.exclusive(directory) { _ in
            if ModelDownloads.isCompleteSnapshot(directory) { return .finished(directory) }
            // A start this one waited for may have created the group.
            if summary(key) != nil { return .alreadyRunning }
            if BackgroundDownloadMarker.isHeldElsewhere(directory, owner: owner) {
                throw ModelFilesInUseError(name: model.displayName)
            }
            let files = try await ModelDownloads.snapshotFiles(repoID: model.repoID,
                                                               patterns: ModelDownloads.mlxFilePatterns,
                                                               transfer: transfer)
            let total = files.map(\.sizeBytes).saturatingSum()
            let present = files.map { ModelDownloads.onDiskBytes(directory.appending(path: $0.path)) }.saturatingSum()
            try transfer.ensureSpace(remaining: max(0, total - present), at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let group = BackgroundDownloadGroup(groupKey: key, modelID: model.id, displayName: model.displayName,
                                                format: "MLX", repoID: model.repoID,
                                                relativeDirectory: relativeDirectory,
                                                files: files.map(BackgroundDownloadGroup.File.init))
            let pending = try files.filter { try !Self.isInPlace($0, in: directory) }
                .map { try Self.memberTicket(for: $0, of: group, allowsCellular: allowsCellular) }
            guard !pending.isEmpty else {
                Self.writeCompleteMarker(in: directory)
                return .finished(directory)
            }
            BackgroundDownloadMarker.mark(directory, owner: owner)
            let reservations = register(group, members: pending)
            do {
                // A pause or cancel during this loop withdraws the files not launched yet.
                for ticket in pending {
                    guard let reservation = reservations[ticket.fileKey] else { continue }
                    try await launch(ticket, destination: try ticket.destination(in: roots), transfer: transfer,
                                     reservation: reservation)
                }
            } catch {
                failGroup(key, error)
                throw error
            }
            return .started
        }
    }

    /// A file a foreground download or an earlier group already finished, at its size and published SHA-256.
    static func isInPlace(_ file: PlannedFile, in directory: URL) throws -> Bool {
        let destination = directory.appending(path: file.path, directoryHint: .notDirectory)
        guard HubFileTransfer.fileSize(at: destination) == file.sizeBytes else { return false }
        return try FileIntegrity.reusable(destination, expectedSHA256: file.sha256)
    }

    static func memberTicket(for file: PlannedFile, of group: BackgroundDownloadGroup,
                             allowsCellular: Bool) throws -> BackgroundDownloadTicket {
        guard let source = ModelDownloads.fileURL(repoID: group.repoID, revision: ModelDownloads.snapshotFolder,
                                                  path: file.path) else {
            throw ModelDownloadError.unsupported("Not a Hugging Face repository id: \(group.repoID)")
        }
        return BackgroundDownloadTicket(
            fileKey: BackgroundDownloadGroup.memberKey(group: group.groupKey, path: file.path),
            modelID: group.modelID, displayName: group.displayName, format: group.format, repoID: group.repoID,
            rootKind: .storageRoot, relativePath: group.relativeDirectory + "/" + file.path, source: source,
            expectedSize: file.sizeBytes, sha256: file.sha256, allowsCellular: allowsCellular,
            groupKey: group.groupKey)
    }

    static func writeCompleteMarker(in directory: URL) {
        let marker = directory.appending(path: ModelDownloads.completeMarker, directoryHint: .notDirectory)
        FileManager.default.createFile(atPath: marker.path(percentEncoded: false), contents: Data())
        BackgroundDownloadMarker.clear(directory)
        TonamoxSharedStorage.postChange(.models)
    }

    // MARK: Commands

    func pauseGroup(_ groupKey: String) async {
        let keys = markPaused(groupKey)
        guard !keys.isEmpty else { return }
        for key in keys {
            if let data = await session.pause(key: key) { store.saveResumeData(data, for: key) }
            // The task may have finished in the meantime and staged its file.
            if let latest = ticket(key), latest.stage == .paused { store.save(latest) }
        }
        notifyGroup(groupKey)
    }

    /// Marks every transferring file of the group paused before its task is cancelled, so the failure event each
    /// cancel produces does not read as a real failure.
    private func markPaused(_ groupKey: String) -> [String] {
        let members = tickets.filter { $0.groupKey == groupKey }.map(\.fileKey)
        return members.filter { key in pauseIfTransferring(key) }
    }

    func cancelGroup(_ groupKey: String) {
        guard let (group, members) = removeGroup(groupKey) else { return }
        for member in members {
            session.cancel(key: member.fileKey)
        }
        let roots = roots()
        if group.isSplitGGUF {
            discardParts(of: group, in: roots)
        } else if let directory = try? group.directory(in: roots) {
            for file in group.files {
                Self.discard(file.path, in: directory)
            }
            BackgroundDownloadMarker.clear(directory)
            let hub = DownloadedModels.hubDirectory(root: roots.storageRoot)
            ModelDownloads.removeEmptyFolders(from: directory, upTo: hub, fileManager: .default)
        }
        emit(group, .cancelled)
    }

    static func discard(_ path: String, in directory: URL) {
        let destination = directory.appending(path: path, directoryHint: .notDirectory)
        BackgroundDownloadFinalizer.discard(destination: destination)
        try? FileManager.default.removeItem(at: destination)
    }

    /// Ends the whole group: the other files' tasks stop, their partials stay for a later start.
    func failGroup(_ groupKey: String, _ error: any Error) {
        guard let (group, members) = removeGroup(groupKey) else { return }
        let roots = roots()
        for member in members {
            session.cancel(key: member.fileKey)
            if let destination = try? member.destination(in: roots) {
                try? FileManager.default.removeItem(at: BackgroundDownloadFinalizer.tailURL(for: destination))
            }
        }
        clearMarker(of: group, in: roots)
        Self.log.error("\(groupKey, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        emit(group, .failed(error))
    }

    /// A split's folder holds other models, so it never carries the marker.
    private func clearMarker(of group: BackgroundDownloadGroup, in roots: BackgroundDownloadRoots) {
        guard !group.isSplitGGUF, let directory = try? group.directory(in: roots) else { return }
        BackgroundDownloadMarker.clear(directory)
    }

    /// Ends the group once no file of it has a ticket left, after checking every file is in place: a snapshot gets its
    /// `.complete`, a split is reported as its part 1. Otherwise reports the group's progress.
    func completeGroupIfDone(_ groupKey: String) {
        guard let group = claimFinishedGroup(groupKey) else {
            notifyGroup(groupKey)
            return
        }
        let roots = roots()
        do {
            let directory = try group.directory(in: roots)
            let missing = group.files.first { file in
                HubFileTransfer.fileSize(at: directory.appending(path: file.path, directoryHint: .notDirectory))
                    != file.size
            }
            if let missing {
                let actual = HubFileTransfer.fileSize(at: directory.appending(path: missing.path)) ?? 0
                throw ModelDownloadError.sizeMismatch(path: missing.path, expected: missing.size, actual: actual)
            }
            let model: URL
            if group.isSplitGGUF, let first = group.files.first {
                model = directory.appending(path: first.path, directoryHint: .notDirectory)
                TonamoxSharedStorage.postChange(.models)
            } else {
                model = directory
                Self.writeCompleteMarker(in: directory)
            }
            Self.log.info("\(groupKey, privacy: .public) finished in the background · \(group.totalBytes) bytes")
            emit(group, .finished(model))
        } catch {
            clearMarker(of: group, in: roots)
            Self.log.error("\(groupKey, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            emit(group, .failed(error))
        }
    }
}
