import Foundation
import XCTest
@testable import TonamoxCore

/// Always-on: the benchmark's prompt-cache figures, the multi-turn `conversation` workload and the report's format
/// version. No model needed.
@MainActor
final class BenchmarkCacheReuseTests: XCTestCase {

    // MARK: - Workloads

    func testConversationIsOptInAndHasTwoFollowUps() {
        XCTAssertEqual(BenchmarkWorkload.conversation.followUps.count, 2)
        XCTAssertFalse(BenchmarkWorkload.all.contains(.conversation))
        XCTAssertTrue(BenchmarkWorkload.all.allSatisfy(\.followUps.isEmpty))
        XCTAssertEqual(BenchmarkWorkload(id: "x", title: "x", systemPrompt: "", userPrompt: "", maxTokens: 1).followUps,
                       [])
    }

    // MARK: - Summaries

    func testWorkloadResultSummarizesKnownCacheFiguresOnly() {
        let runs = [Self.run(cachedTokens: 10), Self.run(cachedTokens: 30), Self.run(cachedTokens: nil, cachedBytes: 64)]
        let result = BenchmarkWorkloadResult(workloadID: "chat", runs: runs, peakMemory: nil, failure: nil)
        XCTAssertEqual(result.cachedPromptTokens?.median, 20)
        XCTAssertEqual(result.cachedPromptTokens?.count, 2)
        XCTAssertEqual(result.cachedPromptBytes?.median, 64)
        XCTAssertEqual(result.followUpTurns, [])
    }

    func testFollowUpTurnsAreSummarizedPerTurn() throws {
        let runs = [Self.run(cachedTokens: 0, followUps: [Self.run(cachedTokens: 40), Self.run(cachedTokens: 90)]),
                    Self.run(cachedTokens: 0, followUps: [Self.run(cachedTokens: 60), Self.run(cachedTokens: 110)])]
        let result = BenchmarkWorkloadResult(workloadID: "conversation", runs: runs, peakMemory: nil, failure: nil)
        XCTAssertEqual(result.followUpTurns.map(\.turn), [2, 3])
        XCTAssertEqual(result.followUpTurns.first?.cachedPromptTokens?.median, 50)
        XCTAssertEqual(result.followUpTurns.last?.cachedPromptTokens?.median, 100)
        XCTAssertEqual(result.followUpTurns.first?.timeToFirstToken?.count, 2)
        XCTAssertEqual(result.cachedPromptTokens?.median, 0, "the workload's own metrics cover the opening turn")
    }

    // MARK: - Measuring conversations

    func testServerConversationSendsTheHistoryAndKeepsTheRunMarker() async throws {
        let log = BenchCallLog()
        let provider = BenchScriptedProvider(
            id: "s", tokens: ["Sure."], usage: TokenUsage(inputTokens: 40, outputTokens: 2, cachedInputTokens: 25),
            log: log)
        let candidate = BenchmarkCandidate(label: "s", weights: Self.weights, provider: provider, modelID: "m",
                                           kind: .llamaServer)
        let report = await EngineBenchmark(candidates: [candidate], workloads: [.conversation],
                                           settings: BenchmarkSettings(measuredRuns: 1, warmUpRuns: 0)).run()

        let requests = log.requests(of: "s")
        XCTAssertEqual(requests.count, 3, "one request per turn")
        XCTAssertEqual(Set(requests.compactMap(\.system)).count, 1, "turns of one run share its marker")
        XCTAssertEqual(requests.map(\.messages.count), [1, 3, 5])
        XCTAssertEqual(requests.last?.messages[1], ["role": "assistant", "content": "Sure."])
        XCTAssertEqual(requests.last?.messages.last?["content"], BenchmarkWorkload.conversation.followUps.last)

        let run = try XCTUnwrap(report.result(of: "s", in: "conversation")?.runs.first)
        XCTAssertEqual(run.followUps.count, 2)
        XCTAssertEqual(run.followUps.map(\.cachedPromptTokens), [25, 25])
        XCTAssertEqual(run.followUps.map(\.followUps.isEmpty), [true, true])
    }

    func testInProcessConversationUsesMessagesAndTheEnginesStats() async throws {
        let backend = ConversationBackend()
        let candidate = BenchmarkCandidate(label: "m", weights: Self.weights) { _ in
            Tonamox(engine: TonamoxEngine(model: .granite4_2_3b_gguf, backend: backend))
        }
        let report = await EngineBenchmark(candidates: [candidate], workloads: [.conversation],
                                           settings: BenchmarkSettings(measuredRuns: 1, warmUpRuns: 0)).run()

        XCTAssertEqual(backend.calls.map(\.count), [2, 4, 6], "system + user, then the history grows by two")
        XCTAssertEqual(backend.calls.last?[2], ["role": "assistant", "content": "Reply 1"])
        let run = try XCTUnwrap(report.result(of: "m", in: "conversation")?.runs.first)
        XCTAssertEqual(run.output, "Reply 1")
        XCTAssertEqual(run.cachedPromptTokens, 0)
        XCTAssertEqual(run.followUps.map(\.cachedPromptTokens), [100, 200])
        XCTAssertEqual(run.followUps.map(\.output), ["Reply 2", "Reply 3"])
    }

    // MARK: - JSON

    func testReportEncodesFormatVersionTwoAndRoundTripsFollowUps() throws {
        let runs = [Self.run(cachedTokens: 0, followUps: [Self.run(cachedTokens: nil, cachedBytes: 512)])]
        let report = Self.report(workload: .conversation, runs: runs)
        XCTAssertEqual(report.formatVersion, 2)
        let data = try JSONEncoder().encode(report)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["formatVersion"] as? Int, 2)
        XCTAssertEqual(try JSONDecoder().decode(BenchmarkReport.self, from: data), report)
    }

    func testRunOmitsUnknownCacheFiguresAndEmptyFollowUps() throws {
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.run(cachedTokens: nil))) as? [String: Any])
        XCTAssertNil(object["cachedPromptTokens"])
        XCTAssertNil(object["cachedPromptBytes"])
        XCTAssertNil(object["followUps"])
    }

    func testVersionOneReportDecodesWithUnknownCacheFigures() throws {
        let report = Self.report(workload: .chat, runs: [Self.run(cachedTokens: 5, cachedBytes: 9)])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as? [String: Any])
        object["formatVersion"] = nil
        object["workloads"] = (object["workloads"] as? [[String: Any]])?.map { $0.filter { $0.key != "followUps" } }
        object["candidates"] = (object["candidates"] as? [[String: Any]])?.map { candidate in
            var candidate = candidate
            candidate["results"] = (candidate["results"] as? [[String: Any]])?.map(Self.versionOneResult)
            return candidate
        }
        let old = try JSONDecoder().decode(BenchmarkReport.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(old.formatVersion, 1)
        XCTAssertEqual(old.workloads.first?.followUps, [])
        let result = try XCTUnwrap(old.result(of: "c", in: "chat"))
        XCTAssertNil(result.runs.first?.cachedPromptTokens)
        XCTAssertNil(result.runs.first?.cachedPromptBytes)
        XCTAssertNil(result.cachedPromptTokens)
        XCTAssertEqual(result.followUpTurns, [])
    }

    // MARK: - Fixtures

    static let weights = BenchmarkModelIdentity(name: "test.gguf", format: .gguf, quantization: "Q4_0")

    static func run(cachedTokens: Int?, cachedBytes: Int? = nil, followUps: [BenchmarkRun] = []) -> BenchmarkRun {
        BenchmarkRun(timeToFirstToken: 0.5, promptTime: 0.5, decodeTime: 1, promptTokens: 200, generatedTokens: 5,
                     source: .runtime, output: "out", cachedPromptTokens: cachedTokens, cachedPromptBytes: cachedBytes,
                     followUps: followUps)
    }

    static func report(workload: BenchmarkWorkload, runs: [BenchmarkRun]) -> BenchmarkReport {
        let candidate = BenchmarkCandidateResult(
            id: "c", label: "c", timing: .inProcess, serverKind: nil, weights: weights, runMarkerNonce: "n",
            memoryBeforeLoad: nil, peakMemory: nil, loadSeconds: 1, loadError: nil,
            results: [BenchmarkWorkloadResult(workloadID: workload.id, runs: runs, peakMemory: nil, failure: nil)])
        return BenchmarkReport.assemble(settings: BenchmarkSettings(), workloads: [workload], candidates: [candidate],
                                        startedAt: Date(timeIntervalSince1970: 0), wasCancelled: false)
    }

    /// A result as a version 1 report wrote it: no cache metrics, no follow-up turns, no cache figures in runs.
    static func versionOneResult(_ result: [String: Any]) -> [String: Any] {
        var result = result.filter { !["cachedPromptTokens", "cachedPromptBytes", "followUpTurns"].contains($0.key) }
        for key in ["runs", "warmUpRuns"] {
            result[key] = (result[key] as? [[String: Any]])?.map { run in
                run.filter { !["cachedPromptTokens", "cachedPromptBytes", "followUps"].contains($0.key) }
            }
        }
        return result
    }
}

/// Answers each `messages` call with "Reply n" and stats whose cached prompt tokens grow by 100 per turn.
@MainActor
private final class ConversationBackend: InferenceBackend {
    private(set) var calls: [[[String: String]]] = []
    private(set) var lastGenerationStats: GenerationStats?
    var isLoaded: Bool { true }

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {}
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        calls.append(messages)
        let turn = calls.count
        let reply = "Reply \(turn)"
        onToken(reply)
        lastGenerationStats = GenerationStats(
            backend: .mlx, source: .runtime, promptTokens: 300 * turn, generatedTokens: 2, promptTime: 0.1,
            timeToFirstToken: 0.1, decodeTime: 0.1, cachedPromptTokens: 100 * (turn - 1))
        return reply
    }
    func unload() {}
}
