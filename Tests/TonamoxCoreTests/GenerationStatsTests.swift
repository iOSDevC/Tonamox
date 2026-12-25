import XCTest
@testable import TonamoxCore

/// Always-on: the arithmetic behind `GenerationStats`, how each backend labels its numbers, and that a conformer
/// written before `lastGenerationStats` existed still compiles. No model needed.
@MainActor
final class GenerationStatsTests: XCTestCase {

    private func stats(source: GenerationStats.Provenance = .runtime, prompt: Int = 100, generated: Int = 11,
                       promptTime: TimeInterval = 0.5, decodeTime: TimeInterval = 2) -> GenerationStats {
        GenerationStats(backend: .mlx, source: source, promptTokens: prompt, generatedTokens: generated,
                        promptTime: promptTime, timeToFirstToken: 0.6, decodeTime: decodeTime)
    }

    // MARK: - Rates

    func testDecodeRateExcludesTheFirstTokenWhichBelongsToPrefill() throws {
        XCTAssertEqual(try XCTUnwrap(stats(generated: 11, decodeTime: 2).decodeTokensPerSecond), 5, accuracy: 1e-9)
    }

    func testDecodeRateIsNilBelowTwoTokensOrWithoutDecodeTime() {
        XCTAssertNil(stats(generated: 1).decodeTokensPerSecond)
        XCTAssertNil(stats(generated: 0).decodeTokensPerSecond)
        XCTAssertNil(stats(decodeTime: 0).decodeTokensPerSecond)
    }

    func testPrefillRateIsPromptTokensOverPromptTime() throws {
        XCTAssertEqual(try XCTUnwrap(stats(prompt: 100, promptTime: 0.5).prefillTokensPerSecond), 200, accuracy: 1e-9)
        XCTAssertNil(stats(prompt: 0).prefillTokensPerSecond)
        XCTAssertNil(stats(promptTime: 0).prefillTokensPerSecond)
    }

    func testEstimateIsUTF8BytesOverFourRoundedUp() {
        XCTAssertEqual(GenerationStats.estimatedTokens(in: ""), 0)
        XCTAssertEqual(GenerationStats.estimatedTokens(in: "a"), 1)
        XCTAssertEqual(GenerationStats.estimatedTokens(in: String(repeating: "a", count: 9)), 3)
        XCTAssertEqual(GenerationStats.estimatedTokens(in: String(repeating: "ñ", count: 4)), 2)
    }

    func testDurationConvertsToSeconds() {
        XCTAssertEqual(GenerationStats.seconds(.milliseconds(1500)), 1.5, accuracy: 1e-12)
    }

    // MARK: - StreamMeter

    func testMeasuredStreamCountsOnePerPieceAndTimesFromTheFirst() {
        var meter = StreamMeter()
        meter.recordPiece()
        meter.recordPiece()
        meter.recordPiece()
        let result = meter.stats(backend: .llamaCpp, source: .measured, prompt: "12345678", output: "a much longer reply")
        XCTAssertEqual(result.backend, .llamaCpp)
        XCTAssertEqual(result.source, .measured)
        XCTAssertEqual(result.generatedTokens, 3, "pieces, not text length")
        XCTAssertEqual(result.promptTokens, 2, "prompt is estimated")
        XCTAssertEqual(result.promptTime, result.timeToFirstToken)
        XCTAssertGreaterThanOrEqual(result.timeToFirstToken, 0)
        XCTAssertGreaterThanOrEqual(result.decodeTime, 0)
    }

    func testEstimatedStreamCountsTheOutputText() {
        var meter = StreamMeter()
        meter.recordPiece()
        let result = meter.stats(backend: .layerStreaming, source: .estimated, prompt: "", output: "12345678")
        XCTAssertEqual(result.generatedTokens, 2)
        XCTAssertEqual(result.promptTokens, 0)
    }

    func testStreamWithoutPiecesReportsNoDecode() {
        let result = StreamMeter().stats(backend: .llamaCpp, source: .measured, prompt: "hi", output: "")
        XCTAssertEqual(result.generatedTokens, 0)
        XCTAssertEqual(result.decodeTime, 0)
        XCTAssertNil(result.decodeTokensPerSecond)
    }

    func testToolCallingStreamsAreLabelledEstimated() {
        XCTAssertEqual(GenerationStats.Provenance.llamaStream(toolsRegistered: false), .measured)
        XCTAssertEqual(GenerationStats.Provenance.llamaStream(toolsRegistered: true), .estimated)
    }

    // MARK: - Backends

    func testBackendsStartWithoutStats() throws {
        let gguf = Model.abliterated_qwen35_4b_gguf
        XCTAssertNil(LlamaCppBackend(model: gguf).lastGenerationStats)
        XCTAssertNil(LayerStreamingBackend(model: gguf).lastGenerationStats)
        let target = RemoteTarget(provider: SilentProvider(), modelID: "fake", contextLength: 8192, origin: .cloud)
        XCTAssertNil(RemoteBackend(target: target).lastGenerationStats)
    }

    func testBackendsReportNoWindowBeforeALoad() {
        let gguf = Model.abliterated_qwen35_4b_gguf
        XCTAssertNil(LlamaCppBackend(model: gguf).contextWindow)
        XCTAssertNil(LayerStreamingBackend(model: gguf).contextWindow)
        XCTAssertNil(Tonamox(model: gguf).contextWindow)
        let target = RemoteTarget(provider: SilentProvider(), modelID: "fake", contextLength: 8192, origin: .cloud)
        XCTAssertNil(RemoteBackend(target: target).contextWindow)
    }

    func testFailedGenerationLeavesNoStats() async {
        let backend = LlamaCppBackend(model: .abliterated_qwen35_4b_gguf)
        _ = try? await backend.generate(prompt: "x", systemPrompt: nil, maxTokens: 8) { _ in }
        XCTAssertNil(backend.lastGenerationStats)
    }

    func testEngineForwardsTheBackendsStats() async throws {
        let backend = ReportingBackend()
        let engine = TonamoxEngine(model: .abliterated_qwen35_4b_gguf, backend: backend)
        XCTAssertNil(engine.lastGenerationStats)
        _ = try await engine.generate(prompt: "x") { _ in }
        XCTAssertEqual(engine.lastGenerationStats, ReportingBackend.report)
    }

    func testEngineClearsStatsWhenACallThrows() async throws {
        let backend = ReportingBackend()
        let engine = TonamoxEngine(model: .abliterated_qwen35_4b_gguf, backend: backend)
        _ = try await engine.generate(prompt: "x") { _ in }
        XCTAssertNotNil(engine.lastGenerationStats)
        backend.failNext = true
        _ = try? await engine.generate(prompt: "x") { _ in }
        XCTAssertNil(engine.lastGenerationStats, "the previous call's numbers must not survive a failed one")
    }

    func testConformerWithoutStatsCompilesAndReportsNil() {
        XCTAssertNil(LegacyBackend().lastGenerationStats)
    }

    // MARK: - Decode intervals

    func testIntervalPercentilesUseNearestRank() throws {
        let intervals: [TimeInterval] = [0.05, 0.01, 0.04, 0.02, 0.03, 0.06, 0.07, 0.08, 0.09, 0.10]
        let result = try XCTUnwrap(DecodeIntervalStats.make(intervals: intervals, truncated: false))
        XCTAssertEqual(result.sampleCount, 10)
        XCTAssertEqual(result.p50Interval, 0.05, accuracy: 1e-12)
        XCTAssertEqual(result.p95Interval, 0.10, accuracy: 1e-12)
        XCTAssertFalse(result.isTruncated)
    }

    func testIntervalStatsNeedTwoIntervals() {
        XCTAssertNil(DecodeIntervalStats.make(intervals: [], truncated: false))
        XCTAssertNil(DecodeIntervalStats.make(intervals: [0.1], truncated: false))
    }

    func testPeakWindowOfABurstIsAboveSustained() throws {
        let burst = Array(repeating: 0.05 as TimeInterval, count: 20) + Array(repeating: 0.5, count: 4)
        let result = try XCTUnwrap(DecodeIntervalStats.make(intervals: burst, truncated: false))
        XCTAssertEqual(try XCTUnwrap(result.peakTokensPerSecond), 20, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(result.sustainedTokensPerSecond), 8, accuracy: 1e-9)
    }

    func testPeakIsNilWhenDecodeLastsUnderOneSecond() throws {
        let result = try XCTUnwrap(DecodeIntervalStats.make(intervals: [0.1, 0.1, 0.1], truncated: false))
        XCTAssertNil(result.peakTokensPerSecond)
        XCTAssertEqual(try XCTUnwrap(result.sustainedTokensPerSecond), 10, accuracy: 1e-9)
    }

    func testEvenIntervalsGiveEqualPeakAndSustained() throws {
        let result = try XCTUnwrap(DecodeIntervalStats.make(intervals: Array(repeating: 0.1, count: 20),
                                                            truncated: false))
        XCTAssertEqual(try XCTUnwrap(result.peakTokensPerSecond), 10, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(result.sustainedTokensPerSecond), 10, accuracy: 1e-9)
    }

    func testMeasuredStreamFillsIntervalsWithOneLessThanPieces() throws {
        let meter = meterWithPieces(5, every: .milliseconds(100))
        let measured = try XCTUnwrap(meter.stats(backend: .llamaCpp, source: .measured, prompt: "p", output: "o")
            .decodeIntervals)
        XCTAssertEqual(measured.sampleCount, 4)
        XCTAssertEqual(measured.p50Interval, 0.1, accuracy: 1e-9)
    }

    func testEstimatedStreamHasNoIntervals() {
        let meter = meterWithPieces(5, every: .milliseconds(100))
        XCTAssertNil(meter.stats(backend: .llamaCpp, source: .estimated, prompt: "p", output: "o").decodeIntervals)
    }

    func testIntervalBufferStopsAtItsCapAndSaysSo() throws {
        let meter = meterWithPieces(InterTokenIntervals.capacity + 10, every: .milliseconds(1))
        let measured = try XCTUnwrap(meter.stats(backend: .llamaCpp, source: .measured, prompt: "p", output: "o")
            .decodeIntervals)
        XCTAssertEqual(measured.sampleCount, InterTokenIntervals.capacity)
        XCTAssertTrue(measured.isTruncated)
    }

    func testMergingRepliesSkipsTheGapBetweenThemAndKeepsTheCap() {
        var first = InterTokenIntervals()
        first.append(0.1)
        first.append(0.2)
        var second = InterTokenIntervals()
        second.append(0.3)
        var merged = InterTokenIntervals()
        merged.append(contentsOf: first)
        merged.append(contentsOf: second)
        XCTAssertEqual(merged.values, [0.1, 0.2, 0.3])
        XCTAssertFalse(merged.truncated)

        var full = InterTokenIntervals()
        full.append(contentsOf: intervals(count: InterTokenIntervals.capacity - 1))
        full.append(contentsOf: first)
        XCTAssertEqual(full.values.count, InterTokenIntervals.capacity)
        XCTAssertTrue(full.truncated)
    }

    func testStatsBuiltWithoutIntervalsReportNil() {
        XCTAssertNil(stats().decodeIntervals)
    }

    func testMeasuredTurnTimesPiecesWhenTheyWereDecodedNotWhenTheyArrived() async throws {
        let engine = DecodeTimedTurnEngine(pieces: 5, every: .milliseconds(40))
        let reply = try await engine.measuredTurn([.user("hi")], sampling: .greedy, maxTokens: 8, backend: .llamaCpp,
                                                  source: .measured) { _ in }
        let measured = try XCTUnwrap(reply.stats.decodeIntervals)
        XCTAssertEqual(measured.sampleCount, 4)
        XCTAssertEqual(measured.p50Interval, 0.04, accuracy: 1e-9)
        XCTAssertEqual(measured.p95Interval, 0.04, accuracy: 1e-9)
    }

    #if canImport(MLXLLM)
    func testMLXTurnStatsJoinTheRepliesIntervals() throws {
        let first = mlxOutcome(intervals: [0.1, 0.1])
        let last = mlxOutcome(intervals: [0.2])
        let measured = try XCTUnwrap(MLXDecodeOutcome.stats(of: [first, last])?.decodeIntervals)
        XCTAssertEqual(measured.sampleCount, 3)
        XCTAssertEqual(measured.p95Interval, 0.2, accuracy: 1e-12)
    }

    private func mlxOutcome(intervals timings: [TimeInterval]) -> MLXDecodeOutcome {
        var buffer = InterTokenIntervals()
        timings.forEach { buffer.append($0) }
        return MLXDecodeOutcome(text: "x", calls: [], generatedTokens: timings.count + 1,
                                pieces: timings.count + 1, finished: true,
                                promptTokens: 4, reusedTokens: 0, promptTime: 0.1, timeToFirstToken: 0.1,
                                decodeTime: timings.reduce(0, +), overflow: nil, intervals: buffer)
    }
    #endif

    private func meterWithPieces(_ count: Int, every step: Duration) -> StreamMeter {
        let start = ContinuousClock.now
        var meter = StreamMeter(start: start)
        (1...count).map { start + step * $0 }.forEach { meter.recordPiece(at: $0) }
        return meter
    }

    private func intervals(count: Int) -> InterTokenIntervals {
        var buffer = InterTokenIntervals()
        Array(repeating: 0.01, count: count).forEach { buffer.append($0) }
        return buffer
    }
}

// MARK: - Fixtures

/// Implements only what `InferenceBackend` required before `lastGenerationStats`.
@MainActor
private final class LegacyBackend: InferenceBackend {
    var isLoaded: Bool { true }
    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {}
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func unload() {}
}

@MainActor
private final class ReportingBackend: InferenceBackend {
    static let report = GenerationStats(backend: .llamaCpp, source: .measured, promptTokens: 3, generatedTokens: 4,
                                        promptTime: 0.1, timeToFirstToken: 0.1, decodeTime: 0.3)
    private(set) var lastGenerationStats: GenerationStats?
    var failNext = false
    var isLoaded: Bool { true }
    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {}
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        if failNext { throw TonamoxError.modelNotLoaded }
        lastGenerationStats = Self.report
        return "ok"
    }
    func generate(prompt: String, systemPrompt: String?, maxTokens: Int, constraint: GenerationConstraint,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(prompt: String, image: PlatformImage?, maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func generate(messages: [[String: String]], maxTokens: Int,
                  onToken: @escaping @MainActor (String) -> Void) async throws -> String { "" }
    func unload() {}
}

private struct SilentProvider: RemoteLLMProvider {
    let id = "test.silent"
    let displayName = "Silent"
    let retentionNote = "test"

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// Hands every piece to `onPiece` at once but reports decode instants `every` apart, as a decoder that ran ahead of
/// a stalled main actor would.
@MainActor
private final class DecodeTimedTurnEngine: GGUFTurnEngine {
    let renderer = LlamaPromptRenderer(template: nil)
    let lastHistory: [LlamaChatMessage] = []
    let rebuildCount = 0
    let isIdle = true
    let modelResources: AnyObject? = nil
    private(set) var pieceDecodedAt: ContinuousClock.Instant?
    private let pieces: Int
    private let every: Duration

    init(pieces: Int, every: Duration) {
        self.pieces = pieces
        self.every = every
    }

    func respond(to messages: [LlamaChatMessage], sampling: SamplingSettings, maxTokens: Int,
                 reasoning: ReasoningPlan, toolLoop: ToolLoopContext, shouldStop: ((Int) -> Bool)?,
                 onPiece: (String) -> Void) async throws -> GGUFTurnReply {
        let base = ContinuousClock.now
        for index in 0..<pieces {
            pieceDecodedAt = base.advanced(by: every * index)
            onPiece("x")
        }
        return GGUFTurnReply(text: String(repeating: "x", count: pieces), prompt: "hi", history: messages)
    }
}
