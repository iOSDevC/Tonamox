import Foundation

/// Split GGUFs as download groups: one background task per part, reported as one model once every part is in place.
extension BackgroundModelDownloads {

    /// Creates one task per part not already in place, all before returning and under the locks of every part.
    func startGGUFSet(_ model: Model, key: String, allowsCellular: Bool,
                      keptFiles: [String]?) async throws -> BackgroundStartOutcome {
        let roots = roots()
        let fallbacks = fallbackRoots()
        let targets = try ModelDownloads.ggufTargets(for: model, root: roots.storageRoot, appFolder: roots.appFolder)
        if let finished = try ModelDownloads.finishedGGUF(model, roots: [roots.storageRoot] + fallbacks,
                                                          appFolder: roots.appFolder, progress: { _, _ in }) {
            return .finished(finished)
        }
        let files = targets.map(\.file)
        let directory = files[0].deletingLastPathComponent()
        guard let (rootKind, relativeDirectory) = BackgroundDownloadTicket.locate(directory, in: roots) else {
            throw ModelDownloadError.unsupported("\(files[0].lastPathComponent) is outside the download roots.")
        }
        let transfer = makeTransfer()
        return try await DownloadGate.shared.exclusive(all: files) {
            if let finished = try ModelDownloads.finishedGGUF(model, roots: [roots.storageRoot],
                                                              appFolder: roots.appFolder, progress: { _, _ in }) {
                return .finished(finished)
            }
            // A start this one waited for may have created the group.
            if summary(key) != nil { return .alreadyRunning }
            if roots.appFolder == nil { ModelDownloads.adoptFallbackPartials(of: model, to: files, from: fallbacks) }
            let parts = try await ModelDownloads.preparedParts(targets, repoID: model.repoID, transfer: transfer)
            let pending = try parts.filter { try !ModelDownloads.isInPlace($0) }
            let inPlace = Set(parts.map(\.planned.path)).subtracting(pending.map(\.planned.path))
            let group = BackgroundDownloadGroup(
                groupKey: key, modelID: model.id, displayName: model.displayName, format: "GGUF", repoID: model.repoID,
                relativeDirectory: relativeDirectory, files: parts.map { BackgroundDownloadGroup.File($0.planned) },
                rootKind: rootKind, keptFiles: (keptFiles ?? inPlace.sorted()).filter(inPlace.contains))
            guard !pending.isEmpty else {
                TonamoxSharedStorage.postChange(.models)
                return .finished(files[0])
            }
            for part in pending {
                // The empty partial also keeps the folder the gate's lock would otherwise remove on release.
                ModelDownloads.createPartial(for: part.file)
                if rootKind == .appFolder { ModelDownloads.markPartialOrigin(model.repoID, of: part.file) }
            }
            let tickets = pending.map { Self.partTicket(for: $0, of: group, allowsCellular: allowsCellular) }
            let reservations = register(group, members: tickets)
            do {
                // A pause or cancel during this loop withdraws the parts not launched yet.
                for ticket in tickets {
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

    private static func partTicket(for part: ModelDownloads.GGUFPart, of group: BackgroundDownloadGroup,
                                   allowsCellular: Bool) -> BackgroundDownloadTicket {
        BackgroundDownloadTicket(
            fileKey: BackgroundDownloadGroup.memberKey(group: group.groupKey, path: part.planned.path),
            modelID: group.modelID, displayName: group.displayName, format: group.format, repoID: group.repoID,
            rootKind: group.rootKind ?? .storageRoot, relativePath: group.relativeDirectory + "/" + part.planned.path,
            source: part.source, expectedSize: part.planned.sizeBytes, sha256: part.planned.sha256,
            allowsCellular: allowsCellular, groupKey: group.groupKey)
    }

    /// A cancel's clean-up: the parts this download wrote, finished or not. Parts that were there before stay, also one
    /// of another size it had not replaced yet, and so do all finished ones when the group does not say which were.
    func discardParts(of group: BackgroundDownloadGroup, in roots: BackgroundDownloadRoots) {
        guard let directory = try? group.directory(in: roots) else { return }
        for file in group.files {
            let part = directory.appending(path: file.path, directoryHint: .notDirectory)
            BackgroundDownloadFinalizer.discard(destination: part)
            if group.keptFiles?.contains(file.path) == false, HubFileTransfer.fileSize(at: part) == file.size {
                try? FileManager.default.removeItem(at: part)
            }
        }
        let stop = group.rootKind == .appFolder ? roots.appFolder : ModelDownloads.modelsRoot(roots.storageRoot)
        if let stop { ModelDownloads.removeEmptyFolders(from: directory, upTo: stop, fileManager: .default) }
    }
}
