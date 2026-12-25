import XCTest
import LocalLLMClient
import Synchronization
@testable import TonamoxCore

/// ``ToolTurnEngine`` on scripted clients: a prompt stopped while it is read, and a client that stops decoding.
@MainActor
final class ToolTurnEngineTests: XCTestCase {

    private typealias Engine = ToolTurnEngine<ScriptedClient>

    /// Like a `LlamaClient`: reading a prompt drops what an earlier reply left queued, and a failed read stays queued.
    private final class ScriptedClient: ToolTurnClient {
        struct State {
            var isDead = false
            var prompts: [String] = []
            var hasQueuedTokens = false
            var flushes = 0
        }

        private let guarded: Mutex<State>
        let reply: [String]
        /// Tokens a prompt may have, one per character.
        let window: Int
        /// Called while a prompt is read.
        let whileReading: @Sendable () -> Void
        /// Whether the reply fails after its pieces, which also ends the client.
        let failsAtTheEnd: Bool

        init(isDead: Bool = false, reply: [String] = ["Ok"], window: Int = 4096, failsAtTheEnd: Bool = false,
             whileReading: @escaping @Sendable () -> Void = {}) {
            guarded = Mutex(State(isDead: isDead))
            self.reply = reply
            self.window = window
            self.failsAtTheEnd = failsAtTheEnd
            self.whileReading = whileReading
        }

        var prompts: [String] { guarded.withLock { $0.prompts } }
        var flushes: Int { guarded.withLock { $0.flushes } }

        func die() { guarded.withLock { $0.isDead = true } }

        func replyStream(to prompt: String) async throws -> AsyncThrowingStream<StreamingChunk, any Error> {
            whileReading()
            if Task.isCancelled { throw LLMError.cancelled }
            guard prompt.count <= window else {
                throw LLMError.failedToDecode(reason: "context size exceeded[\(window) < \(prompt.count)]")
            }
            try guarded.withLock { state in
                state.hasQueuedTokens = state.isDead
                if state.isDead { throw LLMError.failedToDecode(reason: "batch decode failed") }
                state.prompts.append(prompt)
            }
            let (stream, sink) = AsyncThrowingStream<StreamingChunk, any Error>.makeStream()
            reply.forEach { sink.yield(.text($0)) }
            if failsAtTheEnd { die() }
            sink.finish(throwing: failsAtTheEnd ? LLMError.failedToDecode(reason: "batch decode failed") : nil)
            return stream
        }

        func flushQueuedTokens() async -> Bool {
            guarded.withLock {
                $0.flushes += 1
                return !($0.isDead && $0.hasQueuedTokens)
            }
        }
    }

    /// What the engine did to replace its client.
    private final class Remakes: Sendable {
        private struct State {
            weak var first: ScriptedClient?
            var count = 0
            var overlapped = false
        }

        private let guarded = Mutex(State())
        let isDead: Bool

        init(isDead: Bool = false) { self.isDead = isDead }

        var count: Int { guarded.withLock { $0.count } }
        var overlapped: Bool { guarded.withLock { $0.overlapped } }

        func watch(_ client: ScriptedClient) { guarded.withLock { $0.first = client } }

        func make() -> ScriptedClient {
            guarded.withLock {
                $0.count += 1
                $0.overlapped = $0.overlapped || $0.first != nil
            }
            return ScriptedClient(isDead: isDead)
        }
    }

    private static func makeEngine(_ client: ScriptedClient, _ remakes: Remakes) -> Engine {
        remakes.watch(client)
        return Engine(windowSize: client.window, sampling: .greedy,
                      renderer: LlamaPromptRenderer(template: nil, tools: []),
                      client: client) { remakes.make() }
    }

    private static func turn(_ text: String, on engine: Engine, maxTokens: Int = 64) async throws -> String {
        try await Task {
            try await engine.respond(to: [.user(text)], sampling: .greedy, maxTokens: maxTokens,
                                     shouldStop: nil) { _ in }.text
        }.value
    }

    private nonisolated static let cancelCurrentTask: @Sendable () -> Void = { withUnsafeCurrentTask { $0?.cancel() } }

    func testAPromptStoppedWhileItIsReadThrowsACancellationAndKeepsTheClient() async throws {
        let remakes = Remakes()
        let client = ScriptedClient(whileReading: Self.cancelCurrentTask)
        let engine = Self.makeEngine(client, remakes)
        do {
            _ = try await Self.turn("Hi", on: engine)
            XCTFail("the turn was cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(remakes.count, 0)
        XCTAssertEqual(client.flushes, 1)
        XCTAssertTrue(engine.modelResources === client)
    }

    func testATurnThatReadNoPromptForgetsTheHistoryOfTheOneBefore() async throws {
        let stops = Mutex(false)
        let client = ScriptedClient(whileReading: { if stops.withLock({ $0 }) { Self.cancelCurrentTask() } })
        let engine = Self.makeEngine(client, Remakes())
        _ = try await Self.turn("Hi", on: engine)
        XCTAssertEqual(engine.lastHistory, [.user("Hi")])
        stops.withLock { $0 = true }
        _ = try? await Self.turn("Again", on: engine)
        XCTAssertEqual(engine.lastHistory, [])
    }

    func testAClientThatDiedDuringAStopIsReplacedByTheNextTurn() async throws {
        let remakes = Remakes()
        let stops = Mutex(true)
        let engine = Self.makeEngine(
            ScriptedClient { if stops.withLock({ $0 }) { Self.cancelCurrentTask() } }, remakes)
        _ = try? await Self.turn("Hi", on: engine)
        stops.withLock { $0 = false }
        (engine.modelResources as? ScriptedClient)?.die()

        let text = try await Self.turn("Again", on: engine)
        XCTAssertEqual(text, "Ok")
        XCTAssertEqual(remakes.count, 1)
        XCTAssertEqual(engine.rebuildCount, 1)
        XCTAssertFalse(remakes.overlapped, "the old client is freed first")
    }

    func testAClientThatDiedBehindACutReplyIsReplacedByTheNextTurn() async throws {
        let remakes = Remakes()
        let engine = Self.makeEngine(ScriptedClient(reply: ["a", "b", "c"], failsAtTheEnd: true), remakes)
        let cut = try await Self.turn("Hi", on: engine, maxTokens: 1)
        XCTAssertEqual(cut, "a")
        let text = try await Self.turn("Again", on: engine)
        XCTAssertEqual(text, "Ok")
        XCTAssertEqual(remakes.count, 1)
        XCTAssertFalse(remakes.overlapped)
    }

    // MARK: - Released while its client loads again

    /// A turn whose dead client is being replaced; the load ends when the test calls ``finish(_:)``.
    @MainActor
    private final class Reload {
        private(set) weak var reloading: Engine?
        let turn: Task<String, any Error>
        private let load: AsyncStream<ScriptedClient>.Continuation

        init() async throws {
            let (loaded, load) = AsyncStream<ScriptedClient>.makeStream()
            let (loading, signal) = AsyncStream<Void>.makeStream()
            let engine = Engine(windowSize: 4096, sampling: .greedy,
                                renderer: LlamaPromptRenderer(template: nil, tools: []),
                                client: ScriptedClient(isDead: true)) {
                signal.yield()
                for await client in loaded { return client }
                throw CancellationError()
            }
            turn = Task { try await ToolTurnEngineTests.turn("Hi", on: engine) }
            reloading = engine
            self.load = load
            for await _ in loading.prefix(1) {}
        }

        func finish(_ client: ScriptedClient) { load.yield(client) }
        func fail() { load.finish() }
    }

    func testAnEngineReleasedWhileItsClientLoadsIsWaitedForUntilItsTurnEnds() async throws {
        let reload = try await Reload()
        let tracker = ModelReleaseTracker()
        tracker.hold(try XCTUnwrap(reload.reloading), for: .seconds(60))
        XCTAssertTrue(tracker.hasUnreleasedModels)
        let during = await tracker.awaitRelease(timeout: .milliseconds(20))
        XCTAssertEqual(during, .timedOut)

        reload.finish(ScriptedClient())
        let text = try await reload.turn.value
        XCTAssertEqual(text, "Ok")
        let after = await tracker.awaitRelease(timeout: .seconds(5))
        XCTAssertEqual(after, .released)
        XCTAssertNil(reload.reloading)
    }

    func testAnEngineReleasedBeforeItsClientFailsLoadsNoOther() async throws {
        for deadline in [Duration.seconds(60), .zero] {
            let (reading, signal) = AsyncStream<Void>.makeStream()
            let released = DispatchSemaphore(value: 0)
            let remakes = Remakes()
            let client = ScriptedClient(isDead: true) {
                signal.yield()
                released.wait()
            }
            var engine: Engine? = Self.makeEngine(client, remakes)
            let turn = Task { [engine = try XCTUnwrap(engine)] in try await Self.turn("Hi", on: engine) }
            for await _ in reading.prefix(1) {}
            let tracker = ModelReleaseTracker()
            tracker.hold(try XCTUnwrap(engine), for: deadline)
            engine = nil
            released.signal()
            do {
                _ = try await turn.value
                XCTFail("its model was released")
            } catch TonamoxError.modelNotLoaded {}
            XCTAssertEqual(remakes.count, 0, "\(deadline)")
        }
    }

    func testAnEngineReleasedBetweenTwoRepliesLoadsNoOtherClient() async throws {
        let remakes = Remakes()
        let client = ScriptedClient()
        let engine = Self.makeEngine(client, remakes)
        _ = try await Self.turn("Hi", on: engine)
        ModelReleaseTracker().hold(engine)
        client.die()
        do {
            _ = try await Self.turn("Again", on: engine)
            XCTFail("its model was released")
        } catch TonamoxError.modelNotLoaded {}
        XCTAssertEqual(remakes.count, 0)
    }

    /// The new client can outlive the engine, in the decode of a cut reply.
    func testAClientLoadedAfterTheDeadlineOfItsReleaseIsWaitedForToo() async throws {
        let reload = try await Reload()
        let tracker = ModelReleaseTracker()
        tracker.hold(try XCTUnwrap(reload.reloading), for: .zero)
        var decoding: ScriptedClient? = ScriptedClient()
        if let decoding { reload.finish(decoding) }
        _ = try await reload.turn.value
        let during = await tracker.awaitRelease(timeout: .milliseconds(50))
        XCTAssertEqual(during, .timedOut)
        XCTAssertNotNil(decoding)
        decoding = nil
        let after = await tracker.awaitRelease(timeout: .seconds(5))
        XCTAssertEqual(after, .released)
    }

    func testAnEngineWhoseClientFailsToLoadIsReleased() async throws {
        let reload = try await Reload()
        let tracker = ModelReleaseTracker()
        tracker.hold(try XCTUnwrap(reload.reloading), for: .seconds(60))
        reload.fail()
        _ = try? await reload.turn.value
        let after = await tracker.awaitRelease(timeout: .seconds(5))
        XCTAssertEqual(after, .released)
        XCTAssertNil(reload.reloading)
    }

    func testAReplacedClientThatFailsTooEndsTheTurn() async throws {
        let remakes = Remakes(isDead: true)
        let engine = Self.makeEngine(ScriptedClient(isDead: true), remakes)
        do {
            _ = try await Self.turn("Hi", on: engine)
            XCTFail("neither client can decode")
        } catch {
            XCTAssertTrue(LlamaDecodeFailure.matches(error), "\(error)")
        }
        XCTAssertEqual(remakes.count, 1)
    }

    func testATurnAtAnotherSamplingThanTheLoadIsRefusedBeforeItDecodes() async throws {
        let remakes = Remakes()
        let client = ScriptedClient()
        let engine = Self.makeEngine(client, remakes)
        do {
            _ = try await engine.respond(to: [.user("Hi")], sampling: .warm, maxTokens: 4, shouldStop: nil) { _ in }
            XCTFail("the client samples at the values it was loaded with")
        } catch LLMError.unsupportedOperation {}
        XCTAssertEqual(client.prompts, [])
        XCTAssertEqual(remakes.count, 0)
    }

    func testAnOverflowIsTrimmedWithoutANewClient() async throws {
        let remakes = Remakes()
        let client = ScriptedClient(window: 60)
        let engine = Self.makeEngine(client, remakes)
        let long: [LlamaChatMessage] = [.user("Tell me about bees and wasps"), .assistant("Both of them sting"),
                                        .user("Which stings more?")]
        let reply = try await engine.respond(to: long, sampling: .greedy, maxTokens: 4, shouldStop: nil) { _ in }
        XCTAssertEqual(reply.history, [long[2]])
        XCTAssertEqual(remakes.count, 0)
        XCTAssertEqual(client.prompts.count, 1)
        XCTAssertGreaterThan(client.flushes, 0)
    }
}
