import XCTest
import LocalLLMClient
@testable import TonamoxCore

/// ``GGUFTurnCore`` on scripted contexts when its task is cancelled, and when a context stops decoding: what the
/// stopped turn reports, what the next one reads, and how often the model is loaded again.
final class GGUFTurnStopTests: XCTestCase {

    private typealias Cache = GGUFTurnCoreTests.ScriptedTurnCache
    private typealias Core = GGUFTurnCore<Cache>

    private static let reuse = GGUFPromptReuse(
        boundaries: ["<|im_start|>", "<|im_end|>", "<|endoftext|>", "<think>", "</think>"])
    private static let renderer = LlamaPromptRenderer(template: """
    {% for message in messages %}\
    {{ '<|im_start|>' + message['role'] + '\\n' + message['content'] + '<|im_end|>' + '\\n' }}\
    {% endfor %}{% if add_generation_prompt %}{{ '<|im_start|>assistant\\n' }}{% endif %}
    """)
    private static let firstTurn: [LlamaChatMessage] = [.system("Be brief."), .user("Hi there")]
    private static let otherTurn: [LlamaChatMessage] = [.system("Be long."), .user("Tell me about bees")]

    /// Builds the core's contexts and keeps only the last one, as the core does.
    private final class Factory {
        private(set) var made = 0
        private(set) weak var last: Cache?
        /// Whether the context before was still alive when each one was made.
        private(set) var overlapped = false
        var window = 4096
        /// Contexts from this one on, counted from 1, cannot decode.
        var deadFrom = Int.max
        var reply = ["Ok"]
        var willMake: (() -> Void)?

        func make() -> Cache {
            willMake?()
            overlapped = overlapped || last != nil
            made += 1
            let cache = Cache(reuse: GGUFTurnStopTests.reuse, window: window)
            cache.chunkSize = 8
            cache.isDead = made >= deadFrom
            cache.script = reply
            last = cache
            return cache
        }
    }

    private struct Ran {
        var prefill: Core.Prefill?
        var completed = false
        var raw = ""
        var error: (any Error)?

        var resident: String { (prefill?.prompt ?? "") + raw }
    }

    private static func makeFactory(reply: [String]) -> Factory {
        let factory = Factory()
        factory.reply = reply
        return factory
    }

    private static func makeCore(_ factory: Factory) throws -> Core {
        try Core(windowSize: factory.window, reuse: reuse) { factory.make() }
    }

    /// Runs in a task of its own, which a script may cancel.
    private static func run(_ messages: [LlamaChatMessage], on core: Core, resident: String? = nil, maxTokens: Int = 64,
                            reasoning: ReasoningPlan = .automatic) async -> Ran {
        let held = resident.map { Core.Resident(text: $0, sampling: .greedy) }
        let request = Core.Request(messages: messages, sampling: .greedy, maxTokens: maxTokens, renderer: renderer,
                                   resident: held, reasoning: reasoning)
        let (events, sink) = AsyncThrowingStream<Core.Event, any Error>.makeStream()
        await Task { await core.run(request, into: sink) }.value
        var ran = Ran()
        do {
            for try await event in events {
                switch event {
                case .prefilled(let report): ran.prefill = report
                case .piece(_, let decoded, _): ran.raw += decoded
                case .completed: ran.completed = true
                case .reasoning: break
                }
            }
        } catch {
            ran.error = error
        }
        return ran
    }

    private static func cancelCurrentTask() { withUnsafeCurrentTask { $0?.cancel() } }

    private func assertRebuiltOnce(_ turn: Ran, _ factory: Factory, _ message: String = "",
                                   line: UInt = #line) throws {
        XCTAssertNil(turn.error, message, line: line)
        XCTAssertTrue(turn.completed, message, line: line)
        XCTAssertEqual(turn.raw, "Ok", message, line: line)
        let prefill = try XCTUnwrap(turn.prefill, message, line: line)
        XCTAssertTrue(prefill.rebuilt, message, line: line)
        XCTAssertEqual(factory.made, 2, message, line: line)
        XCTAssertFalse(factory.overlapped, "the old context is freed first. \(message)", line: line)
        XCTAssertEqual(factory.last?.tokens, Cache.tokenize(prefill.prompt, reuse: Self.reuse) + ["Ok"], message,
                       line: line)
        XCTAssertEqual(factory.last?.steps, [.prompt, .sampling(.greedy), .reset, .sample, .sample], message,
                       line: line)
    }

    // MARK: - Stops

    func testACancelDuringAFullPrefillEndsTheTurnWithoutAnError() async throws {
        let factory = Factory()
        let core = try Self.makeCore(factory)
        factory.last?.didDecodeChunk = { if $0 == 2 { Self.cancelCurrentTask() } }
        let stopped = await Self.run(Self.firstTurn, on: core)
        XCTAssertNil(stopped.error)
        XCTAssertNil(stopped.prefill)
        XCTAssertFalse(stopped.completed)
        XCTAssertEqual(factory.last?.tokens.count, 16, "two chunks of eight")
    }

    func testTheTurnAfterAStopReadsItsWholePromptIntoAnEmptyCache() async throws {
        let factory = Factory()
        let core = try Self.makeCore(factory)
        factory.last?.didDecodeChunk = { if $0 == 2 { Self.cancelCurrentTask() } }
        _ = await Self.run(Self.firstTurn, on: core)
        factory.last?.didDecodeChunk = nil
        let next = await Self.run(Self.otherTurn, on: core)
        let prefill = try XCTUnwrap(next.prefill)
        XCTAssertEqual(prefill.reused, 0)
        XCTAssertFalse(prefill.rebuilt)
        XCTAssertEqual(factory.last?.tokens, Cache.tokenize(prefill.prompt, reuse: Self.reuse) + ["Ok"])
        XCTAssertEqual(factory.made, 1)
    }

    func testACancelDuringAResumedSuffixStartsNoFullPrefill() async throws {
        let factory = Factory()
        let core = try Self.makeCore(factory)
        let first = await Self.run(Self.firstTurn, on: core)
        let decodes = factory.last?.textDecodes.count ?? 0
        factory.last?.didDecodeChunk = { _ in Self.cancelCurrentTask() }
        let next = Self.firstTurn + [.assistant(first.raw), .user("Tell me a much longer story")]
        let stopped = await Self.run(next, on: core, resident: first.resident)
        XCTAssertNil(stopped.error)
        XCTAssertNil(stopped.prefill)
        let texts = factory.last?.textDecodes.dropFirst(decodes) ?? []
        XCTAssertFalse(texts.isEmpty)
        XCTAssertFalse(texts.contains { $0.contains("Be brief.") }, "\(texts)")
        XCTAssertGreaterThan(factory.last?.position ?? 0, 0, "the cache was not reset")
    }

    // MARK: - A context that stops decoding

    func testAContextThatDiedDuringAStopIsReplacedByTheNextTurn() async throws {
        let reasoning = ReasoningPlan(rendersWithoutThinking: false, budget: 2, openedTag: "<think>")
        let stops: [(String, (Cache) -> Void)] = [
            ("between chunks", { cache in cache.didDecodeChunk = { if $0 == 2 { Self.cancelCurrentTask() } } }),
            ("before the first sample", { cache in
                cache.didDecodeChunk = { [unowned cache] _ in
                    if cache.tokens.suffix(2) == ["t", "\n"] { Self.cancelCurrentTask() }
                }
            }),
            ("in a forced close", { cache in
                cache.willDecodeText = { if $0.contains("</think>") { Self.cancelCurrentTask() } }
            }),
        ]
        for (name, script) in stops {
            let factory = Self.makeFactory(reply: ["a", "b", "Ok"])
            let core = try Self.makeCore(factory)
            try script(XCTUnwrap(factory.last))
            let stopped = await Self.run(Self.firstTurn, on: core, reasoning: reasoning)
            XCTAssertNil(stopped.error, name)
            XCTAssertFalse(stopped.completed, name)
            XCTAssertEqual(stopped.raw, name == "in a forced close" ? "ab" : "", name)
            XCTAssertEqual(factory.last?.queued, [], name)

            factory.last?.isDead = true
            factory.reply = ["Ok"]
            let next = await Self.run(Self.otherTurn, on: core)
            try assertRebuiltOnce(next, factory, name)
        }
    }

    func testARebuiltContextThatFailsTooEndsTheTurn() async throws {
        let factory = Factory()
        factory.deadFrom = 1
        let core = try Self.makeCore(factory)
        let turn = await Self.run(Self.firstTurn, on: core)
        XCTAssertTrue(LlamaDecodeFailure.matches(try XCTUnwrap(turn.error)))
        XCTAssertNil(turn.prefill)
        XCTAssertEqual(factory.made, 2)
    }

    func testAContextCreatedInTheSameTurnIsNotReplacedAgain() async throws {
        let factory = Factory()
        factory.deadFrom = 2
        let core = try Self.makeCore(factory)
        // The queued token cannot be flushed, so the turn starts by creating a context.
        _ = factory.last?.sampleNext()
        factory.last?.isDead = true
        let turn = await Self.run(Self.firstTurn, on: core)
        XCTAssertTrue(LlamaDecodeFailure.matches(try XCTUnwrap(turn.error)))
        XCTAssertEqual(factory.made, 2)
    }

    func testACancelWhileAQueuedTokenFailsToFlushLeavesTheReloadToTheNextTurn() async throws {
        let factory = Factory()
        let core = try Self.makeCore(factory)
        _ = factory.last?.sampleNext()
        factory.last?.isDead = true
        factory.last?.willFail = Self.cancelCurrentTask
        let stopped = await Self.run(Self.firstTurn, on: core)
        XCTAssertNil(stopped.error)
        XCTAssertNil(stopped.prefill)
        XCTAssertEqual(factory.made, 1, "no model is loaded for a cancelled turn")
        try assertRebuiltOnce(await Self.run(Self.otherTurn, on: core), factory)
    }

    func testAContextThatFailedInTheMiddleOfAReplyIsReplacedByTheNextTurn() async throws {
        let factory = Factory()
        factory.reply = ["a", "b"]
        let core = try Self.makeCore(factory)
        factory.last?.didDecodeChunk = { [unowned cache = try XCTUnwrap(factory.last)] _ in
            if cache.tokens.suffix(2) == ["t", "\n"] { cache.isDead = true }
        }
        let failed = await Self.run(Self.firstTurn, on: core)
        XCTAssertTrue(LlamaDecodeFailure.matches(try XCTUnwrap(failed.error)))
        XCTAssertEqual(factory.last?.queued, ["a"])
        factory.reply = ["Ok"]
        try assertRebuiltOnce(await Self.run(Self.otherTurn, on: core), factory)
    }

    /// The decode runs in a task of its own; iOS refuses its GPU work while the main actor still handles the
    /// background notification that cancelled the turn.
    @MainActor
    func testAContextThatDiesAfterACancelIsNotReplacedWhileTheMainActorIsBusy() async throws {
        let factory = Factory()
        let engine = ContextTurnEngine(renderer: Self.renderer, core: try Self.makeCore(factory))
        let (reading, signal) = AsyncStream<Void>.makeStream()
        let resumed = DispatchSemaphore(value: 0)
        let remade = DispatchSemaphore(value: 0)
        factory.willMake = { remade.signal() }
        factory.last?.didDecodeChunk = { [unowned cache = try XCTUnwrap(factory.last)] chunk in
            guard chunk == 1 else { return }
            signal.yield()
            resumed.wait()
            cache.isDead = true
            cache.ignoresCancellation = true
        }
        let turn = Task {
            try await engine.respond(to: Self.firstTurn, sampling: .greedy, maxTokens: 8, shouldStop: nil) { _ in }
        }
        for await _ in reading.prefix(1) {}
        turn.cancel()
        resumed.signal()
        XCTAssertEqual(Self.wait(for: remade, seconds: 0.3), .timedOut, "no model is loaded for a cancelled turn")
        _ = try? await turn.value
        try await engine.waitForDecoder()
        XCTAssertEqual(factory.made, 1)
    }

    /// Blocks the thread, which `DispatchSemaphore` refuses in an async function.
    private static func wait(for semaphore: DispatchSemaphore, seconds: TimeInterval) -> DispatchTimeoutResult {
        semaphore.wait(timeout: .now() + seconds)
    }

    func testAnOverflowIsTrimmedWithoutARebuild() async throws {
        let factory = Factory()
        factory.window = 100
        let core = try Self.makeCore(factory)
        let long: [LlamaChatMessage] = [
            .user("Tell me about bees, please."), .assistant("Bees make honey in hives."),
            .user("And wasps, what do they do?"), .assistant("Wasps hunt other insects."),
            .user("Which one stings more often?"),
        ]
        let turn = await Self.run(long, on: core, maxTokens: 4)
        XCTAssertTrue(turn.completed)
        XCTAssertEqual(turn.prefill?.history, [long[4]])
        XCTAssertEqual(turn.prefill?.rebuilt, false)
        XCTAssertEqual(factory.made, 1)
    }

    func testOnlyAFailedDecodeOfAnOldContextInALiveTaskCallsForARebuild() async {
        let failed = LLMError.failedToDecode(reason: "batch decode failed")
        XCTAssertTrue(LlamaDecodeFailure.callsForRebuild(failed, isNew: false))
        XCTAssertFalse(LlamaDecodeFailure.callsForRebuild(failed, isNew: true))
        let full = LLMError.failedToDecode(reason: "context size exceeded[8 < 9]")
        XCTAssertFalse(LlamaDecodeFailure.callsForRebuild(full, isNew: false))
        XCTAssertFalse(LlamaDecodeFailure.callsForRebuild(LLMError.cancelled, isNew: false))
        let whenCancelled = await Task {
            Self.cancelCurrentTask()
            return LlamaDecodeFailure.callsForRebuild(failed, isNew: false)
        }.value
        XCTAssertFalse(whenCancelled)
    }
}
