import Foundation

/// Why "Compatible only" hides some search results: each ``CompatibilityVerdict/notRunnable`` report counted once,
/// under its main reason. The first that applies wins: not a chat model, then a format or type Tonamox cannot load,
/// then memory alone.
public struct HiddenResultReasons: Sendable, Equatable {
    /// Adapters, draft models and other auxiliary files, image pipelines, and models that do not generate text.
    public private(set) var notChatModels = 0
    /// A weight format, model type or file layout the pinned runtimes cannot load.
    public private(set) var unsupported = 0
    /// They would load, but no version fits the target's memory.
    public private(set) var tooLarge = 0
    /// The smallest memory need among the ``tooLarge`` ones; `nil` when no size is known.
    public private(set) var shortfall: MemoryShortfall?

    /// Reports with any other verdict are ignored.
    public init(_ reports: some Sequence<CompatibilityReport>) {
        for report in reports where report.status == .notRunnable {
            count(report)
        }
    }

    private mutating func count(_ report: CompatibilityReport) {
        switch Self.reason(for: report) {
        case .notChatModel: notChatModels += 1
        case .unsupported: unsupported += 1
        case .memory:
            tooLarge += 1
            shortfall = [shortfall, MemoryShortfall(smallestVersionOf: report)].compactMap { $0 }
                .min { $0.requiredGB < $1.requiredGB }
        }
    }

    public var total: Int { notChatModels + unsupported + tooLarge }

    fileprivate enum Reason {
        case notChatModel, unsupported, memory
    }

    fileprivate static func reason(for report: CompatibilityReport) -> Reason {
        // On a Mac an image pipeline has only the memory blocker, and its need is not a chat model's.
        if report.weightFormat == .imageGeneration { return .notChatModel }
        let blockers = report.blockers
        if blockers.contains(where: { isNotChatModel($0.fact) }) { return .notChatModel }
        return blockers.allSatisfy { $0.rule == "fit" } ? .memory : .unsupported
    }

    private static func isNotChatModel(_ fact: FindingFact?) -> Bool {
        switch fact {
        case .adapter?, .probableAdapter?, .auxiliaryOnly?, .draftModel?, .notGenerative?, .visionProjectorOnly?,
             .notChatArchitecture?: true
        default: false
        }
    }
}

public extension CompatibilityReport {
    /// It would load, but no version fits the target's memory: what ``HiddenResultReasons/tooLarge`` counts.
    var isBlockedOnlyByMemory: Bool {
        status == .notRunnable && HiddenResultReasons.reason(for: self) == .memory
    }
}

// MARK: - MemoryShortfall

/// A memory need above what the device gives, in GB.
public struct MemoryShortfall: Sendable, Equatable {
    public let requiredGB: Double
    public let budgetGB: Double

    /// `nil` unless `requiredGB` is above `budgetGB`.
    public init?(requiredGB: Double, budgetGB: Double) {
        guard requiredGB > budgetGB, budgetGB >= 0, requiredGB.isFinite else { return nil }
        self.requiredGB = requiredGB
        self.budgetGB = budgetGB
    }

    /// The version of `report` that needs the least memory: the MLX weights, or any whole GGUF version of known size.
    init?(smallestVersionOf report: CompatibilityReport) {
        let versions = QuantFit.withoutSidecars(report.quantFits)
            .filter { $0.isUsable && $0.option.areSizesKnown }.map(\.memory)
        guard let smallest = (versions + [report.weightsFit].compactMap { $0 }).min(by: { $0.requiredGB < $1.requiredGB })
        else { return nil }
        self.init(requiredGB: smallest.requiredGB, budgetGB: smallest.budgetGB)
    }

    /// Both amounts rounded for display, and the decimals to show: one, or two when one makes them look equal.
    /// If two still do, the need is rounded up and the budget down.
    public var rounded: (requiredGB: Double, budgetGB: Double, decimals: Int) {
        let oneDecimal = (Self.round(requiredGB, 10), Self.round(budgetGB, 10))
        if oneDecimal.0 > oneDecimal.1 { return (oneDecimal.0, oneDecimal.1, 1) }
        let twoDecimals = (Self.round(requiredGB, 100), Self.round(budgetGB, 100))
        if twoDecimals.0 > twoDecimals.1 { return (twoDecimals.0, twoDecimals.1, 2) }
        return (Self.round(requiredGB, 100, .up), Self.round(budgetGB, 100, .down), 2)
    }

    private static func round(_ value: Double, _ scale: Double,
                              _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Double {
        (value * scale).rounded(rule) / scale
    }
}
