import XCTest
@testable import TonamoxCore

/// XCTest, so this long work does not run beside the parallel Swift Testing tests that measure time.
final class PIIRedactorWideTimingTests: XCTestCase {
    func testALongKoreanOrChineseTextTakesLittleTime() {
        let pieces = [
            "API_KEY=ab가", "KEY：가", "，KEY=a1", "://a:b@c，", "가", "密钥API_KEY=a1b2c3d4e5f6g7h8密",
            "KEY=「a1", "PASSWORD=a！b", "http://a.b:1가", "//a:b@c，가", "@c，가"
        ]
        for piece in pieces {
            XCTAssertLessThan(timeToRedact(repeating: piece), .seconds(5), piece)
        }
    }

    private func timeToRedact(repeating piece: String) -> Duration {
        let text = String(repeating: piece, count: 200_000 / piece.count) + "\n-----END PRIVATE KEY-----"
        return ContinuousClock().measure { _ = PIIRedactor().redact(text) }
    }
}
