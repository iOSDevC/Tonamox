import Foundation
import Testing
@testable import TonamoxCore

@Suite("Hugging Face rate limit: how long to wait")
struct HuggingFaceRateLimitTests {

    /// Sun, 06 Nov 1994 08:49:37 GMT.
    private static let now = Date(timeIntervalSince1970: 784_111_777)

    private static func wait(_ headers: [String: String]) throws -> TimeInterval? {
        let url = try #require(URL(string: "https://huggingface.co/api/models"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 429, httpVersion: "HTTP/1.1",
                                                    headerFields: headers))
        return HuggingFaceRateLimit.retryAfter(in: response, now: now)
    }

    @Test(arguments: [
        ("120", 120), (" 7 ", 7), ("0", 1), ("86400", 300), ("Sun, 06 Nov 1994 08:51:07 GMT", 90),
    ])
    func readsRetryAfter(value: String, seconds: TimeInterval) throws {
        #expect(try Self.wait(["Retry-After": value]) == seconds)
    }

    @Test(arguments: [
        (#""api";r=0;t=249"#, 249), (#""api";r=499;t=249"#, 249), (#""api"; r=0; t=12"#, 12),
        (#""api";r=0;t=99999"#, 300),
        (#""api";r=0;t=40, "resolvers";r=2999;t=280"#, 40), (#""api";r=0;t=40, "pages";r=0;t=90"#, 90),
    ])
    func readsTheResetOfTheExhaustedPolicy(value: String, seconds: TimeInterval) throws {
        #expect(try Self.wait(["ratelimit": value]) == seconds)
    }

    @Test(arguments: [
        [:], ["Retry-After": "-5"], ["Retry-After": "soon"], ["Retry-After": "nan"], ["Retry-After": "inf"],
        ["Retry-After": "Sun, 06 Nov 1994 08:00:00 GMT"],
        ["RateLimit": #""api";r=0;t=-1"#], ["RateLimit": #""api";r=0"#], ["RateLimit": "t"], ["RateLimit": ";;,,="],
    ])
    func ignoresAbsentAndImpossibleValues(headers: [String: String]) throws {
        #expect(try Self.wait(headers) == nil)
    }

    @Test func retryAfterWinsAndAnUnreadableOneFallsBack() throws {
        #expect(try Self.wait(["Retry-After": "30", "RateLimit": #""api";r=0;t=249"#]) == 30)
        #expect(try Self.wait(["Retry-After": "soon", "RateLimit": #""api";r=0;t=249"#]) == 249)
    }

    @Test(arguments: [
        (200, nil), (206, nil), (401, .authRequired), (403, .authRequired), (404, .notFound),
        (429, .rateLimited(retryAfter: 249)), (503, .http(503)),
    ] as [(Int, HuggingFaceRepo.RepoError?)])
    func aListingAnswerBecomesItsOwnError(status: Int, expected: HuggingFaceRepo.RepoError?) throws {
        let url = try #require(URL(string: "https://huggingface.co/api/models/o/r/tree/main"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                                    headerFields: ["RateLimit": #""api";r=0;t=249"#]))
        #expect(HuggingFaceRepo.RepoError(response) == expected)
    }

    @Test func theErrorSaysWhenAndNeverMakesUpANumber() {
        let timed = HuggingFaceRepo.RepoError.rateLimited(retryAfter: 249).errorDescription
        let untimed = HuggingFaceRepo.RepoError.rateLimited(retryAfter: nil).errorDescription
        #expect(timed == "Hugging Face limits how many requests it answers. Try again in 249 seconds.")
        #expect(untimed == "Hugging Face limits how many requests it answers. Try again in a few minutes.")
    }
}

@Suite("Hugging Face request pause: one automatic retry, then the user decides")
struct HuggingFaceRequestPauseTests {

    private static let start = Date(timeIntervalSinceReferenceDate: 0)
    private static func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private static func limited(retryAfter: TimeInterval? = 100) -> HuggingFaceRequestPause {
        var pause = HuggingFaceRequestPause()
        pause.recordRateLimit(startedIn: pause.round, retryAfter: retryAfter, now: start)
        return pause
    }

    @Test func waitsForTheResetAndThenResumesOnce() {
        var pause = Self.limited()
        #expect(!pause.allowsRequests)
        #expect(pause.phase == .waiting(until: Self.at(101), isExact: true))

        let early = pause.resume(now: Self.at(100))
        #expect(!early)
        #expect(!pause.allowsRequests)

        let round = pause.round
        let due = pause.resume(now: Self.at(101))
        #expect(due)
        #expect(pause.allowsRequests)
        #expect(pause.round != round)
        let again = pause.resume(now: Self.at(102))
        #expect(!again)
    }

    @Test func withoutATimeItWaitsAWholeWindowAndSaysSo() {
        #expect(Self.limited(retryAfter: nil).phase == .waiting(until: Self.at(301), isExact: false))
    }

    @Test func aLimitedRetryStopsUntilTheUserAsks() {
        var pause = Self.limited()
        _ = pause.resume(now: Self.at(101))
        pause.recordRateLimit(startedIn: pause.round, retryAfter: 200, now: Self.at(102))
        #expect(pause.phase == .stopped)
        #expect(pause.retryDate == nil)
        let resumed = pause.resume(now: Self.at(5000))
        #expect(!resumed)

        pause.restart()
        #expect(pause.allowsRequests)
        pause.recordRateLimit(startedIn: pause.round, retryAfter: 50, now: Self.at(200))
        #expect(pause.phase == .waiting(until: Self.at(251), isExact: true))
    }

    @Test func aBurstOfLimitedAnswersIsOnePause() {
        var pause = HuggingFaceRequestPause()
        let round = pause.round
        for wait in [100.0, 99, 98] {
            pause.recordRateLimit(startedIn: round, retryAfter: wait, now: Self.start)
        }
        #expect(pause.phase == .waiting(until: Self.at(101), isExact: true))

        _ = pause.resume(now: Self.at(101))
        pause.recordRateLimit(startedIn: round, retryAfter: 97, now: Self.at(102))
        #expect(pause.allowsRequests)
    }

    @Test func aNewSearchCancelsTheRetryAndIgnoresLateAnswers() {
        var pause = Self.limited()
        let round = pause.round
        pause.restart()
        #expect(pause.retryDate == nil)
        pause.recordRateLimit(startedIn: round, retryAfter: 100, now: Self.at(1))
        #expect(pause.allowsRequests)
    }

    @Test func restartingWhileOpenKeepsTheRound() {
        var pause = HuggingFaceRequestPause()
        let round = pause.round
        pause.restart()
        #expect(pause.round == round)
    }

    @Test func aLimitInALaterWindowRetriesByItselfAgain() {
        var pause = Self.limited()
        _ = pause.resume(now: Self.at(101))
        pause.recordRateLimit(startedIn: pause.round, retryAfter: 60, now: Self.at(101 + 300))
        #expect(pause.phase == .waiting(until: Self.at(462), isExact: true))
    }
}
