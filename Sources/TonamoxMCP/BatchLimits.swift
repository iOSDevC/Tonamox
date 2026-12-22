import Foundation
import Synchronization

/// Per-call caps shared by the tools.
public struct BatchLimits: Sendable {
    /// No new item starts after this.
    public var softDeadline: Duration = .seconds(40)
    /// The call answers by this time with what it has; Codex's default tool timeout is 60 s.
    public var hardDeadline: Duration = .seconds(50)
    public var characterCap = 40_000
    public var maxFilesPerCall = 100
    public var maxFileBytes = 20 * 1_048_576
    public var maxPixels = 40_000_000
    public var maxPDFPagesPerCall = 20
    public var maxPDFPagesRead = 200
    public var maxDepth = 4
    public var maxWalkEntries = FileSandbox.maxWalkEntries
    public var maxTextFileBytes = 1_048_576
    public var maxTextFiles = 200
    public var maxTextsBytes = 1_048_576
    public var embeddedCharacters = 4_000

    public static let standard = BatchLimits()

    public init() {}
}

/// Measures one call against its soft deadline.
struct BatchClock: Sendable {
    private let start = ContinuousClock.now
    let softDeadline: Duration

    var pastSoftDeadline: Bool { ContinuousClock.now - start >= softDeadline }
}

/// Answers by `limit` even when `work` is stuck inside a synchronous OS call. The late work is cancelled, its result
/// dropped, and it is counted in `abandoned` until it returns: nothing bounds how long one PDF page takes to draw.
enum DeadlineRace {
    private enum Outcome {
        case pending, finished, timedOut
    }

    static func run<Value: Sendable>(limit: Duration, abandoned: AbandonedWork,
                                     work: @escaping @Sendable () async -> Value,
                                     onTimeout: @escaping @Sendable () -> Value) async -> Value {
        let outcome = Mutex(Outcome.pending)
        let worker = Task { await work() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Value, Never>) in
                let timer = Task {
                    guard (try? await Task.sleep(for: limit)) != nil else { return }
                    worker.cancel()
                    let first = outcome.withLock { state -> Bool in
                        guard state == .pending else { return false }
                        state = .timedOut
                        abandoned.began()
                        return true
                    }
                    if first { continuation.resume(returning: onTimeout()) }
                }
                Task {
                    let value = await worker.value
                    timer.cancel()
                    let first = outcome.withLock { state -> Bool in
                        guard state == .pending else { return false }
                        state = .finished
                        return true
                    }
                    if first {
                        continuation.resume(returning: value)
                    } else {
                        abandoned.ended()
                    }
                }
            }
        } onCancel: {
            worker.cancel()
        }
    }
}

/// Work a deadline gave up on that is still running on a pool thread. While `limit` of them run, new page and
/// text calls answer busy, so retries of a page that never finishes cannot pin every cooperative thread.
final class AbandonedWork: Sendable {
    static let shared = AbandonedWork()

    private let running = Mutex(0)
    let limit: Int

    init(limit: Int = 1) {
        self.limit = limit
    }

    var isFull: Bool { running.withLock { $0 >= limit } }

    func began() { running.withLock { $0 += 1 } }

    func ended() { running.withLock { $0 -= 1 } }

    static let busyResult = ToolCallResult.failure(
        "Busy: an earlier call is still finishing past its deadline. Retry later.")
}

/// Batch state shared between the worker and the hard-deadline answer.
final class BatchProgress: Sendable {
    private struct State {
        var output: BatchOutput
        var nextOffset: Int?
        var nextPage: Int?
        var sealed = false
    }

    private let locked: Mutex<State>

    init(_ output: BatchOutput) {
        locked = Mutex(State(output: output))
    }

    /// Runs `change` unless the hard deadline already answered.
    func update(_ change: (inout BatchOutput) -> Void) {
        locked.withLock { current in
            guard !current.sealed else { return }
            change(&current.output)
        }
    }

    func read<Value>(_ body: (BatchOutput) -> Value) -> Value {
        locked.withLock { body($0.output) }
    }

    /// Where the hard deadline resumes: the item being worked on.
    func mark(offset: Int, page: Int?) {
        locked.withLock { current in
            guard !current.sealed else { return }
            current.nextOffset = offset
            current.nextPage = page
        }
    }

    /// Freezes the output and renders it as stopped by the hard deadline.
    func sealForHardDeadline() -> String {
        locked.withLock { current in
            current.sealed = true
            var output = current.output
            output.status["stopped"] = .string("hard_deadline")
            if let offset = current.nextOffset { output.status["next_offset"] = .int(Int64(offset)) }
            if let page = current.nextPage { output.status["next_page_offset"] = .int(Int64(page)) }
            return output.render()
        }
    }

    func render() -> String {
        locked.withLock { $0.output.render() }
    }
}
