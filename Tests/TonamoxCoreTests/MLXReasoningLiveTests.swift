#if canImport(MLXLLM) && !targetEnvironment(simulator)
import MLXLMCommon
import XCTest
@testable import TonamoxCore

/// Needs TONAMOX_MLX_REASONING_SNAPSHOT: the repo id of an MLX text reasoning model whose snapshot is already
/// complete under the storage root (e.g. `mlx-community/Qwen3-0.6B-4bit`). It skips otherwise, so it never downloads.
/// Greedy sampling; replies are printed.
@MainActor
final class MLXReasoningLiveTests: XCTestCase {

    private static let snapshotVariable = "TONAMOX_MLX_REASONING_SNAPSHOT"
    private static let greedy = SamplingSettings(temperature: 0, topP: 1)
    private static let question = "A train leaves at 9:40 and arrives at 13:05. How long is the trip? Answer briefly."

    /// The budget closes the block, the sentence stays hidden, and an answer follows.
    func testASmallBudgetEndsWithAnAnswer() async throws {
        let backend = try await loadBackend()
        let reply = try await backend.generate(prompt: Self.question, systemPrompt: nil, maxTokens: 96,
                                               reasoning: .budgeted(32)) { _ in }
        let turn = try XCTUnwrap(backend.lastReasoningTurn)
        let split = ReasoningSplitter.split(reply)
        print("---- budget 32: \(turn)\n\(reply)\n----")

        XCTAssertTrue(backend.reasoningSupport.enforcesBudget)
        XCTAssertTrue(turn.wasCut, reply)
        XCTAssertLessThanOrEqual(turn.reasoningTokens, 34)
        XCTAssertTrue(split.hasReasoning)
        XCTAssertFalse(split.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reply)
        XCTAssertFalse(reply.contains("Considering the limited time"), "the forced sentence is not shown")
    }

    func testThinkingOffGivesNoReasoning() async throws {
        let backend = try await loadBackend()
        let reply = try await backend.generate(prompt: Self.question, systemPrompt: nil, maxTokens: 96,
                                               reasoning: .disabled) { _ in }
        let turn = try XCTUnwrap(backend.lastReasoningTurn)
        print("---- thinking off: \(turn)\n\(reply)\n----")

        XCTAssertTrue(turn.renderedWithoutThinking)
        XCTAssertFalse(turn.wasCut)
        XCTAssertFalse(ReasoningSplitter.split(reply).hasReasoning, reply)
        XCTAssertFalse(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// The tag the profile reports for each setting is the tail of the prompt the processor really builds.
    func testTheProfileTagMatchesThePromptTail() async throws {
        let backend = try await loadBackend()
        for options in [ReasoningOptions.automatic, .disabled, .enabled] {
            let tail = try await promptTail(of: backend, options: options)
            let expected = GGUFReasoningProfile.tagOpened(byPrompt: tail)
            print("---- \(options.thinking): tag \(expected ?? "none"), tail \(tail.debugDescription)")
            XCTAssertEqual(backend.promptOpenedReasoningTag(for: options), expected, tail)
        }
    }

    /// The load-time render is the processor's prompt; on Qwen3 thinking off renders a closed block.
    func testTheProfileRenderIsTheProcessorsPrompt() async throws {
        let backend = try await loadBackend()
        let container = try XCTUnwrap(backend.containerForTesting)
        for thinking in [nil, false, true] as [Bool?] {
            let key = GGUFReasoningProfile.RenderKey(thinking: thinking, effort: nil)
            let rendered = try await container.perform { (context: ModelContext) in
                try MLXBackend.promptRenderer(context.tokenizer)(key, false)
            }
            let options = ReasoningOptions(thinking: thinking.map { $0 ? .enabled : .disabled } ?? .automatic)
            let processed = try await prompt(of: backend, options: options)
            XCTAssertEqual(rendered, processed, "\(thinking as Any)")
            if thinking == false { XCTAssertTrue(rendered.contains("</think>"), rendered) }
        }
    }

    /// The forced close encodes `</think>` as the one token the model writes.
    func testTheClosingTagIsOneToken() async throws {
        let backend = try await loadBackend()
        let container = try XCTUnwrap(backend.containerForTesting)
        let (single, encoded) = await container.perform { (context: ModelContext) in
            let closing = ReasoningBudgetMeter.closing("</think>", budget: 32).decoded
            return (context.tokenizer.convertTokenToId("</think>"),
                    context.tokenizer.encode(text: closing, addSpecialTokens: false))
        }
        let id = try XCTUnwrap(single)
        XCTAssertEqual(encoded.filter { $0 == id }.count, 1, "\(encoded)")
    }

    /// After a forced close the cache holds the forced tokens too, so the next turn reuses the prompt.
    func testTheNextTurnReusesTheCacheAfterACut() async throws {
        let backend = try await loadBackend()
        let first = try await backend.generate(messages: [["role": "user", "content": Self.question]],
                                               maxTokens: 64, reasoning: .budgeted(16)) { _ in }
        XCTAssertEqual(backend.lastReasoningTurn?.wasCut, true, first)
        let history = [
            ["role": "user", "content": Self.question], ["role": "assistant", "content": first],
            ["role": "user", "content": "And in minutes?"],
        ]
        let second = try await backend.generate(messages: history, maxTokens: 64, reasoning: .budgeted(16)) { _ in }
        let stats = try XCTUnwrap(backend.lastGenerationStats)
        print("---- second turn: reused \(stats.cachedPromptTokens ?? 0)\n\(second)\n----")

        XCTAssertGreaterThan(stats.cachedPromptTokens ?? 0, 0)
        XCTAssertFalse(ReasoningSplitter.split(second).answer.isEmpty, second)
    }

    // MARK: - Helpers

    private func promptTail(of backend: MLXBackend, options: ReasoningOptions) async throws -> String {
        String(try await prompt(of: backend, options: options).suffix(40))
    }

    private func prompt(of backend: MLXBackend, options: ReasoningOptions) async throws -> String {
        let container = try XCTUnwrap(backend.containerForTesting)
        let probed = backend.templateReasoningForTesting
        let context = MLXReasoningContext(options: options, template: probed, maxTokens: 16, enforcesBudget: true)
        let variables = context.additionalContext
        return try await container.perform { (context: ModelContext) in
            let input = try await context.processor.prepare(
                input: UserInput(messages: [["role": "user", "content": "Hi"]], additionalContext: variables))
            let ids = input.text.tokens.asArray(Int.self)
            return context.tokenizer.decode(tokenIds: ids, skipSpecialTokens: false)
        }
    }

    private func snapshotModel() throws -> Model {
        guard let repoID = ProcessInfo.processInfo.environment[Self.snapshotVariable], !repoID.isEmpty else {
            throw XCTSkip("Set \(Self.snapshotVariable) to the repo id of a complete MLX snapshot "
                          + "(e.g. mlx-community/Qwen3-0.6B-4bit) to run the MLX reasoning tests.")
        }
        let folder = "huggingface/hub/models--\(repoID.replacingOccurrences(of: "/", with: "--"))/snapshots/main"
        let marker = ModelStorage.rootDirectory.appending(path: folder).appending(path: ".complete")
        guard FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) else {
            throw XCTSkip("\(repoID) is not complete under the storage root; this test never downloads")
        }
        return Model(id: "live_mlx_reasoning", repoID: repoID, displayName: repoID, category: .text, domain: nil,
                     docTags: false, format: .mlx, approximateSizeMB: 400, isUncensored: false, license: nil,
                     ggufFilename: nil, defaultDocumentPrompt: nil, numLayers: 28, kvHeads: 8, headDim: 128,
                     kvLayers: nil, experts: nil, maxContextLength: nil, downloadURL: nil, localFileURL: nil)
    }

    private func loadBackend() async throws -> MLXBackend {
        let backend = MLXBackend(model: try snapshotModel(), sampling: Self.greedy)
        try await backend.load { _ in }
        addTeardownBlock { @MainActor in backend.unload() }
        return backend
    }
}
#endif
