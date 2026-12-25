import Foundation
import LocalLLMClient
import LocalLLMClientLlama

// MARK: - LayerStreamingBackend

/// Inference backend that uses mmap-based streaming for models too large for monolithic loading.
///
/// Keeps llama.cpp's default Metal offload of every layer on a device (CPU only in the Simulator) and mmaps the
/// weights, so the OS pages them from disk on demand instead of holding the whole file resident; a small context
/// keeps the KV cache small. That is what lets 7B–14B models run on 6–8 GB iOS devices.
///
/// **Trade-off:** slower than a fully resident model (2–6 tok/s for a 7B Q4, illustrative) because decoding waits on
/// page faults from disk.
///
/// On **macOS**, this backend is rarely selected since Macs typically have 16-96 GB RAM.
@MainActor
final class LayerStreamingBackend: InferenceBackend, PromptReasoningReporting {

    // MARK: - State

    /// Shared with the handles ``sibling(sampling:)`` made.
    private let shared: GGUFLoadedModel
    private var isAttached = false
    private var loaded: GGUFLoadedModel.Contents? { isAttached ? shared.contents : nil }
    private let model: Model
    let sampling: SamplingSettings
    private let memoryManager: MemoryBudgetManager
    private let tools: [any LLMTool]
    private(set) var lastGenerationStats: GenerationStats?
    var toolLoop = ToolLoopOptions.default
    var onToolEvent: (@MainActor (ToolEvent) -> Void)?
    private(set) var lastToolTurn: ToolTurnSummary?
    private var reasoningProfile: GGUFReasoningProfile { loaded?.reasoningProfile ?? .none }
    private(set) var lastReasoningTurn: ReasoningTurn?
    var lastHistoryKept: Int?
    /// Fixed at load, as in ``LlamaCppBackend``.
    var contextWindow: Int? { loaded?.parameter.context }

    var promptOpenedReasoningTag: String? { reasoningProfile.openedTag }

    var isLoaded: Bool { loaded != nil }
    /// Tool names registered for function-calling — a testable view of what was threaded in (empty = none).
    var registeredToolNames: [String] { tools.map(\.name) }

    // MARK: - Init

    private let loadEngine: GGUFLoadedModel.EngineLoader

    /// `loadEngine` replaces llama.cpp in tests.
    init(model: Model, sampling: SamplingSettings? = nil, tools: [any LLMTool] = [],
         loadEngine: @escaping GGUFLoadedModel.EngineLoader = {
             try await GGUFTurnEngines.load(url: $0, parameter: $1, tools: $2, expertCache: $3)
         }) {
        self.shared = GGUFLoadedModel()
        self.loadEngine = loadEngine
        self.model = model
        self.sampling = sampling ?? .defaults(for: model)
        self.memoryManager = MemoryBudgetManager(safetyMarginMB: 250)
        self.tools = tools
    }

    /// Another handle on what `other` has loaded.
    private init(sharing other: LayerStreamingBackend, sampling: SamplingSettings) {
        shared = other.shared
        loadEngine = other.loadEngine
        model = other.model
        self.sampling = sampling
        memoryManager = other.memoryManager
        tools = []
        attach()
    }

    // MARK: - InferenceBackend

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {
        guard !isLoaded else { return }
        // Another handle kept it loaded after this one left.
        if shared.contents != nil { return attach() }

        guard let filename = model.ggufFilename else {
            throw TonamoxError.invalidResponse("Model \(model.displayName) has no GGUF filename")
        }

        // In-place user file, else the download (storage root first, then a copy left in Caches).
        let ggufURL = model.resolvedFileURL ?? model.cacheDirectory.appendingPathComponent(filename)

        if let problem = model.ggufLoadProblem() { throw TonamoxError.invalidResponse(problem) }
        guard FileManager.default.fileExists(atPath: ggufURL.path) else {
            throw TonamoxError.invalidResponse(
                "GGUF file not found. Download \(model.displayName) first."
            )
        }

        onProgress("Preparing \(model.displayName) (streaming mode)...")

        let parameter = loadParameter()
        let engine = try await loadEngine(ggufURL, parameter, tools, nil)
        shared.open(.init(engine: engine, fileURL: ggufURL, parameter: parameter))
        attach()

        onProgress("\(model.displayName) ready (streaming mode)")
    }

    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await generate(prompt: prompt, systemPrompt: systemPrompt, maxTokens: maxTokens, reasoning: .automatic,
                           onToken: onToken)
    }

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, reasoning: ReasoningOptions,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        try await turn(LlamaChatMessage.list(prompt: prompt, systemPrompt: systemPrompt), maxTokens: maxTokens,
                       reasoning: reasoning, onToken: onToken)
    }

    /// A dedicated second context is exactly what a streaming-sized device cannot afford.
    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        constraint: GenerationConstraint,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        throw GenerationConstraintError.unsupportedBackend(.layerStreaming)
    }

    func generate(
        prompt: String,
        image: PlatformImage?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await generate(
            prompt: prompt,
            systemPrompt: nil,
            maxTokens: maxTokens,
            onToken: onToken
        )
    }

    func generate(
        messages: [[String: String]],
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await generate(messages: messages, maxTokens: maxTokens, reasoning: .automatic, onToken: onToken)
    }

    func generate(messages: [[String: String]], maxTokens: Int, reasoning: ReasoningOptions,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        try await turn(LlamaChatMessage.list(from: messages), maxTokens: maxTokens, reasoning: reasoning,
                       onToken: onToken)
    }

    var reasoningSupport: ReasoningCapabilities {
        guard let loaded else { return .unsupported }
        return loaded.reasoningProfile.capabilities(enforcesBudget: loaded.engine is LlamaTurnEngine)
    }

    func promptOpenedReasoningTag(for options: ReasoningOptions) -> String? {
        reasoningProfile.openedTag(for: options)
    }

    private func turn(
        _ conversation: [LlamaChatMessage],
        maxTokens: Int,
        reasoning: ReasoningOptions,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        guard isLoaded else { throw TonamoxError.modelNotLoaded }
        return try await shared.turns.run {
            // Before anything throws, so a turn cancelled while queued does not keep the count of the one before.
            lastHistoryKept = nil
            try Task.checkCancellation()
            guard let loaded else { throw TonamoxError.modelNotLoaded }

            memoryManager.refresh()
            // Adapt max tokens based on memory pressure
            let underPressure = memoryManager.isUnderPressure
            let safeMaxTokens = underPressure ? min(maxTokens, 256) : maxTokens
            // The reasoning budget comes on top of the answer's tokens, so the cap must shrink it too.
            let plan = loaded.reasoningProfile.plan(for: reasoning)
            let memoryManager = memoryManager

            lastGenerationStats = nil
            lastToolTurn = nil
            lastReasoningTurn = nil
            let loop = ToolLoopContext(options: toolLoop, onEvent: onToolEvent)
            defer { lastHistoryKept = LlamaChatNormalizer.exchangesBeforeLastTurn(in: loaded.engine.lastHistory) }
            let reply = try await loaded.engine.measuredTurn(
                conversation,
                sampling: sampling,
                maxTokens: safeMaxTokens,
                reasoning: underPressure ? plan.cappingBudget(at: safeMaxTokens / 4) : plan,
                backend: .layerStreaming,
                source: .llamaStream(toolsRegistered: !tools.isEmpty),
                toolLoop: loop,
                // Stop early if memory becomes critical
                shouldStop: { produced in produced % 32 == 0 && memoryManager.isUnderPressure },
                onToken: onToken
            )
            lastGenerationStats = reply.stats
            lastToolTurn = reply.tools
            lastReasoningTurn = reply.reasoning
            return reply.text
        }
    }

    func unload() {
        guard isAttached else { return }
        isAttached = false
        shared.detach()
    }

    private func attach() {
        guard !isAttached else { return }
        isAttached = true
        shared.attach()
    }

    /// Waits at most `timeout` until the models `unload()` dropped are freed; see
    /// ``LlamaCppBackend/awaitRelease(timeout:)``.
    @discardableResult
    func awaitRelease(timeout: Duration = .seconds(5)) async -> ModelRelease {
        await shared.releases.awaitRelease(timeout: timeout)
    }

    var hasUnreleasedModels: Bool { shared.releases.hasUnreleasedModels }

    // MARK: - Adaptive Configuration

    /// Configured for minimal memory: small context and a bounded batch; GPU offload and mmap are llama.cpp's defaults.
    func loadParameter() -> LlamaClient.Parameter {
        LlamaClient.Parameter(
            context: adaptiveContextLength(),
            numberOfThreads: streamingThreadCount(),
            // Streaming runs on memory-constrained devices and pages weights from disk, so a huge
            // prefill chunk buys little and lengthens the window where memory can spike. Modest
            // bump over the 512 default, still bounded by the (already small) context.
            batch: min(adaptiveContextLength(), 1024),
            temperature: sampling.temperature,
            topP: sampling.topP,
            options: LlamaClient.Options(maxOutputRows: 1)
        )
    }

    private func adaptiveContextLength() -> Int {
        let base: Int
        #if os(macOS)
        base = 4096
        #else
        base = 2048
        #endif
        return memoryManager.recommendedContextLength(baseContext: base)
    }

    private func streamingThreadCount() -> Int {
        #if os(macOS)
        return min(ProcessInfo.processInfo.activeProcessorCount, 6)
        #else
        return min(ProcessInfo.processInfo.activeProcessorCount, 3)
        #endif
    }
}

extension LayerStreamingBackend: SamplingSiblingBackend {
    func sibling(sampling: SamplingSettings) -> (any InferenceBackend)? {
        guard isLoaded, tools.isEmpty else { return nil }
        return LayerStreamingBackend(sharing: self, sampling: sampling)
    }

    func sharesWeights(with other: any InferenceBackend) -> Bool {
        guard let other = other as? LayerStreamingBackend else { return false }
        return isLoaded && other.isLoaded && shared === other.shared
    }
}

extension LayerStreamingBackend: ToolLoopHost {}
extension LayerStreamingBackend: ReasoningControlHost {}
extension LayerStreamingBackend: HistoryReporting {}
