import LocalLLMClientLlama
import Synchronization
import XCTest
@testable import TonamoxCore

/// Needs TONAMOX_MOE_TEST_MODEL, as ``ExpertCacheLiveTests``. Turns on a loaded backend: cancelled while llama.cpp
/// reads their prompt, with the experts on the CPU, where a prompt takes long enough; and repeated.
@MainActor
final class GGUFPromptStopLiveTests: ExpertCacheLiveTestCase {
    private static let promptTokens = 3500

    private func loadedBackend() async throws -> LlamaCppBackend {
        let model = try model(cacheMiB: nil, reads: .mapped).withContextWindow(4096)
        let backend = LlamaCppBackend(model: model, sampling: Self.greedy, experts: .cpu)
        try await backend.load { _ in }
        addTeardownBlock { @MainActor in
            backend.unload()
            await backend.awaitRelease()
        }
        return backend
    }

    func testACancelledPromptFreesTheContextEarlyAndTheNextTurnReadsAllOfIt() async throws {
        let backend = try await loadedBackend()
        let engine = try XCTUnwrap(backend.turnEngine as? LlamaTurnEngine)
        engine.reusesPromptCache = false
        let messages: [LlamaChatMessage] = [.user(prompt(tokens: Self.promptTokens))]
        let clock = ContinuousClock()
        var expected = ""
        let full = try await clock.measure {
            expected = try await engine.respond(to: messages, sampling: Self.greedy, maxTokens: 1,
                                                shouldStop: nil) { _ in }.text
            try await engine.waitForDecoder()
        }

        let turn = Task { @MainActor in
            try await engine.respond(to: messages, sampling: Self.greedy, maxTokens: 1, shouldStop: nil) { _ in }.text
        }
        try await Task.sleep(for: full / 4)
        let cancelled = clock.now
        turn.cancel()
        let stopped = try? await turn.value
        try await engine.waitForDecoder()
        let wait = clock.now - cancelled
        print("full turn \(full), context free \(wait) after the cancel")
        XCTAssertEqual(stopped ?? "", "")
        XCTAssertLessThan(wait, full / 2)

        let next = try await engine.respond(to: messages, sampling: Self.greedy, maxTokens: 1, shouldStop: nil) { _ in }
        XCTAssertEqual(next.text, expected)
        XCTAssertEqual(next.reusedBytes, 0)
        XCTAssertEqual(engine.rebuildCount, 0)
    }

    func testAGreedyTurnRepeatsItself() async throws {
        let backend = try await loadedBackend()
        let engine = try XCTUnwrap(backend.turnEngine)
        let messages: [LlamaChatMessage] = [.user(prompt(tokens: 60))]
        var replies: [String] = []
        for _ in 1...2 {
            let reply = try await engine.respond(to: messages, sampling: Self.greedy, maxTokens: Self.replyTokens,
                                                 shouldStop: nil) { _ in }
            replies.append(reply.text)
        }
        XCTAssertFalse(replies[0].isEmpty)
        XCTAssertEqual(replies[0], replies[1])
    }

    func testOneContextFollowsEachTurnsTemperature() async throws {
        let backend = try await loadedBackend()
        let engine = try XCTUnwrap(backend.turnEngine as? LlamaTurnEngine)
        let messages: [LlamaChatMessage] = [.user(prompt(tokens: 60))]
        var replies: [String] = []
        for sampling in [Self.greedy, SamplingSettings(temperature: 1, topP: 0.9), Self.greedy] {
            let reply = try await engine.respond(to: messages, sampling: sampling, maxTokens: Self.replyTokens,
                                                 shouldStop: nil) { _ in }
            try await engine.waitForDecoder()
            XCTAssertEqual(engine.contextForTesting?.temperature, sampling.temperature)
            XCTAssertEqual(engine.contextForTesting?.topP, sampling.topP)
            replies.append(reply.text)
        }
        XCTAssertFalse(replies[0].isEmpty)
        XCTAssertNotEqual(replies[1], replies[0], "temperature 1 on random weights")
        XCTAssertEqual(replies[2], replies[0])
        XCTAssertEqual(engine.rebuildCount, 0)
    }

    func testLlamaCppAllocatesOneOutputRow() async throws {
        let rows = Mutex<[String]>([])
        setLlamaLog { @Sendable _, text in
            if text.contains("n_outputs_max ") { rows.withLock { $0.append(text) } }
        }
        defer { setLlamaVerbose(false) }
        _ = try await loadedBackend()
        let logged = rows.withLock { $0 }
        XCTAssertEqual(logged.map { $0.split(separator: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines) },
                       ["1"])
    }

    func testAConstrainedCallCancelledWhileItReadsThrowsACancellation() async throws {
        let backend = try await loadedBackend()
        let prompt = prompt(tokens: Self.promptTokens)
        let constraint = GenerationConstraint.grammar(gbnf: #"root ::= "yes""#, root: "root")
        let generate = { @MainActor in
            try await backend.generate(prompt: prompt, systemPrompt: nil, maxTokens: 1, constraint: constraint) { _ in }
        }
        let full = try await ContinuousClock().measure { _ = try await generate() }
        let call = Task { @MainActor in try await generate() }
        try await Task.sleep(for: full / 2)
        call.cancel()
        do {
            _ = try await call.value
            XCTFail("the call was cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}
