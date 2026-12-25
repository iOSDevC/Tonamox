// MLX backend — compiled in only when the MLX products (mlx-swift-lm) are linked.
#if canImport(MLXLLM)
import Foundation
import LocalLLMClientCore
import MLX
import MLXLLM
import MLXVLM
import MLXLMCommon
import os
import Tokenizers

// MARK: - MLXBackend

/// Inference backend powered by Apple's MLX framework.
///
/// Loads the full model into unified memory via `LLMModelFactory` or `VLMModelFactory` and samples with
/// mlx-swift-lm's `TokenIterator`. Best for models that fit entirely in device RAM (typically up to 4B on iOS).
///
/// A text model loaded with tools runs Tonamox's tool loop (``ToolLoopDriver``), as the GGUF backends do. A text
/// model's generations keep their KV cache, and the next one prefills only the tokens its prompt does not share
/// with it (``MLXPromptCache``).
@MainActor
final class MLXBackend: InferenceBackend, WeightSharingBackend {

    // MARK: - State

    private var modelContainer: ModelContainer?
    /// The weights and KV caches `unload()` dropped, until no generation or weight-sharing backend holds them.
    private let releases = ModelReleaseTracker()
    private let model: Model
    /// Read when a generation starts; tests change `prefillStepSize` to reproduce a reused cache's prefill split.
    var parameters: GenerateParameters
    private let tools: [AnyLLMTool]
    /// The tools as chat templates receive them.
    private let toolSpecs: [[String: any Sendable]]
    private(set) var lastGenerationStats: GenerationStats?
    private(set) var lastContextOverflow: ContextWindowOverflow?
    var toolLoop = ToolLoopOptions.default
    var onToolEvent: (@MainActor (ToolEvent) -> Void)?
    private(set) var lastToolTurn: ToolTurnSummary?
    /// Replaced rather than emptied, so a decode still running keeps the one it started with.
    private var promptCache = MLXPromptCache()
    /// Off, every generation prefills its whole prompt (A/B tests). Changing it starts a new, empty cache.
    var reusesPromptCache = true {
        didSet { promptCache = MLXPromptCache() }
    }
    /// The loaded snapshot's chat template, probed once at load; `nil` before it or when no template was found.
    private var templateReasoning: ChatTemplateReasoning?
    /// The template a turn with tools renders, which a list-shaped `chat_template` may name `tool_use`.
    private var toolTemplateReasoning: ChatTemplateReasoning?
    private var activeTemplateReasoning: ChatTemplateReasoning? {
        tools.isEmpty ? templateReasoning : toolTemplateReasoning
    }
    /// The tags the template opens in the prompt, rendered with the tokenizer at load; `nil` before it and after
    /// `unload()`.
    private var reasoningProfile: MLXReasoningProfile?
    private var activeReasoningProfile: GGUFReasoningProfile? {
        reasoningProfile?.profile(tools: !tools.isEmpty)
    }
    private(set) var lastReasoningTurn: ReasoningTurn?
    var lastHistoryKept: Int?
    /// A vision model's prefill on a continued cache is unproven, so only text models get a forced close.
    private var enforcesReasoningBudget: Bool { model.category == .text }

    var isLoaded: Bool { modelContainer != nil }
    var containerForTesting: ModelContainer? { modelContainer }
    var templateReasoningForTesting: ChatTemplateReasoning? { activeTemplateReasoning }
    var contextWindow: Int? { isLoaded ? parameters.maxKVSize : nil }
    /// Tool names registered for function-calling (empty = none).
    var registeredToolNames: [String] { tools.map(\.name) }
    /// Hits and misses of the current prompt cache; read between generations.
    var promptCacheStats: MLXPromptCache.ReuseStats { promptCache.stats }

    private var reusesTextCache: Bool { reusesPromptCache && model.category == .text }

    // MARK: - Init

    /// `nil` sampling takes ``SamplingSettings/defaults(for:)``. Temperature 0 selects MLX's argmax sampler. `tools`
    /// need a text model; ``BackendRouter`` refuses them for the others.
    convenience init(model: Model, sampling: SamplingSettings? = nil, tools: [any LLMTool] = []) {
        self.init(model: model, sampling: sampling, tools: tools.map { AnyLLMTool($0) }, weights: nil,
                  templateReasoning: nil, toolTemplateReasoning: nil, reasoningProfile: nil)
    }

    /// An unloaded backend that reports `reasoningProfile` as if a load had rendered it.
    convenience init(model: Model, templateReasoning: ChatTemplateReasoning?, reasoningProfile: MLXReasoningProfile) {
        self.init(model: model, sampling: nil, tools: [], weights: nil, templateReasoning: templateReasoning,
                  toolTemplateReasoning: templateReasoning, reasoningProfile: reasoningProfile)
    }

    private init(model: Model, sampling: SamplingSettings?, tools: [AnyLLMTool], weights: ModelContainer?,
                 templateReasoning: ChatTemplateReasoning?, toolTemplateReasoning: ChatTemplateReasoning?,
                 reasoningProfile: MLXReasoningProfile?) {
        self.model = model
        let settings = sampling ?? .defaults(for: model)
        // Unbounded, the KV cache grows with every token until jetsam; the window makes MLX rotate it instead.
        self.parameters = GenerateParameters(
            maxKVSize: HardwareAnalyzer.recommendedContextWindow(for: model),
            temperature: settings.temperature,
            topP: settings.topP)
        self.tools = tools
        self.toolSpecs = tools.map { $0.toOAICompatJSON() }
        self.modelContainer = weights
        self.templateReasoning = templateReasoning
        self.toolTemplateReasoning = toolTemplateReasoning
        self.reasoningProfile = reasoningProfile
    }

    /// A backend with `tools` on the weights this one has loaded, so they are not loaded twice; `nil` before load.
    /// The weights stay in memory while either backend holds them, and `ModelContainer` runs one generation at a time.
    func sharingWeights(sampling: SamplingSettings, tools: [any LLMTool]) -> MLXBackend? {
        guard let modelContainer else { return nil }
        return MLXBackend(model: model, sampling: sampling, tools: tools.map { AnyLLMTool($0) },
                          weights: modelContainer, templateReasoning: templateReasoning,
                          toolTemplateReasoning: toolTemplateReasoning, reasoningProfile: reasoningProfile)
    }

    func sharesWeights(with other: any InferenceBackend) -> Bool {
        modelContainer != nil && modelContainer === (other as? MLXBackend)?.modelContainer
    }

    // MARK: - InferenceBackend

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {
        guard modelContainer == nil else { return }
        _ = MLXImageInput.leftoverSweep

        // Scale GPU cache limit proportionally to model size.
        let modelWeightsBytes = model.approximateSizeMB * 1024 * 1024
        let proportionalCache = modelWeightsBytes / 12
        let cacheLimitBytes   = max(128 * 1024 * 1024, min(proportionalCache, 512 * 1024 * 1024))
        MLX.GPU.set(cacheLimit: cacheLimitBytes)
        Self.usesBufferCache = true

        let config = Self.configuration(for: model)
        let downloader = TonamoxHFDownloader()
        let snapshot = MLXSnapshotRecorder()
        let tokenizer = TonamoxTokenizerLoader(recorder: snapshot)

        switch model.purpose {
        case .text:
            modelContainer = try await LLMModelFactory.shared.loadContainer(
                from: downloader,
                using: tokenizer,
                configuration: config
            ) { [model] progress in
                let pct = Int(progress.fractionCompleted * 100)
                Task { @MainActor in
                    onProgress("Downloading \(model.displayName): \(pct)%")
                }
            }

        case .vision, .visionSpecialized:
            modelContainer = try await VLMModelFactory.shared.loadContainer(
                from: downloader,
                using: tokenizer,
                configuration: config
            ) { [model] progress in
                let pct = Int(progress.fractionCompleted * 100)
                Task { @MainActor in
                    onProgress("Downloading \(model.displayName): \(pct)%")
                }
            }
        }

        templateReasoning = snapshot.directory.flatMap(ChatTemplateReasoningProbe.probe(mlxSnapshotAt:))
        toolTemplateReasoning = snapshot.directory.flatMap {
            ChatTemplateReasoningProbe.probe(mlxSnapshotAt: $0, withTools: true)
        }
        if let modelContainer {
            reasoningProfile = await Self.reasoningProfile(of: modelContainer, probed: templateReasoning,
                                                           toolsProbed: toolTemplateReasoning)
        }
        onProgress("\(model.displayName) ready")
    }

    /// The generation prompt rendered by the tokenizer MLX generates with, for every reasoning key the probe allows.
    private static func reasoningProfile(of container: ModelContainer, probed: ChatTemplateReasoning?,
                                         toolsProbed: ChatTemplateReasoning?) async -> MLXReasoningProfile {
        await container.perform { (context: ModelContext) -> MLXReasoningProfile in
            MLXReasoningProfile(probed: probed, toolsProbed: toolsProbed, render: promptRenderer(context.tokenizer))
        }
    }

    /// The profile's render; the live tests compare it with the prompt the processor builds.
    nonisolated static func promptRenderer(_ codec: any MLXLMCommon.Tokenizer) -> MLXReasoningProfile.Render {
        { key, withTools in
            let ids = try codec.applyChatTemplate(messages: [["role": "user", "content": "Hi"]],
                                                  tools: withTools ? [probeToolSpec] : nil,
                                                  additionalContext: MLXReasoningProfile.variables(for: key))
            return codec.decode(tokenIds: ids, skipSpecialTokens: false)
        }
    }

    /// Selects a list template's `tool_use` entry, as a turn with tools does.
    nonisolated private static let probeToolSpec: [String: any Sendable] = [
        "type": "function",
        "function": [
            "name": "noop", "description": "Does nothing.",
            "parameters": ["type": "object", "properties": [String: any Sendable]()] as [String: any Sendable],
        ] as [String: any Sendable],
    ]

    /// Some converted repositories omit a turn terminator from
    /// `generation_config.json`. Keep the exception next to the runtime instead
    /// of pretending that catalog metadata changes tokenizer behavior.
    nonisolated static func configuration(for model: Model) -> ModelConfiguration {
        let extraEOSTokens: Set<String>
        switch model.id {
        case "medgemma_1_5_4b":
            extraEOSTokens = ["<end_of_turn>"]
        default:
            extraEOSTokens = []
        }
        return ModelConfiguration(id: model.rawValue, extraEOSTokens: extraEOSTokens)
    }

    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await respond(to: Self.messages(prompt: prompt, systemPrompt: systemPrompt), maxTokens: maxTokens,
                          onToken: onToken)
    }

    /// Nothing in the MLX path applies a grammar to the logits.
    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        constraint: GenerationConstraint,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        throw GenerationConstraintError.unsupportedBackend(.mlx)
    }

    func generate(
        prompt: String,
        image: PlatformImage?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        guard let container = modelContainer else {
            throw TonamoxError.modelNotLoaded
        }
        // Only text models have tools, and they never see the image.
        guard tools.isEmpty else {
            return try await respond(to: Self.messages(prompt: prompt, systemPrompt: nil), maxTokens: maxTokens,
                                     onToken: onToken)
        }

        nonisolated(unsafe) let unsafeInput = try MLXImageInput.turn(prompt: prompt, image: image)
        let opened = activeReasoningProfile?.openedTag
        let request = MLXDecodeRequest(maxPieces: maxTokens, toolSpecs: nil, earlierText: "",
                                       reusesCache: image == nil && reusesTextCache,
                                       reasoning: ReasoningPlan(rendersWithoutThinking: false, budget: nil,
                                                                openedTag: opened))
        return try await reply(container: container, request: request, onToken: onToken) { context in
            (try await context.processor.prepare(input: unsafeInput), 0)
        }
    }

    func generate(
        messages: [[String: String]],
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await respond(to: messages.map(Self.message), maxTokens: maxTokens, onToken: onToken)
    }

    func unload() {
        if let modelContainer { releases.watched.watch(modelContainer) }
        releases.watched.watch(promptCache)
        modelContainer = nil
        promptCache = MLXPromptCache()
        reasoningProfile = nil
    }

    private static var usesBufferCache = false

    /// Returns MLX's buffer cache to the system. Nothing before the first load, so MLX is not started for it.
    static func clearBufferCache() {
        if usesBufferCache { MLX.Memory.clearCache() }
    }

    /// Waits until the weights and KV cache `unload()` dropped are freed, then returns MLX's buffer cache to the
    /// system. A tool backend from ``sharingWeights(sampling:tools:)`` keeps the weights until it is unloaded too.
    func awaitRelease(timeout: Duration) async -> ModelRelease {
        let outcome = await releases.awaitRelease(timeout: timeout)
        if outcome == .released { Self.clearBufferCache() }
        return outcome
    }

    var hasUnreleasedModels: Bool { releases.hasUnreleasedModels }

    // MARK: - Core generation

    /// One turn over `messages`: the tool loop when the backend has tools, otherwise one reply.
    private func respond(
        to messages: [[String: any Sendable]],
        maxTokens: Int,
        reasoning: ReasoningOptions = .automatic,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        guard let container = modelContainer else {
            throw TonamoxError.modelNotLoaded
        }
        let applied = MLXReasoningContext(options: reasoning, template: activeTemplateReasoning,
                                          profile: activeReasoningProfile, maxTokens: maxTokens,
                                          enforcesBudget: enforcesReasoningBudget)
        let variables = applied.additionalContext
        guard tools.isEmpty else {
            return try await toolTurn(messages, container: container, applied: applied, variables: variables,
                                      onToken: onToken)
        }
        let request = MLXDecodeRequest(maxPieces: applied.tokenLimit, toolSpecs: nil, earlierText: "",
                                       reusesCache: reusesTextCache, reasoning: applied.plan,
                                       answerTokens: applied.answerTokens)
        let parameters = self.parameters
        return try await reply(container: container, request: request, onToken: onToken) { context in
            try await Self.fitted(messages, replyBudget: request.maxPieces, parameters: parameters, context: context) {
                try await context.processor.prepare(input: UserInput(messages: $0, additionalContext: variables))
            }
        }
    }

    private func reply(
        container: ModelContainer,
        request: MLXDecodeRequest,
        onToken: @escaping @MainActor (String) -> Void,
        prepare: @escaping @Sendable (ModelContext) async throws -> (prompt: LMInput, historyKept: Int)
    ) async throws -> String {
        lastHistoryKept = nil
        lastGenerationStats = nil
        lastContextOverflow = nil
        lastReasoningTurn = nil
        let parameters = self.parameters
        let promptCache = self.promptCache
        let (outcome, historyKept) = try await container.perform {
            (context: ModelContext) async throws -> (MLXDecodeOutcome, Int) in
            // Cancelled before its turn, or while queued behind another generation: throw without prefilling, as GGUF
            // does, and leave the prompt cache as it was.
            try Task.checkCancellation()
            let started = ContinuousClock.now
            let (input, historyKept) = try await prepare(context)
            let outcome = try await MLXDecodeLoop.run(input, request: request, context: context,
                                                      parameters: parameters, promptCache: promptCache,
                                                      started: started, onToken: onToken)
            return (outcome, historyKept)
        }
        lastHistoryKept = historyKept
        lastGenerationStats = MLXDecodeOutcome.stats(of: [outcome])
        lastContextOverflow = outcome.overflow
        lastReasoningTurn = outcome.turn
        return outcome.text
    }

    /// The prompt for `messages` and the earlier exchanges it has. Only a conversation loses exchanges, and only where
    /// the model's cache rotates: elsewhere every token stays in it.
    nonisolated private static func fitted(
        _ messages: [[String: any Sendable]],
        replyBudget: Int,
        parameters: GenerateParameters,
        context: ModelContext,
        render: ([[String: any Sendable]]) async throws -> LMInput
    ) async throws -> (prompt: LMInput, historyKept: Int) {
        let rotates = MLXHistoryFitter.hasHistory(messages)
            && MLXDecodeLoop.cacheHonorsWindow(context.model, parameters)
        let fitter = MLXHistoryFitter(windowSize: rotates ? parameters.maxKVSize : nil, replyBudget: replyBudget)
        return try await fitter.fitted(messages, render: render) { $0.text.tokens.size }
    }

    // MARK: - Tool loop

    /// Replies and rounds of tool calls, driven by ``ToolLoopDriver`` as on GGUF; every reply shares the token limit,
    /// the answer's limit and the reasoning budget. Each reply renders the whole conversation again, and the prompt
    /// cache prefills only what it does not hold.
    private func toolTurn(
        _ messages: [[String: any Sendable]],
        container: ModelContainer,
        applied: MLXReasoningContext,
        variables: [String: any Sendable]?,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        lastHistoryKept = nil
        try Task.checkCancellation()
        lastGenerationStats = nil
        lastContextOverflow = nil
        lastToolTurn = nil
        lastReasoningTurn = nil
        let driver = ToolLoopDriver(tools: tools, context: ToolLoopContext(options: toolLoop, onEvent: onToolEvent))
        var transcript = MLXToolTranscript(base: messages)
        var replies: [MLXDecodeOutcome] = []
        var parsedArguments: [String: ParsedArguments] = [:]
        let summary = try await driver.run(
            reply: {
                let reply = try await self.toolReply(over: transcript, container: container,
                                                     request: Self.nextRequest(after: replies, applied: applied,
                                                                               toolSpecs: self.toolSpecs,
                                                                               reusesCache: self.reusesTextCache),
                                                     variables: variables, onToken: onToken)
                transcript.settle(on: reply.shape)
                self.lastHistoryKept = reply.historyKept
                replies.append(reply.outcome)
                guard reply.outcome.finished, !Task.isCancelled else { return nil }
                let converted = MLXToolMessages.calls(from: reply.outcome.calls)
                parsedArguments = converted.arguments
                return converted.calls
            },
            record: { calls, results in
                transcript.record(MLXToolRound(text: replies.last?.text ?? "", calls: calls,
                                               arguments: parsedArguments, results: results))
            }
        )
        lastGenerationStats = MLXDecodeOutcome.stats(of: replies)
        lastContextOverflow = replies.compactMap(\.overflow).last
        lastReasoningTurn = replies.dropFirst().reduce(replies.first?.turn) { total, reply in
            total?.adding(reply.turn)
        }
        lastToolTurn = summary
        return replies.map(\.text).joined()
    }

    /// The next reply's share of the turn: what earlier replies left of the pieces, the answer and the budget.
    nonisolated static func nextRequest(after replies: [MLXDecodeOutcome], applied: MLXReasoningContext,
                                        toolSpecs: [[String: any Sendable]],
                                        reusesCache: Bool) -> MLXDecodeRequest {
        let answered = replies.reduce(0) { $0 + $1.turn.answerTokens }
        return MLXDecodeRequest(maxPieces: applied.tokenLimit - replies.reduce(0) { $0 + $1.pieces },
                                toolSpecs: toolSpecs, earlierText: replies.map(\.text).joined(),
                                reusesCache: reusesCache, reasoning: applied.plan,
                                answerTokens: applied.answerTokens.map { $0 - answered },
                                reasoningSpent: replies.reduce(0) { $0 + $1.turn.reasoningTokens })
    }

    private func toolReply(
        over transcript: MLXToolTranscript,
        container: ModelContainer,
        request: MLXDecodeRequest,
        variables: [String: any Sendable]?,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> MLXToolReply {
        let attempts = transcript.attempts
        let specs = toolSpecs
        let parameters = self.parameters
        let promptCache = self.promptCache
        return try await container.perform { (context: ModelContext) async throws -> MLXToolReply in
            try Task.checkCancellation()
            let started = ContinuousClock.now
            let rendered = try await Self.firstRendering(of: attempts, tools: specs, variables: variables,
                                                         replyBudget: request.maxPieces, parameters: parameters,
                                                         context: context)
            let outcome = try await MLXDecodeLoop.run(rendered.input, request: request, context: context,
                                                      parameters: parameters, promptCache: promptCache,
                                                      started: started, onToken: onToken)
            return MLXToolReply(shape: rendered.shape, outcome: outcome, historyKept: rendered.historyKept)
        }
    }

    /// The native round shape first; a template that throws on it gets the text form.
    nonisolated private static func firstRendering(
        of attempts: [MLXRenderAttempt],
        tools: [[String: any Sendable]],
        variables: [String: any Sendable]?,
        replyBudget: Int,
        parameters: GenerateParameters,
        context: ModelContext
    ) async throws -> (shape: MLXToolTranscript.RoundShape, input: LMInput, historyKept: Int) {
        var failure: (any Error)?
        for attempt in attempts {
            do {
                let (input, historyKept) = try await fitted(attempt.messages, replyBudget: replyBudget,
                                                            parameters: parameters, context: context) {
                    try await context.processor.prepare(input: userInput($0, tools: tools, variables: variables))
                }
                return (attempt.shape, input, historyKept)
            } catch {
                failure = error
            }
        }
        throw failure ?? TonamoxError.invalidResponse("The chat template rendered nothing.")
    }

    nonisolated private static func userInput(_ messages: [[String: any Sendable]],
                                              tools: [[String: any Sendable]],
                                              variables: [String: any Sendable]?) -> UserInput {
        UserInput(messages: messages, tools: tools, additionalContext: variables)
    }

    // MARK: - Helpers

    nonisolated static func messages(prompt: String, systemPrompt: String?) -> [[String: any Sendable]] {
        let user: [String: any Sendable] = ["role": "user", "content": prompt]
        guard let systemPrompt else { return [user] }
        let system: [String: any Sendable] = ["role": "system", "content": systemPrompt]
        return [system, user]
    }

    nonisolated private static func message(_ entry: [String: String]) -> [String: any Sendable] {
        entry.mapValues { $0 as any Sendable }
    }
}

extension MLXBackend: ToolLoopHost {}
extension MLXBackend: HistoryReporting {}

// MARK: - Reasoning control

/// Thinking switch and effort as chat-template variables; a text model's budget closes the block in
/// ``MLXDecodeLoop``, a vision model's widens the reply's limit (``MLXReasoningContext``).
extension MLXBackend: ReasoningControlHost {
    var reasoningSupport: ReasoningCapabilities {
        guard let profile = activeReasoningProfile else { return .unsupported }
        return profile.capabilities(enforcesBudget: enforcesReasoningBudget)
    }

    /// The tag the tokenizer's template ends the prompt with, rendered with `options` at load.
    func promptOpenedReasoningTag(for options: ReasoningOptions) -> String? {
        activeReasoningProfile?.plan(for: options).openedTag
    }

    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, reasoning: ReasoningOptions,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        try await respond(to: Self.messages(prompt: prompt, systemPrompt: systemPrompt), maxTokens: maxTokens,
                          reasoning: reasoning, onToken: onToken)
    }

    func generate(messages: [[String: String]], maxTokens: Int, reasoning: ReasoningOptions,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        try await respond(to: messages.map(Self.message), maxTokens: maxTokens, reasoning: reasoning,
                          onToken: onToken)
    }
}

// MARK: - HuggingFace Downloader (MLXLMCommon.Downloader)

/// Resumable HuggingFace Hub snapshot downloader.
///
/// Chunked + Range instead of `URLSession.download(from:)`: the latter
/// restarts from byte 0 on every network failure, so large LFS files stalled
/// forever (~40%) when the CDN paused mid-stream. Each 32 MB chunk is written
/// to a `.partial` on disk and persists across cuts; progress is monotonic.
/// A finished LFS file is hashed against the tree's `lfs.oid` before it is promoted.
struct TonamoxHFDownloader: Downloader {
    private static let base = "https://huggingface.co"
    private static let chunkSize: Int64 = 32 * 1024 * 1024
    private static let maxChunkAttempts = 6

    private static let log = Logger(subsystem: "dev.auralocal", category: "HFDownloader")

    private struct TransientHTTPError: LocalizedError {
        let statusCode: Int
        var errorDescription: String? { "Download temporarily failed (HTTP \(statusCode))" }
    }

    /// Dedicated session with generous timeouts for large downloads.
    private static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 7200
        config.waitsForConnectivity = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config)
    }()

    private let session: URLSession
    private let cacheDirectory: URL
    /// Read only: a snapshot already completed there is loaded in place instead of downloaded again.
    private let fallbackDirectories: [URL]
    private let waitBeforeRetry: @Sendable (Double) async throws -> Void
    private let availableDiskCapacity: @Sendable (URL) throws -> Int64?

    /// A `nil` `cacheDirectory` downloads into ``ModelStorage/rootDirectory`` and falls back to Caches;
    /// otherwise only `fallbackDirectories` are read besides it.
    init(
        session: URLSession = Self.defaultSession,
        cacheDirectory: URL? = nil,
        fallbackDirectories: [URL] = [],
        waitBeforeRetry: @escaping @Sendable (Double) async throws -> Void = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        },
        availableDiskCapacity: @escaping @Sendable (URL) throws -> Int64? = { url in
            let capacity = try url.resourceValues(
                forKeys: [.volumeAvailableCapacityForImportantUsageKey]
            ).volumeAvailableCapacityForImportantUsage
            return capacity
        }
    ) {
        self.session = session
        self.cacheDirectory = cacheDirectory ?? ModelStorage.rootDirectory
        self.fallbackDirectories = cacheDirectory == nil ? ModelStorage.fallbackRoots : fallbackDirectories
        self.waitBeforeRetry = waitBeforeRetry
        self.availableDiskCapacity = availableDiskCapacity
    }

    func download(
        id: String, revision: String?, matching patterns: [String],
        useLatest: Bool, progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        try Task.checkCancellation()
        let sanitized = id.replacingOccurrences(of: "/", with: "--")
        let snapshotPath = "huggingface/hub/models--\(sanitized)/snapshots/main"
        let dir = cacheDirectory.appending(path: snapshotPath)
        // Two loads of one repo (e.g. two sampling settings), or a load and ModelDownloads, would write the same
        // .partial files and race.
        return try await DownloadGate.shared.exclusive(dir) { _ in
            try await self.downloadSnapshot(id: id, revision: revision, patterns: patterns, useLatest: useLatest,
                                            snapshotPath: snapshotPath, dir: dir, progressHandler: progressHandler)
        }
    }

    private func downloadSnapshot(
        id: String, revision: String?, patterns: [String], useLatest: Bool,
        snapshotPath: String, dir: URL, progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        try Task.checkCancellation()

        let completionMarker = dir.appending(path: ".complete")

        if !useLatest, FileManager.default.fileExists(atPath: completionMarker.path(percentEncoded: false)) {
            Self.log.info("snapshot already complete — skip · \(dir.path(percentEncoded: false), privacy: .public)")
            return dir
        }
        let previous = fallbackDirectories.lazy.map { $0.appending(path: snapshotPath) }
            .first { FileManager.default.fileExists(atPath: $0.appending(path: ".complete").path(percentEncoded: false)) }
        if !useLatest, let previous {
            Self.log.info("snapshot complete in Caches — load in place · \(previous.path(percentEncoded: false), privacy: .public)")
            return previous
        }
        // Refreshing may replace previously complete files. Invalidate their old marker before
        // touching the snapshot, so a failed or cancelled refresh cannot take the offline fast path.
        if FileManager.default.fileExists(atPath: completionMarker.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: completionMarker)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let rev = revision ?? "main"
        Self.log.info("download start: \(id, privacy: .public) rev=\(rev, privacy: .public)")

        // 1. Tree API — repo file list
        let (data, treeResp) = try await session.data(
            from: URL(string: "\(Self.base)/api/models/\(id)/tree/\(rev)")!)
        guard let treeHTTP = treeResp as? HTTPURLResponse,
              (200..<300).contains(treeHTTP.statusCode) else {
            throw TonamoxError.invalidResponse("Hugging Face tree request failed")
        }
        Self.log.info("tree API status=\(treeHTTP.statusCode)")

        struct LFSPointer: Codable { let oid: String? }
        struct F: Codable {
            let path: String?
            let type: String?
            let size: Int64?
            let largeFile: LFSPointer?
            enum CodingKeys: String, CodingKey {
                case path, type, size
                case largeFile = "lfs"
            }
        }
        let entries = try JSONDecoder().decode([F].self, from: data).filter { entry in
            guard entry.type == "file", let path = entry.path else { return false }
            return ModelDownloads.isSnapshotFile(path, patterns: patterns)
        }
        let files = entries.compactMap(\.path)
        var checksums: [String: String] = [:]
        for entry in entries {
            if let path = entry.path, let sha256 = FileIntegrity.normalizedSHA256(entry.largeFile?.oid) {
                checksums[path] = sha256
            }
        }
        try ModelDownloads.requireLoadable(files, patterns: patterns, repoID: id)
        Self.log.info("fetching \(files.count) files: \(files.joined(separator: ", "), privacy: .public)")

        try Task.checkCancellation()

        // 2. Sizes come from the tree (an LFS entry's size is the real file's); HEAD only for an unsized entry.
        var sizes: [String: Int64] = [:]
        for entry in entries {
            if let path = entry.path, let size = entry.size, size >= 0 { sizes[path] = size }
        }
        var totalBytes: Int64 = 0
        for name in files {
            try Task.checkCancellation()
            let size: Int64
            if let listed = sizes[name] {
                size = listed
            } else {
                size = try await remoteSize(of: name, id: id, rev: rev)
                sizes[name] = size
            }
            totalBytes += size
            Self.log.info("\(name, privacy: .public): \(size) bytes")
        }
        Self.log.info("total to download: \(totalBytes / 1_000_000) MB")

        // 3. Disk space pre-check (20% margin)
        let needed = Int64(ceil(Double(totalBytes) * 1.2))
        if let free = try? availableDiskCapacity(dir) {
            Self.log.info("free space: \(free / 1_000_000) MB · required: \(needed / 1_000_000) MB")
            if Int64(free) < needed {
                Self.log.error("insufficient disk space")
                throw TonamoxError.invalidResponse(
                    "Espacio insuficiente: se necesitan \(needed / 1_000_000) MB, disponibles \(free / 1_000_000) MB"
                )
            }
        }

        let progress = Progress(totalUnitCount: totalBytes)
        var aggregated: Int64 = 0

        // 4. Download each file, chunked + resumable
        for name in files {
            try Task.checkCancellation()
            let dest = dir.appending(path: name)
            let expectedSize = sizes[name] ?? 0

            if FileManager.default.fileExists(atPath: dest.path(percentEncoded: false)) {
                let attributes = try FileManager.default.attributesOfItem(atPath: dest.path(percentEncoded: false))
                if attributes[.type] as? FileAttributeType == .typeRegular,
                   attributes[.size] as? Int64 == expectedSize,
                   try FileIntegrity.reusable(dest, expectedSHA256: checksums[name]) {
                    aggregated += expectedSize
                    progress.completedUnitCount = aggregated
                    progressHandler(progress)
                    Self.log.info("\(name, privacy: .public) already on disk — size verified")
                    continue
                }
                // `reusable` has already deleted a file that hashed wrong.
                if FileManager.default.fileExists(atPath: dest.path(percentEncoded: false)) {
                    try FileManager.default.removeItem(at: dest)
                }
            }
            try FileManager.default.createDirectory(
                at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)

            let url = URL(string: "\(Self.base)/\(id)/resolve/\(rev)/\(name)")!
            try await downloadFileChunked(
                from: url,
                to: dest,
                expectedSize: expectedSize,
                expectedSHA256: checksums[name],
                fileBaseBytes: aggregated,
                progress: progress,
                progressHandler: progressHandler
            )
            aggregated += expectedSize
            progress.completedUnitCount = aggregated
            progressHandler(progress)
        }

        try Task.checkCancellation()
        // A tokenizer-only call (mlx-swift-lm's `tokenizerDownloadPatterns`) fetches no weights,
        // so it must not mark the snapshot loadable.
        guard files.contains(where: { $0.lowercased().hasSuffix(".safetensors") }) else {
            Self.log.info("no weights requested — \(aggregated / 1_000_000) MB · no marker")
            return dir
        }
        try Data().write(to: completionMarker, options: .atomic)
        Self.log.info("snapshot complete — \(aggregated / 1_000_000) MB · marker written")
        TonamoxSharedStorage.postChange(.models)
        return dir
    }

    /// HEAD size of one file. `identity` matters: Hugging Face compresses text files and then omits Content-Length.
    private func remoteSize(of name: String, id: String, rev: String) async throws -> Int64 {
        var head = URLRequest(url: URL(string: "\(Self.base)/\(id)/resolve/\(rev)/\(name)")!)
        head.httpMethod = "HEAD"
        head.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (_, resp) = try await session.data(for: head)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw TonamoxError.invalidResponse("Hugging Face size request failed for \(name)")
        }
        // LFS files redirect to a CDN; x-linked-size beats the pointer's ~134-byte Content-Length.
        let header = http.value(forHTTPHeaderField: "x-linked-size") ?? http.value(forHTTPHeaderField: "Content-Length")
        guard let header, let size = Int64(header), size >= 0 else {
            throw TonamoxError.invalidResponse("Missing download size for \(name)")
        }
        return size
    }

    /// Downloads one file in 32 MB `Range` chunks, appending to a `.partial`
    /// on disk. Resumes from the last completed chunk after any network cut.
    /// With `expectedSHA256` the finished partial must hash to it before it is promoted.
    private func downloadFileChunked(
        from url: URL,
        to destination: URL,
        expectedSize: Int64,
        expectedSHA256: String?,
        fileBaseBytes: Int64,
        progress: Progress,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws {
        guard expectedSize >= 0 else {
            throw TonamoxError.invalidResponse("Missing download size for \(destination.lastPathComponent)")
        }
        let partial = destination.appendingPathExtension("partial")

        // Bytes already in the .partial from a prior attempt → resume.
        var offset: Int64 = 0
        if let attrs = try? FileManager.default.attributesOfItem(atPath: partial.path(percentEncoded: false)),
           let existing = attrs[.size] as? Int64 {
            offset = existing
        }
        if offset > 0 {
            Self.log.info("resume \(destination.lastPathComponent, privacy: .public) from \(offset / 1_000_000) MB")
        }

        guard offset <= expectedSize else {
            throw TonamoxError.invalidResponse("Oversized partial download of \(destination.lastPathComponent)")
        }

        if expectedSize == 0 {
            try Task.checkCancellation()
            try Data().write(to: destination, options: .atomic)
            return
        }

        // Partial already complete (only the move failed last time) → promote.
        if offset == expectedSize {
            try Task.checkCancellation()
            if let expectedSHA256 {
                try FileIntegrity.verify(partial, expectedSHA256: expectedSHA256, path: destination.lastPathComponent)
            }
            try HubFileTransfer.promote(partial, to: destination, expectedSize: expectedSize,
                                        path: destination.lastPathComponent)
            Self.log.info("\(destination.lastPathComponent, privacy: .public): partial already complete — promoted")
            return
        }

        if !FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)) {
            FileManager.default.createFile(atPath: partial.path(percentEncoded: false), contents: nil)
        }
        let handle = try FileHandle(forWritingTo: partial)
        try handle.seekToEnd()
        defer { try? handle.close() }

        let startTime = Date()
        var lastLoggedPct = -1

        while offset < expectedSize {
            try Task.checkCancellation()

            let rangeEnd = min(offset + Self.chunkSize - 1, expectedSize - 1)

            var chunkOK = false
            var lastError: Error?
            for attempt in 1...Self.maxChunkAttempts {
                do {
                    try Task.checkCancellation()
                    if attempt > 1 {
                        let waitSec = min(30.0, pow(2.0, Double(attempt - 1)))
                        Self.log.warning("\(destination.lastPathComponent, privacy: .public) chunk @\(offset) retry \(attempt) after \(waitSec)s")
                        try await waitBeforeRetry(waitSec)
                    }
                    var request = URLRequest(url: url)
                    request.setValue("bytes=\(offset)-\(rangeEnd)", forHTTPHeaderField: "Range")
                    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")   // byte ranges of the stored file, not of a compressed reply
                    let (chunk, resp) = try await session.data(for: request)
                    guard let http = resp as? HTTPURLResponse else {
                        throw TonamoxError.invalidResponse("No HTTP response")
                    }
                    if http.statusCode == 408 || http.statusCode == 429 || (500..<600).contains(http.statusCode) {
                        throw TransientHTTPError(statusCode: http.statusCode)
                    }
                    // A completed partial was handled before the loop. Here a 416 means the
                    // advertised size and the available bytes disagree; retrying cannot advance.
                    if http.statusCode == 416 {
                        throw TonamoxError.invalidResponse("Premature end of \(destination.lastPathComponent)")
                    }
                    // 206 = Range honored. 200 = server ignored Range; only OK at offset 0.
                    guard http.statusCode == 206 || (http.statusCode == 200 && offset == 0) else {
                        throw TonamoxError.invalidResponse("Unexpected status \(http.statusCode) for Range @\(offset)")
                    }
                    guard !chunk.isEmpty else {
                        throw TonamoxError.invalidResponse("Empty download chunk for \(destination.lastPathComponent)")
                    }
                    guard Int64(chunk.count) <= expectedSize - offset else {
                        throw TonamoxError.invalidResponse("Oversized download chunk for \(destination.lastPathComponent)")
                    }
                    try Task.checkCancellation()
                    try handle.write(contentsOf: chunk)
                    offset += Int64(chunk.count)
                    progress.completedUnitCount = fileBaseBytes + offset
                    progressHandler(progress)
                    chunkOK = true

                    // Progress + speed log every 5%
                    if expectedSize > 0 {
                        let pct = Int(Double(offset) / Double(expectedSize) * 100)
                        if pct / 5 > lastLoggedPct / 5 {
                            let elapsed = max(0.1, Date().timeIntervalSince(startTime))
                            let mbps = Double(offset) / elapsed / 1_000_000
                            Self.log.info("\(destination.lastPathComponent, privacy: .public): \(pct)% · \(offset / 1_000_000)/\(expectedSize / 1_000_000) MB · \(String(format: "%.1f", mbps)) MB/s")
                            lastLoggedPct = pct
                        }
                    }
                    break
                } catch is CancellationError {
                    throw CancellationError()
                } catch let urlError as URLError where urlError.code == .cancelled {
                    throw CancellationError()
                } catch let integrityError as TonamoxError {
                    // Invalid HTTP responses and size mismatches are not transient network cuts.
                    throw integrityError
                } catch {
                    lastError = error
                    let code = (error as? URLError)?.code.rawValue ?? -1
                    Self.log.error("\(destination.lastPathComponent, privacy: .public) chunk @\(offset) attempt \(attempt) failed: \(error.localizedDescription, privacy: .public) (URLError=\(code)) — partial keeps \(offset / 1_000_000) MB")
                }
            }

            guard chunkOK else {
                // Chunk retries exhausted. The .partial keeps what was downloaded;
                // a re-launch continues from here.
                try? handle.close()
                Self.log.fault("\(destination.lastPathComponent, privacy: .public): chunk @\(offset) exhausted \(Self.maxChunkAttempts) retries")
                throw lastError ?? URLError(.cannotConnectToHost)
            }

            if offset >= expectedSize { break }
        }

        try Task.checkCancellation()
        try handle.close()

        // Size integrity check before promoting.
        guard let finalSize = HubFileTransfer.fileSize(at: partial) else {
            Self.log.error("\(destination.lastPathComponent, privacy: .public): partial vanished after the transfer")
            throw DownloadConflictError.partialChanged(path: destination.lastPathComponent)
        }
        guard finalSize == expectedSize else {
            Self.log.error("\(destination.lastPathComponent, privacy: .public): final size \(finalSize) != expected \(expectedSize)")
            throw TonamoxError.invalidResponse("Incomplete download of \(destination.lastPathComponent): \(finalSize)/\(expectedSize) bytes")
        }
        if let expectedSHA256 {
            try FileIntegrity.verify(partial, expectedSHA256: expectedSHA256, path: destination.lastPathComponent)
        }

        try HubFileTransfer.promote(partial, to: destination, expectedSize: expectedSize,
                                    path: destination.lastPathComponent)
        Self.log.info("\(destination.lastPathComponent, privacy: .public) complete")
    }
}

// MARK: - Tokenizer Loader (MLXLMCommon.TokenizerLoader)

/// The folder a load read its tokenizer from, for the chat-template probe.
final class MLXSnapshotRecorder: Sendable {
    private let state = OSAllocatedUnfairLock<URL?>(initialState: nil)

    var directory: URL? { state.withLock { $0 } }

    func record(_ directory: URL) {
        state.withLock { $0 = directory }
    }
}

/// Loads tokenizer via swift-transformers and bridges to MLXLMCommon.Tokenizer.
struct TonamoxTokenizerLoader: TokenizerLoader {
    /// Told the folder the tokenizer, and so the chat template, came from.
    var recorder: MLXSnapshotRecorder?

    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        recorder?.record(directory)
        let t = try await Tokenizers.AutoTokenizer.from(modelFolder: directory)
        return Bridge(t)
    }

    private struct Bridge: MLXLMCommon.Tokenizer, @unchecked Sendable {
        let t: any Tokenizers.Tokenizer
        init(_ t: any Tokenizers.Tokenizer) { self.t = t }
        var bosToken: String? { t.bosToken }
        var eosToken: String? { t.eosToken }
        var unknownToken: String? { t.unknownToken }
        func encode(text: String, addSpecialTokens: Bool) -> [Int] {
            t.encode(text: text, addSpecialTokens: addSpecialTokens)
        }
        func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
            t.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
        }
        func convertTokenToId(_ token: String) -> Int? { t.convertTokenToId(token) }
        func convertIdToToken(_ id: Int) -> String? { t.convertIdToToken(id) }
        func applyChatTemplate(
            messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
            additionalContext: [String: any Sendable]?
        ) throws -> [Int] {
            try TonamoxTokenizerLoader.renderingTemplate {
                try t.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
            }
        }
    }

    /// mlx-swift-lm falls back to plain text only on its own `missingChatTemplate`, not on swift-transformers' one.
    static func renderingTemplate(_ render: () throws -> [Int]) throws -> [Int] {
        do {
            return try render()
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}

extension MLXBackend: RuntimeReporting {
    var runtimeReport: BackendRuntimeReport? {
        guard isLoaded else { return nil }
        return Self.runtimeReport(parameters: parameters, foundTemplate: activeTemplateReasoning != nil)
    }

    /// What `parameters` give; `foundTemplate`: the snapshot's tokenizer config holds a chat template. The template
    /// text stays inside the tokenizer, so no hash.
    nonisolated static func runtimeReport(parameters: GenerateParameters, foundTemplate: Bool) -> BackendRuntimeReport {
        var report = BackendRuntimeReport(backend: BackendKind.mlx.rawValue)
        report.contextWindow = parameters.maxKVSize
        report.prefillStep = parameters.prefillStepSize
        report.kvCacheType = parameters.kvBits.map { "q\($0)" } ?? "unquantized"
        report.speculative = "none"
        report.temperature = BackendRuntimeReport.stored(parameters.temperature)
        report.topP = BackendRuntimeReport.stored(parameters.topP)
        report.topK = parameters.topK
        report.minP = BackendRuntimeReport.stored(parameters.minP)
        report.repeatPenalty = parameters.repetitionPenalty.map(BackendRuntimeReport.stored)
        report.repeatLastN = parameters.repetitionPenalty == nil ? nil : parameters.repetitionContextSize
        report.chatTemplateSource = foundTemplate ? "tokenizerConfig" : nil
        return report
    }
}

#endif
