import XCTest
@testable import TonamoxCore

/// ``GGUFTurnCore`` on a scripted KV cache: which prefills are split and marked, where sampled special tokens are
/// marked, and that the track follows the cache across turns, resets and overflow retries.
final class GGUFTurnCoreTests: XCTestCase {

    private typealias Core = GGUFTurnCore<ScriptedTurnCache>

    private static let chatML = GGUFPromptReuse(
        boundaries: ["<|im_start|>", "<|im_end|>", "<|endoftext|>", "<think>", "</think>"])
    private static let renderer = LlamaPromptRenderer(template: """
    {% for message in messages %}{{ '<|im_start|>' + message['role'] + '\\n' + message['content'] + '<|im_end|>' + '\\n' }}\
    {% endfor %}{% if add_generation_prompt %}{{ '<|im_start|>assistant\\n' }}{% endif %}
    """)
    private static let generationPrompt = "<|im_start|>assistant\n"

    /// Tokens are the special tokens and single characters, split as llama.cpp splits; a sampled piece is one token.
    /// Like the fork's `Context`, a sampled token waits in the batch until the next decode, and `position` counts
    /// only decoded tokens.
    final class ScriptedTurnCache: GGUFTurnCache {
        let reuse: GGUFPromptReuse
        let window: Int
        private(set) var tokens: [String] = []
        private(set) var queued: [String] = []
        /// Each text decode, in order.
        private(set) var textDecodes: [String] = []
        /// Pieces the next replies sample, in order; the generator ends when it runs out.
        var script: [String] = []
        /// As a memory with recurrent state answers, or a sliding window past the cut.
        var refusesRemoval = false
        private(set) var removals = 0

        init(reuse: GGUFPromptReuse, window: Int) {
            self.reuse = reuse
            self.window = window
        }

        var position: Int32 { Int32(tokens.count) }

        func removeCache(from start: Int32) -> Bool {
            removals += 1
            guard !refusesRemoval, start >= 0, start <= position else { return false }
            tokens.removeSubrange(Int(start)...)
            queued.removeAll()
            return true
        }

        func decode(text: String) throws {
            textDecodes.append(text)
            let new = queued + Self.tokenize(text, reuse: reuse)
            queued.removeAll()
            let needed = tokens.count + new.count
            guard needed <= window else {
                // Earlier chunks stay decoded, as in the fork.
                tokens += new.prefix(window - tokens.count)
                throw LLMError.failedToDecode(reason: "context size exceeded[\(window) < \(needed)]")
            }
            tokens += new
        }

        func clear() { tokens.removeAll() }

        @discardableResult func decode() throws -> Int32 {
            let count = Int32(queued.count)
            tokens += queued
            queued.removeAll()
            return count
        }

        func pieces() -> ScriptedPieces { ScriptedPieces(owner: self) }

        /// Samples the script's next piece and queues its token.
        func sampleNext() -> String? {
            guard !script.isEmpty else { return nil }
            let piece = script.removeFirst()
            queued.append(piece)
            return piece
        }

        static func tokenize(_ text: String, reuse: GGUFPromptReuse) -> [String] {
            let bytes = Array(text.utf8)
            var tokens: [String] = []
            var from = 0
            for start in reuse.boundaryStarts(in: text) {
                tokens += characters(bytes[from..<start])
                let special = reuse.boundaries.filter { bytes[start...].starts(with: $0.utf8) }
                    .max { $0.utf8.count < $1.utf8.count } ?? ""
                tokens.append(special)
                from = start + special.utf8.count
            }
            return tokens + characters(bytes[from...])
        }

        private static func characters(_ bytes: ArraySlice<UInt8>) -> [String] {
            String(decoding: bytes, as: UTF8.self).map(String.init)
        }
    }

    /// The fork's generator: decode what is queued, sample, queue the new token.
    struct ScriptedPieces: AsyncIteratorProtocol {
        let owner: ScriptedTurnCache

        mutating func next() async throws -> String? {
            try owner.decode()
            return owner.sampleNext()
        }
    }

    private struct Ran {
        let prefill: Core.Prefill
        let completed: Bool
        let raw: String

        /// What the engine records as the KV cache's text after a reply that ended by itself.
        var resident: String { prefill.prompt + raw }
    }

    private static func run(_ messages: [LlamaChatMessage], on core: Core, cache: ScriptedTurnCache,
                            resident: String?, reply: [String], maxTokens: Int = 64,
                            reasoning: ReasoningPlan = .automatic) async throws -> Ran {
        cache.script = reply
        let request = Core.Request(messages: messages, maxTokens: maxTokens, renderer: renderer, resident: resident,
                                   reasoning: reasoning)
        let (events, sink) = AsyncThrowingStream<Core.Event, any Error>.makeStream()
        await core.run(request, into: sink)
        var prefill: Core.Prefill?
        var completed = false
        var raw = ""
        for try await event in events {
            switch event {
            case .prefilled(let report): prefill = report
            case .piece(_, let decoded, _): raw += decoded
            case .completed: completed = true
            case .reasoning: break
            }
        }
        return Ran(prefill: try XCTUnwrap(prefill), completed: completed, raw: raw)
    }

    private static func makeCore(window: Int = 4096, tail: GGUFCacheTail = .removable) throws
        -> (Core, ScriptedTurnCache) {
        let reuse = GGUFPromptReuse(boundaries: chatML.boundaries, tail: tail)
        let cache = ScriptedTurnCache(reuse: reuse, window: window)
        cache.refusesRemoval = tail == .fixed
        let core = try Core(windowSize: window, reuse: reuse) { cache }
        return (core, cache)
    }

    private static func fresh(_ text: String) -> [String] { ScriptedTurnCache.tokenize(text, reuse: chatML) }

    private static let firstTurn: [LlamaChatMessage] = [.system("Be brief."), .user("Hi there")]

    // MARK: - Prefill without a resident

    func testATurnWithoutAResidentPrefillsItsPromptInOneDecode() async throws {
        let (core, cache) = try Self.makeCore()
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hel", "lo"])

        XCTAssertEqual(cache.textDecodes, [first.prefill.prompt], "a split prompt would batch unlike llama.cpp's")
        XCTAssertEqual(first.prefill.reused, 0)
        XCTAssertTrue(first.completed)

        // The unsplit prefill still advanced the track, so the next turn extends the cache.
        let next = Self.firstTurn + [.assistant(first.raw), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: ["Ok"])
        XCTAssertEqual(second.prefill.reused, first.resident.utf8.count)
        XCTAssertGreaterThan(cache.textDecodes.count, 2, "a resumed suffix is split at its special tokens")
        XCTAssertEqual(cache.tokens, Self.fresh(first.prefill.prompt) + ["Hel", "lo"]
                       + Self.fresh(String(decoding: second.prefill.prompt.utf8.dropFirst(first.resident.utf8.count),
                                           as: UTF8.self)) + ["Ok"])
    }

    // MARK: - Sampled marks

    func testAnEditAfterASampledCloseTagCutsAtThatTagsKVPosition() async throws {
        let (core, cache) = try Self.makeCore()
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil,
                                       reply: ["<think>", "ok", "</think>", "Hi"])
        XCTAssertTrue(first.completed)

        // The history keeps the reasoning but edits the answer after it.
        let edited = Self.firstTurn + [.assistant("<think>ok</think>Hello"), .user("And?")]
        let second = try await Self.run(edited, on: core, cache: cache, resident: first.resident, reply: [])
        let cut = (first.prefill.prompt + "<think>ok").utf8.count
        XCTAssertEqual(second.prefill.reused, cut, "kept up to the sampled </think>")
        let rest = String(decoding: second.prefill.prompt.utf8.dropFirst(cut), as: UTF8.self)
        XCTAssertTrue(rest.hasPrefix("</think>Hello"))
        XCTAssertEqual(cache.tokens, Self.fresh(first.prefill.prompt) + ["<think>", "ok"] + Self.fresh(rest),
                       "the sampled </think> was dropped with the old answer")
    }

    func testForcedTextFollowsThePrefillsMarking() throws {
        let unmarked = ScriptedTurnCache(reuse: Self.chatML, window: 4096)
        var plain = ContextPieces(context: unmarked, track: GGUFResidentTrack(reuse: Self.chatML), marking: false)
        XCTAssertTrue(plain.force("done</think>\n\n", flushing: false))
        XCTAssertEqual(unmarked.textDecodes, ["done</think>\n\n"])

        let marked = ScriptedTurnCache(reuse: Self.chatML, window: 4096)
        var split = ContextPieces(context: marked, track: GGUFResidentTrack(reuse: Self.chatML), marking: true)
        XCTAssertTrue(split.force("done</think>\n\n", flushing: false))
        XCTAssertEqual(marked.textDecodes, ["done", "</think>\n\n"])
        XCTAssertEqual(split.track.layout.marks, [.init(byte: 4, position: 4)])
    }

    // MARK: - Track resets

    func testAFullPrefillWithoutAResidentForgetsTheTurnBefore() async throws {
        let (core, cache) = try Self.makeCore()
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
        XCTAssertTrue(first.completed)

        // As after a cut reply: no resident, so a full prefill after an empty cache.
        let other: [LlamaChatMessage] = [.system("Be long."), .user("Tell me")]
        let second = try await Self.run(other, on: core, cache: cache, resident: nil, reply: ["Sure"])
        XCTAssertEqual(second.prefill.reused, 0)
        XCTAssertEqual(cache.tokens, Self.fresh(second.prefill.prompt) + ["Sure"])

        let third = try await Self.run(other + [.assistant(second.raw), .user("More")], on: core, cache: cache,
                                       resident: second.resident, reply: [])
        XCTAssertEqual(third.prefill.reused, second.resident.utf8.count, "the track followed the new prefill only")
    }

    func testAPrefillRetriedAfterAnOverflowMarksOnlyTheRetriedPrompt() async throws {
        let (core, cache) = try Self.makeCore(window: 100)
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
        let long: [LlamaChatMessage] = [
            .system("Be brief."),
            .user("Tell me about bees, please."), .assistant("Bees make honey in hives."),
            .user("And wasps, what do they do?"), .assistant("Wasps hunt other insects."),
            .user("Which one stings more often?"),
        ]
        // A resident the prompt cannot resume from makes a marked full prefill, which overflows and is retried.
        let second = try await Self.run(long, on: core, cache: cache, resident: first.resident + "?", reply: ["Ok"],
                                        maxTokens: 4)
        XCTAssertEqual(second.prefill.history, [long[0], long[5]], "the retry dropped the oldest exchanges")
        XCTAssertTrue(second.completed)

        // Regenerating keeps the retried prompt up to its generation prompt.
        let third = try await Self.run(long, on: core, cache: cache, resident: second.resident, reply: [], maxTokens: 4)
        XCTAssertEqual(third.prefill.prompt, second.prefill.prompt)
        XCTAssertEqual(third.prefill.reused,
                       second.prefill.prompt.utf8.count - Self.generationPrompt.utf8.count)
        XCTAssertEqual(cache.tokens, Self.fresh(third.prefill.prompt))
    }

    // MARK: - Memory that cannot be cut

    private static let edited: [LlamaChatMessage] = [.system("Be brief."), .user("Hi here")]

    /// `text` split before each of its special tokens, as a marked prefill of at most eight decodes it.
    private static func segments(_ text: String) -> [String] {
        let bytes = Array(text.utf8)
        let starts = chatML.boundaryStarts(in: text)
        return zip(starts, starts.dropFirst() + [bytes.count]).map { String(decoding: bytes[$0..<$1], as: UTF8.self) }
    }

    /// The text decodes of the turns run since `earlier`.
    private static func decodes(of cache: ScriptedTurnCache, after earlier: Int) -> [String] {
        Array(cache.textDecodes.dropFirst(earlier))
    }

    func testRecurrentStateTakesTheSecondMessageInOneDecodeLikeTheFirst() async throws {
        let (core, cache) = try Self.makeCore(tail: .fixed)
        // The reply samples a special token, which a memory that can be cut would mark.
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil,
                                       reply: ["<think>", "ok", "</think>", "Hi"])
        XCTAssertEqual(cache.textDecodes, [first.prefill.prompt])

        // The template dropped the reasoning, so the prompt does not extend the cache.
        let next = Self.firstTurn + [.assistant("Hi"), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: ["Ok"])
        XCTAssertEqual(Self.decodes(of: cache, after: 1), [second.prefill.prompt])
        XCTAssertEqual(second.prefill.reused, 0)
        XCTAssertEqual(cache.removals, 0, "a removal that always fails is not tried")
        XCTAssertEqual(cache.tokens, Self.fresh(second.prefill.prompt) + ["Ok"])
    }

    func testRecurrentStateNeverTriesToCutAtASampledSpecialToken() async throws {
        let (core, cache) = try Self.makeCore(tail: .fixed)
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil,
                                       reply: ["<think>", "ok", "</think>", "Hi"])
        // The prompt repeats the sampled special tokens and differs only after them.
        let next = Self.firstTurn + [.assistant("<think>ok</think>Bye"), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: [])
        XCTAssertTrue(second.prefill.prompt.contains("<think>ok</think>Bye"))
        XCTAssertEqual(cache.removals, 0)
        XCTAssertEqual(second.prefill.reused, 0)
        XCTAssertEqual(Self.decodes(of: cache, after: 1), [second.prefill.prompt])
    }

    func testRecurrentStateKeepsAnExactContinuationAndDecodesTheRestInOnePiece() async throws {
        let (core, cache) = try Self.makeCore(tail: .fixed)
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hel", "lo"])
        let next = Self.firstTurn + [.assistant(first.raw), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: ["Ok"])

        XCTAssertEqual(second.prefill.reused, first.resident.utf8.count)
        XCTAssertEqual(Self.decodes(of: cache, after: 1), [second.prefill.decoded])

        let third = try await Self.run(next + [.assistant(second.raw), .user("More")], on: core, cache: cache,
                                       resident: second.resident, reply: [])
        XCTAssertEqual(third.prefill.reused, second.resident.utf8.count)
        XCTAssertEqual(Self.decodes(of: cache, after: 2), [third.prefill.decoded])
    }

    func testRecurrentStateTakesAForcedReasoningCloseInOneDecode() async throws {
        let reasoning = ReasoningPlan(rendersWithoutThinking: false, budget: 2, openedTag: "<think>")
        for tail in [GGUFCacheTail.fixed, .removable] {
            let (core, cache) = try Self.makeCore(tail: tail)
            let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
            let next = Self.firstTurn + [.assistant(first.raw), .user("Again")]
            let second = try await Self.run(next, on: core, cache: cache, resident: first.resident,
                                            reply: ["a", "b", "Ok"], reasoning: reasoning)
            let prefills = tail == .fixed ? 2 : 1 + Self.segments(second.prefill.decoded).count
            let forced = Self.decodes(of: cache, after: prefills)
            XCTAssertTrue(forced.joined().contains("</think>"), "\(tail)")
            XCTAssertEqual(forced.count, tail == .fixed ? 1 : 2, "\(tail): \(forced)")
        }
    }

    func testAMemoryThatCanBeCutStillSplitsEveryPromptButTheFirst() async throws {
        let (core, cache) = try Self.makeCore()
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
        let next = Self.firstTurn + [.assistant(first.raw), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: ["Ok"])
        XCTAssertEqual(Self.decodes(of: cache, after: 1), Self.segments(second.prefill.decoded))
        XCTAssertGreaterThan(Self.segments(second.prefill.decoded).count, 1)

        let decoded = cache.textDecodes.count
        let changed = Self.firstTurn + [.assistant(first.raw), .user("Other")]
        let third = try await Self.run(changed, on: core, cache: cache, resident: second.resident, reply: [])
        XCTAssertGreaterThan(third.prefill.reused, first.resident.utf8.count, "cut at the edited message's turn")
        XCTAssertEqual(Self.decodes(of: cache, after: decoded), Self.segments(third.prefill.decoded))
        XCTAssertEqual(cache.removals, 1)
    }

    /// An architecture with recurrent state that ``PinnedRuntimes`` does not list.
    func testTheFirstRefusedRemovalEndsTheSplitsOfAMemoryThoughtRemovable() async throws {
        let (core, cache) = try Self.makeCore()
        cache.refusesRemoval = true
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
        let next = Self.firstTurn + [.assistant(first.raw), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: ["Ok"])
        XCTAssertEqual(Self.decodes(of: cache, after: 1), Self.segments(second.prefill.decoded), "nothing refused yet")

        var decoded = cache.textDecodes.count
        let changed = Self.firstTurn + [.assistant(first.raw), .user("Other")]
        let third = try await Self.run(changed, on: core, cache: cache, resident: second.resident, reply: ["Yes"])
        XCTAssertEqual(cache.removals, 1)
        XCTAssertEqual(Self.decodes(of: cache, after: decoded), [third.prefill.prompt], "the refused turn already")

        decoded = cache.textDecodes.count
        let fourth = try await Self.run(changed + [.assistant(third.raw), .user("More")], on: core, cache: cache,
                                        resident: third.resident, reply: ["Ok"])
        XCTAssertEqual(fourth.prefill.reused, third.resident.utf8.count)
        XCTAssertEqual(Self.decodes(of: cache, after: decoded), [fourth.prefill.decoded])

        decoded = cache.textDecodes.count
        let fifth = try await Self.run(Self.edited, on: core, cache: cache, resident: fourth.resident, reply: [])
        XCTAssertEqual(Self.decodes(of: cache, after: decoded), [fifth.prefill.prompt])
        XCTAssertEqual(cache.removals, 1, "no removal is tried again")
    }

    func testASlidingWindowThatRefusesACutKeepsSplittingAndCanAcceptTheNext() async throws {
        let (core, cache) = try Self.makeCore(tail: .windowed)
        let first = try await Self.run(Self.firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
        let next = Self.firstTurn + [.assistant(first.raw), .user("Again")]
        let second = try await Self.run(next, on: core, cache: cache, resident: first.resident, reply: ["Ok"])

        cache.refusesRemoval = true
        var decoded = cache.textDecodes.count
        let changed = Self.firstTurn + [.assistant(first.raw), .user("Other")]
        let third = try await Self.run(changed, on: core, cache: cache, resident: second.resident, reply: ["Yes"])
        XCTAssertEqual(third.prefill.reused, 0)
        XCTAssertEqual(Self.decodes(of: cache, after: decoded), Self.segments(third.prefill.prompt))

        cache.refusesRemoval = false
        decoded = cache.textDecodes.count
        let fourth = try await Self.run(next, on: core, cache: cache, resident: third.resident, reply: [])
        XCTAssertGreaterThan(fourth.prefill.reused, 0)
        XCTAssertEqual(Self.decodes(of: cache, after: decoded), Self.segments(fourth.prefill.decoded))
        XCTAssertEqual(cache.removals, 2)
    }

    /// From the file's header to the decode calls, through the plan the backends load with.
    func testTheArchitectureInTheHeaderDecidesWhetherPromptsAreSplit() async throws {
        for (architecture, splits) in [("qwen4exp", false), ("qwen35moe", false), ("mamba", false), ("qwen3", true)] {
            let url = try Self.modelFile(architecture: architecture)
            defer { try? FileManager.default.removeItem(at: url) }
            let planned = await GGUFTurnEngines.plan(url: url, tools: []).reuse
            try await Self.assertSecondPrompt(of: url, reuse: planned, splits: splits, architecture)
            try await Self.assertSecondPrompt(of: url, reuse: nil, splits: splits, architecture)
        }
    }

    private static func modelFile(architecture: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tail \(UUID().uuidString).gguf")
        let types: [Int32] = [2] + chatML.boundaries.map { _ in 3 }
        try GGUFFixture.make(strings: [("general.architecture", architecture)], ids: [],
                             tokens: ["<unk>"] + chatML.boundaries,
                             extras: [("tokenizer.ggml.token_type", .int32s(types))]).write(to: url)
        return url
    }

    private static func assertSecondPrompt(of url: URL, reuse: GGUFPromptReuse?, splits: Bool,
                                           _ architecture: String) async throws {
        let cache = ScriptedTurnCache(reuse: chatML, window: 4096)
        let core = try await Core.load(url: url, parameter: .init(context: 4096), reuse: reuse) { _, _ in cache }
        let first = try await run(firstTurn, on: core, cache: cache, resident: nil, reply: ["Hi"])
        let next = firstTurn + [.assistant(first.raw), .user("Again")]
        let second = try await run(next, on: core, cache: cache, resident: first.resident, reply: [])
        XCTAssertEqual(second.prefill.reused, first.resident.utf8.count, architecture)
        XCTAssertEqual(decodes(of: cache, after: 1),
                       splits ? segments(second.prefill.decoded) : [second.prefill.decoded], architecture)
    }
}
