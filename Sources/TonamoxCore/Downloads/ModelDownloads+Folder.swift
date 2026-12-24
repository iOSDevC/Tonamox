import Foundation

// MARK: - Folder downloads

extension ModelDownloads {

    // MARK: Public

    /// Downloads every file under `folder` of `repoID` at `revision` whose path relative to `folder` equals or
    /// starts with one of `include` (a trailing "/" means a directory), keeping the repo layout. Resumes `.partial`
    /// files, checks free space, verifies each LFS file's SHA-256, and writes `.complete` (holding `revision`)
    /// inside the folder after the last file. Returns the local folder (``localFolder(repoID:folder:)``), or the
    /// finished copy an earlier version left in Caches. `progress` receives (bytes on disk, total bytes).
    ///
    /// The folder records the revision its files come from. Files from another revision, finished or partial, are
    /// deleted before fetching, so a file of the same size is never kept from the old revision.
    ///
    /// The listing is untrusted: an absolute path, a `.` or `..` segment, a backslash, a NUL or a path outside
    /// `folder` throws ``ModelDownloadError/unsupported(_:)`` before anything is written. An `include` entry that
    /// matches no file throws ``ModelDownloadError/notFound(repoID:path:)``.
    ///
    /// Downloads into one repo run one at a time, also across processes sharing the storage root; a later call for a
    /// finished folder returns it without a transfer.
    public static func downloadFolder(repoID: String, revision: String, folder: String, include: [String],
                                      auth: any DownloadAuthorizing = NoDownloadAuth(),
                                      progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        try await downloadFolder(repoID: repoID, revision: revision, folder: folder, include: include,
                                 transfer: HubFileTransfer(auth: auth), root: storageRoot,
                                 fallbackRoots: ModelStorage.fallbackRoots, progress: progress)
    }

    /// Adds optional components to a folder `downloadFolder` already finished at `revision`, in the root that holds it
    /// (the storage root, or the copy an earlier version left in Caches), and returns that folder. `include` selects
    /// files as in `downloadFolder`.
    ///
    /// The folder stays complete throughout: the files are fetched and verified in a hidden staging folder inside it,
    /// then each entry of `include` is renamed into place, so a loader never sees half of one. A cancel or a failure
    /// leaves the staged files, partial ones included, for the next call; deleting the folder removes them too. Throws
    /// ``ModelDownloadError/unsupported(_:)`` when the folder is not finished at `revision`.
    public static func downloadExtraComponents(repoID: String, revision: String, folder: String, include: [String],
                                               auth: any DownloadAuthorizing = NoDownloadAuth(),
                                               progress: @escaping @Sendable (Int64, Int64) -> Void) async throws
        -> URL {
        try await downloadExtraComponents(repoID: repoID, revision: revision, folder: folder, include: include,
                                          transfer: HubFileTransfer(auth: auth), root: storageRoot,
                                          fallbackRoots: ModelStorage.fallbackRoots, progress: progress)
    }

    /// Files and sizes ``downloadFolder(repoID:revision:folder:include:auth:progress:)`` would fetch, without
    /// downloading them.
    public static func planFolder(repoID: String, revision: String, folder: String, include: [String],
                                  auth: any DownloadAuthorizing = NoDownloadAuth()) async throws -> DownloadPlan {
        try await planFolder(repoID: repoID, revision: revision, folder: folder, include: include,
                             transfer: HubFileTransfer(auth: auth), root: storageRoot)
    }

    /// Where `downloadFolder` puts `folder`:
    /// `<root>/huggingface/hub/models--org--repo/snapshots/main/<folder>` under ``ModelStorage/rootDirectory``.
    public static func localFolder(repoID: String, folder: String) -> URL {
        localFolder(repoID: repoID, folder: folder, root: storageRoot)
    }

    /// The folder `downloadFolder` finished for `revision`: ``localFolder(repoID:folder:)``, else the copy an
    /// earlier version downloaded into Caches. `nil` when neither is complete.
    public static func completedFolder(repoID: String, folder: String, revision: String) -> URL? {
        completedFolder(repoID: repoID, folder: folder, revision: revision, roots: ModelStorage.readRoots)
    }

    /// Whether `downloadFolder` finished `folder` of `repoID` at `revision`, in the storage root or in Caches.
    public static func isFolderComplete(repoID: String, folder: String, revision: String) -> Bool {
        completedFolder(repoID: repoID, folder: folder, revision: revision) != nil
    }

    /// Whether `directory` holds the `.complete` marker `downloadFolder` writes after its last file, for
    /// `revision`. A folder finished at another revision is not complete.
    public static func isFolderComplete(at directory: URL, revision: String) -> Bool {
        recordedRevision(in: directory, marker: completeMarker) == revision
    }

    /// Removes `models--org--repo` (finished and partial files) from the storage root and from the app's private
    /// root when storage is shared through an App Group; in Caches only its `snapshots/main`, since a Hugging Face
    /// cache there may hold the same repo. Throws ``ModelFilesInUseError`` while a download writes into the repo.
    public static func deleteRepo(_ repoID: String) throws {
        let repo = try validated(repoID: repoID)
        try whileNotDownloading(snapshotDirectory(repoID: repo, root: storageRoot)) {
            try deleteRepo(repo, root: storageRoot)
            for ownedRoot in ModelStorage.ownedFallbackRoots {
                try deleteRepo(repo, root: ownedRoot)
            }
            try deleteLegacySnapshot(repoID: repo, root: ModelStorage.legacyRoot)
        }
        TonamoxSharedStorage.postChange(.models)
    }

    /// Removes `folder` of `repoID` with its partial files and markers, then the parents it leaves empty, so
    /// `models--org--repo` goes with the last folder; in every root models are read from. Other folders of the repo
    /// stay. Does nothing when absent. Throws ``ModelFilesInUseError`` while a download writes into the repo.
    public static func deleteFolder(repoID: String, folder: String) throws {
        let repo = try validated(repoID: repoID)
        let hub = repoFolder(repoID: repo, root: storageRoot).deletingLastPathComponent()
        try whileNotDownloading(snapshotDirectory(repoID: repo, root: storageRoot), removingEmptyFoldersUpTo: hub) {
            for root in ModelStorage.readRoots {
                try deleteFolder(repoID: repo, folder: folder, root: root)
            }
        }
        TonamoxSharedStorage.postChange(.models)
    }

    // MARK: Revision

    /// Written before the first file is fetched: the revision the files in the folder come from.
    static let revisionMarker = ".revision"

    static func recordedRevision(in directory: URL, marker: String) -> String? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(marker)) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Deletes `directory` when its files were fetched for another revision, or for an unrecorded one.
    static func discardOtherRevision(in directory: URL, keeping revision: String) throws {
        guard FileManager.default.fileExists(atPath: directory.path),
              recordedRevision(in: directory, marker: revisionMarker) != revision else { return }
        try FileManager.default.removeItem(at: directory)
    }

    // MARK: Paths

    static func localFolder(repoID: String, folder: String, root: URL) -> URL {
        snapshotDirectory(repoID: repoID, root: root).appending(path: folder, directoryHint: .isDirectory)
    }

    static func completedFolder(repoID: String, folder: String, revision: String, roots: [URL]) -> URL? {
        roots.lazy.map { localFolder(repoID: repoID, folder: folder, root: $0) }
            .first { isFolderComplete(at: $0, revision: revision) }
    }

    /// Relative, non-empty, and free of `.`/`..`/empty segments, backslashes and NULs.
    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0") else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    static func isSafeListedPath(_ path: String, under folder: String) -> Bool {
        isSafeRelativePath(path) && path.hasPrefix(folder + "/")
    }

    /// `path` inside `snapshot`, refusing anything that would land outside it.
    static func destination(for path: String, in snapshot: URL) throws -> URL {
        let destination = snapshot.appending(path: path).diskIndependentFileURL
        guard isSafeRelativePath(path),
              destination.storagePath.hasPrefix(snapshot.storagePath + "/") else {
            throw ModelDownloadError.unsupported("Unsafe path in the Hugging Face listing: \(path)")
        }
        return destination
    }

    static func validated(repoID: String) throws -> String {
        let parts = repoID.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ isSafeRelativePath(String($0)) }) else {
            throw ModelDownloadError.unsupported("Not a Hugging Face repository id: \(repoID)")
        }
        return repoID
    }

    static func validated(folder: String) throws -> String {
        guard isSafeRelativePath(folder) else {
            throw ModelDownloadError.unsupported("Not a safe folder path: \(folder)")
        }
        return folder
    }

    static func validated(include: [String]) throws -> [String] {
        let unsafe = include.first { !isSafeRelativePath($0.hasSuffix("/") ? String($0.dropLast()) : $0) }
        if let unsafe { throw ModelDownloadError.unsupported("Not a safe path to include: \(unsafe)") }
        return include
    }

    // MARK: Plan

    static func planFolder(repoID: String, revision: String, folder: String, include: [String],
                           transfer: HubFileTransfer, root: URL) async throws -> DownloadPlan {
        let files = try await folderFiles(repoID: repoID, revision: revision, folder: folder, include: include,
                                          transfer: transfer)
        let snapshot = snapshotDirectory(repoID: repoID, root: root)
        let present = try files.map { onDiskBytes(try destination(for: $0.path, in: snapshot)) }.saturatingSum()
        // Files from another revision are deleted before the download, so they do not count.
        let directory = localFolder(repoID: repoID, folder: folder, root: root)
        let current = recordedRevision(in: directory, marker: revisionMarker) == revision
        return DownloadPlan(repoID: repoID, files: files, bytesOnDisk: current ? present : 0)
    }

    /// The listed files under `folder` selected by `include`, sized. Rejects the whole listing if any path is unsafe.
    static func folderFiles(repoID: String, revision: String, folder: String, include: [String],
                            transfer: HubFileTransfer) async throws -> [PlannedFile] {
        _ = try validated(repoID: repoID)
        _ = try validated(include: include)
        let prefix = try validated(folder: folder) + "/"
        let listed = try await transfer.listFiles(repoID: repoID, revision: revision, under: folder)
        if let unsafe = listed.first(where: { !isSafeListedPath($0.path, under: folder) }) {
            throw ModelDownloadError.unsupported("Unsafe path in the Hugging Face listing: \(unsafe.path)")
        }
        let relative: (RemoteFile) -> String = { String($0.path.dropFirst(prefix.count)) }
        let matching = listed.filter { file in include.contains { matchesInclude(relative(file), entry: $0) } }
        guard !matching.isEmpty else { throw ModelDownloadError.incompleteRepo(repoID: repoID) }
        if let missing = include.first(where: { entry in
            !matching.contains { matchesInclude(relative($0), entry: entry) }
        }) {
            throw ModelDownloadError.notFound(repoID: repoID, path: prefix + missing)
        }
        var planned: [PlannedFile] = []
        for file in matching {
            planned.append(try await sized(file, repoID: repoID, revision: revision, transfer: transfer))
        }
        return planned
    }

    /// An entry ending in "/" selects everything under that directory; any other entry selects one file.
    static func matchesInclude(_ relativePath: String, entry: String) -> Bool {
        entry.hasSuffix("/") ? relativePath.hasPrefix(entry) : relativePath == entry
    }

    // MARK: Download

    /// `fallbackRoots` are only read: a complete, intact copy there is returned instead of downloaded again.
    static func downloadFolder(repoID: String, revision: String, folder: String, include: [String],
                               transfer: HubFileTransfer, root: URL, fallbackRoots: [URL] = [],
                               progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        _ = try validated(repoID: repoID)
        _ = try validated(include: include)
        let directory = localFolder(repoID: repoID, folder: try validated(folder: folder), root: root)
        if isIntact(directory, revision: revision, include: include) { return directory }
        let previous = fallbackRoots.lazy.map { localFolder(repoID: repoID, folder: folder, root: $0) }
            .first { isIntact($0, revision: revision, include: include) }
        if let previous { return previous }

        // Keyed by the snapshot, not the folder: nested folders and a repo's MLX files then exclude each other
        // across processes too.
        let snapshot = snapshotDirectory(repoID: repoID, root: root)
        return try await DownloadGate.shared.exclusive(snapshot) { _ in
            try await fetchFolder(repoID: repoID, revision: revision, folder: folder, include: include,
                                  into: directory, snapshot: snapshot, transfer: transfer, progress: progress)
        }
    }

    private static func fetchFolder(repoID: String, revision: String, folder: String, include: [String],
                                    into directory: URL, snapshot: URL, transfer: HubFileTransfer,
                                    progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        // The call this one waited for may have finished the folder.
        if isIntact(directory, revision: revision, include: include) { return directory }
        let marker = directory.appendingPathComponent(completeMarker)
        if isFolderComplete(at: directory, revision: revision) {
            // Something was removed after completion: refetch what is missing.
            try FileManager.default.removeItem(at: marker)
        }

        let files = try await folderFiles(repoID: repoID, revision: revision, folder: folder, include: include,
                                          transfer: transfer)
        try discardOtherRevision(in: directory, keeping: revision)
        let targets = try files.map { (file: $0, destination: try destination(for: $0.path, in: snapshot)) }
        let total = files.map(\.sizeBytes).saturatingSum()
        let present = targets.map { onDiskBytes($0.destination) }.saturatingSum()
        try transfer.ensureSpace(remaining: max(0, total - present), at: snapshot)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(revision.utf8).write(to: directory.appendingPathComponent(revisionMarker))

        var finished: Int64 = 0
        for target in targets {
            try Task.checkCancellation()
            try await fetchFolderFile(target.file, to: target.destination, repoID: repoID, revision: revision,
                                      transfer: transfer, finished: finished, total: total, progress: progress)
            finished += target.file.sizeBytes
        }
        progress(total, total)
        try Data(revision.utf8).write(to: marker)
        TonamoxSharedStorage.postChange(.models)
        return directory
    }

    // MARK: Extra components

    /// Inside the finished folder: a rename stays on one volume, and whatever deletes the folder deletes it.
    static let stagingFolder = ".staged-components"

    static func downloadExtraComponents(repoID: String, revision: String, folder: String, include: [String],
                                        transfer: HubFileTransfer, root: URL, fallbackRoots: [URL] = [],
                                        progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        _ = try validated(repoID: repoID)
        _ = try validated(folder: folder)
        _ = try validated(include: include)
        // A delete or another download of the repo locks the storage root's snapshot, whichever root is written.
        return try await DownloadGate.shared.exclusive(snapshotDirectory(repoID: repoID, root: root)) { _ in
            guard let directory = completedFolder(repoID: repoID, folder: folder, revision: revision,
                                                  roots: [root] + fallbackRoots) else {
                throw ModelDownloadError.unsupported("Download \(repoID)/\(folder) before its extra components.")
            }
            try await fetchExtraComponents(repoID: repoID, revision: revision, folder: folder, include: include,
                                           into: directory, transfer: transfer, progress: progress)
            return directory
        }
    }

    private static func fetchExtraComponents(repoID: String, revision: String, folder: String, include: [String],
                                             into directory: URL, transfer: HubFileTransfer,
                                             progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        let listed = try await folderFiles(repoID: repoID, revision: revision, folder: folder, include: include,
                                           transfer: transfer)
        let relative: (PlannedFile) -> String = { String($0.path.dropFirst(folder.count + 1)) }
        let missing = try include.filter { entry in
            try !listed.filter { matchesInclude(relative($0), entry: entry) }
                .allSatisfy { try isInPlace($0, at: try destination(for: relative($0), in: directory)) }
        }
        let files = listed.filter { file in missing.contains { matchesInclude(relative(file), entry: $0) } }
        guard !files.isEmpty else { return }

        let staging = directory.appending(path: stagingFolder, directoryHint: .isDirectory)
        try discardOtherRevision(in: staging, keeping: revision)
        let targets = try files.map { (file: $0, staged: try destination(for: relative($0), in: staging)) }
        let total = files.map(\.sizeBytes).saturatingSum()
        let present = targets.map { onDiskBytes($0.staged) }.saturatingSum()
        try transfer.ensureSpace(remaining: max(0, total - present), at: directory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data(revision.utf8).write(to: staging.appendingPathComponent(revisionMarker))

        var finished: Int64 = 0
        for target in targets {
            try Task.checkCancellation()
            try await fetchFolderFile(target.file, to: target.staged, repoID: repoID, revision: revision,
                                      transfer: transfer, finished: finished, total: total, progress: progress)
            finished += target.file.sizeBytes
        }
        try Task.checkCancellation()
        for entry in missing {
            try moveIntoPlace(staging.appending(path: entry), at: directory.appending(path: entry))
        }
        try? FileManager.default.removeItem(at: staging)
        progress(total, total)
        TonamoxSharedStorage.postChange(.models)
    }

    /// Like ``FileIntegrity/reusable(_:expectedSHA256:)``, but leaves a file that does not match where it is.
    private static func isInPlace(_ file: PlannedFile, at location: URL) throws -> Bool {
        guard HubFileTransfer.fileSize(at: location) == file.sizeBytes else { return false }
        guard let expected = file.sha256, FileIntegrity.verifiedSHA256(of: location) != expected else { return true }
        return try FileIntegrity.sha256(of: location) == expected
    }

    /// One rename; a damaged item already there is replaced.
    private static func moveIntoPlace(_ staged: URL, at location: URL) throws {
        switch ModelStorage.moveExclusively(staged, to: location, fileManager: .default) {
        case .moved:
            return
        case .conflict:
            _ = try FileManager.default.replaceItemAt(location, withItemAt: staged)
        case .vanished:
            throw POSIXError(.ENOENT)
        case .failed(let code):
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    // MARK: Checks and transfer

    static func isIntact(_ directory: URL, revision: String, include: [String]) -> Bool {
        isFolderComplete(at: directory, revision: revision) && include.allSatisfy {
            FileManager.default.fileExists(atPath: directory.appending(path: $0).path)
        }
    }

    private static func fetchFolderFile(_ file: PlannedFile, to destination: URL, repoID: String, revision: String,
                                        transfer: HubFileTransfer, finished: Int64, total: Int64,
                                        progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        if HubFileTransfer.fileSize(at: destination) == file.sizeBytes,
           try FileIntegrity.reusable(destination, expectedSHA256: file.sha256) { return }
        guard let url = fileURL(repoID: repoID, revision: revision, path: file.path) else {
            throw ModelDownloadError.unsupported("Not a Hugging Face repository id: \(repoID)")
        }
        try await transfer.fetch(url, to: destination, expectedSize: file.sizeBytes, expectedSHA256: file.sha256,
                                 repoID: repoID, path: file.path) { bytes in
            progress(finished + bytes, total)
        }
    }

    // MARK: Delete

    static func deleteRepo(_ repoID: String, root: URL, fileManager: FileManager = .default) throws {
        try removeIfPresent(repoFolder(repoID: try validated(repoID: repoID), root: root), fileManager: fileManager)
    }

    static func deleteFolder(repoID: String, folder: String, root: URL, fileManager: FileManager = .default) throws {
        let repo = try validated(repoID: repoID)
        let directory = localFolder(repoID: repo, folder: try validated(folder: folder), root: root)
        try removeIfPresent(directory, fileManager: fileManager)
        removeEmptyFolders(from: directory.deletingLastPathComponent(),
                           upTo: repoFolder(repoID: repo, root: root).deletingLastPathComponent(),
                           fileManager: fileManager)
    }
}
