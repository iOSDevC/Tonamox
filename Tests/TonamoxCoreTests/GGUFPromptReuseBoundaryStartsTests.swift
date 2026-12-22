import XCTest
@testable import TonamoxCore

final class GGUFPromptReuseBoundaryStartsTests: XCTestCase {

    /// llama.cpp's split as written: one left-to-right pass per special text, longest first, over what is still free.
    private static func referenceStarts(of text: String, boundaries: [String]) -> [Int] {
        let bytes = Array(text.utf8)
        var free = [0..<bytes.count]
        var starts: [Int] = []
        let needles = boundaries.filter { !$0.isEmpty }.enumerated()
            .sorted { ($1.element.utf8.count, $0.offset) < ($0.element.utf8.count, $1.offset) }
            .map { Array($0.element.utf8) }
        for needle in needles {
            free = free.flatMap { referenceSplit($0, of: bytes, on: needle, recording: &starts) }
        }
        return starts.sorted()
    }

    private static func referenceSplit(_ range: Range<Int>, of bytes: [UInt8], on needle: [UInt8],
                                       recording starts: inout [Int]) -> [Range<Int>] {
        var parts: [Range<Int>] = []
        var cursor = range.lowerBound
        var index = range.lowerBound
        while index + needle.count <= range.upperBound {
            if bytes[index..<(index + needle.count)].elementsEqual(needle) {
                if cursor < index { parts.append(cursor..<index) }
                starts.append(index)
                index += needle.count
                cursor = index
            } else {
                index += 1
            }
        }
        if cursor < range.upperBound { parts.append(cursor..<range.upperBound) }
        return parts
    }

    private static func starts(of text: String, boundaries: [String]) -> [Int] {
        GGUFPromptReuse(boundaries: boundaries).boundaryStarts(in: text)
    }

    /// Deterministic text over a tiny alphabet, so that needles overlap and nest often.
    private struct Letters {
        var state: UInt64

        mutating func next(_ count: Int) -> String {
            String((0..<count).map { _ in letter() })
        }

        private mutating func letter() -> Character {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return ["a", "b", "c", "<", "|"][Int(state >> 33) % 5]
        }
    }

    func testAnEqualLengthOverlapGoesToTheTextGivenFirst() {
        XCTAssertEqual(GGUFPromptReuse(boundaries: ["abc", "bcd"]).boundaryStarts(in: "abcd"), [0])
        XCTAssertEqual(GGUFPromptReuse(boundaries: ["bcd", "abc"]).boundaryStarts(in: "abcd"), [1])
        XCTAssertEqual(GGUFPromptReuse(boundaries: ["abc", "bcde"]).boundaryStarts(in: "abcde"), [1],
                       "the longer text wins even when the shorter one starts first")
        XCTAssertEqual(GGUFPromptReuse(boundaries: ["aa", "aa"]).boundaryStarts(in: "aaaaa"), [0, 2])
    }

    func testStartsMatchOneSplitPassPerSpecialText() {
        var letters = Letters(state: 52)
        for round in 0..<300 {
            let boundaries = (0..<(1 + round % 7)).map { _ in letters.next(1 + round % 4) }
            let text = letters.next(round % 60)
            XCTAssertEqual(Self.starts(of: text, boundaries: boundaries),
                           Self.referenceStarts(of: text, boundaries: boundaries),
                           "boundaries \(boundaries), text \(text)")
        }
    }

    func testThousandsOfUserDefinedTokensStayFastOnALongPrompt() {
        let pieces = (0..<4_000).map { "<|piece_\($0)|>" }
        let reuse = GGUFPromptReuse(boundaries: ["<|im_start|>", "<|im_end|>"] + pieces)
        let turn = "<|im_start|>user\nHello <b>there</b>, a < b and <|piece_7|><|im_end|>\n"
        let prompt = String(repeating: turn, count: 100_000 / turn.utf8.count)
        let clock = ContinuousClock()
        var starts: [Int] = []
        let elapsed = clock.measure { starts = reuse.boundaryStarts(in: prompt) }
        XCTAssertEqual(starts.count, 3 * (100_000 / turn.utf8.count))
        XCTAssertLessThan(elapsed, .seconds(2), "one scan of the prompt, not one per special text")
    }
}
