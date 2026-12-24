import Foundation

/// One remote call of a task, as its consent gate sees it before anything is sent.
public struct TaskConsentRequest: Sendable {
    public let target: RemoteTarget
    public let stepID: TaskStepID
    /// The exact context, its per-entry manifest and the request sent on approval.
    public let egress: EgressPlan
    public let offer: EscalationOffer
    /// The step read untrusted content: only an explicit `.approved` sends it.
    public let isTainted: Bool
    /// What an approval covers: the allowance proposed for the task or, with ``isLimitReached``, the one the call does
    /// not fit in. Nil when an approval covers this call only.
    public var allowance: TaskAllowance?
    /// The task has an allowance and this call does not fit in it; an approval adds this call to it, nothing more.
    public var isLimitReached: Bool

    public init(
        target: RemoteTarget, stepID: TaskStepID, egress: EgressPlan, offer: EscalationOffer, isTainted: Bool,
        allowance: TaskAllowance? = nil, isLimitReached: Bool = false
    ) {
        self.target = target
        self.stepID = stepID
        self.egress = egress
        self.offer = offer
        self.isTainted = isTainted
        self.allowance = allowance
        self.isLimitReached = isLimitReached
    }
}

/// Asks for one remote call of a task. Unlike ``ConsentGate`` it sees the manifest and the taint, and can say that
/// nobody was asked.
@MainActor
public protocol TaskConsentGate: Sendable {
    /// `.approved` sends the call. `.notRequired` sends it only when the request is untainted. `.declined` and
    /// `.notAsked` (the question could not be shown) keep it on the device.
    func requestConsent(_ request: TaskConsentRequest) async -> EgressConsentResult
}

/// How much one task may send to one target without asking again.
public struct TaskAllowance: Sendable, Equatable {
    public let key: CircuitBreakerKey
    /// Estimated input plus the answer limit of every call allowed.
    public internal(set) var approvedTokens: Int
    public internal(set) var usedTokens: Int
    /// Nil when the price was unknown at approval: only tokens count.
    public internal(set) var approvedCostUSD: Decimal?
    /// The known projected costs of the calls let through.
    public internal(set) var usedCostUSD: Decimal

    public init(
        key: CircuitBreakerKey, approvedTokens: Int, usedTokens: Int = 0, approvedCostUSD: Decimal?,
        usedCostUSD: Decimal = 0
    ) {
        self.key = key
        self.approvedTokens = approvedTokens
        self.usedTokens = usedTokens
        self.approvedCostUSD = approvedCostUSD
        self.usedCostUSD = usedCostUSD
    }

    /// False for a call of unknown cost under a known cost limit.
    func covers(tokens: Int, costUSD: Decimal?) -> Bool {
        guard usedTokens + tokens <= approvedTokens else { return false }
        guard let approvedCostUSD else { return true }
        guard let costUSD else { return false }
        return usedCostUSD + costUSD <= approvedCostUSD
    }

    mutating func charge(tokens: Int, costUSD: Decimal?) {
        usedTokens += tokens
        usedCostUSD += costUSD ?? 0
    }

    mutating func raise(tokens: Int, costUSD: Decimal?) {
        approvedTokens += tokens
        if let approved = approvedCostUSD { approvedCostUSD = approved + (costUSD ?? 0) }
    }
}

/// One approval per task: the first untainted call asks for an allowance, later ones that fit in it go without a
/// question. A tainted call is always asked on its own and neither reads, spends nor grants the allowance. A call is
/// charged when it is let through, because a failed one may have been billed. Use one gate per task.
@MainActor
public final class AllowanceConsentGate: TaskConsentGate {
    /// What the user approved so far, for the last target approved.
    public private(set) var allowance: TaskAllowance?

    private let presenter: any TaskConsentGate
    private let plannedRemoteCalls: Int

    /// `plannedRemoteCalls` sizes the first request: that many calls like the first one.
    public init(presenter: any TaskConsentGate, plannedRemoteCalls: Int) {
        self.presenter = presenter
        self.plannedRemoteCalls = max(plannedRemoteCalls, 1)
    }

    public func requestConsent(_ request: TaskConsentRequest) async -> EgressConsentResult {
        var question = request
        question.allowance = nil
        question.isLimitReached = false
        guard !request.isTainted else { return await presenter.requestConsent(question) }

        let payload = request.egress.payload
        let tokens = payload.estimatedInputTokens + payload.maxTokens
        let cost = request.offer.projectedCostUSD
        let key = CircuitBreakerKey(request.target)
        var granted: TaskAllowance
        if var current = allowance, current.key == key {
            if current.covers(tokens: tokens, costUSD: cost) {
                current.charge(tokens: tokens, costUSD: cost)
                allowance = current
                return .notRequired
            }
            question.allowance = current
            question.isLimitReached = true
            granted = current
            granted.raise(tokens: tokens, costUSD: cost)
        } else {
            granted = TaskAllowance(
                key: key, approvedTokens: tokens * plannedRemoteCalls,
                approvedCostUSD: cost.map { $0 * Decimal(plannedRemoteCalls) })
            question.allowance = granted
        }
        let answer = await presenter.requestConsent(question)
        if answer == .approved {
            granted.charge(tokens: tokens, costUSD: cost)
            allowance = granted
        }
        return answer
    }
}
