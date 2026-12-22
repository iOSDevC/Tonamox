import Foundation
import os

// MARK: - Group

/// One MLX snapshot, or one split GGUF, downloaded as a group of background tasks, one per file. The files themselves
/// are tickets with ``BackgroundDownloadTicket/groupKey`` set; the group lists every file of the snapshot, so the
/// bytes of a file that has no ticket (already in place, or finished) count as done.
package struct BackgroundDownloadGroup: Codable, Sendable, Equatable {
    package struct File: Codable, Sendable, Equatable {
        package let path: String
        package let size: Int64

        init(_ planned: PlannedFile) {
            self.path = planned.path
            self.size = planned.sizeBytes
        }
    }

    /// ``DownloadRecords/key(for:)`` of the model, as the app and the Live Activity name the download.
    package var groupKey: String
    package var modelID: String
    package var displayName: String
    package var format: String
    package var repoID: String
    /// The folder the files land in, relative to ``rootKind``: a `snapshots/main`, or the one a split's parts share with
    /// other models.
    package var relativeDirectory: String
    package var files: [File]
    /// `nil`, as in every group an earlier version saved, is the storage root.
    package var rootKind: BackgroundDownloadTicket.RootFolder? = nil
    /// Parts of a split that were finished before its download first started; a cancel leaves them.
    package var keptFiles: [String]? = nil

    /// The parts of a split, part 1 first, rather than a snapshot that owns its folder.
    package var isSplitGGUF: Bool { format == "GGUF" }

    package var totalBytes: Int64 { files.map(\.size).saturatingSum() }

    package func directory(in roots: BackgroundDownloadRoots) throws -> URL {
        try BackgroundDownloadTicket.resolve(relativeDirectory,
                                             under: rootKind == .appFolder ? roots.appFolder : roots.storageRoot)
    }

    /// What the group alone writes: a snapshot's folder, or each part of a split.
    func writtenPaths(in roots: BackgroundDownloadRoots) -> [String] {
        guard let directory = try? directory(in: roots) else { return [] }
        guard isSplitGGUF else { return [directory.storagePath] }
        return files.map { directory.appending(path: $0.path, directoryHint: .notDirectory).storagePath }
    }

    /// The ticket key of one file of the group.
    package static func memberKey(group: String, path: String) -> String {
        "\(group)#\(path)"
    }
}

/// Where a download stands as one unit: a single file's ticket, or a group summed over its files.
package struct BackgroundDownloadSummary: Sendable, Equatable {
    /// `.transferring`, `.paused`, or `.merged` while only the checks and moves into place are left.
    package let stage: BackgroundDownloadTicket.Status
    package let doneBytes: Int64
    package let totalBytes: Int64

    /// A group runs while any file transfers; it is paused once none does and one waits for a resume.
    static func of(_ group: BackgroundDownloadGroup, members: [BackgroundDownloadTicket]) -> BackgroundDownloadSummary {
        let total = group.totalBytes
        let pending = members.map(\.expectedSize).saturatingSum()
        let held = members.map(\.doneBytes).saturatingSum()
        let done = min(total, max(0, total - pending) + held)
        let stage: BackgroundDownloadTicket.Status =
            if members.contains(where: { $0.stage == .transferring }) { .transferring }
            else if members.contains(where: { $0.stage == .paused }) { .paused }
            else { .merged }
        return BackgroundDownloadSummary(stage: stage, doneBytes: done, totalBytes: total)
    }

    func status(waiting: Bool) -> BackgroundDownloadUpdate.Status {
        switch stage {
        case .transferring:
            waiting ? .waitingForNetwork(done: doneBytes, total: totalBytes)
                : .transferring(done: doneBytes, total: totalBytes)
        case .paused: .paused(done: doneBytes, total: totalBytes)
        case .stagedAppend, .stagedReplace, .merged: .verifying(total: totalBytes)
        }
    }
}

// MARK: - Shared-root marker

/// An extended attribute on a snapshot folder naming the app whose background group writes it. The cross-process
/// lock dies with the process while `nsurlsessiond` keeps writing, so other apps of the group read this instead:
/// they neither start nor delete a snapshot another app's group holds. The owner removes it when the group ends.
package enum BackgroundDownloadMarker {
    static let attribute = "dev.tonamox.background-download"

    package static let currentOwner: String = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName

    package static func owner(of directory: URL) -> String? {
        ExtendedAttributes.string(named: attribute, of: directory)
    }

    package static func mark(_ directory: URL, owner: String) {
        if !ExtendedAttributes.set(owner, name: attribute, on: directory) {
            log.error("could not mark \(directory.lastPathComponent, privacy: .public) as downloading")
        }
    }

    package static func clear(_ directory: URL) {
        ExtendedAttributes.remove(named: attribute, from: directory)
    }

    /// Whether another app's background group holds `url`. A marker of this app is judged by its own engine, which
    /// knows whether a ticket still exists.
    package static func isHeldElsewhere(_ url: URL, owner: String = currentOwner) -> Bool {
        guard let holder = Self.owner(of: url) else { return false }
        return holder != owner
    }

    private static let log = Logger(subsystem: "dev.auralocal", category: "BackgroundDownloads")
}

// MARK: - Store

extension BackgroundDownloadStore {
    private static let groupExtension = "group"
    private static let groupEncoder = JSONEncoder()
    private static let groupDecoder = JSONDecoder()
    private static let groupLog = Logger(subsystem: "dev.auralocal", category: "BackgroundDownloads")

    func groupURL(_ key: String) -> URL {
        directory.appending(path: Self.stem(for: key) + "." + Self.groupExtension, directoryHint: .notDirectory)
    }

    package func saveGroup(_ group: BackgroundDownloadGroup) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Self.groupEncoder.encode(group).write(to: groupURL(group.groupKey), options: .atomic)
        } catch {
            Self.groupLog.error(
                "could not save the group \(group.groupKey, privacy: .public): \(error, privacy: .public)")
        }
    }

    package func loadGroups() -> [BackgroundDownloadGroup] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasSuffix("." + Self.groupExtension) }.compactMap { name in
            let file = directory.appending(path: name, directoryHint: .notDirectory)
            guard let data = try? Data(contentsOf: file) else { return nil }
            return try? Self.groupDecoder.decode(BackgroundDownloadGroup.self, from: data)
        }
    }

    package func removeGroup(_ key: String) {
        try? FileManager.default.removeItem(at: groupURL(key))
    }
}
