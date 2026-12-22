import XCTest
@testable import TonamoxCore

final class GGUFPromptReuseResumeTests: XCTestCase {

    private static let chatML = GGUFPromptReuse(
        boundaries: ["<|im_start|>", "<|im_end|>", "<|endoftext|>", "<think>", "</think>"])
    private static let system = "<|im_start|>system\nBe brief.<|im_end|>\n"
    private static let user = "<|im_start|>user\nHi there<|im_end|>\n"
    private static let assistant = "<|im_start|>assistant\n"
    private static let resident = system + user + assistant + "Hello!"

    /// A layout with one mark per special token of `text`, at the given KV positions.
    private static func layout(of text: String, positions: [Int32],
                               reuse: GGUFPromptReuse = chatML) -> GGUFResidentLayout {
        let starts = reuse.boundaryStarts(in: text)
        precondition(starts.count == positions.count, "one position per special token: \(starts)")
        var layout = GGUFResidentLayout()
        zip(starts, positions).forEach { layout.mark(byte: $0, position: $1) }
        return layout
    }

    // system: im_start 0, im_end 1; user: im_start 2, im_end 3; assistant: im_start 4.
    private static let marked = layout(of: resident, positions: [0, 6, 8, 13, 15])

    private static func bytes(_ text: String) -> Int { text.utf8.count }

    // MARK: - Exact continuation

    func testAnExactContinuationKeepsTheWholeCacheAsBefore() {
        let rest = "<|im_end|>\n<|im_start|>user\nAgain<|im_end|>\n" + Self.assistant
        let prompt = Self.resident + rest
        let resume = Self.chatML.resume(of: prompt, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.resident), dropFrom: nil, suffix: rest))
        XCTAssertEqual(resume?.suffix, Self.chatML.suffix(of: prompt, after: Self.resident))
        XCTAssertEqual(Self.chatML.resume(of: prompt, after: Self.resident, layout: GGUFResidentLayout())?.dropFrom,
                       .some(nil), "the fast path needs no marks")
    }

    // MARK: - Cut at a shared special token

    func testADifferentMessageAfterASharedSpecialTokenCutsThere() {
        let rest = "<|im_start|>user\nSomething else<|im_end|>\n" + Self.assistant
        let resume = Self.chatML.resume(of: Self.system + rest, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system), dropFrom: 8, suffix: rest))
    }

    func testADifferentSpecialTokenAtTheSameOffsetCutsBeforeIt() {
        let rest = "<|endoftext|>"
        let resume = Self.chatML.resume(of: Self.system + rest, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system), dropFrom: 8, suffix: rest))
    }

    func testASpecialTokenWithADifferentFirstByteCutsWhereTheSharedPrefixEnds() {
        let reuse = GGUFPromptReuse(boundaries: Self.chatML.boundaries + ["[INST]"])
        let rest = "[INST] Something else"
        let resume = reuse.resume(of: Self.system + rest, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system), dropFrom: 8, suffix: rest))
    }

    func testAChangeInsideAMessageCutsBackToItsStart() {
        let edited = "<|im_start|>user\nHi where<|im_end|>\n" + Self.assistant
        let resume = Self.chatML.resume(of: Self.system + edited, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system), dropFrom: 8, suffix: edited))
    }

    func testAShorterPromptRegeneratesTheReplyFromItsHeader() {
        let prompt = Self.system + Self.user + Self.assistant
        let resume = Self.chatML.resume(of: prompt, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system + Self.user), dropFrom: 15,
                                     suffix: Self.assistant))
    }

    func testOnlyMarkedSpecialTokensCanBeCutAt() {
        var sparse = GGUFResidentLayout()
        sparse.mark(byte: Self.bytes(Self.system + Self.user), position: 15)
        let rest = "<|im_start|>user\nSomething else<|im_end|>\n"
        XCTAssertNil(Self.chatML.resume(of: Self.system + rest, after: Self.resident, layout: sparse),
                     "the system message's end is not marked")
    }

    func testTheSamePromptAgainDecodesTheLastMessageFromItsHeader() {
        let resume = Self.chatML.resume(of: Self.resident, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system + Self.user), dropFrom: 15,
                                     suffix: Self.assistant + "Hello!"))
    }

    // MARK: - Sampled reply

    func testAChangeInsideTheSampledReplyCutsAtItsLastSampledSpecialToken() {
        let reply = "<think>abc</think>Hello!"
        let resident = Self.system + Self.user + Self.assistant + reply
        // The reply's KV positions come from sampling (22, 25), not from the length of its text.
        let layout = Self.layout(of: resident, positions: [0, 6, 8, 13, 15, 22, 25])
        let rest = "</think>Hullo<|im_end|>\n"
        let prompt = Self.system + Self.user + Self.assistant + "<think>abc" + rest
        let resume = Self.chatML.resume(of: prompt, after: resident, layout: layout)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(prompt) - Self.bytes(rest), dropFrom: 25, suffix: rest))
    }

    func testAChangeInAReplyWithoutSpecialTokensCutsAtItsHeader() {
        let rest = Self.assistant + "Hullo!<|im_end|>\n"
        let resume = Self.chatML.resume(of: Self.system + Self.user + rest, after: Self.resident, layout: Self.marked)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system + Self.user), dropFrom: 15, suffix: rest))
    }

    // MARK: - Nothing to keep

    func testWithoutASharedMarkedSpecialTokenNothingIsKept() {
        let reuse = Self.chatML
        XCTAssertNil(reuse.resume(of: "<|im_start|>system\nBe long.<|im_end|>\n", after: Self.resident,
                                  layout: Self.marked), "only the mark at offset 0 is shared")
        XCTAssertNil(reuse.resume(of: "Plain text", after: Self.resident, layout: Self.marked))
        XCTAssertNil(reuse.resume(of: Self.system + "<|im_start|>user\nX", after: Self.resident,
                                  layout: GGUFResidentLayout()), "no marks")
        XCTAssertNil(GGUFPromptReuse(boundaries: []).resume(of: Self.system + "<|im_start|>user\nX",
                                                            after: Self.resident, layout: Self.marked))
    }

    func testEmptyAndShortTextsKeepNothing() {
        let reuse = Self.chatML
        XCTAssertNil(reuse.resume(of: "", after: Self.resident, layout: Self.marked))
        XCTAssertNil(reuse.resume(of: Self.system, after: "", layout: Self.marked))
        XCTAssertNil(reuse.resume(of: "<|im", after: Self.resident, layout: Self.marked))
        XCTAssertEqual(reuse.boundaryStarts(in: ""), [])
        XCTAssertEqual(reuse.boundaryStarts(in: "<|im"), [])
    }

    // MARK: - UTF-8

    func testADivergenceInsideAMultibyteCharacterCutsAtTheMessageStart() {
        let resident = Self.system + "<|im_start|>user\nCaf\u{E9}<|im_end|>\n"
        let layout = Self.layout(of: resident, positions: [0, 6, 8, 13])
        let edited = "<|im_start|>user\nCaf\u{E8}<|im_end|>\n"
        XCTAssertEqual(Array("\u{E9}".utf8).first, Array("\u{E8}".utf8).first, "they share the first byte")
        let resume = Self.chatML.resume(of: Self.system + edited, after: resident, layout: layout)
        XCTAssertEqual(resume, .init(keptBytes: Self.bytes(Self.system), dropFrom: 8, suffix: edited))
    }

    func testMultibyteSpecialTokensAreFoundByByteOffset() {
        let reuse = GGUFPromptReuse(boundaries: ["<\u{FF5C}User\u{FF5C}>", "<\u{FF5C}Assistant\u{FF5C}>"])
        let first = "\u{F1}and\u{FA}<\u{FF5C}User\u{FF5C}>Hola"
        let resident = first + "<\u{FF5C}Assistant\u{FF5C}>Buenas"
        XCTAssertEqual(reuse.boundaryStarts(in: resident), [Self.bytes("\u{F1}and\u{FA}"), Self.bytes(first)])
        let layout = Self.layout(of: resident, positions: [3, 9], reuse: reuse)
        let rest = "<\u{FF5C}Assistant\u{FF5C}>Hey"
        XCTAssertEqual(reuse.resume(of: first + rest + "<\u{FF5C}User\u{FF5C}>", after: resident, layout: layout),
                       .init(keptBytes: Self.bytes(first), dropFrom: 9, suffix: rest + "<\u{FF5C}User\u{FF5C}>"))
    }

    // MARK: - Special-token starts

    func testSpecialTokenStartsFollowTheTokenizersLongestFirstSplit() {
        XCTAssertEqual(Self.chatML.boundaryStarts(in: "a<|im_start|>b<|im_end|><|im_end|>"), [1, 14, 24])
        let nested = GGUFPromptReuse(boundaries: ["ab", "xaby"])
        XCTAssertEqual(nested.boundaryStarts(in: "xaby ab"), [0, 5], "the ab inside xaby is not a start")
    }

    // MARK: - Layout

    func testTheLayoutKeepsOnlyMarksThatMoveForward() {
        var layout = GGUFResidentLayout()
        layout.mark(byte: 0, position: 0)
        layout.mark(byte: 10, position: 4)
        layout.mark(byte: 10, position: 5)
        layout.mark(byte: 12, position: 4)
        layout.mark(byte: 9, position: 9)
        layout.mark(byte: -1, position: 9)
        layout.mark(byte: 20, position: 7)
        XCTAssertEqual(layout.marks, [.init(byte: 0, position: 0), .init(byte: 10, position: 4),
                                      .init(byte: 20, position: 7)])
        XCTAssertEqual(layout.position(atByte: 10), 4)
        XCTAssertEqual(layout.position(atByte: 20), 7)
        XCTAssertNil(layout.position(atByte: 11))
        XCTAssertNil(layout.position(atByte: 21))
    }

    func testTruncatingDropsTheMarksFromTheCut() {
        var layout = GGUFResidentLayout()
        layout.mark(byte: 0, position: 0)
        layout.mark(byte: 10, position: 4)
        layout.mark(byte: 20, position: 7)
        layout.truncate(before: 10)
        XCTAssertEqual(layout.marks, [.init(byte: 0, position: 0)])
        layout.mark(byte: 10, position: 4)
        XCTAssertEqual(layout.position(atByte: 10), 4, "the cut point is marked again by the next prefill")
        layout.removeAll()
        XCTAssertEqual(layout.marks, [])
    }
}
