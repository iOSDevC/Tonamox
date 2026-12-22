import Foundation

public enum ClassificationReportError: Error, Sendable, Equatable {
    case malformedLog
    case noMeta
    /// No run has its `run_end` line: nothing to summarise.
    case noCompleteRun
    /// The two sides ran different sets; `g1.py report` refuses the comparison too.
    case differentSet(reference: String, side: String)

    public var message: String {
        switch self {
        case .malformedLog: "El registro no tiene la forma JSONL de g1.py."
        case .noMeta: "El registro no tiene línea meta."
        case .noCompleteRun: "Ninguna vuelta llegó a terminar."
        case .differentSet(let reference, let side):
            "Los dos lados usaron conjuntos distintos (\(reference) y \(side)): no se comparan."
        }
    }
}

/// One finished run of one side, as `g1.py`'s `load` counts it.
public struct ClassificationRunStats: Codable, Sendable, Equatable {
    public let run: Int
    public let wall: Double
    public let correct: Int
    public let count: Int
    public let failed: Int
    public let invalid: Int
    public let prefillTokens: Int
    public let decodeTokens: Int

    enum CodingKeys: String, CodingKey {
        case run, wall, correct, failed, invalid
        case count = "n"
        case prefillTokens = "prefill_tokens"
        case decodeTokens = "decode_tokens"
    }
}

/// `g1.py` `summary`: medians over the finished runs and a Wilson 95 % interval on the median correct count.
public struct ClassificationSideSummary: Codable, Sendable, Equatable {
    public let side: String
    public let model: String
    public let setSHA: String
    public let runs: Int
    public let wallMedian: Double
    public let accuracyMedian: Double
    public let accuracyCI95: [Double]
    public let failedMedian: Double
    public let invalidMedian: Double
    public let perRun: [ClassificationRunStats]
    /// Labels of the first finished run by item index; `nil` for a failed job, and two `nil`s agree, as in Python.
    public let firstRunLabels: [String?]

    enum CodingKeys: String, CodingKey {
        case side, model, runs
        case setSHA = "set_sha"
        case wallMedian = "wall_median"
        case accuracyMedian = "accuracy_median"
        case accuracyCI95 = "accuracy_ci95"
        case failedMedian = "failed_median"
        case invalidMedian = "invalid_median"
        case perRun = "per_run"
        case firstRunLabels = "first_run_labels"
    }

    public init(_ log: ClassificationSideLog) throws(ClassificationReportError) {
        guard let meta = log.meta else { throw .noMeta }
        var walls: [Int: Double] = [:]
        for end in log.runEnds { walls[end.run] = end.wall }
        let grouped = Dictionary(grouping: log.jobs.filter { $0.run != nil }, by: { $0.run ?? 0 })
        let stats = walls.keys.sorted().map { Self.stats(run: $0, wall: walls[$0] ?? 0, jobs: grouped[$0] ?? []) }
        guard let first = stats.first, first.count > 0 else { throw .noCompleteRun }
        let correct = Self.median(stats.map { Double($0.correct) })
        side = meta.side
        model = meta.model
        setSHA = meta.setSHA
        runs = stats.count
        wallMedian = Self.median(stats.map(\.wall))
        accuracyMedian = ClassificationSpec.round(correct / Double(first.count), 4)
        let wilson = ClassificationReport.wilson(Int(correct.rounded(.toNearestOrEven)), first.count)
        accuracyCI95 = [wilson.low, wilson.high]
        failedMedian = Self.median(stats.map { Double($0.failed) })
        invalidMedian = Self.median(stats.map { Double($0.invalid) })
        perRun = stats
        let firstJobs = (grouped[first.run] ?? []).enumerated().sorted { lhs, rhs in
            (lhs.element.index ?? 0, lhs.offset) < (rhs.element.index ?? 0, rhs.offset)
        }
        firstRunLabels = firstJobs.map(\.element.label)
    }

    private static func stats(run: Int, wall: Double, jobs: [ClassificationJob]) -> ClassificationRunStats {
        ClassificationRunStats(run: run, wall: wall, correct: jobs.count(where: { $0.correct == true }),
                               count: jobs.count, failed: jobs.count(where: { $0.failed }),
                               invalid: jobs.count(where: { !$0.failed && $0.valid != true }),
                               prefillTokens: jobs.reduce(0) { $0 + ($1.promptTokens ?? 0) },
                               decodeTokens: jobs.reduce(0) { $0 + ($1.completionTokens ?? 0) })
    }

    /// `statistics.median`: the mean of the two middle values for an even count.
    static func median(_ values: [Double]) -> Double {
        BenchmarkMetric(values)?.median ?? 0
    }
}

/// `g1.py report` gate for one side against the reference. Thresholds compare the rounded medians with the same
/// Double arithmetic as Python, so 0.85 against a 0.90 reference fails «within 5 points» (0.9 - 0.05 > 0.85).
public struct ClassificationGate: Codable, Sendable, Equatable {
    public let timeAtMostHalf: Bool
    public let accuracyAtLeast80: Bool
    public let accuracyWithin5Points: Bool
    public let failedAtMost3: Bool

    public var pass: Bool { timeAtMostHalf && accuracyAtLeast80 && accuracyWithin5Points && failedAtMost3 }

    enum CodingKeys: String, CodingKey {
        case timeAtMostHalf = "time_at_most_half"
        case accuracyAtLeast80 = "accuracy_at_least_80"
        case accuracyWithin5Points = "accuracy_within_5_points"
        case failedAtMost3 = "failed_at_most_3"
        case pass
    }

    public init(side: ClassificationSideSummary, reference: ClassificationSideSummary) {
        timeAtMostHalf = side.wallMedian <= reference.wallMedian / 2
        accuracyAtLeast80 = side.accuracyMedian >= 0.80
        accuracyWithin5Points = side.accuracyMedian >= reference.accuracyMedian - 0.05
        failedAtMost3 = side.failedMedian <= 3
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timeAtMostHalf = try container.decode(Bool.self, forKey: .timeAtMostHalf)
        accuracyAtLeast80 = try container.decode(Bool.self, forKey: .accuracyAtLeast80)
        accuracyWithin5Points = try container.decode(Bool.self, forKey: .accuracyWithin5Points)
        failedAtMost3 = try container.decode(Bool.self, forKey: .failedAtMost3)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(timeAtMostHalf, forKey: .timeAtMostHalf)
        try container.encode(accuracyAtLeast80, forKey: .accuracyAtLeast80)
        try container.encode(accuracyWithin5Points, forKey: .accuracyWithin5Points)
        try container.encode(failedAtMost3, forKey: .failedAtMost3)
        try container.encode(pass, forKey: .pass)
    }
}

/// One side compared with the reference side.
public struct ClassificationComparison: Sendable, Equatable {
    public let reference: ClassificationSideSummary
    public let side: ClassificationSideSummary
    /// Share of first-run labels equal to the reference's first run, over the reference's item count.
    public let agreement: Double
    public let gate: ClassificationGate
}

public enum ClassificationReport {
    /// Wilson score interval, bounds rounded to three decimals; `(0, 0)` for no items.
    public static func wilson(_ successes: Int, _ count: Int, z: Double = 1.96) -> (low: Double, high: Double) {
        guard count > 0 else { return (0, 0) }
        let n = Double(count)
        let p = Double(successes) / n
        let d = 1 + z * z / n
        let c = p + z * z / (2 * n)
        let m = z * (p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()
        return (ClassificationSpec.round((c - m) / d, 3), ClassificationSpec.round((c + m) / d, 3))
    }

    /// The pure comparison `g1.py report` makes for one side.
    public static func compare(side: ClassificationSideSummary, reference: ClassificationSideSummary)
        throws(ClassificationReportError) -> ClassificationComparison {
        guard side.setSHA == reference.setSHA else {
            throw .differentSet(reference: reference.setSHA, side: side.setSHA)
        }
        let pairs = zip(side.firstRunLabels, reference.firstRunLabels)
        let agreeing = pairs.reduce(0) { $0 + ($1.0 == $1.1 ? 1 : 0) }
        let agreement = reference.firstRunLabels.isEmpty ? 0
            : ClassificationSpec.round(Double(agreeing) / Double(reference.firstRunLabels.count), 4)
        return ClassificationComparison(reference: reference, side: side, agreement: agreement,
                                        gate: ClassificationGate(side: side, reference: reference))
    }

    /// The JSON `g1.py report` prints, for the parity check and the export: the reference without its labels, then
    /// each side with its agreement and gate.
    public static func json(reference: ClassificationSideSummary, comparisons: [ClassificationComparison]) throws
        -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let referenceObject = try object(reference, encoder)
        let sides = try comparisons.map { comparison in
            var entry = try object(comparison.side, encoder)
            entry["agreement_with_reference_run1"] = comparison.agreement
            entry["gate"] = try JSONSerialization.jsonObject(with: encoder.encode(comparison.gate))
            return entry
        }
        return try JSONSerialization.data(withJSONObject: ["reference": referenceObject, "sides": sides],
                                          options: [.sortedKeys, .prettyPrinted])
    }

    private static func object(_ summary: ClassificationSideSummary, _ encoder: JSONEncoder) throws -> [String: Any] {
        var entry = try JSONSerialization.jsonObject(with: encoder.encode(summary)) as? [String: Any] ?? [:]
        entry["first_run_labels"] = nil
        return entry
    }
}
