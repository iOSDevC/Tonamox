import Combine
import Foundation
import TerminalBridgeKit
import TonamoxCore

/// The state behind «Importar modelo local»: the picked file and its header check, then the copy.
final class ModelImporter: ObservableObject {
    struct PickedFile {
        let url: URL
        let fileName: String
        let byteCount: Int64
        let weights: LocalWeightsSummary
        /// nil while the header is read.
        var check: Result<GGUFImportCandidate, ModelImportProblem>?
    }

    enum ImportPhase: Equatable {
        case editing
        case copying(copied: Int64, total: Int64)
        case finished(name: String)
    }

    @Published var name = ""
    @Published var summary = ""
    @Published private(set) var picked: PickedFile?
    @Published private(set) var phase = ImportPhase.editing
    @Published private(set) var problem: ModelImportProblem?
    /// Shown once after a cancel, until the next action.
    @Published private(set) var wasCancelled = false
    private var copyTask: Task<Void, Never>?
    /// The name last filled in from a file name; a later pick replaces it unless the user edited it.
    private var suggestedName = ""

    var isCopying: Bool {
        if case .copying = phase { return true }
        return false
    }

    var isFinished: Bool {
        if case .finished = phase { return true }
        return false
    }

    var canImport: Bool {
        guard case .success? = picked?.check, !isCopying, !isFinished else { return false }
        return ModelImportRules.formProblem(ModelImportForm(name: name, summary: summary), hasFile: true) == nil
    }

    // MARK: Picking

    func pick(_ result: Result<[URL], any Error>) {
        problem = nil
        wasCancelled = false
        guard case .success(let urls) = result, let url = urls.first else { return }
        let fileName = url.lastPathComponent
        // The catalogue hides these names without reading the header, so an imported model would never show.
        if LocalGGUFFiles.isDraftHead(fileName: fileName) {
            picked = nil
            problem = .draftNamed(fileName)
            return
        }
        if let rejection = GGUFImportCheck.rejection(forFileName: fileName) {
            picked = nil
            problem = ModelImportProblem(rejection)
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) ?? 0
        if accessed { url.stopAccessingSecurityScopedResource() }
        let weights = LocalWeightsSummary(format: .gguf, quantization: ModelPickerText.quantization(in: fileName),
                                          byteCount: size)
        picked = PickedFile(url: url, fileName: fileName, byteCount: size, weights: weights)
        if name.trimmingCharacters(in: .whitespaces).isEmpty || name == suggestedName {
            suggestedName = ModelCardText.familyName(fileName)
            name = suggestedName
        }
        Task {
            let check = await Self.inspect(url)
            guard picked?.url == url else { return }
            picked?.check = check.mapError(ModelImportProblem.init)
        }
    }

    @concurrent
    private nonisolated static func inspect(_ url: URL) async -> Result<GGUFImportCandidate, GGUFImportRejection> {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return GGUFImportCheck.inspect(fileAt: url)
    }

    /// Tonamox's memory verdict for this iPhone, from the file size as every local GGUF card gets it.
    func fit(profile: HardwareProfile = .current()) -> DeviceFit? {
        guard let picked, picked.byteCount > 0 else { return nil }
        let table = (try? picked.check?.get())?.header.lookupTableBytes(fileSize: UInt64(picked.byteCount)) ?? 0
        let level = HardwareAnalyzer.fitLevel(forWeightsBytes: Int(picked.byteCount - table), kind: .llm,
                                              profile: profile)
        return DeviceFit(level.on(.current))
    }

    // MARK: Copying

    /// Checks the form, collisions and free space, then copies in the background. `onDone` runs after the record is
    /// saved.
    func start(installedTitles: [String], installedFileNames: [String], onDone: @escaping (String) -> Void) {
        guard let picked, case .success? = picked.check, !isCopying else { return }
        wasCancelled = false
        let form = ModelImportForm(name: name, summary: summary)
        let directory = ImportedModels.destinationDirectory
        if let found = ModelImportRules.formProblem(form, hasFile: true)
            ?? ModelImportRules.collision(name: form.name, fileName: picked.fileName,
                                          installedTitles: installedTitles, installedFileNames: installedFileNames) {
            problem = found
            return
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            problem = .copyFailed(error.localizedDescription)
            return
        }
        if let found = ModelImportRules.spaceProblem(fileBytes: picked.byteCount,
                                                     availableBytes: Self.availableBytes(at: directory)) {
            problem = found
            return
        }
        problem = nil
        ImportedModels.copyInProgress = true
        phase = .copying(copied: 0, total: picked.byteCount)
        let destination = directory.appending(path: picked.fileName, directoryHint: .notDirectory)
        let total = picked.byteCount
        copyTask = Task {
            let outcome = await Self.copy(picked.url, to: destination) { copied in
                Task { @MainActor in
                    guard self.isCopying else { return }
                    self.phase = .copying(copied: Int64(copied), total: total)
                }
            }
            finish(outcome, form: form, fileName: picked.fileName, onDone: onDone)
        }
    }

    func cancel() {
        copyTask?.cancel()
    }

    private func finish(_ outcome: CopyOutcome, form: ModelImportForm, fileName: String, onDone: (String) -> Void) {
        copyTask = nil
        ImportedModels.copyInProgress = false
        switch outcome {
        case .done:
            let record = ImportedModelRecord(fileName: fileName, name: form.name, summary: form.summary,
                                             importedAt: .now)
            do {
                try ImportedModels.store.save(record)
            } catch {
                // The file is in place and lists under its file name; only the user's name is lost.
                problem = .nameNotSaved(fileName: fileName)
            }
            phase = .finished(name: form.name)
            if problem == nil { onDone(form.name) }
        case .cancelled:
            phase = .editing
            wasCancelled = true
        case .failed(let found):
            phase = .editing
            problem = found
        }
    }

    private nonisolated enum CopyOutcome: Sendable {
        case done
        case cancelled
        case failed(ModelImportProblem)
    }

    @concurrent
    private nonisolated static func copy(_ source: URL, to destination: URL,
                                         progress: @escaping @Sendable (Int) -> Void) async -> CopyOutcome {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        do {
            try await ModelFileCopy.copy(from: source, to: destination, progress: progress)
            return .done
        } catch is CancellationError {
            return .cancelled
        } catch let found as ModelImportProblem {
            return .failed(found)
        } catch {
            return .failed(.copyFailed(error.localizedDescription))
        }
    }

    private static func availableBytes(at directory: URL) -> Int64? {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

extension ModelImportProblem {
    init(_ rejection: GGUFImportRejection) {
        switch rejection {
        case .notGGUFExtension: self = .notGGUFExtension
        case .splitPart(let index, let total): self = .splitPart(index: index, total: total)
        case .notGGUF: self = .notGGUF
        case .unsupportedVersion(let version): self = .unsupportedVersion(version)
        case .unreadable: self = .unreadable
        case .visionProjector: self = .visionProjector
        case .importanceMatrix: self = .importanceMatrix
        case .adapter: self = .adapter
        case .draftHead: self = .draftHead
        case .missingArchitecture: self = .missingArchitecture
        case .notAChatModel(let architecture): self = .notAChatModel(architecture: architecture)
        }
    }
}
