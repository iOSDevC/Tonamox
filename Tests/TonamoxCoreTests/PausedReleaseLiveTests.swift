import XCTest
@testable import LocalLLMClientCore
@testable import LocalLLMClientLlama
@testable import TonamoxCore

/// Needs TONAMOX_MOE_TEST_MODEL, as ``ExpertCacheLiveTests``. Pauses a reply as leaving the app does on iOS.
@MainActor
final class PausedReleaseLiveTests: XCTestCase {

    func testAPausedReplyThatIsCancelledFreesItsModelWithoutResuming() async throws {
        guard let path = ProcessInfo.processInfo.environment["TONAMOX_MOE_TEST_MODEL"],
              FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("Set TONAMOX_MOE_TEST_MODEL to a small GGUF to run this test.")
        }
        let model = try XCTUnwrap(Model.from(.localFile(URL(fileURLWithPath: path)))).withContextWindow(1024)
        let backend = LlamaCppBackend(model: model)
        try await backend.load { _ in }
        try await assertAPausedReplyFreesItsModel(on: backend)
    }
}

extension XCTestCase {
    /// `backend` is loaded; its model must be freed while the reply is still paused.
    @MainActor
    func assertAPausedReplyFreesItsModel(on backend: LlamaCppBackend) async throws {
        let handler = try XCTUnwrap((backend.turnEngine as? LlamaTurnEngine)?.contextForTesting?.pauseHandler)

        let started = expectation(description: "first piece")
        started.assertForOverFulfill = false
        let reply = Task {
            try await backend.generate(prompt: "river stone", systemPrompt: nil, maxTokens: 900) { _ in
                started.fulfill()
            }
        }
        await fulfillment(of: [started], timeout: 30)
        await handler.pause()
        while await handler.waiterCount == 0 { try await Task.sleep(for: .milliseconds(1)) }

        reply.cancel()
        _ = await reply.result
        backend.unload()
        let release = await backend.awaitRelease(timeout: .seconds(5))
        XCTAssertEqual(release, .released)
        let isPaused = await handler.isPaused
        XCTAssertTrue(isPaused)
    }
}
