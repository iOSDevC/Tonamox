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

        init(reuse: GGUFPromptReuse, window: Int) {
            self.reuse = reuse
            self.window = window
        }

        var position: Int32 { Int32(tokens.count) }

        func removeCache(from start: Int32) -> Bool {
            guard start >= 0, start <= position else { return false }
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
                            resident: String?, reply: [String], maxTokens: Int = 64) async throws -> Ran {
        cache.script = reply
        let request = Core.Request(messages: messages, maxTokens: maxTokens, renderer: renderer, resident: resident)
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

    private static func makeCore(window: Int = 4096) throws -> (Core, ScriptedTurnCache) {
        let cache = ScriptedTurnCache(reuse: chatML, window: window)
        let core = try Core(windowSize: window, reuse: chatML) { cache }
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
}
