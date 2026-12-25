import XCTest
@testable import TonamoxCore

/// Always-on: how prompt-cache reuse reaches `GenerationStats`, the remote usage parser and the benchmark's runs.
/// No model needed.
@MainActor
final class PromptCacheMetricsTests: XCTestCase {

    // MARK: - GenerationStats

    func testStatsWithoutCacheFieldsReportThemUnknown() {
        let stats = GenerationStats(backend: .llamaCpp, source: .measured, promptTokens: 10, generatedTokens: 2,
                                    promptTime: 1, timeToFirstToken: 1, decodeTime: 1)
        XCTAssertNil(stats.cachedPromptTokens)
        XCTAssertNil(stats.cachedPromptBytes)
        XCTAssertEqual(stats.evaluatedPromptTokens, 10)
    }

    func testPrefillRateCountsOnlyEvaluatedTokens() throws {
        let stats = GenerationStats(backend: .mlx, source: .runtime, promptTokens: 100, generatedTokens: 2,
                                    promptTime: 0.5, timeToFirstToken: 0.6, decodeTime: 1, cachedPromptTokens: 80)
        XCTAssertEqual(stats.evaluatedPromptTokens, 20)
        XCTAssertEqual(try XCTUnwrap(stats.prefillTokensPerSecond), 40, accuracy: 1e-9)
    }

    func testPrefillRateIsNilWhenTheWholePromptCameFromTheCache() {
        let stats = GenerationStats(backend: .mlx, source: .runtime, promptTokens: 50, generatedTokens: 2,
                                    promptTime: 0.1, timeToFirstToken: 0.1, decodeTime: 1, cachedPromptTokens: 50)
        XCTAssertEqual(stats.evaluatedPromptTokens, 0)
        XCTAssertNil(stats.prefillTokensPerSecond)
    }

    #if canImport(MLXLLM)
    func testMLXTurnStatsCarryTheLastReplysReusedTokens() throws {
        let first = mlxOutcome(promptTokens: 30, reusedTokens: 0, promptTime: 0.3)
        let last = mlxOutcome(promptTokens: 60, reusedTokens: 40, promptTime: 0.1)
        let stats = try XCTUnwrap(MLXDecodeOutcome.stats(of: [first, last]))
        XCTAssertEqual(stats.promptTokens, 60)
        XCTAssertEqual(stats.cachedPromptTokens, 40)
        XCTAssertNil(stats.cachedPromptBytes)
    }

    private func mlxOutcome(promptTokens: Int, reusedTokens: Int, promptTime: TimeInterval) -> MLXDecodeOutcome {
        MLXDecodeOutcome(text: "x", calls: [], generatedTokens: 2, pieces: 2, finished: true,
                         promptTokens: promptTokens,
                         reusedTokens: reusedTokens, promptTime: promptTime, timeToFirstToken: promptTime,
                         decodeTime: 0.1, overflow: nil)
    }
    #endif

    // MARK: - GGUF

    func testGGUFFullPrefillReportsZeroCachedTokens() async throws {
        let engine = ReplyingTurnEngine(reply: GGUFTurnReply(text: "ok", prompt: "abcdefgh", history: [],
                                                             reusedBytes: 0))
        let stats = try await engine.measuredTurn([], sampling: .greedy, maxTokens: 8, backend: .llamaCpp,
                                                  source: .measured) { _ in }.stats
        XCTAssertEqual(stats.cachedPromptTokens, 0, "nothing reused is known exactly")
        XCTAssertEqual(stats.cachedPromptBytes, 0)
    }

    func testGGUFReuseReportsBytesButNoTokenCount() async throws {
        let engine = ReplyingTurnEngine(reply: GGUFTurnReply(text: "ok", prompt: "abcdefghijkl", history: [],
                                                             prefilled: "ijkl", reusedBytes: 8))
        let stats = try await engine.measuredTurn([], sampling: .greedy, maxTokens: 8, backend: .llamaCpp,
                                                  source: .measured) { _ in }.stats
        XCTAssertNil(stats.cachedPromptTokens, "llama.cpp's token count is not reachable without the fork")
        XCTAssertEqual(stats.cachedPromptBytes, 8)
        XCTAssertEqual(stats.promptTokens, 1, "the decoded part only, as before")
    }

    func testGGUFEngineWithoutAReuseReportLeavesBothUnknown() async throws {
        let engine = ReplyingTurnEngine(reply: GGUFTurnReply(text: "ok", prompt: "abcd", history: []))
        let stats = try await engine.measuredTurn([], sampling: .greedy, maxTokens: 8, backend: .llamaCpp,
                                                  source: .estimated) { _ in }.stats
        XCTAssertNil(stats.cachedPromptTokens)
        XCTAssertNil(stats.cachedPromptBytes)
    }

    // MARK: - Remote usage

    func testOpenAIUsageReadsCachedTokensWhenSent() {
        let line = #"data: {"choices":[],"usage":{"prompt_tokens":50,"completion_tokens":5,"#
            + #""prompt_tokens_details":{"cached_tokens":32}}}"#
        XCTAssertEqual(usages(in: line), [TokenUsage(inputTokens: 50, outputTokens: 5, cachedInputTokens: 32)])
    }

    func testOpenAIUsageWithoutDetailsLeavesCachedTokensUnknown() {
        let line = #"data: {"choices":[],"usage":{"prompt_tokens":50,"completion_tokens":5}}"#
        XCTAssertEqual(usages(in: line), [TokenUsage(inputTokens: 50, outputTokens: 5)])
        XCTAssertNil(TokenUsage(inputTokens: 1, outputTokens: 1).cachedInputTokens)
    }

    private func usages(in line: String) -> [TokenUsage] {
        OpenAICompatibleProvider.parse(line: line).compactMap { event in
            if case .usage(let usage) = event { usage } else { nil }
        }
    }

    // MARK: - Benchmark runs

    func testInProcessRunCarriesTheEnginesCacheFigures() {
        let stats = GenerationStats(backend: .mlx, source: .runtime, promptTokens: 100, generatedTokens: 2,
                                    promptTime: 0.5, timeToFirstToken: 0.6, decodeTime: 1, cachedPromptTokens: 60)
        let run = BenchmarkRun(stats: stats, output: "x")
        XCTAssertEqual(run.cachedPromptTokens, 60)
        XCTAssertNil(run.cachedPromptBytes)
        XCTAssertEqual(run.prefillTokensPerSecond, 80, "40 evaluated tokens over 0.5 s")
    }

    func testServerRunTakesCachedTokensFromUsage() {
        let prompt = BenchmarkPrompt.make(for: .chat, slot: 0, nonce: "n", maxTokens: 8)
        let run = DeltaClock.run(timeToFirstToken: 1, decodeTime: 1, output: "x",
                                 usage: TokenUsage(inputTokens: 50, outputTokens: 2, cachedInputTokens: 30),
                                 prompt: prompt)
        XCTAssertEqual(run.cachedPromptTokens, 30)
        XCTAssertEqual(run.prefillTokensPerSecond, 20)
        let unknown = DeltaClock.run(timeToFirstToken: 1, decodeTime: 1, output: "x",
                                     usage: TokenUsage(inputTokens: 50, outputTokens: 2), prompt: prompt)
        XCTAssertNil(unknown.cachedPromptTokens)
    }
}

/// Returns a fixed reply without decoding.
@MainActor
private final class ReplyingTurnEngine: GGUFTurnEngine {
    let renderer = LlamaPromptRenderer(template: nil)
    let lastHistory: [LlamaChatMessage] = []
    let rebuildCount = 0
    let isIdle = true
    let modelResources: AnyObject? = nil
    private let reply: GGUFTurnReply

    init(reply: GGUFTurnReply) {
        self.reply = reply
    }

    func respond(to messages: [LlamaChatMessage], sampling: SamplingSettings, maxTokens: Int,
                 reasoning: ReasoningPlan, toolLoop: ToolLoopContext, shouldStop: ((Int) -> Bool)?,
                 onPiece: (String) -> Void) async throws -> GGUFTurnReply {
        onPiece(reply.text)
        return reply
    }
}
