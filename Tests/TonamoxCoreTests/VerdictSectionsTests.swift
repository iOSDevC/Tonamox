import XCTest
import TonamoxCore

/// The section order both model searches share.
final class VerdictSectionsTests: XCTestCase {
    func testTheOnesThatRunComeFirstAndTheUncheckedAfterTheRunnable() {
        let results: [(name: String, verdict: CompatibilityVerdict?)] = [
            ("no", .notRunnable), ("pending", nil), ("caveat", .runnableWithCaveats), ("unread", .unknown),
            ("runs", .runnable),
        ]
        let sections = CompatibilityVerdict.sections(of: results, verdict: \.verdict)
        XCTAssertEqual(sections.map(\.status), [.runnable, .runnableWithCaveats, nil, .unknown, .notRunnable])
        XCTAssertEqual(sections.map { $0.matches.map(\.name) }, [["runs"], ["caveat"], ["pending"], ["unread"], ["no"]])
    }

    func testEmptyGroupsAreLeftOutAndEachGroupKeepsTheSearchOrder() {
        let results: [(name: String, verdict: CompatibilityVerdict?)] = [
            ("b", .runnable), ("x", .notRunnable), ("a", .runnable),
        ]
        let sections = CompatibilityVerdict.sections(of: results, verdict: \.verdict)
        XCTAssertEqual(sections.map(\.status), [.runnable, .notRunnable])
        XCTAssertEqual(sections.first?.matches.map(\.name), ["b", "a"])
        XCTAssertTrue(CompatibilityVerdict.sections(of: [String]()) { _ in nil }.isEmpty)
    }
}
