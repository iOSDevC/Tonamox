import Foundation
import Dispatch
import TonamoxCore
import LocalLLMClientCore
#if os(iOS) || os(tvOS)
import UIKit
#endif

// MARK: - ModelLoadState

/// Observable load state for a single model, published by ``ModelManager``.
///
/// Use ``isActive`` to determine whether a progress indicator should be shown.
public enum ModelLoadState: Equatable {
    /// No load has been requested yet (or the model was evicted).
    case idle
    /// The model weights are being downloaded; `progress` contains a human-readable status string.
    case downloading(progress: String)
    /// Download complete — the model is being loaded into memory.
    case loading
    /// The model is loaded and ready for inference.
    case ready
    /// Loading failed with the given error description.
    case failed(String)

    /// `true` when the model is actively downloading or loading.
    public var isActive: Bool {
        switch self {
            case .downloading, .loading: return true
            default: return false
        }
    }
}

// MARK: - ModelManager

/// Centralized model lifecycle manager with LRU caching and memory-pressure eviction.
///
/// `ModelManager` is the recommended way to load models across your app.
/// It provides four key guarantees:
///
/// 1. **LRU cache** — keeps up to ``memoryBudget`` loaded models in RAM, automatically evicting the
///    least-recently-used when the budget is exceeded. A GGUF counts once at any number of samplings; an MLX model
///    is loaded, and counts, once per sampling.
/// 2. **In-flight deduplication** — concurrent requests for the same model (for MLX, at the same sampling)
///    share a single download/load `Task`, avoiding redundant work.
/// 3. **Memory-pressure handling** — listens for OS memory warnings
///    (`DispatchSource` + `UIApplication` notifications) and evicts every model but the most recent one, or that one
///    too with ``MemoryPressurePolicy/releaseLastModel``.
/// 4. **Dual-backend support** — transparently routes MLX and GGUF models
///    to the appropriate backend via ``BackendRouter``.
///
/// ```swift
/// // Load any model (MLX or GGUF — routing is automatic)
/// let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
/// let gguf = try await ModelManager.shared.load(.qwen35_4b_gguf)
///
/// // Observe per-model state in SwiftUI
/// @ObservedObject var manager = ModelManager.shared
/// let state = manager.state(for: .qwen35_4b_gguf) // .idle | .downloading | .loading | .ready | .failed
/// ```
@MainActor
public final class ModelManager: ObservableObject {

    // MARK: - Singleton

    public static let shared = ModelManager()

    // MARK: - Published state

    @Published public private(set) var states: [Model: ModelLoadState] = [:]

    // MARK: - Private storage

    /// One cache slot per load: model, expert placement, chosen window and expert cache, which are fixed when a GGUF
    /// loads, and for MLX the sampling.
    struct InstanceKey: Hashable {
        let base: Model
        /// `nil` for GGUF, whose instances at any sampling share one context.
        let sampling: SamplingSettings?
        var experts: GGUFExpertPlacement = .automatic
        /// `Model ==` compares ids only, so the chosen window and the expert cache need their own fields.
        let window: Int?
        let expertCache: ExpertCacheOptions?

        init(base: Model, sampling: SamplingSettings, experts: GGUFExpertPlacement = .automatic) {
            self.base = base
            self.sampling = base.format == .gguf ? nil : sampling
            self.experts = experts
            self.window = base.contextWindowOverride
            self.expertCache = base.expertCache
        }

        /// Whether this slot answers for `model` at `sampling`, at any expert placement.
        func serves(_ model: Model, sampling: SamplingSettings) -> Bool {
            base == model && (self.sampling == nil || self.sampling == sampling) && hasContextOptions(of: model)
        }

        /// Whether loading `model` replaces this slot: the same file with another window or expert cache.
        func isReplaced(by model: Model) -> Bool {
            base == model && !hasContextOptions(of: model)
        }

        private func hasContextOptions(of model: Model) -> Bool {
            window == model.contextWindowOverride && expertCache == model.expertCache
        }
    }

    /// The instances of one load, by their sampling.
    private typealias Slot = [SamplingSettings: Tonamox]

    /// The budget and ``lruOrder`` count slots, not their instances.
    private var cache:    [InstanceKey: Slot] = [:]
    private var lruOrder: [InstanceKey] = []
    /// Unloaded instances a decode still keeps in memory, so a later wait does not miss them.
    private var unreleased: [Tonamox] = []

    /// In-flight load tasks — deduplicates concurrent requests for the same slot.
    private var inFlight: [InstanceKey: Task<Tonamox, Error>] = [:]
    /// Every shared load until it ends: a cancelled one leaves ``inFlight`` at once and goes on holding memory.
    private var runningLoads: [UUID: Task<Tonamox, Error>] = [:]

    /// GGUF downloader instance (shared across downloads).
    public let ggufDownloader = GGUFModelDownloader()

    /// Max models to keep in RAM simultaneously (adaptive, based on device RAM).
    public private(set) var memoryBudget: Int

    // MARK: Memory pressure state

    /// What memory pressure does to the last loaded model. ``MemoryPressurePolicy/keepMostRecent`` by default, on
    /// every platform.
    public var memoryPressurePolicy: MemoryPressurePolicy = .keepMostRecent
    /// Told about every memory event, with either policy.
    public weak var memoryPressureHost: (any MemoryPressureHost)?

    var pressure = MemoryPressureState()
    let lifecycle: BackgroundLifecycle
    let now: @MainActor () -> ContinuousClock.Instant

    typealias InstanceMaker = @MainActor (Model, SamplingSettings, [any LLMTool], GGUFExpertPlacement) -> Tonamox
    private let makeInstance: InstanceMaker
    private let platform: TargetOS

    /// `makeInstance` replaces the router's backends in tests, and the rest their signals and clock; everyone else
    /// uses ``shared``.
    init(makeInstance: @escaping InstanceMaker = { Tonamox(model: $0, sampling: $1, tools: $2, experts: $3) },
         lifecycle: BackgroundLifecycle = .shared, observesSystemMemory: Bool = true,
         now: @escaping @MainActor () -> ContinuousClock.Instant = { .now }, platform: TargetOS = .current) {
        self.makeInstance = makeInstance
        self.platform = platform
        self.lifecycle = lifecycle
        self.now = now
        self.memoryBudget = Self.detectMemoryBudget()
        if observesSystemMemory { observeMemoryPressure() }
    }

    // MARK: - Memory pressure

    /// The signals keep their order: both arrive on the main queue and are handled there, without a task.
    private func observeMemoryPressure() {
        #if os(iOS) || os(tvOS)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.receiveMemoryPressure(.warning, from: .appWarning) }
        }
        #endif

        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            MainActor.assumeIsolated {
                let isCritical = source?.data.contains(.critical) ?? false
                self?.receiveMemoryPressure(isCritical ? .critical : .warning, from: .pressureSource)
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    private var memoryPressureSource: Any?

    /// The ids of the models loaded, or loading, with an expert cache.
    var expertCacheModelIDs: [String] {
        let keys = Array(cache.keys) + Array(inFlight.keys)
        return Set(keys.filter { $0.expertCache != nil }.map(\.base.id)).sorted()
    }

    var hasLoadedExpertCache: Bool { cache.keys.contains { $0.expertCache != nil } }

    /// Evict every loaded model except the most-recently-used one, freeing RAM while keeping
    /// the active model warm. Owned here because it needs the private LRU order; called both
    /// on OS memory pressure and by ``BackgroundLifecycle`` when backgrounding aggressively.
    public func evictAllButMostRecent() {
        _ = evictAllButMostRecentReturningInstances()
    }

    /// ``evictAllButMostRecent()``, then waits at most `timeout` until the evicted models' memory is freed,
    /// including a decode a cancelled stream left running on one of them.
    @discardableResult
    public func evictAllButMostRecentAndWait(timeout: Duration = .seconds(10)) async -> ModelRelease {
        await Self.awaitRelease(of: evictAllButMostRecentReturningInstances(), timeout: timeout)
    }

    private func evictAllButMostRecentReturningInstances() -> [Tonamox] {
        var evicted = stillInMemory()
        while cache.count > 1, let lru = lruOrder.last {
            evicted += evict(lru)
        }
        return evicted
    }

    // MARK: - Public API

    /// Load a model and return the instance.
    /// Returns immediately from cache if already loaded with the same sampling, and for a GGUF at any sampling.
    /// Deduplicates concurrent loads — multiple callers requesting the same model (for MLX, at the same sampling)
    /// share a single in-flight load Task.
    ///
    /// For GGUF models, this automatically downloads the GGUF file from HuggingFace
    /// if not already present, then loads via the llama.cpp backend.
    ///
    /// `temperature` and `topP` hold for the instance's lifetime; `nil` keeps the backend default, and temperature
    /// 0 is greedy. Each distinct setting is its own cached instance. The GGUF instances of one model share one load,
    /// with its KV cache, and take turns on it; a turn at another sampling than the one before reads its whole prompt
    /// again. An MLX model loads once per setting. `tools` need a GGUF model or an MLX text model. Both are checked
    /// before anything is downloaded and throw ``ModelConfigurationError``. An MLX instance with tools runs on the
    /// weights of a cached instance of the same model when there is one, instead of loading them again.
    ///
    /// `experts` places a GGUF mixture of experts' routed experts: ``GGUFExpertPlacement/automatic`` maps them from
    /// the file only when the whole model does not fit but the rest does. MLX models ignore it. Each placement is
    /// a separate load.
    public func load(
        _ model: Model,
        tools: [any LLMTool] = [],
        temperature: Float? = nil,
        topP: Float? = nil,
        experts: GGUFExpertPlacement = .automatic,
        onProgress: (@MainActor (String) -> Void)? = nil
    ) async throws -> Tonamox {
        try BackendRouter.requireToolSupport(tools, for: model)
        let sampling = try SamplingSettings.resolve(temperature: temperature, topP: topP, for: model)

        // Tool-enabled sessions are always freshly built and never cached/deduped — a function-calling
        // instance must not be served from (or pollute) the plain shared cache.
        guard tools.isEmpty else {
            return try await performLoad(model, sampling: sampling, tools: tools, experts: experts,
                                         onProgress: onProgress)
        }
        let key = InstanceKey(base: model, sampling: sampling, experts: experts)

        // Return cached immediately
        if let slot = cache[key] {
            if let cached = slot[sampling] ?? newSibling(of: slot, sampling: sampling) {
                cache[key]?[sampling] = cached
                touch(key)
                return cached
            }
            evict(key)
        }

        // Deduplicate: if this slot is already loading, join the existing Task
        if let existing = inFlight[key] {
            let instance = try await existing.value
            guard instance.sampling != sampling else { return instance }
            return try await load(model, temperature: sampling.temperature, topP: sampling.topP, experts: experts,
                                  onProgress: onProgress)
        }

        // Create a new load Task and register it
        let id = UUID()
        let task = Task<Tonamox, Error> { @MainActor [weak self] in
            guard let self else { throw TonamoxError.modelNotLoaded }
            defer {
                // A newer load may have taken the key of one that was cancelled.
                if self.inFlight[key] == self.runningLoads[id] { self.inFlight[key] = nil }
                self.runningLoads[id] = nil
            }
            return try await self.performLoad(model, sampling: sampling, experts: experts, onProgress: onProgress)
        }
        inFlight[key] = task
        runningLoads[id] = task
        return try await task.value
    }

    /// Another instance on what `slot` has loaded; `nil` when no backend there can give one.
    private func newSibling(of slot: Slot, sampling: SamplingSettings) -> Tonamox? {
        for loaded in slot.values {
            guard let backend = (loaded.engine.backend as? any SamplingSiblingBackend)?.sibling(sampling: sampling)
            else { continue }
            let engine = TonamoxEngine(model: loaded.model, backend: backend, lifecycle: loaded.engine.appLifecycle)
            return Tonamox(engine: engine, sampling: sampling, experts: loaded.expertPlacement)
        }
        return nil
    }

    /// Current load state for a model. While a loaded model loads again (an MLX model at another sampling, a GGUF
    /// at another expert placement), this reports that load's progress, and returns to `.ready` if it fails or is
    /// cancelled.
    public func state(for model: Model) -> ModelLoadState {
        states[model] ?? .idle
    }

    /// `model` loaded for one caller: downloaded and checked against the memory budget like
    /// ``load(_:tools:temperature:topP:experts:onProgress:)``, but never taken from or added to the cache, so releasing it
    /// cannot unload an instance someone else holds. Release it with ``release(_:)``, then ``settleAfterRelease(_:)``.
    func loadUncached(_ model: Model, temperature: Float?) async throws -> Tonamox {
        let sampling = try SamplingSettings.resolve(temperature: temperature, topP: nil, for: model)
        return try await performLoad(model, sampling: sampling, cachesInstance: false)
    }

    /// Resets `model`'s state to `.idle` unless a cached instance of it is still loaded; an uncached load leaves it
    /// `.ready` after its release.
    func settleAfterRelease(_ model: Model) {
        settle(model, otherwise: .idle)
    }

    /// Release a specific instance obtained from `load`: unload it, and — only if it is a SHARED cached instance —
    /// drop it from the cache so the next `load` rebuilds instead of serving a torn-down zombie. A GGUF's context
    /// stays in memory while an instance at another sampling holds it. A tool-enabled instance is never cached, so
    /// this just unloads it (identity check via `===` distinguishes the two). Use this from `TonamoxSession` teardown
    /// instead of a bare `unload()`.
    public func release(_ instance: Tonamox) {
        unload(instance)
        guard let key = slotKey(of: instance) else { return }
        cache[key]?[instance.sampling] = nil
        if cache[key]?.isEmpty == true { drop(key) }
    }

    /// Whether `instance` is still the one the cache serves. `false` once it was evicted or released, also when its
    /// model has been loaded again since, and for an instance its caller owns (one with tools, or from a factory such
    /// as ``Tonamox/text(_:temperature:topP:onProgress:)``).
    public func holds(_ instance: Tonamox) -> Bool {
        slotKey(of: instance) != nil
    }

    private func slotKey(of instance: Tonamox) -> InstanceKey? {
        cache.first { $0.value[instance.sampling] === instance }?.key
    }

    /// Evict a model from memory, at every sampling setting it is loaded with.
    public func evict(_ model: Model) {
        for key in cache.keys where key.base == model {
            evict(key)
        }
        states[model] = .idle
    }

    /// Cancels an in-flight load, including the network download (cancelling the load Task alone doesn't reach
    /// the URLSession transfer). No-op if already loaded or never started.
    public func cancelLoad(_ model: Model) {
        ggufDownloader.cancel()
        for (key, task) in inFlight where key.base == model {
            task.cancel()
            inFlight[key] = nil
        }
        settle(model, otherwise: .idle)
    }

    /// Whether the model download (if any) is currently paused.
    public var isDownloadPaused: Bool { ggufDownloader.isPaused }
    /// Whether a model file is actively downloading (false while paused).
    public var isDownloading: Bool { ggufDownloader.isDownloading }

    /// Pause the in-flight model download, retaining progress. The load Task stays suspended in `download(...)`.
    /// The resume data is kept in memory only, so a relaunch starts the transfer over.
    public func pauseDownload() { ggufDownloader.pause() }
    /// Resume a paused model download from where it stopped.
    public func resumeDownload() { ggufDownloader.resume() }

    /// Evict all loaded models. Their memory may outlive this call while a decode still holds a model; use
    /// ``evictAllAndWait(timeout:)`` before loading another model in its place.
    public func evictAll() {
        _ = evictAllReturningInstances()
    }

    /// ``evictAll()``, then waits at most `timeout` until the evicted models' memory is freed, including a decode
    /// a cancelled stream left running on one of them. Models evicted earlier and still in memory count too.
    /// In-flight loads are not cancelled.
    @discardableResult
    public func evictAllAndWait(timeout: Duration = .seconds(10)) async -> ModelRelease {
        await Self.awaitRelease(of: evictAllReturningInstances(), timeout: timeout)
    }

    /// ``evictAllAndWait(timeout:)`` that also cancels the loads in progress and waits for them to end: a llama.cpp
    /// load goes on after its cancellation and holds the weights meanwhile. A load requested during the wait is left
    /// alone. A GGUF transfer in progress is not cancelled; use ``cancelLoad(_:)`` for that.
    @discardableResult
    public func cancelLoadsAndEvictAllAndWait(timeout: Duration = .seconds(10)) async -> ModelRelease {
        let deadline = ContinuousClock.now + timeout
        let loads = Array(runningLoads.keys)
        for load in runningLoads.values { load.cancel() }
        for key in inFlight.keys { states[key.base] = .idle }
        inFlight = [:]
        let evicted = evictAllReturningInstances()
        while loads.contains(where: { runningLoads[$0] != nil }) {
            guard ContinuousClock.now < deadline else { return .timedOut }
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return .cancelled }
        }
        let known = Set(evicted.map(ObjectIdentifier.init))
        let late = stillInMemory().filter { !known.contains(ObjectIdentifier($0)) }
        let outcome = await Self.awaitRelease(of: evicted + late, timeout: max(.zero, deadline - ContinuousClock.now))
        #if canImport(MLXLLM)
        // A cancelled MLX load leaves its buffers there without an instance to wait for.
        if outcome == .released { MLXBackend.clearBufferCache() }
        #endif
        return outcome
    }

    private func evictAllReturningInstances() -> [Tonamox] {
        let loaded = cache.values.flatMap(\.values)
        let evicted = stillInMemory() + loaded
        for instance in loaded {
            unload(instance)
        }
        cache     = [:]
        lruOrder  = []
        for key in states.keys { states[key] = .idle }
        return evicted
    }

    /// Waits for every instance's release within one shared deadline and reports the worst outcome. The instances
    /// are already unloaded, so each wait only observes.
    static func awaitRelease(of instances: [Tonamox], timeout: Duration) async -> ModelRelease {
        let deadline = ContinuousClock.now + timeout
        var outcome = ModelRelease.released
        for instance in instances {
            let remaining = max(.zero, deadline - ContinuousClock.now)
            outcome = outcome.combined(with: await instance.engine.awaitRelease(timeout: remaining))
            if outcome == .cancelled { break }
        }
        return outcome
    }

    /// Whether the model is currently loaded and ready, at any sampling setting.
    public func isReady(_ model: Model) -> Bool {
        isLoaded(model)
    }

    /// Whether the model is already loaded in memory, at any sampling setting.
    public func isLoaded(_ model: Model) -> Bool {
        cache.keys.contains { $0.base == model }
    }

    /// Whether the model is loaded with the sampling ``load(_:tools:temperature:topP:experts:onProgress:)`` resolves
    /// for `temperature` and `topP` (`nil`: the backend default) and with `model`'s chosen window and expert cache, at
    /// any expert placement. A loaded GGUF answers for every valid sampling. `load` reuses the weights only at the
    /// placement they were loaded with; another one reads them again. It says nothing about an instance held since
    /// before; ask ``holds(_:)``.
    public func isLoaded(_ model: Model, temperature: Float?, topP: Float? = nil) -> Bool {
        guard let sampling = try? SamplingSettings.resolve(temperature: temperature, topP: topP, for: model) else {
            return false
        }
        return cache.keys.contains { $0.serves(model, sampling: sampling) }
    }

    /// Whether a load through ``load(_:tools:temperature:topP:experts:onProgress:)`` without tools has not ended. A
    /// cancelled one counts: it goes on holding memory while its model already reads `.idle`.
    public var hasRunningLoads: Bool { !runningLoads.isEmpty }

    /// Whether an instance is loaded, or was unloaded and its memory is not free yet.
    public var hasInstancesInMemory: Bool { !cache.isEmpty || !stillInMemory().isEmpty }

    /// Whether a cached instance or an in-flight load reads the GGUF at `file`, or the split it is a part of, under
    /// any model id. Instances a caller owns (tool-enabled or uncached loads) are not tracked here.
    public func isUsingFile(_ file: URL) -> Bool {
        let path = file.storagePath
        return (Array(cache.keys) + Array(inFlight.keys)).contains { key in
            guard let loaded = key.base.resolvedFileURL else { return false }
            return loaded.storagePath == path
                || GGUFFileSet(fileAt: loaded).files.contains { $0.storagePath == path }
        }
    }

    /// The ``BackendKind`` that will be used for a model on this device.
    public func recommendedBackend(for model: Model) -> BackendKind {
        BackendRouter.recommendedBackend(for: model)
    }

    // MARK: - Load

    private func performLoad(
        _ model: Model,
        sampling: SamplingSettings,
        tools: [any LLMTool] = [],
        experts: GGUFExpertPlacement = .automatic,
        cachesInstance: Bool = true,
        onProgress: (@MainActor (String) -> Void)? = nil
    ) async throws -> Tonamox {
        if let shared = try await toolInstanceOnLoadedWeights(model, sampling: sampling, tools: tools) {
            return shared
        }
        do {
            try GGUFChipSupport.require(for: model)
        } catch {
            throw settledFailure(error, of: model)
        }
        let replacesCopy = tools.isEmpty && cachesInstance
            && (Array(cache.keys) + Array(inFlight.keys)).contains { $0.isReplaced(by: model) }
        // Checked before anything is evicted, so a refused cache leaves the loaded copy alone.
        if model.expertCache != nil,
           let refusal = Self.memoryRefusal(
            for: model, experts: experts,
            profile: Self.profileBeforeEviction(replacesCopy: replacesCopy, measured: .current(),
                                                isMemoryLimit: Self.profileIsMemoryLimit)) {
            settle(model, otherwise: .failed(refusal.localizedDescription))
            throw refusal
        }
        var evicted: [Tonamox] = []
        var superseded: [Task<Tonamox, Error>] = []
        if tools.isEmpty, cachesInstance {
            // A newly chosen window or expert cache replaces the cached copy, or a still-loading one, of the same file.
            for key in cache.keys where key.isReplaced(by: model) {
                let copies = evict(key)
                if model.expertCache != nil { evicted += copies }
            }
            for (key, task) in inFlight where key.isReplaced(by: model) {
                if model.expertCache != nil { superseded.append(task) }
                task.cancel()
                inFlight[key] = nil
            }
        }
        if replacesCopy, model.expertCache != nil {
            do {
                try await releaseForExpertCache(of: model, experts: experts, evicted: evicted, superseded: superseded)
            } catch {
                throw settledFailure(error, of: model)
            }
        }
        // Refuse a model that can't fit even with streaming — BEFORE downloading gigabytes or
        // risking a jetsam kill mid-load. HardwareAnalyzer only *flags* .tooLarge; this is where
        // it's enforced, together with the models already resident. Sized like the router does, so a user-supplied
        // GGUF counts its weights and the cache of its chosen window instead of a flat guess.
        let profile = HardwareProfile.current()
        let sized = BackendRouter.headerSized(model)
        if let msg = Self.windowRefusal(for: sized, profile: profile) {
            settle(model, otherwise: .failed(msg))
            throw TonamoxError.modelTooLarge(msg)
        }
        if let refusal = BackendRouter.layerStreamingRefusal(for: sized, profile: profile, experts: experts,
                                                             platform: platform) {
            throw settledFailure(refusal, of: model)
        }
        let residents = lruOrder.filter { cache[$0] != nil }
        let residentModels = Self.profileIsMemoryLimit ? residents.map { BackendRouter.headerSized($0.base) }
                                                       : residents.map(\.base)
        guard let evictions = Self.evictionsBeforeLoading(
            sized, residents: residentModels, budget: memoryBudget, profile: profile,
            residentsCountAgainstProfile: Self.profileIsMemoryLimit,
            isRefused: { [platform] room in
                BackendRouter.layerStreamingRefusal(for: sized, profile: room, experts: experts,
                                                    platform: platform) != nil
            }
        ) else {
            let msg = "\(model.displayName) needs more memory than this device has, even with streaming."
            settle(model, otherwise: .failed(msg))
            throw TonamoxError.modelTooLarge(msg)
        }
        evicted = []
        for lru in residents.suffix(evictions).reversed() {
            let copies = evict(lru)
            if model.expertCache != nil { evicted += copies }
        }

        let progress: @MainActor (String) -> Void = { [weak self] p in
            self?.states[model] = .downloading(progress: p)
            onProgress?(p)
        }
        // engine.load reports both download progress (MLX fetches inside it) and load messages ("… ready"); only the
        // former is a download, so the state no longer flips back to .downloading after .loading.
        let engineProgress: @MainActor (String) -> Void = { [weak self] p in
            self?.states[model] = Self.isDownloadMessage(p) ? .downloading(progress: p) : .loading
            onProgress?(p)
        }

        do {
            // GGUF models: download first if needed
            if model.format == .gguf {
                states[model] = .downloading(progress: "Checking \(model.displayName)...")
                _ = try await ggufDownloader.download(model: model, onProgress: progress)
                try Task.checkCancellation()
            }

            // Checks the size again too: a file that was not on disk before had no header to size it from.
            if model.expertCache != nil {
                try await releaseForExpertCache(of: model, experts: experts, evicted: evicted)
            }

            states[model] = .loading

            // Create Tonamox instance — BackendRouter picks the right backend; `tools` (if any) enable
            // GGUF function-calling.
            let instance = makeInstance(model, sampling, tools, experts)
            try await instance.engine.load(onProgress: engineProgress)
            // A load superseded (another window) or cancelled after its last suspension must not stay resident.
            if Task.isCancelled {
                unload(instance)
                throw CancellationError()
            }

            // Only plain (tool-less) instances are cached; tool-enabled and uncached ones are caller-owned.
            if tools.isEmpty, cachesInstance {
                let key = InstanceKey(base: model, sampling: sampling, experts: experts)
                cache[key, default: [:]][sampling] = instance
                touch(key)
            }
            states[model] = .ready
            return instance
        } catch {
            throw settledFailure(error, of: model)
        }
    }

    /// `error` as a failed load of `model` throws it, with the model's state set to match.
    private func settledFailure(_ error: any Error, of model: Model) -> any Error {
        guard error is CancellationError else {
            settle(model, otherwise: .failed(error.localizedDescription))
            return error
        }
        // A load that superseded this one reports its own progress.
        if !inFlight.keys.contains(where: { $0.base == model }) {
            settle(model, otherwise: .idle)   // user cancelled the download/load — not a failure
        }
        return CancellationError()
    }

    /// The memory to judge an expert cache against before anything is evicted. A `measured` reading that is free
    /// memory still leaves out what the copy about to be replaced holds, so only a size this device could never hold
    /// is refused then; ``releaseForExpertCache(of:experts:evicted:superseded:)`` judges it once that copy is gone.
    nonisolated static func profileBeforeEviction(replacesCopy: Bool, measured: HardwareProfile,
                                                  isMemoryLimit: Bool) -> HardwareProfile {
        guard replacesCopy, !isMemoryLimit else { return measured }
        return measured.withAvailableMemory(measured.totalMemoryGB)
    }

    /// Waits until the copies a load of `model` evicted or superseded are gone, then checks that its expert cache fits.
    /// Nothing when the load would ignore the cache.
    private func releaseForExpertCache(of model: Model, experts: GGUFExpertPlacement, evicted: [Tonamox],
                                       superseded: [Task<Tonamox, Error>] = []) async throws {
        // A cancelled load never waits: the load that superseded it may be the one it would wait for.
        try Task.checkCancellation()
        let sized = Self.expertCacheSized(model)
        if case .ignored = HardwareAnalyzer.expertCacheRoute(sized, placement: experts, profile: .current()) { return }
        for task in superseded { _ = await task.result }
        try Task.checkCancellation()
        try await Self.releaseBeforeExpertCache(evicted, requestedBytes: model.expertCache?.bytes ?? 0)
        if let refusal = Self.memoryRefusal(for: model, experts: experts) { throw refusal }
    }

    /// Why `sized`'s chosen window does not fit, judged without its expert cache; `nil` when it does.
    nonisolated static func windowRefusal(for sized: Model, profile: HardwareProfile) -> String? {
        let uncached = sized.withExpertCache(nil)
        guard !HardwareAnalyzer.chosenContextWindowFits(uncached, profile: profile) else { return nil }
        return "\(sized.displayName) does not fit in memory with a "
            + "\(sized.admissionContextLength)-token context window. Choose a smaller window."
    }

    /// Why a model that asks for an expert cache cannot load: its window does not fit, no cache works here, or this
    /// one does not fit.
    nonisolated static func memoryRefusal(for model: Model, experts: GGUFExpertPlacement,
                                          profile: HardwareProfile = .current(),
                                          onSimulator: Bool = Model.runsOnSimulator) -> (any Error)? {
        guard let requested = model.expertCache else { return nil }
        let sized = expertCacheSized(model)
        if let message = windowRefusal(for: sized, profile: profile) { return TonamoxError.modelTooLarge(message) }
        if case .ignored = HardwareAnalyzer.expertCacheRoute(sized, placement: experts, profile: profile) { return nil }
        if onSimulator { return ExpertCacheError.unavailableHere }
        guard !HardwareAnalyzer.expertCacheFits(sized, placement: experts, profile: profile) else { return nil }
        return ExpertCacheError.tooLarge(requestedBytes: requested.bytes)
    }

    /// `model` with the footprint of its file, as the router sizes it.
    private nonisolated static func expertCacheSized(_ model: Model) -> Model {
        BackendRouter.headerSized(model.withLocalExpertFootprint() ?? model)
    }

    /// Waits until `evicted` are freed: `evict` returns before that, and the backend's reading of free memory would
    /// count the old copy too.
    static func releaseBeforeExpertCache(_ evicted: [Tonamox], requestedBytes: Int,
                                         timeout: Duration = .seconds(10)) async throws {
        switch await awaitRelease(of: evicted, timeout: timeout) {
        case .released: return
        case .timedOut: throw ExpertCacheError.tooLarge(requestedBytes: requestedBytes)
        case .cancelled: throw CancellationError()
        }
    }

    /// An MLX instance with `tools` on the weights a cached instance of `model` holds: nothing to download, load or
    /// evict. It keeps those weights in memory after that instance is evicted, until it is released too.
    private func toolInstanceOnLoadedWeights(_ model: Model, sampling: SamplingSettings,
                                             tools: [any LLMTool]) async throws -> Tonamox? {
        #if canImport(MLXLLM)
        guard !tools.isEmpty,
              let slot = cache.first(where: { $0.key.base == model })?.value,
              let loaded = slot.values.first?.engine.backend as? MLXBackend,
              let backend = loaded.sharingWeights(sampling: sampling, tools: tools) else { return nil }
        let instance = Tonamox(engine: TonamoxEngine(model: model, backend: backend, toolsEnabled: true),
                               sampling: sampling)
        try await instance.engine.load { _ in }
        return instance
        #else
        return nil
        #endif
    }

    /// A load that fails or is cancelled leaves the model `.ready` while another setting of it is still cached.
    /// Backends prefix download progress with "Downloading"; every other load message means the weights are on disk.
    nonisolated static func isDownloadMessage(_ message: String) -> Bool {
        message.hasPrefix("Downloading")
    }

    private func settle(_ model: Model, otherwise state: ModelLoadState) {
        states[model] = isLoaded(model) ? .ready : state
    }

    // MARK: - LRU

    private func touch(_ key: InstanceKey) {
        lruOrder.removeAll { $0 == key }
        lruOrder.insert(key, at: 0)
    }

    /// Unloads every instance of a slot and returns them: one of them is the one to wait for.
    @discardableResult
    private func evict(_ key: InstanceKey) -> [Tonamox] {
        let evicted = cache[key].map { Array($0.values) } ?? []
        for instance in evicted { unload(instance) }
        drop(key)
        return evicted
    }

    private func unload(_ instance: Tonamox) {
        // Weights a cached instance also holds are freed with that one, not with this.
        let sharesCachedWeights = cache.values.lazy.flatMap(\.values).contains { cached in
            cached !== instance && ((instance.engine.backend as? any WeightSharingBackend)?
                .sharesWeights(with: cached.engine.backend) ?? false)
        }
        instance.engine.unload()
        unreleased = stillInMemory().filter { $0 !== instance }
        if !sharesCachedWeights, instance.engine.hasUnreleasedModels { unreleased.append(instance) }
    }

    private func stillInMemory() -> [Tonamox] {
        unreleased.removeAll { !$0.engine.hasUnreleasedModels }
        return unreleased
    }

    /// Forgets one slot without unloading its instances. The model stays `.ready` while another setting of it is
    /// still cached.
    private func drop(_ key: InstanceKey) {
        cache[key] = nil
        lruOrder.removeAll { $0 == key }
        if !isLoaded(key.base) {
            states[key.base] = .idle
        }
    }

    // MARK: - Memory detection

    /// On iOS ``HardwareProfile/current()`` reports the app's memory limit, which does not shrink while models are
    /// loaded; on macOS it reads free memory, which already leaves them out.
    #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
    static let profileIsMemoryLimit = true
    #else
    static let profileIsMemoryLimit = false
    #endif

    /// How many of `residents` (most recently used first) to evict before loading `model`, or `nil` when it does
    /// not fit even alone. The ``memoryBudget`` count leaves room for the new model; when
    /// `residentsCountAgainstProfile`, the estimated memory of the models that stay is also taken off the profile,
    /// evicting the least recently used until `model` is no longer ``ModelFitLevel/tooLarge`` beside them, nor
    /// `isRefused` with the memory they leave.
    nonisolated static func evictionsBeforeLoading(
        _ model: Model,
        residents: [Model],
        budget: Int,
        profile: HardwareProfile,
        residentsCountAgainstProfile: Bool,
        isRefused: (HardwareProfile) -> Bool = { _ in false }
    ) -> Int? {
        func fits(beside kept: ArraySlice<Model>) -> Bool {
            let used = residentsCountAgainstProfile ? kept.reduce(0) { $0 + $1.estimatedRuntimeMemoryGB } : 0
            let room = profile.withAvailableMemory(max(0, profile.availableMemoryGB - used))
            return HardwareAnalyzer.assess(model, profile: room).fitLevel != .tooLarge && !isRefused(room)
        }
        guard fits(beside: []) else { return nil }
        var kept = min(residents.count, max(budget - 1, 0))
        while kept > 0, !fits(beside: residents.prefix(kept)) {
            kept -= 1
        }
        return residents.count - kept
    }

    private static func detectMemoryBudget() -> Int {
        // Unknown → keep exactly one model resident. The OS reports unknown when the process is at
        // its jetsam limit, which is the worst possible moment to cache a second model.
        guard let available = availableMemoryBytes() else { return 1 }
        let usable    = max(0, available - 2 * 1024 * 1024 * 1024) // reserve 2 GB for OS
        let budget    = max(1, Int(usable / (1_500 * 1024 * 1024))) // ~1.5 GB per model
        return min(budget, 4)
    }

    /// Delegates to ``HardwareProfile/availableMemoryBytes()`` — the single place that asks the OS.
    private static func availableMemoryBytes() -> Int? {
        HardwareProfile.availableMemoryBytes()
    }
}

// MARK: - ModelLoadingOverlay (SwiftUI)

#if canImport(SwiftUI)
import SwiftUI

/// Drop-in overlay that shows model load progress.
/// Renders nothing when the model is idle or ready.
public struct ModelLoadingOverlay: View {
    let model: Model
    @ObservedObject private var manager = ModelManager.shared

    public init(model: Model) { self.model = model }

    public var body: some View {
        let s = manager.state(for: model)
        if s.isActive {
            VStack(spacing: 12) {
                ProgressView().scaleEffect(1.2)
                switch s {
                    case .downloading(let p):
                        Text(p)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    case .loading:
                        Text("Loading \(model.displayName)…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    default:
                        EmptyView()
                }
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
#endif
