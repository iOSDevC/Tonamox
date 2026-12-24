import Foundation
import TonamoxCore
import TonamoxImageGen
#if os(macOS)
import AppKit
#endif

// MARK: - ImageGenState

/// Model choice, downloads and inputs of the Image tab, and what its engines share. The App owns the only one, for
/// all windows. Running is in ImageGenState+Run.swift.
@Observable
final class ImageGenState {
    private static let selectedModelKey = "auraExample.imageModelID"
    private let store = CoreMLDiffusionModelStore.standard

    /// The Simulator shows the whole screen with sample data (ImageStudioPreview).
    static var isPreview: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ImageStudioPreview.isOn
        #else
        false
        #endif
    }

    // Shared by the engines
    let history: ImageHistoryModel
    #if os(iOS)
    let playground = PlaygroundInputs()
    #endif
    #if os(macOS)
    let flux: FluxState
    #endif

    // Model
    private(set) var selectedModel: CoreMLDiffusionModel
    private(set) var availableModels: [CoreMLDiffusionModel]
    private var downloadedIDs: Set<String> = []
    /// Set while `select` applies a model's compute unit, so that change does not replace the engine twice.
    @ObservationIgnored private var isSelecting = false

    // Download
    private(set) var isDownloaded = false
    private(set) var downloadedBytes: Int64 = 0
    private(set) var downloadTotal: Int64 = 0
    private(set) var freeDiskBytes: Int64?
    private var downloadTask: Task<Void, Never>?
    var isDownloading: Bool { downloadTask != nil }

    // Image encoder
    private(set) var isImageEncoderDownloaded = false
    private(set) var encoderBytes: Int64 = 0
    private(set) var encoderTotal: Int64 = 0
    private var encoderTask: Task<Void, Never>?
    var isDownloadingEncoder: Bool { encoderTask != nil }

    // Inputs
    var inputs = ImageRunInputs()
    let start = StartPictureModel()
    var computeUnits = DiffusionComputeUnits.neuralEngine {
        didSet { if computeUnits != oldValue && !isSelecting { replaceEngine() } }
    }
    var memoryMode = DiffusionMemoryMode.automatic {
        didSet { if memoryMode != oldValue { replaceEngine() } }
    }

    // Run, changed by ImageGenState+Run.swift
    var isGenerating = false
    var phaseText = ""
    var stepFraction = 0.0
    /// Set while the model loads, which reports no progress of its own.
    var preparingSince: Date?
    var failure: FailureNotice?
    var notice: StudioNotice?
    private(set) var engine: CoreMLDiffusionEngine
    @ObservationIgnored var generateTask: Task<Void, Never>?
    @ObservationIgnored var currentRunID: ImageRun.ID?
    @ObservationIgnored var stopCause: ImageRunStop?

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.selectedModelKey)
        let model = saved.flatMap { CoreMLDiffusionModelStore.standard.model(id: $0) } ?? .stableDiffusion21Base
        selectedModel = model
        availableModels = CoreMLDiffusionModelStore.standard.all
        engine = CoreMLDiffusionEngine(model: model, computeUnits: model.preferredComputeUnits)
        #if DEBUG && targetEnvironment(simulator)
        history = ImageStudioPreview.isOn ? ImageHistoryModel(store: ImageStudioPreview.store) : ImageHistoryModel()
        #else
        history = ImageHistoryModel()
        #endif
        #if os(macOS)
        flux = FluxState(history: history)
        #endif
        inputs.steps = model.recommendedSteps
        inputs.guidance = Double(model.recommendedGuidance)
        computeUnits = model.preferredComputeUnits
        Task { await ImageRunFiles.removeEarlierLaunches() }
        #if os(macOS)
        stopAtQuit()
        #endif
    }

    #if os(macOS)
    /// Here and not in a view: the app can quit with every window closed. Posted on the main thread.
    private func stopAtQuit() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: nil) { [flux] _ in
            MainActor.assumeIsolated {
                flux.cancel()
                ImageRunFiles.removeThisLaunch()
            }
        }
    }
    #endif

    /// Set in the Simulator (and on visionOS): the engine cannot run there whatever is downloaded.
    var unavailability: OnDeviceImageGenError? {
        Self.isPreview ? nil : engine.unavailability
    }

    /// Changing the model waits for anything that uses the selected one.
    var canChangeModel: Bool {
        !isGenerating && !isDownloading && !isDownloadingEncoder
    }

    // MARK: Model

    /// Applies the model's defaults and swaps the engine. Ignored while a generation or a download runs.
    func select(_ model: CoreMLDiffusionModel) {
        guard canChangeModel, model != selectedModel else { return }
        selectedModel = model
        UserDefaults.standard.set(model.id, forKey: Self.selectedModelKey)
        inputs.steps = model.recommendedSteps
        inputs.guidance = Double(model.recommendedGuidance)
        isSelecting = true
        computeUnits = model.preferredComputeUnits
        isSelecting = false
        phaseText = ""
        replaceEngine()
        refreshDisk()
    }

    /// Lists a model chosen in the Hugging Face finder, selects it and starts its download where the engine can
    /// run (in the Simulator it is only listed and selected).
    func adopt(_ model: CoreMLDiffusionModel) {
        store.remember(model)
        availableModels = store.all
        select(model)
        if engine.unavailability == nil, selectedModel.id == model.id, !model.isDownloaded { startDownload() }
    }

    func isDownloaded(_ model: CoreMLDiffusionModel) -> Bool {
        downloadedIDs.contains(model.id)
    }

    /// The display name, plus the folder when another listed model has the same name.
    func title(for model: CoreMLDiffusionModel) -> String {
        let shared = availableModels.filter { $0.displayName == model.displayName }.count > 1
        return shared ? "\(model.displayName) (\(model.folder))" : model.displayName
    }

    // MARK: Download

    /// Re-reads the model list after another app of the group remembered or forgot an image model. The selected model
    /// takes a newer record of the same folder, and the inputs stay.
    func reloadModels() {
        availableModels = store.all
        if canChangeModel, let stored = availableModels.first(where: { $0.id == selectedModel.id }),
           stored != selectedModel {
            selectedModel = stored
            replaceEngine()
        }
        refreshDisk()
    }

    func refreshDisk() {
        isDownloaded = selectedModel.isDownloaded
        isImageEncoderDownloaded = selectedModel.isImageEncoderDownloaded
        downloadedIDs = Set(availableModels.filter(\.isDownloaded).map(\.id))
        freeDiskBytes = ModelDownloads.availableDiskBytes()
        #if DEBUG && targetEnvironment(simulator)
        if ImageStudioPreview.isOn {
            isDownloaded = true
            isImageEncoderDownloaded = ImageStudioPreview.shown != .encoder
            downloadedIDs.insert(selectedModel.id)
        }
        #endif
    }

    func startDownload() {
        guard downloadTask == nil else { return }
        failure = nil
        downloadedBytes = 0
        let model = selectedModel
        downloadTotal = model.approximateDownloadBytes
        downloadTask = Task {
            do {
                try await model.download { done, total in
                    Task { @MainActor in self.downloadProgressed(done, of: total) }
                }
            } catch is CancellationError {
                // The partial files stay for the next Download.
            } catch {
                self.show(error)
            }
            self.downloadTask = nil
            self.refreshDisk()
        }
    }

    private func downloadProgressed(_ done: Int64, of total: Int64) {
        downloadedBytes = done
        downloadTotal = total
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    /// The optional part image to image needs. The model can keep generating meanwhile.
    func startEncoderDownload() {
        guard encoderTask == nil else { return }
        failure = nil
        encoderBytes = 0
        let model = selectedModel
        encoderTotal = model.imageEncoderBytes ?? 0
        encoderTask = Task {
            do {
                try await model.downloadImageEncoder { done, total in
                    Task { @MainActor in self.encoderProgressed(done, of: total) }
                }
            } catch is CancellationError {
                // The partial files stay for the next download.
            } catch {
                self.show(error)
            }
            self.encoderTask = nil
            self.refreshDisk()
        }
    }

    private func encoderProgressed(_ done: Int64, of total: Int64) {
        encoderBytes = done
        encoderTotal = total
    }

    func cancelEncoderDownload() {
        encoderTask?.cancel()
    }

    /// A Hugging Face model is also dropped from the list, and the built-in model is selected.
    func deleteModel() async {
        do {
            try await delete(selectedModel)
        } catch {
            show(error)
        }
    }

    /// Deletes `model`'s files, unloading the engine first when it runs `model`. A Hugging Face model is also
    /// dropped from the list; when it was selected, the built-in model is selected. The Models tab uses this too.
    func delete(_ model: CoreMLDiffusionModel) async throws {
        if model.id == selectedModel.id { await engine.unload() }
        defer { refreshDisk() }
        try model.delete()
        guard !model.isBuiltIn else { return }
        store.forget(model)
        availableModels = store.all
        if model.id == selectedModel.id { select(.stableDiffusion21Base) }
    }

    /// Whether a download or a generation uses `model` now.
    func isBusy(with model: CoreMLDiffusionModel) -> Bool {
        model.id == selectedModel.id && !canChangeModel
    }

    private func replaceEngine() {
        let previous = engine
        engine = CoreMLDiffusionEngine(model: selectedModel, computeUnits: computeUnits, memoryMode: memoryMode)
        Task { await previous.unload() }
    }

    // MARK: Failure

    func clearFailure() {
        failure = nil
    }

    func show(_ error: any Error) {
        failure = FailureNotice(error)
    }
}
