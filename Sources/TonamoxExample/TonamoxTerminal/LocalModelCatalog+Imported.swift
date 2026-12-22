import Foundation
import TerminalBridgeKit
import TonamoxCore

/// `Documents/Modelos`, the app's folder in Files: new downloads land in `<autor>/<archivo>.gguf` and copied imports
/// directly in it. The other Tonamox apps keep the App Group root and do not see what lands here.
enum TerminalModelsFolder {
    static let url = URL.documentsDirectory.appending(path: "Modelos", directoryHint: .isDirectory)
}

/// Files brought in with «Importar modelo local»: they land directly in the downloads folder (`Modelos`), so the
/// catalogue lists them like any other file there; the user's name and description live in the app's own support
/// folder. Earlier builds copied them into the shared GGUF root, which is still read.
enum ImportedModels {
    static let store = ImportedModelStore(
        fileURL: URL.applicationSupportDirectory.appending(path: "Imported models/imported-models.json"))

    /// Read once per catalogue refresh, so cards do not read the disk on every render.
    private(set) static var records: [ImportedModelRecord] = []

    /// `DownloadedModels.downloadsDirectory`: a file directly in it has no `<org>/<repo>` folder.
    static var destinationDirectory: URL { DownloadedModels.downloadsDirectory }

    /// The destination, then the shared GGUF root that earlier builds copied into.
    static var directories: [URL] {
        let shared = DownloadedModels.modelsDirectory
        return destinationDirectory == shared ? [shared] : [destinationDirectory, shared]
    }

    /// True while the import sheet copies; the sweep of stale temporary files must not touch the live one.
    static var copyInProgress = false

    static func reload() {
        let folders = directories
        if !copyInProgress {
            for folder in folders {
                removeStaleTemporaryFiles(in: folder)
            }
        }
        records = store.records().filter { record in
            folders.contains { LocalGGUFFiles.exists($0.appending(path: record.fileName, directoryHint: .notDirectory)) }
        }
    }

    /// A copy killed with the app leaves its hidden `.<file>.importing` behind.
    private static func removeStaleTemporaryFiles(in directory: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        for name in names where name.hasPrefix(".") && name.hasSuffix(".gguf.importing") {
            try? FileManager.default.removeItem(at: directory.appending(path: name, directoryHint: .notDirectory))
        }
    }

    /// The record of a file directly in the shared GGUF root; nil for downloads, Documents and catalogue entries.
    static func record(for choice: ModelChoice) -> ImportedModelRecord? {
        guard choice.repoID == "", let fileName = choice.localFileName else { return nil }
        return records.first { $0.fileName == fileName }
    }

    /// Titles an imported name must not repeat or join.
    static func installedTitles(in listing: CatalogListing) -> [String] {
        (listing.onDevice + listing.ggufFiles).map(\.title)
    }

    /// Every GGUF file name the catalogue lists or the import folders and Documents hold, mmproj and draft files included.
    static func installedFileNames(in listing: CatalogListing) -> [String] {
        let listed = (listing.onDevice + listing.ggufFiles).compactMap(\.localFileName)
        // Documents too: the catalogue leaves out the parts of a split, whose names are taken all the same.
        let onDisk = (directories + [URL.documentsDirectory]).flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        }
        return listed + onDisk.filter { $0.lowercased().hasSuffix(".gguf") }
    }

    /// File names, on disk or not, of the splits with parts missing in those folders.
    static func incompleteFileNames() -> [String] {
        (directories + [URL.documentsDirectory])
            .flatMap { DownloadedModels.incompleteSplits(in: $0) }
            .flatMap { file in file.modelFilename.flatMap(GGUFSplitName.init)?.allParts ?? [file.filename] }
    }
}

extension CatalogListing {
    /// The user's names on imported files; every other row is unchanged.
    func applyingImportedNames() -> CatalogListing {
        ImportedModels.reload()
        guard !ImportedModels.records.isEmpty else { return self }
        var renamed = self
        renamed.ggufFiles = ggufFiles.map { choice in
            ImportedModels.record(for: choice).map { choice.renamed($0.name) } ?? choice
        }
        return renamed
    }
}

extension ModelChoice {
    /// The GGUF file name of weights on disk; nil for MLX snapshots and engines without files.
    var localFileName: String? {
        guard case .onDisk(let weights) = kind, weights.format == .gguf else { return nil }
        return weights.localFileURL?.lastPathComponent
    }

    func renamed(_ name: String) -> ModelChoice {
        ModelChoice(id: id, title: name, detail: detail, kind: kind, source: source,
                    safetyFiltersRemoved: safetyFiltersRemoved, weights: weights, repoID: repoID,
                    catalogueID: catalogueID)
    }
}
