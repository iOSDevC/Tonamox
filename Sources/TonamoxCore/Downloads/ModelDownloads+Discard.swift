import Foundation

// What a cancelled or paused download of a split leaves: only what that download wrote may go.
extension ModelDownloads {

    /// Names of `model`'s parts already finished where a download would write; `nil` unless it is a split.
    package static func finishedParts(of model: Model) -> [String]? {
        finishedParts(of: model, root: storageRoot, appFolder: DownloadedModels.appDownloadsFolder)
    }

    static func finishedParts(of model: Model, root: URL, appFolder: URL?) -> [String]? {
        guard model.format == .gguf, model.ggufPartFilenames.count > 1,
              let file = try? ggufTargets(for: model, root: root, appFolder: appFolder).first?.file else { return nil }
        return GGUFFileSet(fileAt: file).present.map(\.lastPathComponent)
    }

    /// Removes what a cancelled download of `model` wrote. For a split that is its partials and the parts it finished:
    /// those not in `kept`, the ones ``finishedParts(of:)`` gave when it first started. `nil` keeps every finished part.
    /// Anything else loses all its files, as ``delete(_:)`` does.
    package static func discardTransfer(of model: Model, keeping kept: [String]?) throws {
        guard model.format == .gguf, model.ggufPartFilenames.count > 1 else { return try delete(model) }
        try discardTransfer(of: model, keeping: kept, root: storageRoot, appFolder: DownloadedModels.appDownloadsFolder,
                            fallbackRoots: ModelStorage.fallbackRoots)
        TonamoxSharedStorage.postChange(.models)
    }

    static func discardTransfer(of model: Model, keeping kept: [String]?, root: URL, appFolder: URL?,
                                fallbackRoots: [URL]) throws {
        let destination = try ggufDestinationSet(for: model, root: root, appFolder: appFolder)
        let written = destination.isSplit && kept != nil
            ? destination.present.filter { kept?.contains($0.lastPathComponent) == false } : []
        try discard(written + partials(of: destination), of: destination, upTo: appFolder ?? modelsRoot(root))
        // Into an app folder nothing is adopted, and a partial in the shared root may be another app's.
        for other in appFolder == nil ? fallbackRoots : [] {
            let set = fileSet(at: try ggufFile(for: model, root: other))
            let left = partials(of: set)
            if !left.isEmpty { try discard(left, of: set, upTo: modelsRoot(other)) }
        }
    }

    private static func ggufDestinationSet(for model: Model, root: URL, appFolder: URL?) throws -> GGUFFileSet {
        GGUFFileSet(fileAt: try ggufTargets(for: model, root: root, appFolder: appFolder)[0].file)
    }

    private static func partials(of set: GGUFFileSet) -> [URL] {
        set.files.map(HubFileTransfer.partialURL(for:)).filter { HubFileTransfer.fileSize(at: $0) != nil }
    }

    /// Refuses with no files too: a download still measuring its parts holds the locks and has written nothing.
    private static func discard(_ files: [URL], of set: GGUFFileSet, upTo folder: URL) throws {
        try whileNotDownloading(all: set.files, removingEmptyFoldersUpTo: folder) {
            for file in files {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    /// ``bytesOnDisk(for:)`` when they belong to a download that can continue. Finished parts alone, with no partial
    /// and no saved total, are what a cancel left: 0, so the model reads as not downloaded instead of paused for ever.
    package static func resumableBytes(for model: Model, isStarted: Bool) -> Int64 {
        resumableBytes(for: model, isStarted: isStarted, roots: ModelStorage.readRoots,
                       appFolder: DownloadedModels.appDownloadsFolder)
    }

    static func resumableBytes(for model: Model, isStarted: Bool, roots: [URL], appFolder: URL?) -> Int64 {
        let bytes = (roots.map { bytesOnDisk(for: model, root: $0) }
            + [appFolder.map { appFolderBytes(for: model, folder: $0) } ?? 0]).saturatingSum()
        guard model.ggufPartFilenames.count > 1, !isStarted else { return bytes }
        // With an app folder, a partial in the shared root is not one this app resumes.
        let files = appFolder.map {
            AppFolderLayout.candidates(repoID: model.repoID, filename: model.ggufFilename ?? "", in: $0)
        } ?? roots.compactMap { try? ggufFile(for: model, root: $0) }
        let hasPartial = files.contains { file in
            partials(of: GGUFFileSet(fileAt: file)).contains { partial in
                AppFolderLayout.origin(of: partial).map { $0 == model.repoID } ?? true
            }
        }
        return hasPartial ? bytes : 0
    }
}

/// The parts of each split that were finished before its download first started, by file key, so a cancel in a later
/// launch still tells them from the ones it wrote. Pause and resume leave the list alone.
package struct KeptPartsLedger {
    static let defaultsKey = "dev.tonamox.downloadCenter.keptParts"
    private let defaults: UserDefaults

    package init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var stored: [String: [String]] {
        defaults.dictionary(forKey: Self.defaultsKey) as? [String: [String]] ?? [:]
    }

    package func parts(for key: String) -> [String]? { stored[key] }

    /// Saves `finished` unless the download `isResuming` with a list of its own: one left by a start that wrote nothing
    /// does not know the parts added since. `nil` (not a split) saves nothing. Returns the list in force.
    @discardableResult
    package func downloadStarts(_ key: String, isResuming: Bool, finished: @autoclosure () -> [String]?) -> [String]? {
        if isResuming, let known = stored[key] { return known }
        guard let finished = finished() else { return nil }
        defaults.set(stored.merging([key: finished]) { _, new in new }, forKey: Self.defaultsKey)
        return finished
    }

    /// The download finished, or was cancelled or deleted.
    package func forget(_ key: String) {
        var lists = stored
        guard lists.removeValue(forKey: key) != nil else { return }
        defaults.set(lists, forKey: Self.defaultsKey)
    }
}
