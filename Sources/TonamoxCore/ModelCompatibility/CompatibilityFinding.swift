import Foundation

/// How much a finding matters. Sorted blockers first.
public enum FindingSeverity: Int, Sendable, Comparable, CaseIterable {
    /// The model will not load or run in Tonamox.
    case blocker
    /// It runs, but with a limitation the user should know about.
    case caveat
    /// Context only.
    case info

    public static func < (lhs: FindingSeverity, rhs: FindingSeverity) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .blocker: "Blocker"
        case .caveat: "Caveat"
        case .info: "Info"
        }
    }

    public var systemImage: String {
        switch self {
        case .blocker: "xmark.octagon.fill"
        case .caveat: "exclamationmark.triangle.fill"
        case .info: "info.circle"
        }
    }
}

/// What a `fit` finding's title says, so a UI can word it in its own language.
public enum FitVerdict: Sendable, Equatable {
    /// Unconverted weights, sized before any conversion.
    case sizeAsShipped
    case tooLarge
    /// Only layer streaming would run it, and the target does not offer it (``TargetOS/allowsLayerStreaming``).
    case layerStreamingOff
    case layerStreamingOnly
    case tight
    case fits
    case fitsWithExpertOffload
    /// `fitting` of `total` GGUF versions load fully.
    case versionsFit(fitting: Int, total: Int)
}

/// One typed, human-readable result of a compatibility rule.
public struct CompatibilityFinding: Sendable, Equatable, Identifiable {
    /// The rule that produced it (e.g. `mlx.weight-prefixes`).
    public let rule: String
    public let level: FindingSeverity
    /// English; an interface in another language words ``fact`` instead.
    public let title: String
    /// The evidence: which file, key or pinned source line decides it. English, like ``title``.
    public let detail: String
    /// What the title says, for findings of the `fit` rule; `nil` for every other rule.
    public let fit: FitVerdict?
    /// The values ``title`` and ``detail`` are worded from; `nil` for findings built from text only (another
    /// module's rules).
    public let fact: FindingFact?

    public init(rule: String, level: FindingSeverity, title: String, detail: String, fit: FitVerdict? = nil,
                fact: FindingFact? = nil) {
        self.rule = rule
        self.level = level
        self.title = title
        self.detail = detail
        self.fit = fit
        self.fact = fact
    }

    /// A finding worded from `fact` in English for `target`; ``fit`` is the fact's ``FindingFact/fitVerdict``.
    public init(rule: String, level: FindingSeverity, fact: FindingFact, on target: DevicePreset) {
        self.init(rule: rule, level: level, title: fact.englishTitle(on: target), detail: fact.englishDetail(on: target),
                  fit: fact.fitVerdict, fact: fact)
    }

    public var id: String { "\(rule)|\(title)" }

    /// ``detail`` without the English layer-streaming note the checker appends to ``FitVerdict/layerStreamingOff``,
    /// so an interface can append its own translation.
    public var detailWithoutLayerStreamingNote: String {
        let note = " " + CompatibilityEvaluator.layerStreamingOffNote
        guard fit == .layerStreamingOff, detail.hasSuffix(note) else { return detail }
        return String(detail.dropLast(note.count))
    }

    /// The same finding stamped with another rule id.
    func stamped(_ rule: String) -> CompatibilityFinding {
        CompatibilityFinding(rule: rule, level: level, title: title, detail: detail, fit: fit, fact: fact)
    }

    static func blocker(_ rule: String, _ title: String, _ detail: String) -> CompatibilityFinding {
        CompatibilityFinding(rule: rule, level: .blocker, title: title, detail: detail)
    }

    // Without a rule id: ``CompatibilityRule/findings(for:)`` stamps it.
    static func blocker(_ fact: FindingFact, on target: DevicePreset) -> CompatibilityFinding {
        CompatibilityFinding(rule: "", level: .blocker, fact: fact, on: target)
    }

    static func caveat(_ fact: FindingFact, on target: DevicePreset) -> CompatibilityFinding {
        CompatibilityFinding(rule: "", level: .caveat, fact: fact, on: target)
    }

    static func info(_ fact: FindingFact, on target: DevicePreset) -> CompatibilityFinding {
        CompatibilityFinding(rule: "", level: .info, fact: fact, on: target)
    }
}

/// The overall answer for one repository on one device.
public enum CompatibilityVerdict: String, Sendable, CaseIterable {
    case runnable
    case runnableWithCaveats
    case notRunnable
    /// The repository could not be read (network, 404, token).
    case unknown

    public var label: String {
        switch self {
        case .runnable: "Runs"
        case .runnableWithCaveats: "Runs, with caveats"
        case .notRunnable: "Won't run"
        case .unknown: "Unknown"
        }
    }

    public var systemImage: String {
        switch self {
        case .runnable: "checkmark.circle.fill"
        case .runnableWithCaveats: "exclamationmark.triangle.fill"
        case .notRunnable: "xmark.octagon.fill"
        case .unknown: "questionmark.circle"
        }
    }

    public var isRunnable: Bool { self == .runnable || self == .runnableWithCaveats }
}
