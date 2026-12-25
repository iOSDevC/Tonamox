import Foundation
import LocalLLMClient
import LocalLLMClientLlama
import Synchronization

// MARK: - GGUFTurnEngine

/// Runs one GGUF chat turn at a time over a whole conversation, on a model loaded once. A turn whose prompt extends
/// exactly what the KV cache holds decodes only the new part (``GGUFPromptReuse``); one that changes it keeps the
/// cache up to the last marked special token both share and decodes the rest (``GGUFResidentTrack``), and that kept
/// part can hold tokens the model sampled in earlier replies. A model with recurrent state cannot drop part of its
/// cache, so it keeps only an exact extension (``GGUFCacheTail``). Any other turn starts from an empty KV cache and
/// decode batch.
///
/// Not reentrant: the backends serialise turns with a ``DecodeGate``. A turn that returns early (cancelled, or
/// stopped by `shouldStop`) can leave its decode finishing in the background; the next turn waits for it.
@MainActor
protocol GGUFTurnEngine: AnyObject {
    var renderer: LlamaPromptRenderer { get }
    /// No decode of this engine is running and no LocalLLMClient task holds its model, so dropping the engine
    /// frees the model right away.
    var isIdle: Bool { get }
    /// The object whose deinit frees the model's weights and contexts; a weak reference to it says when they are gone.
    /// The engine itself while it loads its model again.
    var modelResources: AnyObject? { get }
    /// Its owner dropped it. A turn may still be running, but it must not load the model again from here on.
    func retire()
    /// Messages the last turn's prefill rendered, after normalisation and trimming; empty when it read no prompt.
    var lastHistory: [LlamaChatMessage] { get }
    /// Contexts or clients rebuilt (a model reload) because the one before could not decode.
    var rebuildCount: Int { get }
    /// When the decoder produced the piece `onPiece` is receiving; `nil` when the engine cannot say. Pieces reach
    /// `onPiece` on the main actor, so its own clock would time main-actor stalls as decode gaps.
    var pieceDecodedAt: ContinuousClock.Instant? { get }

    /// Streams the reply to `messages`, sampled at `sampling`, through `onPiece`. `sampling` has no default anywhere:
    /// callers with different values can share an engine. Stops after `maxTokens` pieces, when `shouldStop` returns
    /// `true` for the pieces so far, or when the task is cancelled; then it returns the text so far. An engine with
    /// tools runs them as `toolLoop` says, with every round sharing `maxTokens`.
    ///
    /// With a reasoning budget (`reasoning`), `maxTokens` is the answer's: the reasoning may take up to the budget
    /// on top, shared by every round, and a block still open at the budget is closed by decoding its closing tag
    /// (``LlamaTurnEngine`` only; the tool engine ignores the budget and caps the whole reply at `maxTokens`).
    func respond(
        to messages: [LlamaChatMessage],
        sampling: SamplingSettings,
        maxTokens: Int,
        reasoning: ReasoningPlan,
        toolLoop: ToolLoopContext,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> GGUFTurnReply
}

struct GGUFTurnReply: Sendable {
    let text: String
    /// The last prompt decoded, as rendered after any trimming; empty when the turn stopped before prefilling.
    let prompt: String
    /// The messages `prompt` was rendered from.
    let history: [LlamaChatMessage]
    /// What the tool loop did; `nil` for an engine without tools.
    var tools: ToolTurnSummary? = nil
    /// The text the last prefill decoded: the end of `prompt` when the KV cache already held the rest; `nil` means
    /// all of `prompt`.
    var prefilled: String? = nil
    /// Reasoning and answer counts across the turn's replies.
    var reasoning: ReasoningTurn? = nil
    /// Bytes at the start of `prompt` the KV cache already held at the last prefill; `nil` when the engine does not
    /// report reuse or the turn stopped before prefilling.
    var reusedBytes: Int? = nil
}

extension GGUFTurnEngine {
    var pieceDecodedAt: ContinuousClock.Instant? { nil }

    func retire() {}

    /// A turn with the default tool loop.
    func respond(
        to messages: [LlamaChatMessage],
        sampling: SamplingSettings,
        maxTokens: Int,
        reasoning: ReasoningPlan = .automatic,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> GGUFTurnReply {
        try await respond(to: messages, sampling: sampling, maxTokens: maxTokens, reasoning: reasoning,
                          toolLoop: .standard, shouldStop: shouldStop, onPiece: onPiece)
    }

    /// A turn without reasoning control.
    func respond(
        to messages: [LlamaChatMessage],
        sampling: SamplingSettings,
        maxTokens: Int,
        toolLoop: ToolLoopContext,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> GGUFTurnReply {
        try await respond(to: messages, sampling: sampling, maxTokens: maxTokens, reasoning: .automatic,
                          toolLoop: toolLoop, shouldStop: shouldStop, onPiece: onPiece)
    }

    /// A turn timed with a ``StreamMeter``: `onToken` receives the accumulated text, and the stats estimate the
    /// prompt that was actually decoded.
    func measuredTurn(
        _ conversation: [LlamaChatMessage],
        sampling: SamplingSettings,
        maxTokens: Int,
        reasoning: ReasoningPlan = .automatic,
        backend: BackendKind,
        source: GenerationStats.Provenance,
        toolLoop: ToolLoopContext = .standard,
        shouldStop: ((Int) -> Bool)? = nil,
        onToken: (String) -> Void
    ) async throws -> (text: String, stats: GenerationStats, tools: ToolTurnSummary?, reasoning: ReasoningTurn?) {
        var meter = StreamMeter()
        var fullText = ""
        let reply = try await respond(to: conversation, sampling: sampling, maxTokens: maxTokens, reasoning: reasoning,
                                      toolLoop: toolLoop, shouldStop: shouldStop) { piece in
            meter.recordPiece(at: pieceDecodedAt ?? .now)
            fullText += piece
            onToken(fullText)
        }
        let stats = meter.stats(backend: backend, source: source, prompt: reply.prefilled ?? reply.prompt,
                                output: reply.text, reusedPromptBytes: reply.reusedBytes)
        return (reply.text, stats, reply.tools, reply.reasoning)
    }
}

@MainActor
enum GGUFTurnEngines {
    /// The total pieces a turn may produce: the answer's, plus the reasoning budget and its forced close.
    nonisolated static func pieceLimit(maxTokens: Int, reasoning: ReasoningPlan) -> Int {
        ReasoningPlan.pieceLimit(maxTokens: maxTokens, budget: reasoning.budget)
    }

    /// Tokens kept free for the reply when trimming history: the answer's, plus the budget only when the prompt
    /// opens a reasoning block. A model that opens one itself may then run into the window, which ends its reply.
    nonisolated static func replyReserve(answer: Int, total: Int, reasoning: ReasoningPlan) -> Int {
        reasoning.budget != nil && reasoning.openedTag != nil ? total : answer
    }

    /// Loads the model once, off the main actor. Without tools, or with tools the model writes in `<tool_call>` tags,
    /// the engine drives a bare `Context` and keeps its KV cache between turns and rounds; other tool-call formats
    /// need LocalLLMClient's parser, which only a `LlamaClient` owns. Pass `expertCache` only when `parameter` asks
    /// for one.
    static func load(url: URL, parameter: LlamaClient.Parameter, tools: [any LLMTool],
                     expertCache: ExpertCacheLoad? = nil) async throws -> any GGUFTurnEngine {
        try await engine(url: url, parameter: parameter, plan: await plan(url: url, tools: tools),
                         expertCache: expertCache)
    }

    /// The engine ``load(url:parameter:tools:expertCache:)`` builds for `renderer`.
    static func engine(url: URL, parameter: LlamaClient.Parameter, renderer: LlamaPromptRenderer,
                       expertCache: ExpertCacheLoad? = nil) async throws -> any GGUFTurnEngine {
        try await engine(url: url, parameter: parameter, plan: await plan(for: renderer, reuse: nil),
                         expertCache: expertCache)
    }

    private static func engine(url: URL, parameter: LlamaClient.Parameter, plan: Plan,
                               expertCache: ExpertCacheLoad?) async throws -> any GGUFTurnEngine {
        // A `LlamaClient` creates its context in an async call, which the variables' lock cannot cover.
        guard plan.ownsContext || expertCache == nil else { throw ExpertCacheError.toolFormat }
        do {
            if plan.ownsContext {
                let core = try await LlamaTurnCore.load(url: url, parameter: parameter, reuse: plan.reuse,
                                                        expertCache: expertCache)
                return LlamaTurnEngine(renderer: plan.renderer, core: core)
            }
            let client = try await LlamaToolTurnEngine.makeClient(url: url, parameter: parameter,
                                                                  tools: plan.renderer.tools)
            return LlamaToolTurnEngine(url: url, parameter: parameter, renderer: plan.renderer, client: client)
        } catch {
            throw await GGUFLoadDiagnosis.explained(error, loading: url)
        }
    }

    /// What picking an engine needs from the file.
    struct Plan: Sendable {
        let renderer: LlamaPromptRenderer
        /// What the file says about keeping the KV cache; `nil` reads it when the context loads.
        let reuse: GGUFPromptReuse?
        /// No tools, or calls written in `<tool_call>` tags: the engine drives its own `Context`.
        let ownsContext: Bool
    }

    /// Worked out off the main actor: finding the special tokens walks the whole vocabulary, and parsing the
    /// template and probing its call format grow with the template.
    nonisolated static func plan(url: URL, tools: [any LLMTool]) async -> Plan {
        let metadata = try? GGUFChatMetadata.read(from: url)
        return await plan(for: renderer(for: metadata, tools: tools), reuse: GGUFPromptReuse(metadata: metadata))
    }

    nonisolated static func plan(for renderer: LlamaPromptRenderer, reuse: GGUFPromptReuse?) async -> Plan {
        Plan(renderer: renderer, reuse: reuse,
             ownsContext: renderer.tools.isEmpty || renderer.asksForTaggedToolCalls)
    }

    /// The template and special tokens llama.cpp itself uses. Metadata this parser rejects but llama.cpp loads
    /// falls back to a labelled transcript rather than failing the load.
    nonisolated static func renderer(for url: URL, tools: [any LLMTool]) async -> LlamaPromptRenderer {
        renderer(for: try? GGUFChatMetadata.read(from: url), tools: tools)
    }

    nonisolated static func renderer(for metadata: GGUFChatMetadata?, tools: [any LLMTool]) -> LlamaPromptRenderer {
        guard let metadata else { return LlamaPromptRenderer(template: nil, tools: tools.map { AnyLLMTool($0) }) }
        return LlamaPromptRenderer(metadata: metadata, tools: tools)
    }

    /// Waits for `task`, or throws `CancellationError` as soon as the caller is cancelled while `task` runs on.
    nonisolated static func finish(of task: Task<Void, Never>) async throws {
        let (finished, signal) = AsyncStream<Void>.makeStream()
        Task {
            await task.value
            signal.finish()
        }
        for await _ in finished {}
        try Task.checkCancellation()
    }
}

/// Whether a turn's background decode is running: written by that decode, read on the main actor.
final class DecodeActivity: Sendable {
    private let running = Atomic<Bool>(false)

    var isRunning: Bool { running.load(ordering: .acquiring) }

    func begin() { running.store(true, ordering: .releasing) }
    func end() { running.store(false, ordering: .releasing) }
}

// MARK: - LlamaTurnEngine

typealias LlamaTurnEngine = ContextTurnEngine<LocalLLMClientLlama.Context>

/// Drives the model's one `Context` with `.plain` semantics: when the rendered prompt shares a marked prefix with what
/// the KV cache holds (``GGUFResidentTrack/resumed(_:after:in:)``) keep that part and decode only the rest, otherwise
/// reset the KV cache and batch and prefill the whole conversation; then sample. The decode runs in a task of its own, so a cancelled caller returns at once even while
/// LocalLLMClient has the generator parked (it pauses on `willResignActive`).
///
/// With tools the model writes its calls in `<tool_call>` tags (``LlamaPromptRenderer/asksForTaggedToolCalls``) and
/// ``ToolCallTagParser`` reads them. Each reply that asks for tools is a round: ``ToolLoopDriver`` runs its calls,
/// and the reply exactly as the model wrote it, tags included, joins the conversation with one tool turn per result,
/// so the next reply's prompt extends what the KV cache holds. Generic so tests can drive it with a scripted cache.
@MainActor
final class ContextTurnEngine<Cache: GGUFTurnCache & Sendable>: GGUFTurnEngine {
    typealias TurnCore = GGUFTurnCore<Cache>

    let renderer: LlamaPromptRenderer
    /// Never reassigned; a `var` only so ``isIdle`` can check that no decode task still holds it.
    private var core: TurnCore
    private var decoder: Task<Void, Never>?
    private let activity = DecodeActivity()
    private(set) var lastHistory: [LlamaChatMessage] = []
    private(set) var rebuildCount = 0
    /// Off, every prompt is prefilled in full; for comparisons.
    var reusesPromptCache = true
    /// The text the KV cache holds, known only after a reply that ended by itself (end of generation or a full
    /// window); `nil` after a cut, cancelled or failed one.
    private var resident: TurnCore.Resident?
    /// Prefills that decoded only the end of their prompt, and the prompt bytes the last prefill found in the cache.
    private(set) var reusedPrefills = 0
    private(set) var lastReusedBytes = 0
    private(set) var pieceDecodedAt: ContinuousClock.Instant?

    /// Pieces across every round of a turn, which share `maxTokens`, and the text a reader sees. With a reasoning
    /// budget, answer pieces are also counted against `answerLimit`.
    private struct Budget {
        let limit: Int
        let answerLimit: Int?
        var produced = 0
        var answered = 0
        var text = ""
        var reasoning: ReasoningTurn?

        var remaining: Int { limit - produced }
        var answerRemaining: Int? { answerLimit.map { $0 - answered } }

        mutating func record(_ turn: ReasoningTurn) {
            answered += turn.answerTokens
            reasoning = reasoning.map { $0.adding(turn) } ?? turn
        }
    }

    private struct Streamed {
        let history: [LlamaChatMessage]
        let prompt: String
        let prefilled: String?
        /// ``GGUFTurnCore/Prefill/reused``; `nil` when the reply stopped before prefilling.
        let reused: Int?
        /// Everything the model wrote, tool-call tags included.
        let raw: String
        /// The calls a reply that ended by itself made; `nil` for a cut reply.
        let calls: [LLMToolCall]?
    }

    init(renderer: LlamaPromptRenderer, core: TurnCore) {
        self.renderer = renderer
        self.core = core
    }

    var isIdle: Bool { !activity.isRunning && isKnownUniquelyReferenced(&core) }

    var modelResources: AnyObject? { core }

    /// The context, for tests that read its KV position while the engine is idle.
    var contextForTesting: Cache? { core.currentContext }

    func respond(
        to messages: [LlamaChatMessage],
        sampling: SamplingSettings,
        maxTokens: Int,
        reasoning: ReasoningPlan,
        toolLoop: ToolLoopContext,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> GGUFTurnReply {
        lastHistory = []
        try await waitForDecoder()
        try Task.checkCancellation()
        pieceDecodedAt = nil

        var budget = Budget(limit: GGUFTurnEngines.pieceLimit(maxTokens: maxTokens, reasoning: reasoning),
                            answerLimit: reasoning.budget == nil ? nil : maxTokens)
        var history = LlamaChatNormalizer.normalize(messages)
        guard !renderer.tools.isEmpty else {
            let reply = try await stream(history, sampling: sampling, toolRoundsRemain: false, reasoning: reasoning,
                                         budget: &budget, shouldStop: shouldStop, onPiece: onPiece)
            return GGUFTurnReply(text: budget.text, prompt: reply.prompt, history: reply.history,
                                 prefilled: reply.prefilled, reasoning: budget.reasoning, reusedBytes: reply.reused)
        }

        let limit = max(0, toolLoop.options.maxToolRounds)
        var rounds = 0
        var replies = 0
        var last: Streamed?
        let driver = ToolLoopDriver(tools: renderer.tools, context: toolLoop)
        let summary = try await driver.run(
            reply: {
                if replies > 0 {
                    try await waitForDecoder()
                    try Task.checkCancellation()
                }
                replies += 1
                let streamed = try await stream(history, sampling: sampling, toolRoundsRemain: rounds < limit,
                                                reasoning: reasoning, budget: &budget, shouldStop: shouldStop,
                                                onPiece: onPiece)
                history = streamed.history
                last = streamed
                return streamed.calls
            },
            record: { _, results in
                rounds += 1
                history += Self.roundMessages(reply: last?.raw ?? "", results: results)
            }
        )
        return GGUFTurnReply(text: budget.text, prompt: last?.prompt ?? "", history: last?.history ?? [],
                             tools: summary, prefilled: last?.prefilled, reasoning: budget.reasoning,
                             reusedBytes: last?.reused)
    }

    /// One round as the conversation records it: the reply as the model wrote it, then one tool turn per result.
    static func roundMessages(reply: String, results: [ToolCallResult]) -> [LlamaChatMessage] {
        [.assistant(reply)] + results.map { .tool($0.output) }
    }

    /// One reply, decoded by the core in a task of its own. With tools, the pieces pass through a
    /// ``ToolCallTagParser`` and only the text outside calls reaches `onPiece`.
    private func stream(
        _ messages: [LlamaChatMessage],
        sampling: SamplingSettings,
        toolRoundsRemain: Bool,
        reasoning: ReasoningPlan,
        budget: inout Budget,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> Streamed {
        let held = reusesPromptCache ? resident : nil
        resident = nil
        let reserve = GGUFTurnEngines.replyReserve(answer: budget.answerRemaining ?? budget.remaining,
                                                   total: budget.remaining, reasoning: reasoning)
        let request = TurnCore.Request(messages: messages, sampling: sampling, maxTokens: budget.remaining,
                                   renderer: renderer.applying(reasoning),
                                   toolRoundsRemain: toolRoundsRemain, resident: held, reasoning: reasoning,
                                   answerTokens: budget.answerRemaining, replyReserve: reserve,
                                   reasoningSpent: budget.reasoning?.reasoningTokens ?? 0)
        let (events, sink) = AsyncThrowingStream<TurnCore.Event, any Error>.makeStream()
        let core = self.core
        let activity = self.activity
        activity.begin()
        let decoder = Task.detached(priority: Task.currentPriority) {
            await core.run(request, into: sink)
            activity.end()
        }
        self.decoder = decoder
        defer { decoder.cancel() }

        var parser = renderer.toolCallParser
        var raw = ""
        var prefilled: TurnCore.Prefill?
        var completed = false
        // Reaches the decode at once, also while the main actor is too busy to resume this loop: a decode that then
        // fails, as GPU work does in the background, must not load the model again.
        try await withTaskCancellationHandler {
            reading: for try await event in events {
                switch event {
                case .prefilled(let report):
                    prefilled = report
                    record(report)
                case .piece(let piece, let decoded, let instant):
                    pieceDecodedAt = instant
                    raw += decoded
                    budget.produced += 1
                    if parser == nil {
                        show(piece, in: &budget, onPiece: onPiece)
                    } else if let visible = parser?.consume(piece), !visible.isEmpty {
                        show(visible, in: &budget, onPiece: onPiece)
                    }
                    if let shouldStop, shouldStop(budget.produced) { break reading }
                case .reasoning(let turn):
                    budget.record(turn)
                case .completed:
                    completed = true
                }
            }
        } onCancel: {
            decoder.cancel()
        }
        let ended = completed && !Task.isCancelled
        if let rest = parser?.finish(includingOpenCall: ended), !rest.isEmpty { show(rest, in: &budget, onPiece: onPiece) }
        if ended, let prefilled { resident = .init(text: prefilled.prompt + raw, sampling: sampling) }
        return Streamed(history: prefilled?.history ?? [], prompt: prefilled?.prompt ?? "",
                        prefilled: prefilled?.decoded, reused: prefilled?.reused, raw: raw,
                        calls: ended ? parser?.calls ?? [] : nil)
    }

    private func record(_ report: TurnCore.Prefill) {
        lastHistory = report.history
        if report.rebuilt { rebuildCount += 1 }
        lastReusedBytes = report.reused
        if report.reused > 0 { reusedPrefills += 1 }
    }

    private func show(_ text: String, in budget: inout Budget, onPiece: (String) -> Void) {
        budget.text += text
        onPiece(text)
    }

    /// Waits for the decode a cut or cancelled turn left running.
    func waitForDecoder() async throws {
        guard let decoder else { return }
        try await GGUFTurnEngines.finish(of: decoder)
        if self.decoder == decoder { self.decoder = nil }
    }
}

// MARK: - LlamaTurnCore

typealias LlamaTurnCore = GGUFTurnCore<LocalLLMClientLlama.Context>

/// The context of a ``LlamaTurnEngine`` and what it has learned about prompt sizes. Only the current turn's decode
/// task touches it: a turn starts after the previous one's task has finished. Generic so tests can drive it with a
/// scripted cache.
final class GGUFTurnCore<Cache: GGUFTurnCache>: @unchecked Sendable {
    /// Builds a context; called again when a reset fails.
    private let makeCache: () throws -> Cache
    private var liveContext: Cache?
    private var fitter: GGUFPromptFitter
    /// What the KV cache holds, as marks a later prompt can cut it at; it follows `liveContext`.
    private var track: GGUFResidentTrack
    /// The load whose log lines the contexts write; `nil` without an expert cache.
    private let expertCache: ExpertCacheLoad?

    /// The text the KV cache holds and the sampling of the reply that ended it.
    struct Resident: Sendable {
        let text: String
        let sampling: SamplingSettings
    }

    struct Request: Sendable {
        let messages: [LlamaChatMessage]
        /// The context can be left at another turn's values, so every turn brings its own.
        let sampling: SamplingSettings
        let maxTokens: Int
        let renderer: LlamaPromptRenderer
        /// Passed to ``LlamaPromptRenderer/render(_:toolRoundsRemain:)``.
        var toolRoundsRemain = false
        /// What the KV cache holds, when the reply before ended by itself; `nil` starts from an empty cache.
        var resident: Resident? = nil
        var reasoning = ReasoningPlan.automatic
        /// Answer pieces allowed after the reasoning; `nil` leaves only `maxTokens`.
        var answerTokens: Int? = nil
        /// Tokens kept free for the reply when trimming; `nil` keeps `maxTokens`.
        var replyReserve: Int? = nil
        /// Reasoning pieces earlier rounds of the turn used against the budget.
        var reasoningSpent = 0

        var reserve: Int { replyReserve ?? maxTokens }
        /// The text this turn may resume from. One at another sampling belongs to another conversation's handle, and
        /// its turns must read their prompt as on a context of their own.
        var heldText: String? { resident?.sampling == sampling ? resident?.text : nil }
        /// Without a resident (first turn, reuse off, or after a cut) the prompt decodes in one call:
        /// llama.cpp is not batch-invariant, so splitting it could change a temperature-0 reply. With one it is still
        /// one call when the memory cannot be cut (``GGUFResidentTrack/keepsMarks``).
        var marksPrefill: Bool { heldText != nil }
    }

    struct Prefill: Sendable {
        let history: [LlamaChatMessage]
        let prompt: String
        /// The context had to be rebuilt first.
        let rebuilt: Bool
        /// Bytes at the start of `prompt` the KV cache already held; 0 after a full prefill.
        let reused: Int

        var decoded: String {
            reused == 0 ? prompt : String(decoding: prompt.utf8.dropFirst(reused), as: UTF8.self)
        }
    }

    enum Event: Sendable {
        case prefilled(Prefill)
        /// As shown, and as decoded into the context: they differ only for a forced reasoning close.
        case piece(String, decoded: String, at: ContinuousClock.Instant)
        /// The reply's reasoning and answer counts, once it stopped.
        case reasoning(ReasoningTurn)
        /// The reply ended by itself (end of generation or a full window): the KV cache holds exactly the prompt and
        /// every piece, and no token is left queued.
        case completed
    }

    init(windowSize: Int, reuse: GGUFPromptReuse, expertCache: ExpertCacheLoad? = nil,
         makeCache: @escaping () throws -> Cache) throws {
        self.makeCache = makeCache
        self.expertCache = expertCache
        // First, so a failure leaves the object incomplete and skips `deinit`: `opening` ends that load.
        liveContext = try makeCache()
        fitter = GGUFPromptFitter(windowSize: windowSize)
        track = GGUFResidentTrack(reuse: reuse)
    }

    deinit {
        expertCache?.close {
            let freed = WeakResourceSet()
            if let liveContext { freed.watch(liveContext) }
            liveContext = nil
            return freed.isEmpty
        }
    }

    var currentContext: Cache? { liveContext }

    func run(_ request: Request, into events: AsyncThrowingStream<Event, any Error>.Continuation) async {
        do {
            // A turn cancelled before it got here (e.g. while queued) skips the prefill too.
            guard !Task.isCancelled else { return events.finish() }
            let (context, report) = try expertCache?.attributing { try prepared(request) } ?? prepared(request)
            events.yield(.prefilled(report))

            // After `prepared`, which can replace the context and flushes a token a cut reply left queued.
            try context.setSampling(temperature: request.sampling.temperature, topP: request.sampling.topP)
            context.resetSampling()
            var source = ContextPieces(context: context, track: track, marking: request.marksPrefill)
            let outcome = try await BudgetedDecode.runDecoded(
                &source, plan: request.reasoning, maxTokens: request.maxTokens, answerTokens: request.answerTokens,
                spent: request.reasoningSpent
            ) { events.yield(.piece($0.visible, decoded: $0.decoded, at: .now)) }
            track = source.track
            events.yield(.reasoning(outcome.turn))
            // A break leaves the last sampled token queued; the generator ending on its own does not.
            if outcome.endedByItself && !Task.isCancelled { events.yield(.completed) }
            events.finish()
        } catch {
            events.finish(throwing: LlamaDecodeFailure.isStop(error) ? nil : error)
        }
    }

    /// `Context.clear()` empties only the KV cache. A reply cut short leaves its last sampled token queued in the
    /// batch, and a decode that failed leaves its tokens; decoding into the emptied cache flushes them, and the second
    /// clear drops what that wrote. An empty batch decodes nothing.
    static func reset(_ context: Cache) throws {
        context.clear()
        try context.decode()
        context.clear()
    }

    /// The context with the request's prompt decoded: only what follows the part of the cache it shares
    /// (``GGUFResidentTrack/resumed(_:after:in:)``), otherwise in full after a reset. A context that cannot decode it
    /// is replaced once (``LlamaDecodeFailure/callsForRebuild(_:isNew:)``).
    private func prepared(_ request: Request) throws -> (context: Cache, report: Prefill) {
        let render = { (messages: [LlamaChatMessage]) throws -> String in
            try request.renderer.render(messages, toolRoundsRemain: request.toolRoundsRemain)
        }
        let (history, prompt) = try fitter.fitted(LlamaChatNormalizer.normalize(request.messages),
                                                  replyBudget: request.reserve, render: render)
        if let resident = request.heldText, let context = liveContext,
           let kept = track.resumed(prompt, after: resident, in: context) {
            return (context, Prefill(history: history, prompt: prompt, rebuilt: false, reused: kept))
        }
        // `resumed` answers a stop with `nil` too.
        try Task.checkCancellation()
        let prefillAll = { (isNew: inout Bool) in
            try self.fullPrefill(history, prompt: prompt, request: request, render: render, isNew: &isNew)
        }
        var isNew = false
        do {
            return try prefillAll(&isNew)
        } catch where LlamaDecodeFailure.callsForRebuild(error, isNew: isNew) {
            dropContext()
            return try prefillAll(&isNew)
        }
    }

    /// Decodes the whole prompt into an emptied context. Holds the context only while it runs, so that
    /// ``dropContext()`` frees it before the next one is created. `isNew` says whether this call created it, also when
    /// it throws.
    private func fullPrefill(_ history: [LlamaChatMessage], prompt: String, request: Request,
                             render: ([LlamaChatMessage]) throws -> String,
                             isNew: inout Bool) throws -> (context: Cache, report: Prefill) {
        track.reset()
        let context: Cache
        (context, isNew) = try preparedContext()
        let fitted = try prefill(history, prompt: prompt, budget: request.reserve, render: render,
                                 marking: request.marksPrefill, into: context)
        return (context, Prefill(history: fitted.history, prompt: fitted.prompt, rebuilt: isNew, reused: 0))
    }

    /// A context whose reset fails is replaced, which reloads the model; the old one is freed first. A turn cancelled
    /// by then leaves that to the next one.
    private func preparedContext() throws -> (context: Cache, rebuilt: Bool) {
        if let liveContext {
            do {
                try Self.reset(liveContext)
                return (liveContext, false)
            } catch {
                dropContext()
            }
        }
        try Task.checkCancellation()
        let fresh = try makeCache()
        liveContext = fresh
        return (fresh, true)
    }

    /// The context is freed once its last user returns.
    private func dropContext() {
        expertCache?.willFreeContext()
        liveContext = nil
    }

    private func prefill(_ fitted: [LlamaChatMessage], prompt fittedPrompt: String, budget: Int,
                         render: ([LlamaChatMessage]) throws -> String, marking: Bool,
                         into context: Cache) throws -> (history: [LlamaChatMessage], prompt: String) {
        var (history, prompt) = (fitted, fittedPrompt)
        while true {
            do {
                try track.decode(prompt, into: context, marking: marking)
                return (history, prompt)
            } catch {
                track.reset()
                guard fitter.learn(from: error, promptBytes: prompt.utf8.count) else { throw error }
                do {
                    try Self.reset(context)
                } catch {
                    dropContext()
                    throw error
                }
                guard let shorter = try fitter.shortened(history, replyBudget: budget, render: render) else { throw error }
                (history, prompt) = shorter
            }
        }
    }
}

extension GGUFTurnCore {
    /// Loads the model off the main actor. `reuse` is read from the file's header when `nil`. With an `expertCache`,
    /// every context the core creates, now or later, gets its variables.
    static func load(url: URL, parameter: LlamaClient.Parameter, reuse: GGUFPromptReuse? = nil,
                     expertCache: ExpertCacheLoad? = nil,
                     makeContext: @escaping (URL, LlamaClient.Parameter) throws -> Cache) async throws -> GGUFTurnCore {
        let reuse = reuse ?? GGUFPromptReuse(metadata: try? GGUFChatMetadata.read(from: url))
        guard let expertCache else {
            return try GGUFTurnCore(windowSize: parameter.context, reuse: reuse) { try makeContext(url, parameter) }
        }
        return try expertCache.opening {
            try GGUFTurnCore(windowSize: parameter.context, reuse: reuse, expertCache: expertCache) {
                try expertCache.creatingContext { try makeContext(url, parameter) }
            }
        }
    }
}

extension GGUFTurnCore where Cache == LocalLLMClientLlama.Context {
    static func load(url: URL, parameter: LlamaClient.Parameter, reuse: GGUFPromptReuse? = nil,
                     expertCache: ExpertCacheLoad? = nil) async throws -> LlamaTurnCore {
        try await load(url: url, parameter: parameter, reuse: reuse, expertCache: expertCache) {
            try LocalLLMClientLlama.Context(url: $0, parameter: $1)
        }
    }
}

// MARK: - ContextPieces

/// A `Context`'s sampled pieces, and forced text decoded into it, recorded on `track` as they enter the KV cache.
struct ContextPieces<Cache: GGUFTurnCache>: PieceSource {
    let llama: Cache
    private(set) var track: GGUFResidentTrack
    /// Splits forced text at its special tokens, as the turn's prefill did (``GGUFTurnCore/Request/marksPrefill``).
    let marking: Bool
    private var generator: Cache.Pieces

    init(context: Cache, track: GGUFResidentTrack, marking: Bool) {
        llama = context
        self.track = track
        self.marking = marking
        generator = context.pieces()
    }

    /// The piece's token is queued at the cache's current position until the next call decodes it.
    mutating func next() async throws -> String? {
        guard let piece = try await generator.next() else { return nil }
        track.sampled(piece, at: llama.position)
        return piece
    }

    /// After a piece its sampled token is still queued in the batch: `flushing` decodes it first, or the forced text
    /// would be placed at the same position. A new generator then samples from the forced text's last logits.
    mutating func force(_ text: String, flushing: Bool) -> Bool {
        do {
            if flushing { try llama.decode() }
            try track.decode(text, into: llama, marking: marking)
        } catch {
            return false
        }
        generator = llama.pieces()
        return true
    }
}

// MARK: - ToolTurnClient

/// What ``ToolTurnEngine`` needs from a `LlamaClient`; tests use a scripted one.
protocol ToolTurnClient: AnyObject, Sendable {
    /// Reads `prompt` into an emptied KV cache, then streams the reply.
    func replyStream(to prompt: String) async throws -> AsyncThrowingStream<StreamingChunk, any Error>
    /// Decodes and drops the tokens a failed decode left queued; `false` when that fails too.
    func flushQueuedTokens() async -> Bool
}

extension LlamaClient: ToolTurnClient {
    func replyStream(to prompt: String) async throws -> AsyncThrowingStream<StreamingChunk, any Error> {
        try await responseStream(from: .plain(prompt))
    }

    /// The client keeps its `Context` private, so it is read by reflection; `false` too when a LocalLLMClient upgrade
    /// renamed it.
    func flushQueuedTokens() async -> Bool {
        guard let context = Mirror(reflecting: self).descendant("context") as? LocalLLMClientLlama.Context else {
            return false
        }
        return await Task.detached { (try? LlamaTurnCore.reset(context)) != nil }.value
    }
}

// MARK: - LlamaToolTurnEngine

typealias LlamaToolTurnEngine = ToolTurnEngine<LlamaClient>

/// The tool-calling turn for call formats ``ToolCallTagParser`` does not read (``LlamaPromptRenderer/asksForTaggedToolCalls``):
/// LocalLLMClient's parser on a `LlamaClient`, fed `.plain` prompts (which clear the KV cache) rendered with real roles.
/// Each reply that asks for tools is a round: ``ToolLoopDriver`` runs its calls, the round (the reply's calls and
/// their results) joins the conversation, and the whole conversation is prefilled again for the next reply, up to
/// ``ToolLoopOptions/maxToolRounds`` rounds.
///
/// `LlamaClient.responseStream` stops its prefill when the turn is cancelled, but decodes the reply in a task nobody
/// can cancel. A reply cut by `maxTokens`, `shouldStop` or cancellation returns at once, but the next turn waits until
/// that decode reaches end of generation or fills the window, so it never decodes on top of it.
@MainActor
final class ToolTurnEngine<TurnClient: ToolTurnClient>: GGUFTurnEngine {
    let renderer: LlamaPromptRenderer
    /// Loads the model again, for a client that can no longer decode.
    private let remakeClient: @Sendable () async throws -> TurnClient
    private var client: TurnClient?
    /// Whether ``remakeClient`` is running, with no client yet to say that a model is in memory.
    private var isReloading = false
    private var isRetired = false
    /// What every client is loaded with; it cannot change, since a `LlamaClient` keeps its context private.
    private let loadedSampling: SamplingSettings
    private var fitter: GGUFPromptFitter
    /// Reads the current stream to its end, so finishing means the client's decode has stopped.
    private var drain: Task<Void, Never>?
    private let activity = DecodeActivity()
    /// Messages the last turn's stream rendered, after normalisation and trimming; empty when it read no prompt.
    private(set) var lastHistory: [LlamaChatMessage] = []
    /// Clients replaced (a model reload) because the one before could not decode.
    private(set) var rebuildCount = 0
    private(set) var pieceDecodedAt: ContinuousClock.Instant?

    private enum Outcome {
        case finished([LLMToolCall])
        case cut
    }

    /// Text and pieces across every round of a turn, which share `maxTokens`; a reasoning budget adds nothing here.
    private struct Progress {
        let limit: Int
        var text = ""
        var produced = 0
        /// The visible text of the current round's reply.
        var roundText = ""
        /// Counts only: LocalLLMClient owns this decode, so no block can be closed for the model.
        var meter: ReasoningBudgetMeter
    }

    init(windowSize: Int, sampling: SamplingSettings, renderer: LlamaPromptRenderer, client: TurnClient,
         remakeClient: @escaping @Sendable () async throws -> TurnClient) {
        self.remakeClient = remakeClient
        self.renderer = renderer
        self.client = client
        loadedSampling = sampling
        fitter = GGUFPromptFitter(windowSize: windowSize)
    }

    var isIdle: Bool {
        guard !activity.isRunning, !isReloading else { return false }
        return client == nil || isKnownUniquelyReferenced(&client)
    }

    var modelResources: AnyObject? { client ?? (isReloading ? self : nil) }

    func retire() { isRetired = true }

    func respond(
        to messages: [LlamaChatMessage],
        sampling: SamplingSettings,
        maxTokens: Int,
        reasoning: ReasoningPlan,
        toolLoop: ToolLoopContext,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> GGUFTurnReply {
        lastHistory = []
        guard sampling == loadedSampling else {
            throw LLMError.unsupportedOperation(reason: "this tool engine keeps the sampling it was loaded with")
        }
        try await waitForDrain()
        try Task.checkCancellation()
        pieceDecodedAt = nil

        let renderer = self.renderer.applying(reasoning)
        var progress = Progress(limit: maxTokens,
                                meter: ReasoningBudgetMeter(openedTag: reasoning.openedTag, budget: nil))
        var history = LlamaChatNormalizer.normalize(messages)
        var sent: (history: [LlamaChatMessage], prompt: String) = (history, "")
        var replies = 0
        let limit = max(0, toolLoop.options.maxToolRounds)
        var rounds = 0
        let driver = ToolLoopDriver(tools: renderer.tools, context: toolLoop)
        let summary = try await driver.run(
            reply: {
                if replies > 0 {
                    try await waitForDrain()
                    try Task.checkCancellation()
                }
                replies += 1
                progress.roundText = ""
                let streamed = try await stream(history, renderer: renderer, toolRoundsRemain: rounds < limit,
                                                progress: &progress, shouldStop: shouldStop, onPiece: onPiece)
                history = streamed.history
                sent = (streamed.history, streamed.prompt)
                guard case .finished(let calls) = streamed.outcome else { return nil }
                return calls
            },
            record: { calls, results in
                rounds += 1
                history += Self.roundMessages(text: progress.roundText, calls: calls, results: results)
            }
        )
        return GGUFTurnReply(text: progress.text, prompt: sent.prompt, history: sent.history, tools: summary,
                             reasoning: progress.meter.turn(renderedWithoutThinking: reasoning.rendersWithoutThinking))
    }

    /// One round as the conversation records it: the reply with its calls, then one tool turn per result.
    static func roundMessages(text: String, calls: [LLMToolCall], results: [ToolCallResult]) -> [LlamaChatMessage] {
        // The parser leaves the newlines between calls as text; kept, they would precede the calls in the prompt.
        let visible = LlamaChatNormalizer.isBlank(text) ? "" : text
        return [.assistant(visible, toolCalls: calls)] + results.map { .tool($0.output) }
    }

    /// One `responseStream`, trimmed to the window. Returns the history it sent, after any trimming, and the prompt
    /// that rendered; trimming drops whole exchanges before the newest user turn, never the rounds after it.
    private func stream(
        _ messages: [LlamaChatMessage],
        renderer: LlamaPromptRenderer,
        toolRoundsRemain: Bool,
        progress: inout Progress,
        shouldStop: ((Int) -> Bool)?,
        onPiece: (String) -> Void
    ) async throws -> (outcome: Outcome, history: [LlamaChatMessage], prompt: String) {
        let render = { (messages: [LlamaChatMessage]) throws -> String in
            try renderer.render(messages, toolRoundsRemain: toolRoundsRemain)
        }
        var (history, prompt) = try fitter.fitted(messages, replyBudget: progress.limit, render: render)
        let chunks: AsyncThrowingStream<StreamingChunk, any Error>
        var isNew = false
        while true {
            isNew = isNew || client == nil
            let client = try await liveClient()
            do {
                chunks = try await client.replyStream(to: prompt)
                break
            } catch where LlamaDecodeFailure.callsForRebuild(error, isNew: isNew) {
                self.client = nil
            } catch {
                await discardQueuedTokens(of: client)
                if LlamaDecodeFailure.isStop(error) { throw LlamaDecodeFailure.normalized(error) }
                guard fitter.learn(from: error, promptBytes: prompt.utf8.count),
                      let shorter = try fitter.shortened(history, replyBudget: progress.limit,
                                                         render: render) else { throw error }
                (history, prompt) = shorter
            }
        }
        lastHistory = history

        let (relay, sink) = AsyncThrowingStream<(chunk: StreamingChunk, at: ContinuousClock.Instant), any Error>
            .makeStream()
        let activity = self.activity
        activity.begin()
        drain = Task.detached(priority: Task.currentPriority) {
            do {
                for try await chunk in chunks { sink.yield((chunk, .now)) }
                sink.finish()
            } catch {
                sink.finish(throwing: error)
            }
            activity.end()
        }

        var calls: [LLMToolCall] = []
        do {
            for try await (chunk, instant) in relay {
                switch chunk {
                case .text(let piece):
                    pieceDecodedAt = instant
                    progress.text += piece
                    progress.roundText += piece
                    progress.produced += 1
                    _ = progress.meter.record(piece)
                    onPiece(piece)
                    if progress.produced >= progress.limit || shouldStop?(progress.produced) == true {
                        return (.cut, history, prompt)
                    }
                case .toolCall(let call):
                    calls.append(call)
                }
            }
        } catch {
            // A decode that failed mid-reply can leave its token queued, like a failed prefill.
            if let client { await discardQueuedTokens(of: client) }
            throw error
        }
        return (Task.isCancelled ? .cut : .finished(calls), history, prompt)
    }

    private func waitForDrain() async throws {
        guard let drain else { return }
        try await GGUFTurnEngines.finish(of: drain)
        if self.drain == drain { self.drain = nil }
    }

    private func liveClient() async throws -> TurnClient {
        if let client { return client }
        guard !isRetired else { throw TonamoxError.modelNotLoaded }
        isReloading = true
        defer { isReloading = false }
        let fresh = try await remakeClient()
        rebuildCount += 1
        client = fresh
        return fresh
    }

    /// A failed decode leaves its tokens queued in the client's batch; a client that cannot flush them is replaced.
    private func discardQueuedTokens(of failed: TurnClient) async {
        if await !failed.flushQueuedTokens() { client = nil }
    }
}

extension ToolTurnEngine where TurnClient == LlamaClient {
    convenience init(url: URL, parameter: LlamaClient.Parameter, renderer: LlamaPromptRenderer, client: LlamaClient) {
        let tools = renderer.tools
        let sampling = SamplingSettings(temperature: parameter.temperature, topP: parameter.topP)
        self.init(windowSize: parameter.context, sampling: sampling, renderer: renderer, client: client) {
            try await Self.makeClient(url: url, parameter: parameter, tools: tools)
        }
    }

    nonisolated static func makeClient(url: URL, parameter: LlamaClient.Parameter,
                                       tools: [AnyLLMTool]) async throws -> LlamaClient {
        try await LocalLLMClient.llama(url: url, parameter: parameter, tools: tools.map(\.underlyingTool))
    }
}
