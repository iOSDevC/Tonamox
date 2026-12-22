import Foundation
import Synchronization

// MARK: - Plan

/// One file a download will fetch.
public struct PlannedFile: Sendable, Equatable {
    /// Repo-relative path.
    public let path: String
    public let sizeBytes: Int64
    /// The SHA-256 Hugging Face publishes for an LFS file; `nil` for a file kept in git.
    let sha256: String?

    public init(path: String, sizeBytes: Int64) {
        self.init(path: path, sizeBytes: sizeBytes, sha256: nil)
    }

    init(path: String, sizeBytes: Int64, sha256: String?) {
        self.path = path
        self.sizeBytes = sizeBytes
        self.sha256 = sha256
    }

    /// Path and size, as before the checksum existed: it is download bookkeeping, not part of what a plan shows.
    public static func == (lhs: PlannedFile, rhs: PlannedFile) -> Bool {
        lhs.path == rhs.path && lhs.sizeBytes == rhs.sizeBytes
    }
}

/// What downloading a model involves, computed without downloading it.
public struct DownloadPlan: Sendable, Equatable {
    public let repoID: String
    public let files: [PlannedFile]
    public let totalBytes: Int64
    /// Finished files plus `.partial` bytes already on disk.
    public let bytesOnDisk: Int64

    public init(repoID: String, files: [PlannedFile], bytesOnDisk: Int64) {
        self.repoID = repoID
        self.files = files
        self.totalBytes = files.map(\.sizeBytes).saturatingSum()
        self.bytesOnDisk = bytesOnDisk
    }

    public var remainingBytes: Int64 { max(0, totalBytes - bytesOnDisk) }
}

// MARK: - ModelDownloads

/// Download-only API: fetches a model to the exact path its backend loads from, without loading it. Paths are under
/// ``ModelStorage/rootDirectory`` (`<root>` below):
///
/// - GGUF: `<root>/models/<org>/<repo>/<ggufFilename>` (``Model/resolvedFileURL``).
/// - MLX: `<root>/huggingface/hub/models--<org>--<repo>/snapshots/main/` plus a `.complete` marker
///   (``Model/isDownloaded``), with only the files mlx-swift-lm reads.
///
/// A model an earlier version downloaded into Caches is used from there until it is migrated, and is not fetched
/// again. Transfers resume from `<file>.partial` after a cancel, a network cut or a relaunch. Each finished LFS file
/// is hashed and compared with the SHA-256 Hugging Face publishes for it before it is moved into place; a mismatch
/// deletes it and throws ``ModelIntegrityError/checksumMismatch(path:expected:actual:)``. Only single-file GGUF
/// quants at the top level of a repo are supported. The Hugging Face token comes from ``KeychainDownloadAuth``.
/// ``downloadFolder(repoID:revision:folder:include:auth:progress:)`` fetches one folder of a repo instead, such as
/// a Core ML model, and sends no token by default. Two downloads that would write the same `.partial` files never run
/// at once; see ``download(_:auth:progress:)``.
public enum ModelDownloads {

    /// Mirrors mlx-swift-lm's `modelDownloadPatterns` (`ModelFactory.swift`, package-internal there).
    static let mlxFilePatterns = ["*.safetensors", "*.json", "*.jinja"]
    static let completeMarker = ".complete"
    /// The MLX snapshot folder is always `main`, whatever revision was fetched; ``Model/isDownloaded`` reads it.
    static let snapshotFolder = "main"

    static var storageRoot: URL { ModelStorage.rootDirectory }

    // MARK: Public

    /// Files and sizes for `model` without downloading. GGUF: one file (HEAD). MLX: the filtered top-level tree.
    public static func plan(for model: Model,
                            auth: any DownloadAuthorizing = KeychainDownloadAuth()) async throws -> DownloadPlan {
        try await plan(for: model, transfer: HubFileTransfer(auth: auth), root: storageRoot)
    }

    /// Downloads to the exact path the backends load from, resuming any `.partial` (a GGUF one left in Caches is
    /// moved into the storage root first), and verifies each LFS file's SHA-256. Returns the GGUF file or the MLX
    /// snapshot folder; one still in Caches from an earlier version is returned as is. `progress` receives (bytes
    /// on disk, total bytes). Cancel the calling task to stop; the partial file is kept for the next call.
    ///
    /// Downloads of one file or snapshot run one at a time, from any API or process sharing the storage root: a later
    /// call waits, then returns the finished model without a transfer. Cancelling a waiting call stops only that call.
    ///
    /// With ``DownloadedModels/useAppDownloadsFolder(_:)`` a GGUF lands in that folder, unless a finished copy is
    /// already in a storage root.
    public static func download(_ model: Model,
                                auth: any DownloadAuthorizing = KeychainDownloadAuth(),
                                progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        try await download(model, transfer: HubFileTransfer(auth: auth), root: storageRoot,
                           fallbackRoots: ModelStorage.fallbackRoots, appFolder: DownloadedModels.appDownloadsFolder,
                           progress: progress)
    }

    /// Removes the model's files, finished and partial, from the storage root, from the app's private root when
    /// storage is shared through an App Group, and from Caches. GGUF: the file, then its empty `<org>/<repo>`
    /// folders; MLX: the whole `models--<org>--<repo>` folder (in Caches only its `snapshots/main`, since a Hugging
    /// Face cache there may hold the same repo). Unload the model first (``ModelManager/evict(_:)``).
    ///
    /// Throws ``ModelFilesInUseError`` without deleting anything while a download, in this process or another,
    /// writes the model.
    public static func delete(_ model: Model) throws {
        if model.format == .gguf, let folder = DownloadedModels.appDownloadsFolder {
            try deleteFromAppFolder(model, folder: folder)
        }
        try delete(model, root: storageRoot, ownedFallbackRoots: ModelStorage.ownedFallbackRoots,
                   legacyRoot: ModelStorage.legacyRoot)
        TonamoxSharedStorage.postChange(.models)
    }

    /// Removes one finished GGUF file, its `.partial` and the folders that leaves empty, and returns the bytes the
    /// file held (0 for a symlink, which frees nothing). The file must sit under one of
    /// ``DownloadedModels/modelsDirectories``, or directly in one of `extraFolders` (an app's Documents, say).
    ///
    /// Refuses with ``ModelFilesInUseError`` while a download holds the file, in this process or another app of the
    /// group, and with ``ModelFileOutsideStorageError`` anywhere else. Unloading the model is the caller's job.
    @discardableResult
    public static func deleteFile(at file: URL, extraFolders: [URL] = []) throws -> Int64 {
        let bytes = try deleteFile(at: file, roots: DownloadedModels.modelsDirectories, extraFolders: extraFolders)
        TonamoxSharedStorage.postChange(.models)
        return bytes
    }

    static func deleteFile(at file: URL, roots: [URL], extraFolders: [URL],
                           fileManager: FileManager = .default) throws -> Int64 {
        let target = file.standardizedFileURL
        let path = target.storagePath
        let folder = target.deletingLastPathComponent().storagePath
        let root = roots.first { path.hasPrefix($0.storagePath + "/") }
        let isDirectChild = extraFolders.contains { $0.storagePath == folder }
        guard target.pathExtension.lowercased() == "gguf", root != nil || isDirectChild else {
            throw ModelFileOutsideStorageError(name: target.lastPathComponent)
        }
        let attributes = try fileManager.attributesOfItem(atPath: path)
        let isLink = attributes[.type] as? FileAttributeType == .typeSymbolicLink
        let bytes = isLink ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? 0
        try whileNotDownloading(target, removingEmptyFoldersUpTo: root) {
            try fileManager.removeItem(at: target)
            try removeIfPresent(HubFileTransfer.partialURL(for: target), fileManager: fileManager)
        }
        return bytes
    }

    /// The model's finished and partial files in an app downloads folder, each removed under its own lock.
    static func deleteFromAppFolder(_ model: Model, folder: URL) throws {
        let filename = try ggufTarget(for: model, root: folder).file.lastPathComponent
        for file in AppFolderLayout.candidates(repoID: model.repoID, filename: filename, in: folder) {
            try deleteOwned(file, repoID: model.repoID, folder: folder)
        }
    }

    private static func deleteOwned(_ file: URL, repoID: String, folder: URL) throws {
        let owned = AppFolderLayout.ownedFiles(at: file, repoID: repoID)
        guard !owned.isEmpty else { return }
        try whileNotDownloading(file, removingEmptyFoldersUpTo: folder) {
            for item in owned {
                try FileManager.default.removeItem(at: item)
            }
        }
    }

    /// Everything in `root` and `ownedFallbackRoots`, only Tonamox's part in `legacyRoot`, under `root`'s lock.
    static func delete(_ model: Model, root: URL, ownedFallbackRoots: [URL], legacyRoot: URL) throws {
        let target = try downloadLockTarget(for: model, root: root)
        try whileNotDownloading(target, removingEmptyFoldersUpTo: modelsRoot(root)) {
            try delete(model, root: root)
            for ownedRoot in ownedFallbackRoots {
                try delete(model, root: ownedRoot)
            }
            try deleteLegacy(model, root: legacyRoot)
        }
    }

    /// Bytes on disk for `model`, finished plus partial, in the storage root and in Caches; 0 when nothing is there.
    public static func bytesOnDisk(for model: Model) -> Int64 {
        let shared = ModelStorage.readRoots.map { bytesOnDisk(for: model, root: $0) }.saturatingSum()
        guard let folder = DownloadedModels.appDownloadsFolder else { return shared }
        let (sum, overflow) = shared.addingReportingOverflow(appFolderBytes(for: model, folder: folder))
        return overflow ? .max : sum
    }

    /// Finished plus partial bytes of a GGUF in an app downloads folder; 0 for MLX, which never lands there.
    static func appFolderBytes(for model: Model, folder: URL) -> Int64 {
        guard model.format == .gguf, let filename = model.ggufFilename, model.localFileURL == nil else { return 0 }
        return AppFolderLayout.ownedFiles(repoID: model.repoID, filename: filename, in: folder)
            .map { HubFileTransfer.fileSize(at: $0) ?? 0 }.saturatingSum()
    }

    /// Where a GGUF download of `model` writes: the app downloads folder when one is set, else `root`.
    static func ggufDestination(for model: Model, root: URL, appFolder: URL?) throws -> (file: URL, source: URL) {
        let target = try ggufTarget(for: model, root: root)
        guard let appFolder else { return target }
        let file = AppFolderLayout.destination(repoID: model.repoID, filename: target.file.lastPathComponent,
                                                  in: appFolder)
        return (file, target.source)
    }

    // MARK: Background transfers

    private static let backgroundEngine = Mutex<BackgroundModelDownloads?>(nil)

    /// The engine ``enableBackgroundTransfers(sessionIdentifier:)`` created; `nil` keeps every download in the
    /// foreground.
    package static var background: BackgroundModelDownloads? {
        backgroundEngine.withLock { $0 }
    }

    /// Opts this app into background `URLSession` transfers for single-file GGUF downloads and MLX snapshots started
    /// through TonamoxUI's `ModelDownloadCenter`: they keep going while the app is suspended and survive a relaunch by
    /// the system. An MLX snapshot runs one task per file and gets its `.complete` marker only after the last file is
    /// verified and in place. Call it once at launch, before any view, with an identifier unique to the app
    /// (`<bundle id>.model-downloads`); it recreates the session and picks up the transfers of an earlier launch.
    /// A second call with another identifier is ignored. Folders and apps that never call this keep the foreground
    /// path.
    public static func enableBackgroundTransfers(sessionIdentifier: String) {
        let created = backgroundEngine.withLock { engine -> BackgroundModelDownloads? in
            guard engine == nil else { return nil }
            let made = BackgroundModelDownloads { events in
                URLBackgroundTransferSession(identifier: sessionIdentifier, events: events)
            }
            engine = made
            identifierBox.withLock { $0 = sessionIdentifier }
            return made
        }
        guard let created else { return }
        Task { await created.reattach() }
    }

    /// Hands the completion handler of `application(_:handleEventsForBackgroundURLSession:completionHandler:)` to
    /// the engine, which calls it on the main queue once the session delivered its events. Returns `false`, without
    /// calling it, for a session this SDK does not own.
    @discardableResult
    public static func handleBackgroundEvents(forSession identifier: String,
                                              completion: @escaping @Sendable () -> Void) -> Bool {
        guard let engine = background, identifier == backgroundIdentifier(engine) else { return false }
        engine.handleEvents(completion: completion)
        return true
    }

    private static let identifierBox = Mutex<String?>(nil)

    private static func backgroundIdentifier(_ engine: BackgroundModelDownloads) -> String? {
        identifierBox.withLock { $0 }
    }

    /// Free space for important data on the volume of ``ModelStorage/rootDirectory``, where every download lands;
    /// `nil` when unknown. ``download(_:auth:progress:)`` requires the remaining bytes plus a 20 % margin.
    public static func availableDiskBytes() -> Int64? {
        HubFileTransfer.volumeFreeSpace(storageRoot)
    }

    /// The SHA-256 a download verified `file` against, or `nil` when it was not verified: downloaded before
    /// verification existed, from a source that publishes no SHA-256, or changed in size since.
    public static func verifiedSHA256(of file: URL) -> String? {
        FileIntegrity.verifiedSHA256(of: file)
    }

    // MARK: Paths

    /// The path whose ``DownloadFileLock`` a download of `model` holds: the GGUF file or the snapshot folder.
    static func downloadLockTarget(for model: Model, root: URL) throws -> URL {
        switch model.format {
        case .gguf: try ggufTarget(for: model, root: root).file
        case .mlx: snapshotDirectory(repoID: model.repoID, root: root)
        }
    }

    /// Runs `body` while holding `destination`'s download lock, taken without waiting. With `emptyFoldersRoot`, then
    /// removes the folders above `destination` that are left empty, up to that root. A background transfer's ticket
    /// for `destination` or a file inside it, and another app's background marker on it, count as a held lock.
    package static func whileNotDownloading<T>(_ destination: URL,
                                               removingEmptyFoldersUpTo emptyFoldersRoot: URL? = nil,
                                               backgroundEngine: BackgroundModelDownloads? = background,
                                               _ body: () throws -> T) throws -> T {
        let result: T
        // The process lock dies with a relaunch while a background transfer keeps writing.
        if backgroundEngine?.isBusy(destination) == true || BackgroundDownloadMarker.isHeldElsewhere(destination) {
            throw ModelFilesInUseError(name: destination.lastPathComponent)
        }
        switch try DownloadFileLock.attempt(for: destination) {
        case .absent:
            return try body()
        case .busy:
            throw ModelFilesInUseError(name: destination.lastPathComponent)
        case .held(let lock):
            do {
                defer { lock.release() }
                result = try body()
            }
        }
        // Only now: the lock file kept its folder from being empty until the release unlinked it.
        if let emptyFoldersRoot {
            removeEmptyFolders(from: destination.deletingLastPathComponent(), upTo: emptyFoldersRoot,
                               fileManager: .default)
        }
        return result
    }

    static func modelsRoot(_ root: URL) -> URL {
        root.appendingPathComponent("models")
    }

    static func repoFolder(repoID: String, root: URL) -> URL {
        root.appending(path: "huggingface/hub/models--\(repoID.replacingOccurrences(of: "/", with: "--"))")
    }

    static func snapshotDirectory(repoID: String, root: URL) -> URL {
        repoFolder(repoID: repoID, root: root).appending(path: "snapshots/\(snapshotFolder)")
    }

    /// The GGUF destination, or why this model cannot be downloaded here.
    static func ggufTarget(for model: Model, root: URL) throws -> (file: URL, source: URL) {
        guard model.localFileURL == nil else {
            throw ModelDownloadError.unsupported("\(model.displayName) is a local file; there is nothing to download.")
        }
        guard let filename = model.ggufFilename, !filename.isEmpty else {
            throw ModelDownloadError.unsupported("\(model.displayName) has no GGUF file name.")
        }
        // A repo subfolder (`gguf/x.gguf`) is kept under the repo folder; a path that could leave it is refused.
        let components = filename.split(separator: "/", omittingEmptySubsequences: false)
        guard !filename.hasPrefix("/"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ModelDownloadError.unsupported("\(filename) is not a file path inside the repo.")
        }
        guard !HuggingFaceRepo.isShard(filename) else {
            throw ModelDownloadError.unsupported("\(filename) is one part of a split quant; Tonamox loads single files.")
        }
        let parts = model.repoID.split(separator: "/").map(String.init)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0 != ".." }),
              let source = model.downloadURL
                ?? HuggingFaceRepo.resolveURL(owner: parts[0], repo: parts[1], revision: "main", path: filename)
        else {
            throw ModelDownloadError.unsupported("Not a Hugging Face repository id: \(model.repoID)")
        }
        let file = modelsRoot(root).appendingPathComponent(model.repoID).appendingPathComponent(filename)
        return (file, source)
    }

    // MARK: Plan

    static func plan(for model: Model, transfer: HubFileTransfer, root: URL,
                     appFolder: URL? = DownloadedModels.appDownloadsFolder) async throws -> DownloadPlan {
        switch model.format {
        case .gguf:
            let target = try ggufTarget(for: model, root: root)
            let path = target.file.lastPathComponent
            let size = try await transfer.size(of: target.source, repoID: model.repoID, path: path)
            let present = appFolder.map { appFolderBytes(for: model, folder: $0) } ?? bytesOnDisk(for: model, root: root)
            return DownloadPlan(repoID: model.repoID, files: [PlannedFile(path: path, sizeBytes: size)],
                                bytesOnDisk: present)
        case .mlx:
            let files = try await snapshotFiles(repoID: model.repoID, patterns: mlxFilePatterns, transfer: transfer)
            let directory = snapshotDirectory(repoID: model.repoID, root: root)
            let present = files.map { onDiskBytes(directory.appendingPathComponent($0.path)) }.saturatingSum()
            return DownloadPlan(repoID: model.repoID, files: files, bytesOnDisk: present)
        }
    }

    /// Top-level files matching `patterns`, sized from the tree (HEAD when the tree has no size). Throws
    /// ``ModelDownloadError/incompleteRepo(repoID:)`` when a model download would miss weights or config.
    static func snapshotFiles(repoID: String, patterns: [String], revision: String = snapshotFolder,
                              transfer: HubFileTransfer) async throws -> [PlannedFile] {
        let listed = try await transfer.listTopLevelFiles(repoID: repoID, revision: revision)
        let matching = listed.filter { isSnapshotFile($0.path, patterns: patterns) }
        try requireLoadable(matching.map(\.path), patterns: patterns, repoID: repoID)
        var planned: [PlannedFile] = []
        for file in matching {
            planned.append(try await sized(file, repoID: repoID, revision: revision, transfer: transfer))
        }
        return planned
    }

    static func sized(_ file: RemoteFile, repoID: String, revision: String,
                      transfer: HubFileTransfer) async throws -> PlannedFile {
        if let size = file.size, size > 0 {
            return PlannedFile(path: file.path, sizeBytes: size, sha256: file.sha256)
        }
        guard let url = fileURL(repoID: repoID, revision: revision, path: file.path) else {
            throw ModelDownloadError.unsupported("Not a Hugging Face repository id: \(repoID)")
        }
        let size = try await transfer.size(of: url, repoID: repoID, path: file.path)
        return PlannedFile(path: file.path, sizeBytes: size, sha256: file.sha256)
    }

    static func hasWeightsAndConfig(_ paths: [String]) -> Bool {
        paths.contains { $0.lowercased().hasSuffix(".safetensors") } && paths.contains("config.json")
    }

    /// A top-level entry a snapshot fetches: not hidden (`.gitattributes`) and matching one of `patterns`.
    static func isSnapshotFile(_ path: String, patterns: [String]) -> Bool {
        !path.hasPrefix(".") && patterns.contains { matches(path, pattern: $0) }
    }

    /// Throws ``ModelDownloadError/incompleteRepo(repoID:)`` when nothing matched, or when a weights download
    /// (`patterns` include `*.safetensors`) would miss the weights or `config.json`.
    static func requireLoadable(_ paths: [String], patterns: [String], repoID: String) throws {
        if paths.isEmpty || (patterns.contains("*.safetensors") && !hasWeightsAndConfig(paths)) {
            throw ModelDownloadError.incompleteRepo(repoID: repoID)
        }
    }

    /// `*.ext` globs as mlx-swift-lm passes them; anything else must match the name exactly.
    static func matches(_ path: String, pattern: String) -> Bool {
        if pattern.hasPrefix("*") { return path.hasSuffix(pattern.dropFirst()) }
        return path == pattern
    }

    static func fileURL(repoID: String, revision: String, path: String) -> URL? {
        let parts = repoID.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        return HuggingFaceRepo.resolveURL(owner: parts[0], repo: parts[1], revision: revision, path: path)
    }

    // MARK: Download

    /// `fallbackRoots` are only read: a finished model found there is returned instead of downloaded again. A GGUF
    /// with an `appFolder` downloads there, after `root` and `fallbackRoots` had no finished copy.
    static func download(_ model: Model, transfer: HubFileTransfer, root: URL, fallbackRoots: [URL] = [],
                         appFolder: URL? = nil,
                         progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        switch model.format {
        case .gguf:
            return try await downloadGGUF(model, transfer: transfer, root: root, fallbackRoots: fallbackRoots,
                                          appFolder: appFolder, progress: progress)
        case .mlx:
            if let finished = completedSnapshot(repoID: model.repoID, roots: [root] + fallbackRoots) {
                return finished
            }
            return try await downloadSnapshot(repoID: model.repoID, patterns: mlxFilePatterns,
                                              revision: snapshotFolder, transfer: transfer, root: root,
                                              progress: progress)
        }
    }

    private static func downloadGGUF(_ model: Model, transfer: HubFileTransfer, root: URL, fallbackRoots: [URL],
                                     appFolder: URL?,
                                     progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        let target = try ggufDestination(for: model, root: root, appFolder: appFolder)
        if let finished = try finishedGGUF(model, roots: [root] + fallbackRoots, appFolder: appFolder,
                                           progress: progress) {
            return finished
        }
        return try await DownloadGate.shared.exclusive(target.file) { _ in
            // The call this one waited for may have finished the file.
            if let finished = try finishedGGUF(model, roots: [root], appFolder: appFolder, progress: progress) {
                return finished
            }
            // A partial in the shared root may be another app's paused download; only this app's own roots adopt.
            if appFolder == nil { adoptFallbackPartial(of: model, to: target.file, from: fallbackRoots) }
            let path = target.file.lastPathComponent
            let total = try await transfer.size(of: target.source, repoID: model.repoID, path: path)
            let directory = target.file.deletingLastPathComponent()
            let present = onDiskBytes(target.file)
            try transfer.ensureSpace(remaining: max(0, total - present), at: directory)
            let sha256 = try await transfer.publishedSHA256(of: target.source)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if appFolder != nil { markPartialOrigin(model.repoID, of: target.file) }
            try await transfer.fetch(target.source, to: target.file, expectedSize: total, expectedSHA256: sha256,
                                     repoID: model.repoID, path: path) { bytes in
                progress(bytes, total)
            }
            if appFolder != nil { AppFolderLayout.markOrigin(model.repoID, on: target.file) }
            TonamoxSharedStorage.postChange(.models)
            return target.file
        }
    }

    /// Creates the empty `.partial` the transfer appends to and records the repo on it, so a paused download in an
    /// app downloads folder is listed under its repo and its name is not taken by another repo's download.
    private static func markPartialOrigin(_ repoID: String, of file: URL) {
        let partial = HubFileTransfer.partialURL(for: file)
        if !FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)) {
            FileManager.default.createFile(atPath: partial.path(percentEncoded: false), contents: nil)
        }
        AppFolderLayout.markOrigin(repoID, on: partial)
    }

    /// The finished GGUF file in the app downloads folder, else in the first of `roots` that has one.
    static func finishedGGUF(_ model: Model, roots: [URL], appFolder: URL? = nil,
                                     progress: @Sendable (Int64, Int64) -> Void) throws -> URL? {
        if let appFolder, let filename = model.ggufFilename,
           let file = AppFolderLayout.existingFile(repoID: model.repoID, filename: filename, in: appFolder),
           let size = HubFileTransfer.fileSize(at: file) {
            progress(size, size)
            return file
        }
        for candidate in roots {
            let file = try ggufTarget(for: model, root: candidate).file
            if let size = HubFileTransfer.fileSize(at: file) {
                progress(size, size)
                return file
            }
        }
        return nil
    }

    /// Moves a `.partial` an earlier version left in a fallback root next to `file`, so the transfer resumes from
    /// it instead of starting over and leaving it behind. Nothing moves when `file` already has a partial.
    static func adoptFallbackPartial(of model: Model, to file: URL, from fallbackRoots: [URL]) {
        let partial = HubFileTransfer.partialURL(for: file)
        guard HubFileTransfer.fileSize(at: partial) == nil else { return }
        for fallback in fallbackRoots {
            guard let old = try? HubFileTransfer.partialURL(for: ggufTarget(for: model, root: fallback).file) else {
                continue
            }
            if ModelStorage.moveExclusively(old, to: partial, fileManager: .default) == .moved {
                ModelStorage.removeEmptyFolders(from: old.deletingLastPathComponent(), upTo: fallback)
                return
            }
        }
    }

    /// The first of `roots` whose snapshot of `repoID` has its `.complete` marker.
    static func completedSnapshot(repoID: String, roots: [URL]) -> URL? {
        roots.lazy.map { snapshotDirectory(repoID: repoID, root: $0) }.first(where: isCompleteSnapshot)
    }

    static func isCompleteSnapshot(_ directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(completeMarker).path)
    }

    /// Fetches the matching top-level files into the `snapshots/main` folder and writes `.complete` only after
    /// every file is in place, and only for a weights download (a tokenizer-only call must not mark it loadable).
    /// Throws ``ModelFilesInUseError`` while a background group, of this app or another, writes the folder.
    static func downloadSnapshot(repoID: String, patterns: [String], revision: String, transfer: HubFileTransfer,
                                 root: URL,
                                 progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        let directory = snapshotDirectory(repoID: repoID, root: root)
        let marker = directory.appendingPathComponent(completeMarker)
        if FileManager.default.fileExists(atPath: marker.path) { return directory }

        return try await DownloadGate.shared.exclusive(directory) { _ in
            // The call this one waited for may have finished the snapshot.
            if FileManager.default.fileExists(atPath: marker.path) { return directory }
            // A background group writes it while no process may hold the lock.
            if BackgroundDownloadMarker.isHeldElsewhere(directory) || background?.isBusy(directory) == true {
                throw ModelFilesInUseError(name: repoID)
            }
            let files = try await snapshotFiles(repoID: repoID, patterns: patterns, revision: revision,
                                                transfer: transfer)
            let total = files.map(\.sizeBytes).saturatingSum()
            let present = files.map { onDiskBytes(directory.appendingPathComponent($0.path)) }.saturatingSum()
            try transfer.ensureSpace(remaining: max(0, total - present), at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            var finished: Int64 = 0
            for file in files {
                try Task.checkCancellation()
                try await fetchSnapshotFile(file, repoID: repoID, revision: revision, into: directory,
                                            transfer: transfer, finished: finished, total: total, progress: progress)
                finished += file.sizeBytes
            }
            progress(total, total)
            if patterns.contains("*.safetensors") {
                FileManager.default.createFile(atPath: marker.path, contents: Data())
                TonamoxSharedStorage.postChange(.models)
            }
            return directory
        }
    }

    private static func fetchSnapshotFile(_ file: PlannedFile, repoID: String, revision: String, into directory: URL,
                                          transfer: HubFileTransfer, finished: Int64, total: Int64,
                                          progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        let destination = directory.appendingPathComponent(file.path)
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

    // MARK: Disk

    /// Size of a finished file, else of its `.partial`, else 0.
    static func onDiskBytes(_ file: URL) -> Int64 {
        HubFileTransfer.fileSize(at: file) ?? HubFileTransfer.fileSize(at: HubFileTransfer.partialURL(for: file)) ?? 0
    }

    static func bytesOnDisk(for model: Model, root: URL) -> Int64 {
        switch model.format {
        case .gguf:
            guard let target = try? ggufTarget(for: model, root: root) else { return 0 }
            return onDiskBytes(target.file)
        case .mlx:
            return DownloadedModels.directorySize(snapshotDirectory(repoID: model.repoID, root: root),
                                                  fileManager: .default)
        }
    }

    static func delete(_ model: Model, root: URL, fileManager: FileManager = .default) throws {
        switch model.format {
        case .gguf:
            let target = try ggufTarget(for: model, root: root)
            try removeIfPresent(target.file, fileManager: fileManager)
            try removeIfPresent(HubFileTransfer.partialURL(for: target.file), fileManager: fileManager)
            removeEmptyFolders(from: target.file.deletingLastPathComponent(), upTo: modelsRoot(root),
                               fileManager: fileManager)
        case .mlx:
            try removeIfPresent(repoFolder(repoID: model.repoID, root: root), fileManager: fileManager)
        }
    }

    /// ``delete(_:root:fileManager:)`` for a root Tonamox shares with other tools: an MLX model loses only its
    /// `snapshots/main` and the folders that leaves empty.
    static func deleteLegacy(_ model: Model, root: URL, fileManager: FileManager = .default) throws {
        switch model.format {
        case .gguf:
            try delete(model, root: root, fileManager: fileManager)
        case .mlx:
            try deleteLegacySnapshot(repoID: model.repoID, root: root, fileManager: fileManager)
        }
    }

    static func deleteLegacySnapshot(repoID: String, root: URL, fileManager: FileManager = .default) throws {
        let snapshot = snapshotDirectory(repoID: repoID, root: root)
        try removeIfPresent(snapshot, fileManager: fileManager)
        removeEmptyFolders(from: snapshot.deletingLastPathComponent(), upTo: DownloadedModels.hubDirectory(root: root),
                           fileManager: fileManager)
    }

    static func removeIfPresent(_ url: URL, fileManager: FileManager) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    /// Walks up from `folder`, removing each empty folder, and stops at `root` or the first non-empty one.
    static func removeEmptyFolders(from folder: URL, upTo root: URL, fileManager: FileManager) {
        let rootPath = root.standardizedFileURL.path
        var current = folder.standardizedFileURL
        while current.path.hasPrefix(rootPath + "/"),
              let contents = try? fileManager.contentsOfDirectory(atPath: current.path), contents.isEmpty {
            try? fileManager.removeItem(at: current)
            current.deleteLastPathComponent()
        }
    }
}
