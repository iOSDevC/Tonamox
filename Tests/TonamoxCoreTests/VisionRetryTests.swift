import Foundation
import Testing
@testable import TonamoxCore

/// Same shape as Vision's private `TextRecognition.CRImageReaderError`.
private enum FakeReaderError: Error, CustomNSError {
    case e5rtError(String, Int)
    case otherError(String)

    static var errorDomain: String { VisionRetry.transientDomain }
}

private struct UnrelatedError: Error {}

/// Counts attempts and fails the first `failures` of them with `failure` (or `laterFailure` after the first);
/// records pauses and retry reports.
private final class FlakyPerformer: @unchecked Sendable {
    private(set) var attempts = 0
    private(set) var sleeps: [Duration] = []
    private(set) var reports: [Bool] = []
    let failures: Int
    let failure: any Error
    let laterFailure: (any Error)?
    var cancelOnFailure = false

    init(
        failures: Int,
        failure: any Error = FakeReaderError.e5rtError("e5rt_execution_stream_failed", 13),
        laterFailure: (any Error)? = nil
    ) {
        self.failures = failures
        self.failure = failure
        self.laterFailure = laterFailure
    }

    func perform() throws -> String {
        attempts += 1
        guard attempts > failures else {
            if cancelOnFailure { withUnsafeCurrentTask { $0?.cancel() } }
            throw attempts > 1 ? laterFailure ?? failure : failure
        }
        return "text"
    }

    func runBlocking() throws -> String {
        try VisionRetry.run(sleep: { sleeps.append($0) }, report: { reports.append($0) }) { try perform() }
    }

    /// Every closure suspends, so the async overload of `VisionRetry.run` is the one under test.
    func runAsync() async throws -> String {
        try await VisionRetry.run(
            sleep: { duration in
                await Task.yield()
                self.sleeps.append(duration)
            },
            report: { reports.append($0) },
            {
                await Task.yield()
                return try self.perform()
            })
    }
}

@Suite("Vision e5rt retry")
struct VisionRetryTests {

    @Test func classifiesOnlyTheE5rtCaseOfTheReaderDomain() {
        #expect(VisionRetry.isTransient(FakeReaderError.e5rtError("x", 13)))
        #expect(!VisionRetry.isTransient(FakeReaderError.otherError("e5rtError")))
        #expect(!VisionRetry.isTransient(UnrelatedError()))
        #expect(!VisionRetry.isTransient(NSError(domain: "VNErrorDomain", code: 1)))
        #expect(!VisionRetry.isTransient(CancellationError()))
    }

    @Test func retriesOnceAfterTheTransientErrorAndSucceeds() throws {
        let performer = FlakyPerformer(failures: 1)
        #expect(try performer.runBlocking() == "text")
        #expect(performer.attempts == 2)
        #expect(performer.sleeps == [VisionRetry.pause])
        #expect(performer.reports == [true])
    }

    @Test func doesNotRetryOtherErrors() {
        let performer = FlakyPerformer(failures: 1, failure: FakeReaderError.otherError("model missing"))
        #expect(throws: FakeReaderError.self) { try performer.runBlocking() }
        #expect(performer.attempts == 1)
        #expect(performer.sleeps.isEmpty)
        #expect(performer.reports.isEmpty)
    }

    @Test func givesUpAfterTheSecondTransientFailure() {
        let performer = FlakyPerformer(failures: 5)
        #expect { try performer.runBlocking() } throws: { VisionRetry.isTransient($0) }
        #expect(performer.attempts == 2)
        #expect(performer.reports == [false])
    }

    @Test func aDifferentSecondFailureIsThrownButNotReportedAsTransient() async {
        let blocking = FlakyPerformer(failures: 2, laterFailure: UnrelatedError())
        #expect(throws: UnrelatedError.self) { try blocking.runBlocking() }
        #expect(blocking.attempts == 2)
        #expect(blocking.reports.isEmpty)

        let suspending = FlakyPerformer(failures: 2, laterFailure: UnrelatedError())
        await #expect(throws: UnrelatedError.self) { try await suspending.runAsync() }
        #expect(suspending.attempts == 2)
        #expect(suspending.reports.isEmpty)
    }

    @Test func cancellationStopsTheRetry() async {
        let performer = FlakyPerformer(failures: 1)
        performer.cancelOnFailure = true
        let outcome = await Task { try performer.runBlocking() }.result
        #expect(throws: CancellationError.self) { try outcome.get() }
        #expect(performer.attempts == 1)
        #expect(performer.sleeps.isEmpty)
    }

    @Test func asyncVariantRetriesOnceAndGivesUpAfterTheSecondFailure() async throws {
        let recovering = FlakyPerformer(failures: 1)
        #expect(try await recovering.runAsync() == "text")
        #expect(recovering.attempts == 2)
        #expect(recovering.sleeps == [VisionRetry.pause])
        #expect(recovering.reports == [true])

        let stuck = FlakyPerformer(failures: 5)
        await #expect { try await stuck.runAsync() } throws: { VisionRetry.isTransient($0) }
        #expect(stuck.attempts == 2)
        #expect(stuck.reports == [false])
    }

    @Test func asyncVariantDoesNotRetryOtherErrorsAndHonoursCancellation() async {
        let unrelated = FlakyPerformer(failures: 1, failure: UnrelatedError())
        await #expect(throws: UnrelatedError.self) { try await unrelated.runAsync() }
        #expect(unrelated.attempts == 1)

        let cancelled = FlakyPerformer(failures: 1)
        cancelled.cancelOnFailure = true
        let outcome = await Task { try await cancelled.runAsync() }.result
        #expect(throws: CancellationError.self) { try outcome.get() }
        #expect(cancelled.attempts == 1)
        #expect(cancelled.sleeps.isEmpty)
    }

    @Test func blockingPauseEndsEarlyWhenCancelled() async {
        // Timed inside the task: on a busy Mac the task itself can take over a second to start.
        let (outcome, elapsed) = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let start = ContinuousClock.now
            let outcome = Result { try VisionRetry.sleepUnlessCancelled(.seconds(5)) }
            return (outcome, ContinuousClock.now - start)
        }.value
        #expect(throws: CancellationError.self) { try outcome.get() }
        #expect(elapsed < .seconds(1))
    }
}
