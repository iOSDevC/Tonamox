import Foundation
import LocalLLMClient
import LocalLLMClientLlama

// MARK: - LlamaCppBackend

/// Inference backend powered by llama.cpp via LocalLLMClient.
///
/// Loads the full GGUF model into memory and runs inference using llama.cpp's
/// optimized Metal compute kernels. Best for GGUF models that fit in device RAM.
///
/// For models too large for monolithic loading, see ``LayerStreamingBackend``. A mixture of experts can instead
/// keep its routed experts mapped from the file (``GGUFExpertPlacement``): a reduced context, a 256-token physical
/// batch and no host-op offload, so the expert matmuls run on the CPU in prompt processing too.
@MainActor
final class LlamaCppBackend: InferenceBackend, PromptReasoningReporting {

    // MARK: - State

    /// Shared with the handles ``sibling(sampling:)`` made.
    private let shared: GGUFLoadedModel
    private var isAttached = false
    private var loaded: GGUFLoadedModel.Contents? { isAttached ? shared.contents : nil }
    private let model: Model
    /// Every turn of this handle brings it to the shared engine; dedicated constrained clients use it too.
    let sampling: SamplingSettings
    private let tools: [any LLMTool]
    /// Fixed at init; the loaded model and every dedicated constrained client use it.
    let experts: LlamaClient.ExpertPlacement
    /// ``experts`` as the caller asked for it, which the memory sums take.
    private let requestedPlacement: GGUFExpertPlacement
    private(set) var lastGenerationStats: GenerationStats?
    var toolLoop = ToolLoopOptions.default
    var onToolEvent: (@MainActor (ToolEvent) -> Void)?
    private(set) var lastToolTurn: ToolTurnSummary?
    private var reasoningProfile: GGUFReasoningProfile { loaded?.reasoningProfile ?? .none }
    private(set) var lastReasoningTurn: ReasoningTurn?
    var lastHistoryKept: Int?
    /// Fixed at load: ``contextSize()`` follows free memory, so a later reading could differ from the real window.
    var contextWindow: Int? { loaded?.parameter.context }

    var promptOpenedReasoningTag: String? { reasoningProfile.openedTag }

    var isLoaded: Bool { loaded != nil }
    /// Tool names registered for function-calling — a testable view of what was threaded in (empty = none).
    var registeredToolNames: [String] { tools.map(\.name) }
    /// The loaded engine, for tests.
    var turnEngine: (any GGUFTurnEngine)? { loaded?.engine }

    private let loadEngine: GGUFLoadedModel.EngineLoader

    // MARK: - Init

    /// `loadEngine` replaces llama.cpp in tests.
    init(model: Model, sampling: SamplingSettings? = nil, tools: [any LLMTool] = [],
         experts: GGUFExpertPlacement = .gpu,
         loadEngine: @escaping GGUFLoadedModel.EngineLoader = {
             try await GGUFTurnEngines.load(url: $0, parameter: $1, tools: $2, expertCache: $3)
         }) {
        self.shared = GGUFLoadedModel()
        self.loadEngine = loadEngine
        self.model = model
        self.sampling = sampling ?? .defaults(for: model)
        self.tools = tools
        self.experts = Self.placement(experts)
        self.requestedPlacement = experts
    }

    /// Another handle on what `other` has loaded.
    private init(sharing other: LlamaCppBackend, sampling: SamplingSettings) {
        shared = other.shared
        loadEngine = other.loadEngine
        model = other.model
        self.sampling = sampling
        tools = []
        experts = other.experts
        requestedPlacement = other.requestedPlacement
        attach()
    }

    nonisolated static func placement(_ experts: GGUFExpertPlacement) -> LlamaClient.ExpertPlacement {
        switch experts {
        case .automatic, .gpu: .gpu
        case .cpu: .cpu
        case .cpuFirstLayers(let count): count > 0 ? .cpuFirstLayers(count) : .gpu
        }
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

        onProgress("Loading \(model.displayName)...")

        let parameter = loadParameter()
        let expertCache = try expertCacheToLoad(with: parameter)

        // With `tools` the engine runs the tool loop (`toolLoop`), so the generate calls below invoke tools and feed
        // their results back transparently.
        let engine = try await loadEngine(ggufURL, parameter, tools, expertCache)
        shared.open(.init(engine: engine, fileURL: ggufURL, parameter: parameter, expertCache: expertCache))
        attach()

        onProgress("\(model.displayName) ready")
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

    // A context's grammar is fixed when it is created, so each call gets its own client.
    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        constraint: GenerationConstraint,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        if case .grammar(let gbnf, let root) = constraint,
           gbnf.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw GenerationConstraintError.invalidGrammar(root: root)
        }
        guard let loaded else { throw TonamoxError.modelNotLoaded }

        let fullPrompt = try loaded.engine.renderer.withoutTools.render(
            LlamaChatMessage.list(prompt: prompt, systemPrompt: systemPrompt)
        )
        let window = Self.constrainedContextWindow(forPrompt: fullPrompt, maxTokens: maxTokens, cap: contextSize())
        let parameter = constrainedParameter(window: window, format: constraint.llamaFormat)

        return try await shared.turns.run {
            try Task.checkCancellation()
            // unload() (e.g. ModelManager.evict) may have run while this call was queued.
            guard let loaded = self.loaded else { throw TonamoxError.modelNotLoaded }
            lastGenerationStats = nil
            lastToolTurn = nil
            lastReasoningTurn = nil
            let reply = try await Self.generateOnDedicatedClient(
                url: loaded.fileURL,
                parameter: parameter,
                watched: shared.releases.watched,
                constraint: constraint,
                prompt: fullPrompt,
                maxTokens: maxTokens,
                onToken: onToken
            )
            lastGenerationStats = reply.stats
            return reply.text
        }
    }

    func generate(
        prompt: String,
        image: PlatformImage?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        // llama.cpp text-only — ignore image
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

    /// One turn over the whole conversation, with its roles.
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
            lastGenerationStats = nil
            lastToolTurn = nil
            lastReasoningTurn = nil
            let loop = ToolLoopContext(options: toolLoop, onEvent: onToolEvent)
            defer { lastHistoryKept = LlamaChatNormalizer.exchangesBeforeLastTurn(in: loaded.engine.lastHistory) }
            let reply = try await loaded.engine.measuredTurn(
                conversation,
                sampling: sampling,
                maxTokens: maxTokens,
                reasoning: loaded.reasoningProfile.plan(for: reasoning),
                backend: .llamaCpp,
                source: .llamaStream(toolsRegistered: !tools.isEmpty),
                toolLoop: loop,
                onToken: onToken
            )
            lastGenerationStats = reply.stats
            lastToolTurn = reply.tools
            lastReasoningTurn = reply.reasoning
            return reply.text
        }
    }

    /// Leaves the shared model, which is freed when its last handle does.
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

    /// Waits at most `timeout` until the models `unload()` dropped are freed, including a decode a cancelled turn
    /// left running and a dedicated client a cancelled constrained call left decoding. An engine is held for 5 s
    /// after `unload()` so that, once idle, its model is freed on the main actor; past that the model is freed only
    /// when its decode ends: with tools on a `LlamaClient` it runs to the end of generation or of the context, and
    /// such a decode parked in the background waits for the app to be active.
    /// A process that exits before then aborts in `ggml_metal_device_free`.
    @discardableResult
    func awaitRelease(timeout: Duration = .seconds(5)) async -> ModelRelease {
        await shared.releases.awaitRelease(timeout: timeout)
    }

    var hasUnreleasedModels: Bool { shared.releases.hasUnreleasedModels }

    // MARK: - Constrained generation

    /// Headroom on top of the rendered prompt and the budget.
    static let templateTokenAllowance = 256

    /// KV window for a dedicated constrained client. A token never covers less than one UTF-8 byte, so the
    /// prompt's byte count bounds its token count without loading a tokenizer. Terms are clamped to `cap`
    /// first so `maxTokens: .max` cannot overflow.
    static func constrainedContextWindow(forPrompt prompt: String, maxTokens: Int, cap: Int) -> Int {
        let needed = min(prompt.utf8.count, cap) + min(max(maxTokens, 0), cap) + templateTokenAllowance
        let padded = (needed + 255) / 256 * 256   // llama.cpp pads n_ctx to 256 anyway
        return min(padded, cap)
    }

    /// The generator runs in its own task because LocalLLMClient parks it on `willResignActive` until the app is
    /// active again, and a cancelled caller must not wait for that. On a normal end or the token budget this waits
    /// for the decode to stop, so the client (context, KV cache, model handle) is freed before it returns; when
    /// cancelled it returns at once and the decode stops by itself, parked or not.
    nonisolated private static func generateOnDedicatedClient(
        url: URL,
        parameter: LlamaClient.Parameter,
        watched: WeakResourceSet,
        constraint: GenerationConstraint,
        prompt: String,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> (text: String, stats: GenerationStats) {
        let client = try await LocalLLMClient.llama(url: url, parameter: parameter)
        watched.watch(client)
        if case .grammar(_, let root) = constraint, !grammarSamplerExists(in: client) {
            throw GenerationConstraintError.invalidGrammar(root: root)
        }

        var fullText = ""
        var tokenCount = 0
        // Started after the client loads: `textStream` tokenizes and prefills before it returns.
        var meter = StreamMeter()
        let pieces: LocalLLMClientLlama.Generator
        do {
            pieces = try client.textStream(from: .plain(prompt))
        } catch {
            throw LlamaDecodeFailure.normalized(error)
        }
        // Timed here, not in the loop below: that loop waits for `onToken` on the main actor after every piece.
        let (stream, continuation) = AsyncThrowingStream<(piece: String, at: ContinuousClock.Instant), any Error>
            .makeStream()
        let decoder = Task {
            do {
                for try await piece in pieces { continuation.yield((piece, .now)) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            // `pieces` keeps the context alive but not the client, which is what `watched` sees.
            withExtendedLifetime(client) {}
        }
        defer { decoder.cancel() }
        // Iterating the stream returns at once when this task is cancelled, even while the decoder is parked.
        for try await (piece, instant) in stream where tokenCount < maxTokens {
            meter.recordPiece(at: instant)
            fullText += piece
            tokenCount += 1
            await onToken(fullText)
            if tokenCount >= maxTokens { decoder.cancel() }
        }
        // Cancellation ends the stream early; the partial text would not satisfy the constraint.
        try Task.checkCancellation()
        return (fullText, meter.stats(backend: .llamaCpp, source: .measured, prompt: prompt, output: fullText))
    }

    /// 0.5.0 chains a nil sampler when llama.cpp rejects a GBNF and crashes on the first token, so read its
    /// private state first. If an upgrade renames it, this fails closed.
    nonisolated static func grammarSamplerExists(in client: LlamaClient) -> Bool {
        guard let sampler = Mirror(reflecting: client).descendant("context", "grammer") else { return false }
        let optional = Mirror(reflecting: sampler)
        return optional.displayStyle != .optional || !optional.children.isEmpty
    }

    // MARK: - Platform Configuration

    /// The loaded context's parameters. llama.cpp's temperature sampler keeps only the top token at 0, so 0 is greedy.
    func loadParameter() -> LlamaClient.Parameter {
        let context = contextSize()
        return LlamaClient.Parameter(
            context: context,
            numberOfThreads: threadCount(),
            batch: batchSize(context: context),
            temperature: sampling.temperature,
            topP: sampling.topP,
            options: clientOptions(responseFormat: nil, expertCacheBytes: model.expertCache?.bytes ?? 0)
        )
    }

    /// A dedicated constrained client's parameters: the loaded model's placement, so a second load of the same
    /// file never puts the experts in Metal buffers. No expert cache: this context sits next to the loaded one.
    func constrainedParameter(window: Int, format: LlamaClient.ResponseFormat) -> LlamaClient.Parameter {
        LlamaClient.Parameter(
            context: window,
            numberOfThreads: threadCount(),
            batch: batchSize(context: window),
            temperature: sampling.temperature,
            topP: sampling.topP,
            options: clientOptions(responseFormat: format, expertCacheBytes: 0)
        )
    }

    /// Physical batch (`n_ubatch`) with the experts on the CPU, where each prompt chunk's expert matmuls run.
    static let offloadPhysicalBatch = 256
    /// Decoder chunk with the experts on the CPU.
    static let offloadBatch = 512

    /// Whether loading allocates an expert cache: `false` where the model's option is ignored.
    var allocatesExpertCache: Bool {
        clientOptions(responseFormat: nil, expertCacheBytes: model.expertCache?.bytes ?? 0).moeCacheBytes > 0
    }

    func clientOptions(responseFormat: LlamaClient.ResponseFormat?, expertCacheBytes: Int) -> LlamaClient.Options {
        guard experts != .gpu else { return LlamaClient.Options(responseFormat: responseFormat, maxOutputRows: 1) }
        // Host-op offload copied whole expert tensors to the GPU for every prompt chunk of inkling2_loop until
        // b13580, which lifts that exclusion (#33256); untried on a device, so it stays off.
        return LlamaClient.Options(responseFormat: responseFormat, experts: experts, offloadHostOps: false,
                                   physicalBatch: Self.offloadPhysicalBatch,
                                   // llama.cpp refuses the context of a dense model that asks for a cache.
                                   moeCacheBytes: model.experts == nil ? 0 : expertCacheBytes, maxOutputRows: 1)
    }

    /// `nil` when `parameter` asks for no cache; throws when it asks for one that cannot work or fit now.
    private func expertCacheToLoad(with parameter: LlamaClient.Parameter) throws -> ExpertCacheLoad? {
        guard parameter.options.moeCacheBytes > 0, let requested = model.expertCache else { return nil }
        if Model.runsOnSimulator { throw ExpertCacheError.unavailableHere }
        let checkMemory: @Sendable () throws -> Void = { [model, requestedPlacement] in
            if let refusal = Self.expertCacheRefusal(for: model, placement: requestedPlacement,
                                                     window: parameter.context,
                                                     availableBytes: HardwareProfile.availableMemoryBytes()) {
                throw refusal
            }
        }
        // Again before each context is created: another load may take the memory in between.
        try checkMemory()
        return ExpertCacheLoad(modelID: model.id, options: requested, checkMemory: checkMemory)
    }

    /// Why the expert cache cannot be allocated in `availableBytes`, read before the weights load; `nil` when it can.
    /// An unknown reading refuses it: iOS reports unknown at the memory limit.
    nonisolated static func expertCacheRefusal(for model: Model, placement: GGUFExpertPlacement, window: Int,
                                               availableBytes: Int?) -> ExpertCacheError? {
        guard let requested = model.expertCache else { return nil }
        let needed = HardwareAnalyzer.expertCacheResidentGB(model, placement: placement, window: window)
        let budget = HardwareAnalyzer.offloadBudgetShare * Double(availableBytes ?? 0) / 1_073_741_824
        return needed < budget ? nil : .tooLarge(requestedBytes: requested.bytes)
    }

    /// KV-aware window for THIS model — a hardcoded platform tier used to collapse
    /// every model to 2048 (iOS) / 8192 (macOS) no matter what it supported. With the experts on the CPU, sized
    /// next to the resident weights only and kept within 1,024–4,096 tokens. A window the caller chose
    /// (``Model/contextWindowOverride``) wins, within the platform ceiling and the model's own.
    private func contextSize() -> Int {
        if let chosen = model.contextWindowOverride {
            return HardwareAnalyzer.chosenContextWindow(chosen, for: model)
        }
        return experts == .cpu
            ? HardwareAnalyzer.offloadContextWindow(for: model)
            : HardwareAnalyzer.recommendedContextWindow(for: model)
    }

    /// Tokens submitted per `llama_decode` while prefilling.
    ///
    /// LocalLLMClient chunks the prompt by this value (its `Decoder` strides over the token array),
    /// so the 512 default splits a 4 000-token prompt into eight round trips. The staging buffer
    /// costs roughly 30 bytes per token — ~60 KB at 2048 — so context length is the only real
    /// ceiling worth respecting.
    ///
    /// This is not llama.cpp's `n_ubatch`, the GPU-side split that published benchmarks tune; that one
    /// is `physicalBatch`.
    private func batchSize(context: Int) -> Int {
        min(context, experts == .gpu ? 2048 : Self.offloadBatch)
    }

    private func threadCount() -> Int {
        #if os(macOS)
        return min(ProcessInfo.processInfo.activeProcessorCount, 8)
        #else
        return min(ProcessInfo.processInfo.activeProcessorCount, 4)
        #endif
    }
}

extension LlamaCppBackend: RuntimeReporting {
    var runtimeReport: BackendRuntimeReport? {
        guard let loaded else { return nil }
        var report = Self.runtimeReport(parameter: loaded.parameter, sampling: sampling, expertsOnCPU: experts != .gpu,
                                        template: loaded.engine.renderer.template, expertCache: model.expertCache,
                                        reading: loaded.expertCache?.reading)
        report.engineFeatures = LlamaBinaryInfo.systemInfo
        report.engineBinaryUUID = LlamaBinaryInfo.imageUUID
        return report
    }

    /// What `parameter`, the template and the expert cache's log lines give, apart from the binary facts. `sampling`
    /// is what this handle's turns use; `parameter` has the values of the handle that loaded the context.
    nonisolated static func runtimeReport(parameter: LlamaClient.Parameter, sampling: SamplingSettings,
                                          expertsOnCPU: Bool, template: String?,
                                          expertCache: ExpertCacheOptions? = nil,
                                          reading: ExpertCacheReading? = nil) -> BackendRuntimeReport {
        var report = BackendRuntimeReport(backend: BackendKind.llamaCpp.rawValue)
        report.contextWindow = parameter.context
        report.batch = parameter.batch
        report.microBatch = parameter.options.physicalBatch.map { min($0, parameter.batch) }
        report.threads = parameter.numberOfThreads
        report.gpuLayers = gpuLayers
        report.expertsOnCPU = expertsOnCPU
        if let expertCache {
            let ignored = parameter.options.moeCacheBytes == 0
            report.expertCacheBytes = expertCache.bytes
            report.expertCacheReads = expertCache.reads.rawValue
            report.expertCacheAllocatedBytes = ignored ? 0 : reading?.allocatedBytes
            report.expertCacheInDecodeGraph = ignored ? false : reading?.isInDecodeGraph
        }
        // Never set by the fork, so llama.cpp's context defaults apply.
        report.flashAttention = "auto"
        report.kvCacheType = "f16"
        report.speculative = "none"
        report.temperature = BackendRuntimeReport.stored(sampling.temperature)
        report.topP = BackendRuntimeReport.stored(sampling.topP)
        report.topK = parameter.topK
        // The fork chains min_p at 1 - top_p (Context.swift).
        report.minP = BackendRuntimeReport.stored(1 - sampling.topP)
        report.typicalP = BackendRuntimeReport.stored(parameter.typicalP)
        report.repeatPenalty = BackendRuntimeReport.stored(parameter.penaltyRepeat)
        report.repeatLastN = parameter.penaltyLastN
        report.seed = parameter.seed.map(String.init) ?? "random"
        if let template {
            report.chatTemplateSource = "gguf"
            report.chatTemplateSHA256 = BackendRuntimeReport.shortHash(template)
        } else {
            report.chatTemplateSource = "fallback"
        }
        return report
    }

    private nonisolated static var gpuLayers: String {
        #if targetEnvironment(simulator)
        "0"
        #else
        "default"
        #endif
    }
}

extension LlamaCppBackend: SamplingSiblingBackend {
    func sibling(sampling: SamplingSettings) -> (any InferenceBackend)? {
        guard isLoaded, tools.isEmpty else { return nil }
        return LlamaCppBackend(sharing: self, sampling: sampling)
    }

    func sharesWeights(with other: any InferenceBackend) -> Bool {
        guard let other = other as? LlamaCppBackend else { return false }
        return isLoaded && other.isLoaded && shared === other.shared
    }
}

extension LlamaCppBackend: ToolLoopHost {}
extension LlamaCppBackend: ReasoningControlHost {}
extension LlamaCppBackend: HistoryReporting {}

// MARK: - GenerationConstraint → LocalLLMClient

extension GenerationConstraint {
    var llamaFormat: LlamaClient.ResponseFormat {
        switch self {
            case .json:
                return .json
            case .grammar(let gbnf, let root):
                return .grammar(gbnf: gbnf, root: root)
        }
    }
}
