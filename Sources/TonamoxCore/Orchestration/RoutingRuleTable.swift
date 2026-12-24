import Foundation

/// What the routing table sees for one step, before (`localDraft == nil`) or after the local attempt.
public struct StepRoutingInput: Sendable, Equatable {
    public var engine: EngineChoice
    public var hasImage: Bool
    /// The step reads untrusted content (or may call a tool that returns it).
    public var isTainted: Bool
    /// The step's raw prompt: its inputs plus the question.
    public var promptTokens: Int
    public var localContextWindow: Int
    public var localDraft: String?
    public var modelDomain: Model.Domain?
    /// The task so far, this step's draft included; nil before the attempt.
    public var progress: TaskProgress?

    public init(
        engine: EngineChoice, hasImage: Bool = false, isTainted: Bool = false, promptTokens: Int = 0,
        localContextWindow: Int = 8192, localDraft: String? = nil, modelDomain: Model.Domain? = nil,
        progress: TaskProgress? = nil
    ) {
        self.engine = engine
        self.hasImage = hasImage
        self.isTainted = isTainted
        self.promptTokens = promptTokens
        self.localContextWindow = localContextWindow
        self.localDraft = localDraft
        self.modelDomain = modelDomain
        self.progress = progress
    }

    /// The escalation trigger the router would see: size overflow before the attempt, low confidence after it.
    public var trigger: EscalationReason? {
        if let localDraft {
            return EscalationRouter.isLowConfidence(localDraft, domain: modelDomain) ? .lowConfidence : nil
        }
        return EscalationRouter.overflows(promptTokens: promptTokens, localContextWindow: localContextWindow)
            ? .sizeOverflow : nil
    }
}

/// Where a step goes.
public enum StepRoute: Sendable, Equatable {
    /// Run, or keep, the local answer.
    case local
    /// Ask the user before anything is sent; never sent automatically.
    case offerRemote(EscalationReason)
    /// Hand off through `HybridEscalator.routeAndEscalate`, whose policy decides between asking and sending.
    case handoff(EscalationReason)
}

/// One row of a ``RoutingRuleTable``: a route when the row applies, nil to fall through.
public struct RoutingRule: Sendable {
    public let name: String
    /// The trigger this row checks; nil for the other rows.
    public let checkedTrigger: EscalationTrigger?
    private let decision: @Sendable (StepRoutingInput) -> StepRoute?

    public init(name: String, _ decision: @escaping @Sendable (StepRoutingInput) -> StepRoute?) {
        self.name = name
        self.checkedTrigger = nil
        self.decision = decision
    }

    /// A row that treats the local draft as low confidence when `trigger` fires; asked, never automatic, when tainted.
    public init(trigger: EscalationTrigger) {
        name = trigger.ruleName
        checkedTrigger = trigger
        decision = { input in
            guard trigger.fires(on: input) else { return nil }
            return input.isTainted ? .offerRemote(.lowConfidence) : .handoff(.lowConfidence)
        }
    }

    public func route(_ input: StepRoutingInput) -> StepRoute? { decision(input) }
}

/// The route a table chose and the row that chose it (nil when no row applied and the default held).
public struct RoutingVerdict: Sendable, Equatable {
    public let ruleName: String?
    public let route: StepRoute
    /// The ``EscalationTrigger`` that chose it, when the row checks one.
    public let firedTrigger: EscalationTrigger?

    init(ruleName: String?, route: StepRoute, firedTrigger: EscalationTrigger? = nil) {
        self.ruleName = ruleName
        self.route = route
        self.firedTrigger = firedTrigger
    }
}

/// Rows evaluated in order; the first that applies decides, and no row applying means ``StepRoute/local``.
public struct RoutingRuleTable: Sendable {
    public let rules: [RoutingRule]

    public init(rules: [RoutingRule]) {
        self.rules = rules
    }

    public func evaluate(_ input: StepRoutingInput) -> RoutingVerdict {
        for rule in rules {
            if let route = rule.route(input) {
                return RoutingVerdict(ruleName: rule.name, route: route, firedTrigger: rule.checkedTrigger)
            }
        }
        return RoutingVerdict(ruleName: nil, route: .local)
    }

    /// Image → local only; local-only step → local; tainted → offer, never automatic; size overflow → offer;
    /// low-confidence local draft → handoff; then one row per ``EscalationTrigger/standard`` trigger.
    public static let standard = RoutingRuleTable(rules: [
        RoutingRule(name: "imageLocalOnly") { $0.hasImage ? .local : nil },
        RoutingRule(name: "localOnlyStep") { $0.engine == .local ? .local : nil },
        RoutingRule(name: "taintedNeverAuto") { input in
            guard input.isTainted, let reason = input.trigger else { return nil }
            return .offerRemote(reason)
        },
        RoutingRule(name: "sizeOverflow") { input in
            input.localDraft == nil && input.trigger == .sizeOverflow ? .offerRemote(.sizeOverflow) : nil
        },
        RoutingRule(name: "lowConfidenceHandoff") { input in
            input.localDraft != nil && input.trigger == .lowConfidence ? .handoff(.lowConfidence) : nil
        },
    ] + EscalationTrigger.standard.map(RoutingRule.init(trigger:)))
}
