// MLX decode loop — compiled in only when the MLX products (mlx-swift-lm) are linked.
#if canImport(MLXLLM)
import Foundation
import MLX
import MLXLMCommon

// MARK: - Request and outcome

/// What one MLX reply may do.
struct MLXDecodeRequest: Sendable {
    /// Pieces the reply may produce, its stop token not counted and a forced close counted as one.
    let maxPieces: Int
    /// With tools, calls are parsed out of the reply in the model's format and only the text around them streams.
    let toolSpecs: [[String: any Sendable]]?
    /// Visible text of the turn's earlier rounds; `onToken` receives it followed by this reply's.
    let earlierText: String
    /// Whether the prompt may reuse the backend's prompt cache and leave its own behind.
    let reusesCache: Bool
    var reasoning = ReasoningPlan.automatic
    /// Answer pieces allowed after the reasoning; `nil` leaves only ``maxPieces``.
    var answerTokens: Int? = nil
    /// Reasoning pieces earlier replies of the turn used against the budget.
    var reasoningSpent = 0
}

/// One reply, with counts and timings for ``GenerationStats``.
struct MLXDecodeOutcome: Sendable {
    /// Everything decoded, or without tools' calls only the text around them; a forced close shows its tag only.
    let text: String
    let calls: [ToolCall]
    /// Sampled tokens; forced ones are prefill, not decode.
    let generatedTokens: Int
    /// Pieces against ``MLXDecodeRequest/maxPieces``.
    let pieces: Int
    /// The reply reached a stop token; `false` when the limit, the reasoning meter or a cancellation cut it.
    let finished: Bool
    /// The whole prompt, reused tokens included.
    let promptTokens: Int
    let reusedTokens: Int
    let promptTime: TimeInterval
    let timeToFirstToken: TimeInterval
    let decodeTime: TimeInterval
    let overflow: ContextWindowOverflow?
    var intervals = InterTokenIntervals()
    var turn = ReasoningTurn(renderedWithoutThinking: false, budget: nil, reasoningTokens: 0, answerTokens: 0,
                             wasCut: false)

    /// One turn's stats from its replies: counts and prefill and decode times summed, the prompt and cache reuse of
    /// the last reply, time to first token of the first.
    static func stats(of replies: [MLXDecodeOutcome]) -> GenerationStats? {
        guard let first = replies.first, let last = replies.last else { return nil }
        let intervals = replies.reduce(into: InterTokenIntervals()) { $0.append(contentsOf: $1.intervals) }
        return GenerationStats(
            backend: .mlx,
            source: .runtime,
            promptTokens: last.promptTokens,
            generatedTokens: replies.reduce(0) { $0 + $1.generatedTokens },
            promptTime: replies.reduce(0) { $0 + $1.promptTime },
            timeToFirstToken: first.timeToFirstToken,
            decodeTime: replies.reduce(0) { $0 + $1.decodeTime },
            cachedPromptTokens: last.reusedTokens,
            decodeIntervals: intervals.stats)
    }
}

// MARK: - MLXDecodeLoop

/// Samples one reply token by token on a cache it owns, so it knows exactly which tokens the cache holds afterwards.
enum MLXDecodeLoop {
    /// Runs inside `ModelContainer.perform`. `started` is when the request began, before the prompt was rendered.
    static func run(
        _ input: LMInput,
        request: MLXDecodeRequest,
        context: ModelContext,
        parameters: GenerateParameters,
        promptCache: MLXPromptCache,
        started: ContinuousClock.Instant,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> MLXDecodeOutcome {
        let prompt = input.text.tokens.asArray(Int.self)
        let reuses = request.reusesCache && reusable(input, parameters: parameters)
        let fresh = { context.model.newCache(parameters: parameters) }
        let lease = reuses
            ? promptCache.lease(for: prompt, window: parameters.maxKVSize, fresh: fresh)
            : MLXPromptCache.Lease(cache: fresh(), reused: 0)
        let feed = lease.reused > 0 ? suffix(of: prompt, from: lease.reused) : input

        let prefillStart = ContinuousClock.now
        let stream = try MLXIteratorStream(input: feed, model: context.model, cache: lease.cache,
                                           parameters: parameters)
        let codec = context.tokenizer
        let earlier = request.earlierText
        var source = MLXTokenPieces(
            stream: stream, stops: stopTokens(context),
            reply: MLXReplyText(context: context, toolSpecs: request.toolSpecs),
            encode: { codec.encode(text: $0, addSpecialTokens: false) },
            deliver: { visible in deliver(earlier + visible, to: onToken) })
        let decoded = try await decode(&source, request: request)
        let calls = source.finishReply()
        // TokenIterator keeps one step evaluating ahead; let it finish before the cache is stored or freed.
        Stream().synchronize()
        if reuses && source.cacheIsExact { promptCache.keep(lease.cache, holding: prompt + source.fed) }

        let overflow = parameters.maxKVSize.flatMap {
            ContextWindowOverflow.detect(promptTokens: prompt.count,
                                         generatedTokens: source.reply.generated + source.forcedTokens,
                                         windowSize: $0)
        }.flatMap { candidate in
            cacheHonorsWindow(context.model, parameters) ? candidate : nil
        }
        return MLXDecodeOutcome(
            text: source.reply.visible,
            calls: calls,
            generatedTokens: source.reply.generated,
            pieces: source.pieces,
            finished: source.reachedStop,
            promptTokens: prompt.count,
            reusedTokens: lease.reused,
            promptTime: source.clock.prefill(since: prefillStart),
            timeToFirstToken: source.clock.timeToFirstToken(since: started),
            decodeTime: source.clock.decode,
            overflow: overflow,
            intervals: source.clock.intervals,
            turn: decoded.turn)
    }

    /// The reply under the request's reasoning plan and limits.
    static func decode<Stream: MLXTokenStream>(_ source: inout MLXTokenPieces<Stream>,
                                               request: MLXDecodeRequest) async throws -> BudgetedDecode.Outcome {
        try await BudgetedDecode.runDecoded(&source, plan: request.reasoning, maxTokens: request.maxPieces,
                                            answerTokens: request.answerTokens, spent: request.reasoningSpent) { _ in }
    }

    /// Tokens alone carry the prompt, and no logit processor needs to see the whole of it.
    private static func reusable(_ input: LMInput, parameters: GenerateParameters) -> Bool {
        input.image == nil && input.video == nil
            && parameters.repetitionPenalty == nil && parameters.presencePenalty == nil
            && parameters.frequencyPenalty == nil
    }

    private static func suffix(of prompt: [Int], from start: Int) -> LMInput {
        LMInput(tokens: MLXArray(Array(prompt[start...])))
    }

    /// The stop set mlx-swift-lm's own loops use.
    private static func stopTokens(_ context: ModelContext) -> Set<Int> {
        let extra = context.configuration.extraEOSTokens.compactMap { context.tokenizer.convertTokenToId($0) }
        let single = [context.tokenizer.eosTokenId, context.tokenizer.unknownTokenId].compactMap { $0 }
        return context.configuration.eosTokenIds.union(extra).union(single)
    }

    private static func deliver(_ text: String, to onToken: @escaping @MainActor (String) -> Void) {
        Task { @MainActor in onToken(text) }
    }

    /// Several architectures (Qwen3.5 text, Gemma 3/4, LFM2…) build their own caches and ignore `maxKVSize`, so
    /// nothing was dropped there. Comparing the caches built with and without it tells them apart.
    static func cacheHonorsWindow(_ model: any LanguageModel, _ parameters: GenerateParameters) -> Bool {
        var unbounded = parameters
        unbounded.maxKVSize = nil
        return model.newCache(parameters: parameters).map(\.maxSize)
            != model.newCache(parameters: unbounded).map(\.maxSize)
    }
}

// MARK: - MLXTokenStream

/// Token ids out of a model, which can also be fed ids as if it had sampled them.
protocol MLXTokenStream {
    /// The next sampled token, already in the cache when it is returned; `nil` at the iterator's own limit.
    mutating func next() -> Int?
    /// Puts `ids` into the cache after the last returned token and samples on from them.
    mutating func feed(_ ids: [Int]) throws
}

/// mlx-swift-lm's `TokenIterator`. In 3.31.3 `next()` steps the model on the token it returns before returning it,
/// so the cache already holds it and only a sampled, unfed lookahead is dropped when ids are fed.
struct MLXIteratorStream: MLXTokenStream {
    private var iterator: TokenIterator
    private let model: any LanguageModel
    private let cache: [KVCache]
    private let parameters: GenerateParameters

    init(input: LMInput, model: any LanguageModel, cache: [KVCache], parameters: GenerateParameters) throws {
        iterator = try TokenIterator(input: input, model: model, cache: cache, parameters: parameters)
        self.model = model
        self.cache = cache
        self.parameters = parameters
    }

    mutating func next() -> Int? {
        iterator.next()
    }

    mutating func feed(_ ids: [Int]) throws {
        iterator = try TokenIterator(input: LMInput(tokens: MLXArray(ids)), model: model, cache: cache,
                                     parameters: parameters)
    }
}

// MARK: - MLXTokenPieces

/// A reply's tokens as ``BudgetedDecode`` pieces: each sampled token gives the text it adds (`""` while it holds part
/// of a character), and forced text is encoded and fed on the same cache. `fed` lists every token the cache took
/// after the prompt, in order, so the prompt cache stays exact after a forced close.
struct MLXTokenPieces<Stream: MLXTokenStream>: PieceSource {
    private var stream: Stream
    private let stops: Set<Int>
    private let encode: (String) -> [Int]
    /// Receives the reply's visible text whenever it changes.
    private let deliver: (String) -> Void
    private(set) var reply: MLXReplyText
    private(set) var fed: [Int] = []
    private(set) var clock = MLXTokenClock()
    private(set) var pieces = 0
    private(set) var forcedTokens = 0
    private(set) var reachedStop = false
    /// `false` once a feed failed part way, when the cache may hold tokens `fed` does not list.
    private(set) var cacheIsExact = true

    init(stream: Stream, stops: Set<Int>, reply: MLXReplyText, encode: @escaping (String) -> [Int],
         deliver: @escaping (String) -> Void) {
        self.stream = stream
        self.stops = stops
        self.reply = reply
        self.encode = encode
        self.deliver = deliver
    }

    mutating func next() async throws -> String? {
        guard !reachedStop, let token = stream.next() else { return nil }
        clock.step()
        fed.append(token)
        if stops.contains(token) {
            reachedStop = true
            return nil
        }
        clock.token()
        pieces += 1
        let appended = reply.append(token)
        if appended.changed { deliver(reply.visible) }
        return appended.piece
    }

    /// The calls parsed from the reply; call once, after the decode.
    mutating func finishReply() -> [ToolCall] {
        reply.finish()
    }

    /// `flushing` is not needed: the last returned token is already in the cache (``MLXIteratorStream``).
    mutating func force(_ text: String, flushing: Bool) -> Bool {
        let ids = encode(text)
        guard !ids.isEmpty else { return false }
        do {
            try stream.feed(ids)
        } catch {
            cacheIsExact = false
            return false
        }
        fed += ids
        forcedTokens += ids.count
        pieces += 1
        reply.force(visible: ReasoningBudgetMeter.visible(ofForced: text))
        deliver(reply.visible)
        return true
    }
}

// MARK: - MLXReplyText

/// The reply's text as it streams: every sampled token decoded, or, with tools, the text around the calls the model's
/// format parser takes out. A forced close joins the text as shown and starts a new segment, so its tokens never reach
/// the parser.
struct MLXReplyText {
    private let decode: ([Int]) -> String
    private let toolCallFormat: ToolCallFormat
    private let toolSpecs: [[String: any Sendable]]?
    private var parser: ToolCallProcessor?
    /// Text the parser holds back as a possible call start; a forced close shows it as reasoning.
    private var held = ""
    private var pieceText: MLXPieceDecoder
    /// Sampled tokens since the last forced close.
    private var segment: [Int] = []
    /// Text before the segment; with tools, everything shown so far.
    private var committed = ""
    private(set) var generated = 0

    var visible: String {
        parser == nil ? committed + decode(segment) : committed
    }

    init(decode: @escaping ([Int]) -> String, toolCallFormat: ToolCallFormat?, toolSpecs: [[String: any Sendable]]?) {
        self.decode = decode
        self.toolCallFormat = toolCallFormat ?? .json
        self.toolSpecs = toolSpecs
        pieceText = MLXPieceDecoder(decode: decode)
        parser = toolSpecs.map { ToolCallProcessor(format: toolCallFormat ?? .json, tools: $0) }
    }

    init(context: ModelContext, toolSpecs: [[String: any Sendable]]?) {
        let codec = context.tokenizer
        self.init(decode: { codec.decode(tokenIds: $0) }, toolCallFormat: context.configuration.toolCallFormat,
                  toolSpecs: toolSpecs)
    }

    /// The token's piece, and whether the visible text changed.
    mutating func append(_ token: Int) -> (piece: String, changed: Bool) {
        generated += 1
        segment.append(token)
        let piece = pieceText.piece(after: token)
        guard let parser, !piece.isEmpty else { return (piece, parser == nil) }
        let calls = parser.toolCalls.count
        let pending = held + piece
        guard let text = parser.processChunk(piece), !text.isEmpty else {
            held = parser.toolCalls.count == calls ? pending : ""
            return (piece, false)
        }
        held = parser.toolCalls.count == calls && pending.hasPrefix(text) ? String(pending.dropFirst(text.count)) : ""
        committed += text
        return (piece, true)
    }

    mutating func force(visible text: String) {
        if let parser {
            // Held text is reasoning; a call collected inside the block must not swallow the answer.
            let fresh = ToolCallProcessor(format: toolCallFormat, tools: toolSpecs)
            fresh.toolCalls = parser.toolCalls
            self.parser = fresh
            committed += held
            held = ""
        }
        committed = visible + text
        segment = []
        pieceText = MLXPieceDecoder(decode: decode)
    }

    /// The calls parsed from the whole reply, in the order the model wrote them.
    mutating func finish() -> [ToolCall] {
        guard let parser else { return [] }
        parser.processEOS()
        return parser.toolCalls
    }
}

// MARK: - MLXPieceDecoder

/// The text each token adds, as mlx-swift-lm's `NaiveStreamingDetokenizer` finds it, with `""` instead of `nil`
/// while the token ends inside a character.
struct MLXPieceDecoder {
    private let decode: ([Int]) -> String
    private var tokens: [Int] = []
    private var shown = ""

    init(decode: @escaping ([Int]) -> String) {
        self.decode = decode
    }

    mutating func piece(after token: Int) -> String {
        tokens.append(token)
        let text = decode(tokens)
        let new = String(text.dropFirst(shown.count))
        if new.last == "\u{fffd}" { return "" }
        if new.hasSuffix("\n") {
            // A segment ends at a newline, so decoding stays short; the last token keeps the next one's spacing.
            tokens = [token]
            shown = decode(tokens)
        } else {
            shown = text
        }
        return new
    }
}

// MARK: - MLXTokenClock

/// Timings of one reply, matching the callback-based timing it replaces.
struct MLXTokenClock {
    private var firstStep: ContinuousClock.Instant?
    private var firstToken: ContinuousClock.Instant?
    private var lastToken: ContinuousClock.Instant?
    private(set) var intervals = InterTokenIntervals()

    /// A token came out of the iterator, stop tokens included.
    mutating func step() {
        if firstStep == nil { firstStep = ContinuousClock.now }
    }

    /// A token joined the reply.
    mutating func token() {
        let now = ContinuousClock.now
        if firstToken == nil { firstToken = now }
        lastToken = now
        intervals.record(now)
    }

    /// Prefill: from the start of prompt processing to the first token out.
    func prefill(since start: ContinuousClock.Instant) -> TimeInterval {
        GenerationStats.seconds((firstStep ?? ContinuousClock.now) - start)
    }

    func timeToFirstToken(since start: ContinuousClock.Instant) -> TimeInterval {
        GenerationStats.seconds((firstToken ?? firstStep ?? ContinuousClock.now) - start)
    }

    var decode: TimeInterval {
        firstToken.flatMap { first in lastToken.map { GenerationStats.seconds($0 - first) } } ?? 0
    }
}
#endif
