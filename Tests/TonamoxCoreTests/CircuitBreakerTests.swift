import XCTest
@testable import TonamoxCore

final class CircuitBreakerTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let key = CircuitBreakerKey(providerIdentity: "test.fake@https://lan.example:8080/v1", modelID: "m")

    // MARK: - Pure value

    func testOpensOnThirdFailureInsideWindow() {
        var breaker = CircuitBreaker()
        fail(&breaker, at: start)
        fail(&breaker, at: start + 20)
        XCTAssertEqual(breaker.current, .closed)
        fail(&breaker, at: start + 40)
        XCTAssertEqual(breaker.current, .open(until: start + 40 + 120))
        XCTAssertEqual(breaker.admit(now: start + 41), .refused(until: start + 160))
    }

    func testStaysClosedAfterThreeFailuresSpreadOver61Seconds() {
        var breaker = CircuitBreaker()
        fail(&breaker, at: start)
        fail(&breaker, at: start + 30)
        fail(&breaker, at: start + 61)
        XCTAssertEqual(breaker.current, .closed)
        XCTAssertFalse(isProbe(breaker.admit(now: start + 62)))
        XCTAssertNotNil(breaker.admit(now: start + 62).ticket)
    }

    func testSuccessWhileClosedClearsFailureCount() {
        var breaker = CircuitBreaker()
        fail(&breaker, at: start)
        fail(&breaker, at: start + 1)
        succeed(&breaker, at: start + 1)
        fail(&breaker, at: start + 2)
        XCTAssertEqual(breaker.current, .closed)
    }

    func testOnlyOneProbeAfterOpenPeriod() {
        var breaker = openedBreaker()
        XCTAssertEqual(breaker.admit(now: start + 119), .refused(until: start + 120))
        XCTAssertTrue(isProbe(breaker.admit(now: start + 120)))
        XCTAssertEqual(breaker.admit(now: start + 121), .refused(until: nil))
    }

    func testSuccessfulProbeClosesAndResetsOpenTime() throws {
        var breaker = openedBreaker()
        let first = try XCTUnwrap(breaker.admit(now: start + 120).ticket)
        breaker.record(.failure, ticket: first, now: start + 121)
        let second = try XCTUnwrap(breaker.admit(now: start + 121 + 240).ticket)
        breaker.record(.success, ticket: second, now: start + 362)
        XCTAssertEqual(breaker.current, .closed)
        XCTAssertEqual(breaker.nextOpenDuration, 120)
    }

    func testFailedProbeDoublesOpenTimeAndCapsAt600() {
        var breaker = openedBreaker()
        var now = start + 120
        var observed: [TimeInterval] = []
        for _ in 0..<5 {
            let admission = breaker.admit(now: now)
            XCTAssertTrue(isProbe(admission))
            guard let ticket = admission.ticket else { return XCTFail("expected a probe") }
            breaker.record(.failure, ticket: ticket, now: now)
            guard case .open(let until) = breaker.current else { return XCTFail("expected open") }
            observed.append(until.timeIntervalSince(now))
            now = until
        }
        XCTAssertEqual(observed, [240, 480, 600, 600, 600])
    }

    func testReleasedProbeFreesTheSlot() throws {
        var breaker = openedBreaker()
        let probe = try XCTUnwrap(breaker.admit(now: start + 130).ticket)
        breaker.record(.neutral, ticket: probe, now: start + 131)
        XCTAssertTrue(isProbe(breaker.admit(now: start + 132)))
    }

    func testLateFailureWhileOpenDoesNotExtendIt() throws {
        var breaker = CircuitBreaker()
        let late = try XCTUnwrap(breaker.admit(now: start).ticket)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        breaker.record(.failure, ticket: late, now: start + 10)
        XCTAssertEqual(breaker.current, .open(until: start + 120))
    }

    // MARK: - Outcomes tied to their admission

    func testNeutralFromAnEarlierCallDoesNotFreeTheProbeSlot() throws {
        var breaker = CircuitBreaker()
        let waitingOnConsent = try XCTUnwrap(breaker.admit(now: start).ticket)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        XCTAssertTrue(isProbe(breaker.admit(now: start + 120)))
        breaker.record(.neutral, ticket: waitingOnConsent, now: start + 121)
        XCTAssertEqual(breaker.current, .probing)
        XCTAssertEqual(breaker.admit(now: start + 122), .refused(until: nil), "only one probe in flight")
    }

    func testLateFailureDuringProbeIsIgnoredAndTheProbeDecides() throws {
        var breaker = CircuitBreaker()
        let longStream = try XCTUnwrap(breaker.admit(now: start).ticket)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        let probe = try XCTUnwrap(breaker.admit(now: start + 120).ticket)
        breaker.record(.failure, ticket: longStream, now: start + 125)
        XCTAssertEqual(breaker.current, .probing)
        breaker.record(.success, ticket: probe, now: start + 126)
        XCTAssertEqual(breaker.current, .closed)
        XCTAssertEqual(breaker.nextOpenDuration, 120)
    }

    func testLateSuccessDuringProbeDoesNotClose() throws {
        var breaker = CircuitBreaker()
        let earlier = try XCTUnwrap(breaker.admit(now: start).ticket)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        XCTAssertTrue(isProbe(breaker.admit(now: start + 120)))
        breaker.record(.success, ticket: earlier, now: start + 121)
        XCTAssertEqual(breaker.current, .probing)
    }

    // MARK: - Classification

    func testCountedErrors() {
        let counted: [any Error] = [
            URLError(.notConnectedToInternet), URLError(.timedOut),
            TonamoxError.remoteFailed(-1, "No HTTP response"), TonamoxError.remoteFailed(429, ""),
            TonamoxError.remoteFailed(500, ""), TonamoxError.remoteFailed(503, ""),
            TonamoxError.remoteUnreachable,
        ]
        for error in counted {
            XCTAssertEqual(CircuitBreaker.verdict(for: error), .failure, "\(error)")
        }
    }

    func testNeutralErrors() {
        let neutral: [any Error] = [
            CancellationError(), URLError(.cancelled), TonamoxError.escalationDeclined,
            TonamoxError.remoteAuthMissing, TonamoxError.remoteFailed(401, ""), TonamoxError.remoteFailed(402, ""),
            TonamoxError.remoteFailed(403, ""), TonamoxError.remoteFailed(400, ""),
        ]
        for error in neutral {
            XCTAssertEqual(CircuitBreaker.verdict(for: error), .neutral, "\(error)")
        }
    }

    func testEachCountedTransportErrorOpensAfterThree() async {
        let cases: [any Error] = [
            URLError(.notConnectedToInternet), URLError(.timedOut), TonamoxError.remoteFailed(-1, "No HTTP response"),
        ]
        for error in cases {
            let registry = makeRegistry()
            await report(error, times: 3, to: registry)
            let state = await registry.state(for: key).current
            XCTAssertEqual(state, .open(until: start + 120), "\(error)")
        }
    }

    func testAuthFailureAndCancellationLeaveItClosed() async {
        let registry = makeRegistry()
        await report(TonamoxError.remoteFailed(401, "unauthorized"), times: 3, to: registry)
        await report(CancellationError(), times: 3, to: registry)
        let state = await registry.state(for: key).current
        XCTAssertEqual(state, .closed)
    }

    // MARK: - Registry

    func testOpenBreakerRefusesWithoutReachingProvider() async throws {
        let clock = TestClock(start)
        let registry = CircuitBreakerRegistry(clock: clock.read)
        let provider = CountingProvider(failure: URLError(.notConnectedToInternet))
        for _ in 0..<3 {
            _ = try? await registry.perform(key) { try await provider.call() }
        }
        XCTAssertEqual(provider.calls, 3)
        do {
            _ = try await registry.perform(key) { try await provider.call() }
            XCTFail("expected CircuitOpenError")
        } catch let error as CircuitOpenError {
            XCTAssertEqual(error.until, start + 120)
        }
        XCTAssertEqual(provider.calls, 3)
    }

    func testCancelledProbeThroughPerformFreesTheSlot() async throws {
        let clock = TestClock(start)
        let registry = CircuitBreakerRegistry(clock: clock.read)
        await report(URLError(.timedOut), times: 3, to: registry)
        clock.set(start + 120)
        _ = try? await registry.perform(key) { () async throws -> String in throw CancellationError() }
        let admission = await registry.admit(key)
        XCTAssertTrue(isProbe(admission))
    }

    func testRegistryIgnoresANeutralFromBeforeTheBreakerOpened() async throws {
        let clock = TestClock(start)
        let registry = CircuitBreakerRegistry(clock: clock.read)
        let admitted = await registry.admit(key)
        let declined = try XCTUnwrap(admitted.ticket)
        await report(URLError(.timedOut), times: 3, to: registry)
        clock.set(start + 120)
        let probe = await registry.admit(key)
        XCTAssertTrue(isProbe(probe))
        await registry.record(.neutral, ticket: declined, for: key)
        let second = await registry.admit(key)
        XCTAssertEqual(second, .refused(until: nil))
    }

    func testTwoHoldersShareState() async {
        let registry = makeRegistry()
        let router = Holder(registry: registry)
        let workerPool = Holder(registry: registry)
        await report(URLError(.timedOut), times: 3, to: router.registry)
        let admission = await workerPool.registry.admit(key)
        XCTAssertEqual(admission, .refused(until: start + 120))
    }

    func testKeysAreIndependentAndBuiltFromTarget() async {
        let target = RemoteTarget(provider: CountingProvider(failure: nil), modelID: "model-a", origin: .cloud)
        let targetKey = CircuitBreakerKey(target)
        XCTAssertEqual(targetKey, CircuitBreakerKey(providerIdentity: "test.counting", modelID: "model-a"))
        let registry = makeRegistry()
        await report(URLError(.timedOut), times: 3, to: registry, for: targetKey)
        let other = await registry.admit(CircuitBreakerKey(providerIdentity: "test.counting", modelID: "model-b"))
        XCTAssertNotNil(other.ticket)
    }

    // MARK: - Helpers

    private func openedBreaker() -> CircuitBreaker {
        var breaker = CircuitBreaker()
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        fail(&breaker, at: start)
        return breaker
    }

    private func fail(_ breaker: inout CircuitBreaker, at now: Date) {
        guard let ticket = breaker.admit(now: now).ticket else { return XCTFail("refused at \(now)") }
        breaker.record(.failure, ticket: ticket, now: now)
    }

    private func succeed(_ breaker: inout CircuitBreaker, at now: Date) {
        guard let ticket = breaker.admit(now: now).ticket else { return XCTFail("refused at \(now)") }
        breaker.record(.success, ticket: ticket, now: now)
    }

    private func isProbe(_ admission: CircuitBreaker.Admission) -> Bool {
        if case .probe = admission { return true }
        return false
    }

    private func makeRegistry() -> CircuitBreakerRegistry {
        CircuitBreakerRegistry(clock: { [start] in start })
    }

    /// Admits and reports `error` `times` times, as separate calls would.
    private func report(
        _ error: any Error, times: Int, to registry: CircuitBreakerRegistry, for target: CircuitBreakerKey? = nil
    ) async {
        let reported = target ?? key
        for _ in 0..<times {
            guard let ticket = await registry.admit(reported).ticket else { return XCTFail("refused") }
            await registry.record(error: error, ticket: ticket, for: reported)
        }
    }
}

// MARK: - Test doubles

private struct Holder {
    let registry: CircuitBreakerRegistry
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now: Date

    init(_ start: Date) { now = start }

    var read: @Sendable () -> Date { { [self] in lock.withLock { now } } }

    func set(_ date: Date) { lock.withLock { now = date } }
}

/// Counts stream calls and fails with `failure` when set — no network.
private final class CountingProvider: RemoteLLMProvider, @unchecked Sendable {
    let id = "test.counting"
    let displayName = "Counting"
    let retentionNote = "test"
    private let failure: (any Error)?
    private let lock = NSLock()
    private var count = 0

    init(failure: (any Error)?) { self.failure = failure }

    var calls: Int { lock.withLock { count } }

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        lock.withLock { count += 1 }
        let failure = self.failure
        return AsyncThrowingStream { continuation in
            if let failure {
                continuation.finish(throwing: failure)
            } else {
                continuation.yield(.token("ok"))
                continuation.finish()
            }
        }
    }

    func call() async throws -> String {
        var text = ""
        for try await event in stream(RemoteRequest(model: "m", messages: [["role": "user", "content": "hi"]])) {
            if case .token(let token) = event { text += token }
        }
        return text
    }
}
