import Foundation

/// A reason, checked in code after each local step, to treat a confident-looking draft like a low-confidence one.
/// It never widens what may leave the device: the consent mode, cost, taint and circuit-breaker rules still decide.
public enum EscalationTrigger: Sendable, Hashable {
    /// The task's first step. Not in ``standard``: only useful with a remote planner.
    case firstStep
    /// This many steps in a row stored no text the task did not already have; again at each further multiple.
    /// Like the two below, it is due on the first checked step at or after its count (``TaskProgress/stepsSinceCheck``).
    case noProgress(Int)
    /// Every this many steps.
    case reviewEvery(Int)
    /// A local step wrote the same normalised text for this many times; again at each further multiple.
    case repeatedState(Int)
    /// The step finished, but its text matches ``StepOutcome/failurePhrases``.
    case suspiciousDone

    /// Starting thresholds, not measured on real tasks.
    public static let standard: [EscalationTrigger] = [
        .suspiciousDone, .repeatedState(3), .noProgress(4), .reviewEvery(10),
    ]

    /// The name of this trigger's row, as ``RoutingVerdict/ruleName`` reports it.
    public var ruleName: String {
        switch self {
        case .firstStep: "firstStep"
        case .noProgress: "noProgress"
        case .reviewEvery: "reviewEvery"
        case .repeatedState: "repeatedState"
        case .suspiciousDone: "suspiciousDone"
        }
    }

    /// Whether it fires on `input`; never before the local step has ended.
    public func fires(on input: StepRoutingInput) -> Bool {
        guard let draft = input.localDraft else { return false }
        if self == .suspiciousDone { return StepOutcome.reportsFailure(draft) }
        guard let progress = input.progress else { return false }
        switch self {
        case .firstStep: return progress.stepCount == 1
        case .noProgress(let threshold): return Self.reached(progress.stepsWithoutNewText, since: progress.stepsSinceCheck, every: threshold)
        case .reviewEvery(let interval): return Self.reached(progress.stepCount, since: progress.stepsSinceCheck, every: interval)
        case .repeatedState(let threshold): return Self.reached(progress.latestTextCount, since: progress.repeatsSinceCheck, every: threshold)
        case .suspiciousDone: return false
        }
    }

    // Multiples rather than "at least", so a declined offer is not repeated on every following step.
    private static func reached(_ count: Int, since added: Int, every threshold: Int) -> Bool {
        threshold > 0 && count / threshold > max(count - added, 0) / threshold
    }
}

/// How a task is advancing, read from its entries.
public struct TaskProgress: Sendable, Hashable {
    /// Steps that produced an output; a local draft and the remote answer that replaced it are one step.
    public let stepCount: Int
    /// The latest steps in a row whose outputs were empty or repeated an earlier entry.
    public let stepsWithoutNewText: Int
    /// How many local outputs carry the latest local output's text, itself included.
    public let latestTextCount: Int
    /// The steps among ``stepCount`` added since the triggers were last checked; above 1 after steps that skip the
    /// check (local only, images, sent on size overflow).
    public let stepsSinceCheck: Int
    /// The same for ``latestTextCount``.
    public let repeatsSinceCheck: Int

    public init(
        stepCount: Int, stepsWithoutNewText: Int, latestTextCount: Int, stepsSinceCheck: Int = 1,
        repeatsSinceCheck: Int = 1
    ) {
        self.stepCount = stepCount
        self.stepsWithoutNewText = stepsWithoutNewText
        self.latestTextCount = latestTextCount
        self.stepsSinceCheck = stepsSinceCheck
        self.repeatsSinceCheck = repeatsSinceCheck
    }

    /// As ``init(entries:checkedThrough:)`` for a task whose triggers were checked after every earlier step.
    public init(entries: [TaskEntry]) {
        let counted = TaskProgress(entries: entries, checkedThrough: nil)
        self.init(
            stepCount: counted.stepCount, stepsWithoutNewText: counted.stepsWithoutNewText,
            latestTextCount: counted.latestTextCount)
    }

    /// `entries` oldest first, as ``TaskContextStore/entries`` returns them. Texts are compared ignoring case and
    /// whitespace differences. `checkedThrough` is the last entry the triggers have seen; nil when never checked.
    public init(entries: [TaskEntry], checkedThrough: TaskEntryID?) {
        var seen = Set<String>()
        var localCounts: [String: Int] = [:]
        var uncheckedCounts: [String: Int] = [:]
        var uncheckedSteps = 0
        var latestLocalText: String?
        var draftStep: TaskStepID?
        var steps = 0
        var idle = 0
        for item in entries {
            let text = item.text.normalizedForComparison
            let isNew = !text.isEmpty && seen.insert(text).inserted
            guard let stepID = item.stepID else { continue }
            let isUnchecked = checkedThrough.map { item.id > $0 } ?? true
            switch item.origin {
            case .user, .tool, .web:
                // Read by the step, not its output.
                continue
            case .local:
                localCounts[text, default: 0] += 1
                if isUnchecked { uncheckedCounts[text, default: 0] += 1 }
                latestLocalText = text
                draftStep = stepID
            case .remote:
                let replacesDraft = draftStep == stepID
                draftStep = nil
                if replacesDraft {
                    idle = isNew ? 0 : idle
                    continue
                }
            }
            steps += 1
            if isUnchecked { uncheckedSteps += 1 }
            idle = isNew ? 0 : idle + 1
        }
        self.init(
            stepCount: steps, stepsWithoutNewText: idle,
            latestTextCount: latestLocalText.flatMap { localCounts[$0] } ?? 0, stepsSinceCheck: uncheckedSteps,
            repeatsSinceCheck: latestLocalText.flatMap { uncheckedCounts[$0] } ?? 0)
    }
}

extension StepOutcome {
    /// Phrases in a finished step's text that suggest it did not do what it was asked. Kept apart from
    /// ``EscalationRouter``'s refusal phrases, so what counts as a low-confidence chat answer does not change.
    public static let failurePhrases = [
        "couldn't", "could not", "failed to", "wasn't able to", "was not able to", "weren't able to",
        "were not able to", "didn't manage to", "did not manage to",
        "no pude", "no pudimos", "no he podido", "no hemos podido", "no se pudo", "no se ha podido",
        "no fue posible", "no ha sido posible", "no logré", "no he logrado", "no conseguí", "no he conseguido",
    ]

    static func reportsFailure(_ text: String) -> Bool {
        let normalized = text.normalizedForComparison
        return failurePhrases.contains { normalized.contains($0) }
    }
}

extension String {
    /// Lowercased, with straight apostrophes and single spaces.
    fileprivate var normalizedForComparison: String {
        lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
