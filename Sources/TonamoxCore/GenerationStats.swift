import Foundation

// MARK: - GenerationStats

/// Token counts and timings of one generation, labelled with where they come from.
///
/// Read ``Tonamox/lastGenerationStats`` after `chat`, `analyze` or a stream finishes. Check ``source``
/// before comparing runs: only ``Provenance/runtime`` counts are exact for both prompt and output.
public struct GenerationStats: Sendable, Hashable {

    /// Where the counts and durations come from.
    public enum Provenance: String, Sendable, Hashable, CaseIterable {
        /// MLX's exact prompt and output token counts. Tonamox times prefill (up to the first sampled token) and
        /// decode (first generated token to last) around mlx-swift-lm's token iterator.
        case runtime
        /// Tonamox's monotonic clock around the token stream. Output tokens are counted one per streamed piece,
        /// which llama.cpp emits once per sampled token; the prompt count is estimated (UTF-8 bytes ÷ 4 of the text
        /// prefilled: the rendered prompt, chat template included, or only its new part when llama.cpp kept the KV
        /// cache), and ``GenerationStats/promptTime`` equals the time to first token.
        case measured
        /// Prompt and output counts estimated from text length (UTF-8 bytes ÷ 4). Used when streamed pieces are
        /// not tokens, e.g. llama.cpp with tools registered. The prompt count covers the last round's prefill: its
        /// rendered prompt, or only its new part when llama.cpp kept the KV cache.
        case estimated

        /// Short label for display.
        public var label: String {
            switch self {
            case .runtime:   "runtime counters"
            case .measured:  "measured stream, prompt tokens estimated"
            case .estimated: "estimated from text length"
            }
        }
    }

    /// The backend that ran the generation.
    public let backend: BackendKind
    public let source: Provenance
    /// The prompt's tokens. MLX and servers: the whole prompt, ``cachedPromptTokens`` included. llama.cpp: only the
    /// part it prefilled (with tool rounds, the last round's), since it cannot count the reused part. Exact only for
    /// ``Provenance/runtime``.
    public let promptTokens: Int
    /// Tokens generated, not counting the stop token.
    public let generatedTokens: Int
    /// Prefill: prompt processing up to the first generated token.
    public let promptTime: TimeInterval
    /// From when the backend starts the request (after waiting for an earlier one) to the first generated token.
    /// Includes chat-template rendering and tokenization.
    public let timeToFirstToken: TimeInterval
    /// From the first generated token to the last.
    public let decodeTime: TimeInterval
    /// Prompt tokens taken from the KV cache instead of prefilled. MLX: exact. llama.cpp: `0` after a full prefill,
    /// `nil` when it reused part of the prompt (see ``cachedPromptBytes``). With tool rounds, the last reply's.
    /// `nil` when the backend does not say.
    public let cachedPromptTokens: Int?
    /// UTF-8 bytes at the start of the rendered prompt that llama.cpp's KV cache already held; exact. With tool
    /// rounds, the last round's. `nil` for other backends and for tool formats that run on LocalLLMClient's client.
    public let cachedPromptBytes: Int?
    /// How regular the decode was: inter-token intervals and peak versus sustained decode rate. `nil` for
    /// ``Provenance/estimated`` (streamed pieces are not tokens there) and for backends that do not time each token.
    public let decodeIntervals: DecodeIntervalStats?

    public init(
        backend: BackendKind,
        source: Provenance,
        promptTokens: Int,
        generatedTokens: Int,
        promptTime: TimeInterval,
        timeToFirstToken: TimeInterval,
        decodeTime: TimeInterval,
        cachedPromptTokens: Int? = nil,
        cachedPromptBytes: Int? = nil,
        decodeIntervals: DecodeIntervalStats? = nil
    ) {
        self.backend = backend
        self.source = source
        self.promptTokens = promptTokens
        self.generatedTokens = generatedTokens
        self.promptTime = promptTime
        self.timeToFirstToken = timeToFirstToken
        self.decodeTime = decodeTime
        self.cachedPromptTokens = cachedPromptTokens
        self.cachedPromptBytes = cachedPromptBytes
        self.decodeIntervals = decodeIntervals
    }

    /// Tokens after the first, divided by ``decodeTime``. The first token belongs to prefill, so counting it
    /// here would inflate short answers. `nil` below two tokens.
    public var decodeTokensPerSecond: Double? {
        guard generatedTokens > 1, decodeTime > 0 else { return nil }
        return Double(generatedTokens - 1) / decodeTime
    }

    /// Prompt tokens actually prefilled: ``promptTokens`` minus ``cachedPromptTokens`` when known. llama.cpp's
    /// ``promptTokens`` already leaves the reused part out.
    public var evaluatedPromptTokens: Int {
        max(0, promptTokens - (cachedPromptTokens ?? 0))
    }

    /// ``evaluatedPromptTokens`` divided by ``promptTime``: reused tokens never count. Estimated unless ``source`` is
    /// ``Provenance/runtime``. `nil` when nothing was prefilled. A turn with tool rounds understates it: the tokens
    /// are the last reply's, the time spans more (MLX: every reply's prefill; llama.cpp: the first round's).
    public var prefillTokensPerSecond: Double? {
        guard evaluatedPromptTokens > 0, promptTime > 0 else { return nil }
        return Double(evaluatedPromptTokens) / promptTime
    }

    /// Rough token count for text the backend cannot tokenize for us.
    static func estimatedTokens(in text: String) -> Int {
        text.isEmpty ? 0 : max(1, (text.utf8.count + 3) / 4)
    }

    static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

extension GenerationStats.Provenance {
    /// Pinned LocalLLMClient 0.5.0 yields one piece per sampled token, except on the tool-calling path, which
    /// buffers pieces and drops tool-call text.
    static func llamaStream(toolsRegistered: Bool) -> Self {
        toolsRegistered ? .estimated : .measured
    }
}

// MARK: - DecodeIntervalStats

/// The distribution of the gaps between consecutive generated tokens (inter-token latency, ITL, also called time per
/// output token) and the decode rate it implies.
public struct DecodeIntervalStats: Sendable, Hashable {
    /// Intervals measured: one less than the tokens timed.
    public let sampleCount: Int
    /// Median inter-token interval, nearest rank.
    public let p50Interval: TimeInterval
    /// 95th percentile inter-token interval, nearest rank.
    public let p95Interval: TimeInterval
    /// Tokens in the best 1 s window of the decode. `nil` when the timed intervals add up to less than 1 s.
    public let peakTokensPerSecond: Double?
    /// Intervals divided by their total time: the same rate as ``GenerationStats/decodeTokensPerSecond`` when nothing
    /// was truncated. `nil` when the total is zero.
    public let sustainedTokensPerSecond: Double?
    /// The buffer filled up: the stats cover only the first intervals of the decode.
    public let isTruncated: Bool

    public init(sampleCount: Int, p50Interval: TimeInterval, p95Interval: TimeInterval,
                peakTokensPerSecond: Double?, sustainedTokensPerSecond: Double?, isTruncated: Bool) {
        self.sampleCount = sampleCount
        self.p50Interval = p50Interval
        self.p95Interval = p95Interval
        self.peakTokensPerSecond = peakTokensPerSecond
        self.sustainedTokensPerSecond = sustainedTokensPerSecond
        self.isTruncated = isTruncated
    }

    /// Length of the window behind ``peakTokensPerSecond``.
    public static let peakWindow: TimeInterval = 1

    /// Stats of `intervals`, in decode order. `nil` below two intervals.
    public static func make(intervals: [TimeInterval], truncated: Bool) -> DecodeIntervalStats? {
        guard intervals.count >= 2 else { return nil }
        let sorted = intervals.sorted()
        let total = intervals.reduce(0, +)
        return DecodeIntervalStats(
            sampleCount: intervals.count,
            p50Interval: nearestRank(50, in: sorted),
            p95Interval: nearestRank(95, in: sorted),
            peakTokensPerSecond: total < peakWindow ? nil : bestWindowCount(intervals) / peakWindow,
            sustainedTokensPerSecond: total > 0 ? Double(intervals.count) / total : nil,
            isTruncated: truncated)
    }

    private static func nearestRank(_ percent: Int, in sorted: [TimeInterval]) -> TimeInterval {
        let rank = (percent * sorted.count + 99) / 100
        return sorted[min(sorted.count, max(1, rank)) - 1]
    }

    /// Most intervals whose summed span fits in ``peakWindow``, by a two-pointer sweep.
    private static func bestWindowCount(_ intervals: [TimeInterval]) -> Double {
        // Tolerates float drift so ten 0.1 s intervals still fit in 1 s.
        let limit = peakWindow + 1e-9
        var best = 0
        var lower = 0
        var span: TimeInterval = 0
        for upper in intervals.indices {
            span += intervals[upper]
            while span > limit, lower <= upper {
                span -= intervals[lower]
                lower += 1
            }
            best = max(best, upper - lower + 1)
        }
        return Double(best)
    }
}

// MARK: - InterTokenIntervals

/// Gaps between consecutive tokens, bounded so a runaway reply cannot grow it without limit.
struct InterTokenIntervals: Sendable {
    static let capacity = 4096

    private(set) var values: [TimeInterval] = []
    private(set) var truncated = false
    private var previous: ContinuousClock.Instant?

    /// A token arrived at `instant`; the first one only starts the clock.
    mutating func record(_ instant: ContinuousClock.Instant) {
        if let previous { append(GenerationStats.seconds(instant - previous)) }
        previous = instant
    }

    mutating func append(_ interval: TimeInterval) {
        guard values.count < Self.capacity else {
            truncated = true
            return
        }
        values.append(interval)
    }

    /// Appends another reply's intervals; the gap between the two replies is not an interval.
    mutating func append(contentsOf other: InterTokenIntervals) {
        let room = Self.capacity - values.count
        values.append(contentsOf: other.values.prefix(max(0, room)))
        truncated = truncated || other.truncated || other.values.count > room
    }

    var stats: DecodeIntervalStats? {
        DecodeIntervalStats.make(intervals: values, truncated: truncated)
    }
}

// MARK: - StreamMeter

/// Times a token stream with a monotonic clock. Call ``recordPiece()`` once per streamed piece.
struct StreamMeter {
    private let start: ContinuousClock.Instant
    private var firstPiece: ContinuousClock.Instant?
    private var lastPiece: ContinuousClock.Instant?
    private var intervals = InterTokenIntervals()
    private(set) var pieces = 0

    init(start: ContinuousClock.Instant = .now) {
        self.start = start
    }

    mutating func recordPiece() {
        recordPiece(at: .now)
    }

    mutating func recordPiece(at instant: ContinuousClock.Instant) {
        if firstPiece == nil { firstPiece = instant }
        lastPiece = instant
        intervals.record(instant)
        pieces += 1
    }

    /// `.measured` counts the pieces; `.estimated` counts `output` by length. A stream with no pieces
    /// reports its whole duration as time to first token. `reusedPromptBytes` is llama.cpp's reuse report: `0` is a
    /// full prefill (no cached tokens), more than `0` leaves the token count unknown.
    func stats(backend: BackendKind, source: GenerationStats.Provenance, prompt: String, output: String,
               reusedPromptBytes: Int? = nil) -> GenerationStats {
        let ttft = GenerationStats.seconds((firstPiece ?? ContinuousClock.now) - start)
        let decode = firstPiece.flatMap { first in lastPiece.map { GenerationStats.seconds($0 - first) } } ?? 0
        let generated = source == .estimated ? GenerationStats.estimatedTokens(in: output) : pieces
        return GenerationStats(
            backend: backend,
            source: source,
            promptTokens: GenerationStats.estimatedTokens(in: prompt),
            generatedTokens: generated,
            promptTime: ttft,
            timeToFirstToken: ttft,
            decodeTime: decode,
            cachedPromptTokens: reusedPromptBytes == 0 ? 0 : nil,
            cachedPromptBytes: reusedPromptBytes,
            decodeIntervals: source == .estimated ? nil : intervals.stats
        )
    }
}
