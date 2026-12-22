import XCTest
@testable import TonamoxCore

final class GGUFResidentTrackTests: XCTestCase {

    private static let chatML = GGUFPromptReuse(
        boundaries: ["<|im_start|>", "<|im_end|>", "<|endoftext|>", "<think>", "</think>"])
    private static let system = "<|im_start|>system\nBe brief.<|im_end|>\n"
    private static let assistant = "<|im_start|>assistant\n"

    private static func user(_ text: String) -> String { "<|im_start|>user\n\(text)<|im_end|>\n" }

    /// A KV cache whose tokens are the special tokens and single characters, split as llama.cpp splits: special
    /// tokens first.
    private final class ScriptedCache: GGUFResumableCache {
        let reuse: GGUFPromptReuse
        private(set) var tokens: [String] = []
        private(set) var decodeCalls = 0
        private(set) var trims: [Int32] = []
        var refusesTrim = false
        var failsDecode = false

        init(reuse: GGUFPromptReuse) { self.reuse = reuse }

        var position: Int32 { Int32(tokens.count) }

        func removeCache(from start: Int32) -> Bool {
            trims.append(start)
            guard !refusesTrim, start >= 0, start <= position else { return false }
            tokens.removeSubrange(Int(start)...)
            return true
        }

        func decode(text: String) throws {
            decodeCalls += 1
            if failsDecode { throw CancellationError() }
            tokens += Self.tokenize(text, reuse: reuse)
        }

        /// A token the model sampled.
        func sample(_ piece: String) { tokens.append(piece) }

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

    /// Prefills `prompt`, then samples `reply` piece by piece as the engine does; returns the resident text.
    private static func turn(_ prompt: String, reply: [String], track: inout GGUFResidentTrack,
                             cache: ScriptedCache) throws -> String {
        try track.decode(prompt, into: cache)
        for piece in reply {
            track.sampled(piece, at: cache.position)
            cache.sample(piece)
        }
        return prompt + reply.joined()
    }

    private static func fresh(_ prompt: String) -> [String] { ScriptedCache.tokenize(prompt, reuse: chatML) }

    /// The end-of-generation token never reaches the text: the next prompt closes the turn itself.
    private static let reply = ["<think>", "ok", "</think>", "Hel", "lo", "!"]
    private static let close = "<|im_end|>\n"
    private static let firstPrompt = system + user("Hi there") + assistant

    // MARK: - Decoding with marks

    func testAPrefillMarksEachSpecialTokenAtItsKVPosition() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        try track.decode(Self.firstPrompt, into: cache)

        XCTAssertEqual(cache.tokens, Self.fresh(Self.firstPrompt), "splitting at special tokens tokenizes the same")
        let starts = Self.chatML.boundaryStarts(in: Self.firstPrompt)
        XCTAssertEqual(track.layout.marks.map(\.byte), starts)
        for mark in track.layout.marks {
            XCTAssertTrue(["<|im_start|>", "<|im_end|>"].contains(cache.tokens[Int(mark.position)]),
                          "mark at byte \(mark.byte) points at \(cache.tokens[Int(mark.position)])")
        }
        XCTAssertEqual(track.byte, Self.firstPrompt.utf8.count)
        XCTAssertEqual(cache.decodeCalls, starts.count, "one decode per segment; the prompt starts with a mark")
    }

    func testOnlyTheLastSpecialTokensOfAPromptAreMarked() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let prompt = Self.system + (1...10).map { Self.user("question \($0)") }.joined() + Self.assistant
        try track.decode(prompt, into: cache)

        let starts = Self.chatML.boundaryStarts(in: prompt)
        XCTAssertGreaterThan(starts.count, GGUFResidentTrack.markedTail)
        XCTAssertEqual(track.layout.marks.map(\.byte), [0] + starts.suffix(GGUFResidentTrack.markedTail),
                       "the last ones, and the text's own start")
        XCTAssertEqual(cache.decodeCalls, GGUFResidentTrack.markedTail + 1, "marking the start costs no split")
        XCTAssertEqual(cache.tokens, Self.fresh(prompt))
    }

    func testAnUnmarkedDecodeIsOneCallAndStillAdvancesTheTrack() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        try track.decode(Self.firstPrompt, into: cache, marking: false)
        XCTAssertEqual(cache.decodeCalls, 1)
        XCTAssertEqual(track.layout, GGUFResidentLayout())
        XCTAssertEqual(track.byte, Self.firstPrompt.utf8.count)
        XCTAssertEqual(cache.tokens, Self.fresh(Self.firstPrompt))
    }

    /// Vocabularies that mark ordinary pieces user-defined (here `<br>`) can fill the last marks with the newest
    /// message; the marked start of the decoded suffix still lets an edit of that message keep the turn before.
    func testAnEditedMessageFullOfSpecialPiecesStillCutsAtTheSuffixStart() throws {
        let reuse = GGUFPromptReuse(boundaries: Self.chatML.boundaries + ["<br>"])
        let cache = ScriptedCache(reuse: reuse)
        var track = GGUFResidentTrack(reuse: reuse)
        let first = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        let lines = Array(repeating: "line<br>", count: 10).joined()
        let second = first + Self.close + Self.user("Fix " + lines) + Self.assistant
        XCTAssertEqual(track.resumed(second, after: first, in: cache), first.utf8.count)

        let edited = first + Self.close + Self.user("Check " + lines) + Self.assistant
        XCTAssertEqual(track.resumed(edited, after: second, in: cache), first.utf8.count,
                       "cut where the suffix began, not at the reply's </think>")
        let keptTokens = Self.fresh(Self.firstPrompt) + Self.reply
        XCTAssertEqual(cache.tokens, keptTokens + ScriptedCache.tokenize(Self.close + Self.user("Check " + lines)
                                                                         + Self.assistant, reuse: reuse))
    }

    func testOnlyASampledPieceThatIsASpecialTokenIsMarked() {
        var track = GGUFResidentTrack(reuse: Self.chatML)
        track.sampled("<think>", at: 4)
        track.sampled("x<|im_end|>", at: 5)
        track.sampled("", at: 6)
        track.sampled("<|im_end|>", at: 7)
        XCTAssertEqual(track.layout.marks, [.init(byte: 0, position: 4), .init(byte: 18, position: 7)])
        XCTAssertEqual(track.byte, 28)
    }

    func testResetForgetsTheMarks() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        try track.decode(Self.firstPrompt, into: cache)
        track.reset()
        XCTAssertEqual(track.layout, GGUFResidentLayout())
        XCTAssertEqual(track.byte, 0)
    }

    // MARK: - Resuming

    func testAnExactContinuationDecodesOnlyTheNewTurn() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let resident = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        let prompt = resident + Self.close + Self.user("Again") + Self.assistant

        let kept = track.resumed(prompt, after: resident, in: cache)
        XCTAssertEqual(kept, resident.utf8.count)
        XCTAssertEqual(cache.trims, [], "nothing to drop")
        XCTAssertEqual(track.byte, prompt.utf8.count)
        XCTAssertEqual(Array(cache.tokens.suffix(from: Self.fresh(Self.firstPrompt).count + Self.reply.count)),
                       Self.fresh(Self.close + Self.user("Again") + Self.assistant))
    }

    func testRegeneratingTheReplyCutsAtTheAssistantTurnAndMatchesAFullPrefill() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let resident = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)

        let kept = track.resumed(Self.firstPrompt, after: resident, in: cache)
        let assistantStart = Self.firstPrompt.utf8.count - Self.assistant.utf8.count
        XCTAssertEqual(kept, assistantStart)
        XCTAssertEqual(cache.trims.count, 1)
        XCTAssertEqual(cache.tokens, Self.fresh(Self.firstPrompt))
        XCTAssertEqual(track.byte, Self.firstPrompt.utf8.count)
        XCTAssertEqual(track.layout.marks.last?.byte, assistantStart, "the cut was marked again")
        XCTAssertFalse(track.layout.marks.contains { $0.byte > assistantStart }, "the reply's marks were dropped")
    }

    func testAnEditedLastMessageCutsAtItsTurnAndMatchesAFullPrefill() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let first = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        let secondPrompt = first + Self.close + Self.user("Tell me more") + Self.assistant
        XCTAssertEqual(track.resumed(secondPrompt, after: first, in: cache), first.utf8.count)
        let resident = secondPrompt + "Sure."
        ["Sure", "."].forEach { piece in
            track.sampled(piece, at: cache.position)
            cache.sample(piece)
        }

        let edited = first + Self.close + Self.user("Tell me less") + Self.assistant
        let kept = try XCTUnwrap(track.resumed(edited, after: resident, in: cache))
        XCTAssertEqual(kept, (first + Self.close).utf8.count)
        // The kept part holds the sampled reply's tokens; the rest is what a full prefill decodes.
        let keptTokens = Self.fresh(Self.firstPrompt) + Self.reply + Self.fresh(Self.close)
        XCTAssertEqual(cache.tokens, keptTokens + Self.fresh(Self.user("Tell me less") + Self.assistant))
        XCTAssertEqual(track.byte, edited.utf8.count)
    }

    func testARefusedTrimKeepsNothingAndLeavesTheCacheAlone() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let resident = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        let before = cache.tokens
        cache.refusesTrim = true

        XCTAssertNil(track.resumed(Self.firstPrompt, after: resident, in: cache))
        XCTAssertEqual(cache.tokens, before)
        XCTAssertEqual(cache.trims.count, 1)
    }

    func testAFailedDecodeAfterTheCutKeepsNothing() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let resident = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        cache.failsDecode = true
        XCTAssertNil(track.resumed(Self.firstPrompt, after: resident, in: cache))
    }

    func testATrackThatMissedPartOfTheResidentTextKeepsNothing() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let resident = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        let longer = resident + "!"
        XCTAssertNil(track.resumed(Self.firstPrompt, after: longer, in: cache))
        XCTAssertEqual(cache.trims, [], "the cache was not touched")
    }

    func testNoSharedMarkedSpecialTokenKeepsNothing() throws {
        let cache = ScriptedCache(reuse: Self.chatML)
        var track = GGUFResidentTrack(reuse: Self.chatML)
        let resident = try Self.turn(Self.firstPrompt, reply: Self.reply, track: &track, cache: cache)
        XCTAssertNil(track.resumed("<|im_start|>system\nBe long.<|im_end|>\n", after: resident, in: cache))
        XCTAssertEqual(cache.trims, [])
    }
}
