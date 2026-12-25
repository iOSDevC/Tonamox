import Foundation
import LocalLLMClientCore

// MARK: - ModelFormat

/// The weight format of a model, determining which backend can load it.
public enum ModelFormat: String, Sendable, Codable {
    /// MLX safetensors format — loaded by ``MLXBackend``.
    case mlx
    /// GGUF quantized format — loaded by ``LlamaCppBackend`` or ``LayerStreamingBackend``.
    case gguf
}

// MARK: - BackendRouter

/// Selects the appropriate ``InferenceBackend`` for a model based on its format
/// and the device's hardware profile.
///
/// Routing logic:
/// - **MLX format** → ``MLXBackend``; with tools, only for a text model: a vision or document model gets a backend
///   whose load throws ``ModelConfigurationError/toolsUnsupported(_:)``
/// - **GGUF format + fits in RAM** → ``LlamaCppBackend`` (standard full-load)
/// - **GGUF mixture of experts + too large, but its non-expert part fits** → ``LlamaCppBackend`` with the routed
///   experts mapped from the file (``ModelCompatibility/expertOffload``)
/// - **GGUF format + too large** → ``LayerStreamingBackend`` (layer-by-layer); with ``Model/expertCache`` set, a
///   mixture of experts gets a backend whose load throws ``ExpertCacheError/tooLarge(requestedBytes:)``. Where layer
///   streaming is off (``TargetOS/allowsLayerStreaming``) the load throws ``TonamoxError/modelTooLarge(_:)``
/// - **GGUF format on a chip that cannot run it** (``HardwareProfile/runsGGUF``) → a backend whose load throws
///   ``UnsupportedGGUFChipError``
///
/// On macOS, the router is more aggressive with standard mode since Macs
/// typically have 16-96 GB of unified memory.
@MainActor
public enum BackendRouter {

    /// Select the best backend for the given model and device. `nil` sampling takes the backend defaults.
    /// `experts` applies to GGUF models only.
    static func selectBackend(
        for model: Model,
        sampling: SamplingSettings? = nil,
        profile: HardwareProfile = .current(),
        tools: [any LLMTool] = [],
        experts: GGUFExpertPlacement = .automatic,
        platform: TargetOS = .current
    ) -> any InferenceBackend {
        switch model.format {
        case .mlx:
            // Public paths throw this before building an engine; refusing here too keeps an internal caller from
            // loading weights that would ignore the tools.
            guard tools.isEmpty || runsToolLoop(for: model) else {
                return UnavailableBackend(failure: ModelConfigurationError.toolsUnsupported(.mlx))
            }
            #if targetEnvironment(simulator)
            // MLX needs a Metal GPU family the simulator does not provide; upstream mlx-swift
            // documents that MLX cannot run there. Fail clearly instead of crashing mid-load.
            return UnavailableBackend(
                "MLX models can't run on the iOS Simulator (no Metal GPU). Use a GGUF model here, "
                + "or run on a device.")
            #elseif canImport(MLXLLM)
            return MLXBackend(model: model, sampling: sampling, tools: tools)
            #else
            return UnavailableBackend(
                "This is an MLX model, but the MLX backend isn't linked. Add the MLX products or "
                + "use a GGUF model.")
            #endif

        case .gguf:
            // Runs on the simulator too: llama.xcframework ships an ios-arm64_x86_64-simulator
            // slice and upstream sets n_gpu_layers = 0 there, so it falls back to CPU inference.
            if let refusal = layerStreamingRefusal(for: model, profile: profile, experts: experts, platform: platform) {
                return UnavailableBackend(failure: refusal)
            }
            switch ggufRoute(for: model, profile: profile, experts: experts) {
            case .llamaCpp(let routed, let placement):
                return LlamaCppBackend(model: headerSized(routed), sampling: sampling, tools: tools, experts: placement)
            case .layerStreaming where platform.allowsLayerStreaming:
                return LayerStreamingBackend(model: model, sampling: sampling, tools: tools)
            case .layerStreaming:
                return UnavailableBackend(failure: layerStreamingOff(for: model))
            case .tooLarge:
                // Even streaming can't help (e.g. 70B on iPhone). ModelManager.load refuses this
                // case up front (throws .modelTooLarge before downloading), so this is only reached
                // if a caller drives the router directly — return llama.cpp as a defensive fallback
                // that fails at load rather than silently doing nothing.
                return LlamaCppBackend(model: model, sampling: sampling, tools: tools)
            case .refused(let failure):
                return UnavailableBackend(failure: failure)
            }
        }
    }

    // MARK: GGUF routes

    /// What a GGUF load does with a model, before the platform has its say on layer streaming.
    enum GGUFRoute {
        case llamaCpp(Model, experts: GGUFExpertPlacement)
        case layerStreaming
        case tooLarge
        case refused(any Error)
    }

    /// Reads the entry as given; only the window of the llama.cpp backend uses the file's header
    /// (``headerSized(_:)``), so a user-supplied file is no longer sized by the fallback tier.
    nonisolated static func ggufRoute(for model: Model, profile: HardwareProfile,
                                      experts: GGUFExpertPlacement) -> GGUFRoute {
        guard profile.runsGGUF else { return .refused(UnsupportedGGUFChipError()) }
        switch experts {
        case .cpu, .cpuFirstLayers:
            return .llamaCpp(model.withLocalExpertFootprint() ?? model, experts: experts)
        case .automatic:
            if let sized = expertOffloadModel(model, profile: profile) { return .llamaCpp(sized, experts: .cpu) }
        case .gpu:
            break
        }
        let fit = HardwareAnalyzer.assess(model, profile: profile, allowsExpertOffload: false).fitLevel
        if experts == .automatic, [.streamingRequired, .tooLarge].contains(fit),
           let refusal = unusableExpertCache(of: model) {
            return .refused(refusal)
        }
        switch fit {
        case .excellent, .good, .marginal: return .llamaCpp(model, experts: .gpu)
        case .streamingRequired: return .layerStreaming
        case .tooLarge: return .tooLarge
        }
    }

    /// Why `platform` does not load `model`: only layer streaming would run it and that tier is off there. An entry
    /// with no size is judged by its file; ``ggufRoute(for:profile:experts:)`` would take it for a small model and load
    /// it whole. `nil` for every other route, and before the download of a mixture of experts whose footprint is still
    /// unknown: its file may show that it runs with expert offload.
    package nonisolated static func layerStreamingRefusal(
        for model: Model, profile: HardwareProfile = .current(), experts: GGUFExpertPlacement = .automatic,
        platform: TargetOS = .current
    ) -> TonamoxError? {
        guard model.format == .gguf, !platform.allowsLayerStreaming else { return nil }
        let sized = model.approximateSizeMB == 0 ? headerSized(model) : model
        guard case .layerStreaming = ggufRoute(for: sized, profile: profile, experts: experts) else { return nil }
        if experts == .automatic, let routing = model.experts, routing.expertSizeMB == nil, !model.isDownloaded {
            return nil
        }
        return layerStreamingOff(for: model)
    }

    private nonisolated static func layerStreamingOff(for model: Model) -> TonamoxError {
        .modelTooLarge("\(model.displayName) would only run by layer streaming, which Tonamox uses only on Macs. "
            + "Choose a smaller model or version.")
    }

    /// The refusal of a mixture of experts that asks for an expert cache and does not fit even with its experts
    /// offloaded: the backends left for it have no cache and would drop it silently.
    private nonisolated static func unusableExpertCache(of model: Model) -> ExpertCacheError? {
        guard let requested = model.expertCache, (model.withLocalExpertFootprint() ?? model).experts != nil else {
            return nil
        }
        return .tooLarge(requestedBytes: requested.bytes)
    }

    nonisolated static func headerSized(_ model: Model) -> Model {
        model.withLocalHeaderMetadata() ?? model
    }

    /// `model` (or, when it carries no expert footprint, the same model sized from its file on disk) when it fits
    /// only with expert offload; `nil` otherwise. A user-supplied file has no size in its entry, so it is sized
    /// from the file, but only a mixture of experts changes route.
    nonisolated static func expertOffloadModel(_ model: Model, profile: HardwareProfile) -> Model? {
        if HardwareAnalyzer.assess(model, profile: profile).expertOffload != nil { return model }
        let plain = HardwareAnalyzer.assess(model, profile: profile, allowsExpertOffload: false).fitLevel
        guard model.approximateSizeMB == 0 || plain == .streamingRequired || plain == .tooLarge,
              let sized = model.withLocalExpertFootprint(),
              HardwareAnalyzer.assess(sized, profile: profile).expertOffload != nil else { return nil }
        return sized
    }

    /// Throws ``ModelConfigurationError/toolsUnsupported(_:)`` when `model`'s backend has no tool-calling loop for
    /// it: an MLX vision or document model, or any MLX model where MLX cannot run.
    nonisolated static func requireToolSupport(_ tools: [any LLMTool], for model: Model) throws {
        guard !tools.isEmpty, !runsToolLoop(for: model) else { return }
        throw ModelConfigurationError.toolsUnsupported(.mlx)
    }

    /// Whether `model`'s backend runs a tool-calling loop, reported as ``ModelCapabilities/tools``: the llama.cpp
    /// backends for every GGUF model, ``MLXBackend`` for text models.
    nonisolated static func runsToolLoop(for model: Model) -> Bool {
        switch model.format {
        case .gguf:
            return true
        case .mlx:
            #if canImport(MLXLLM) && !targetEnvironment(simulator)
            return model.category == .text
            #else
            return false
            #endif
        }
    }

    /// Whether `model`'s backend passes an image to it, reported as ``ModelCapabilities/vision``. The llama.cpp
    /// backends are text-only and drop the image, whatever the model's category says.
    nonisolated static func acceptsImages(for model: Model) -> Bool {
        model.format == .mlx
    }

    /// Returns the ``BackendKind`` that would be selected for a model.
    /// Useful for UI to display backend info before loading. Never ``BackendKind/layerStreaming`` where `platform`
    /// keeps that tier off.
    public static func recommendedBackend(
        for model: Model,
        profile: HardwareProfile = .current(),
        platform: TargetOS = .current
    ) -> BackendKind {
        switch model.format {
        case .mlx:
            return .mlx
        case .gguf:
            let assessment = HardwareAnalyzer.assess(model, profile: profile)
            return assessment.fitLevel.on(platform) == .streamingRequired ? .layerStreaming : .llamaCpp
        }
    }
}

// MARK: - UnavailableBackend

/// A no-op ``InferenceBackend`` for a model this configuration cannot run: MLX on the simulator or without the
/// mlx-swift products, an MLX vision or document model asked for tools, an expert cache with no backend to hold it, a
/// GGUF that only layer streaming would run where that is off, or any GGUF on a chip that cannot run it. It never
/// loads and every call throws `failure`, so the model fails clearly instead of crashing the router or answering
/// without its tools.
@MainActor
final class UnavailableBackend: InferenceBackend {
    let failure: any Error
    init(_ message: String) { self.failure = TonamoxError.invalidResponse(message) }
    init(failure: any Error) { self.failure = failure }

    var isLoaded: Bool { false }

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {
        throw failure
    }

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        throw failure
    }

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        throw failure
    }

    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        throw failure
    }

    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        throw failure
    }

    func unload() {}
}
