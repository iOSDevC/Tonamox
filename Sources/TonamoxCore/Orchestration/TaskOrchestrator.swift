import Foundation

/// What a local step produced.
public struct StepExecution: Sendable, Equatable {
    public let text: String
    /// The on-device engine that wrote it, recorded as ``Provenance/local(engine:)``.
    public let engine: String

    public init(text: String, engine: String) {
        self.text = text
        self.engine = engine
    }
}

/// Runs one plan step on an on-device engine. The app adapts its engines (GGUF, MLX, Apple Intelligence) to this;
/// tests use a fake. Remote work never goes through it: handoffs go through ``TaskOrchestrator``.
public protocol StepExecutor: Sendable {
    /// Runs `step` over `inputs`, already fitted to the local window, for the user's `question`.
    func run(_ step: PlanStep, inputs: [TaskEntry], question: String) async throws -> StepExecution
}

/// The remote calls of one task, so its spend can be shown on its own.
public struct TaskTally: Sendable {
    public struct Call: Sendable {
        public let stepID: TaskStepID
        public let destination: EgressDestination
        /// Answered by ``ResponseCache``: nothing was sent and nothing billed.
        public let fromCache: Bool
        /// The ledger record; nil for a cache hit or a failure before anything was billed.
        public let ledgerRecord: CostLedger.Record?

        /// 0 for a cache hit; nil when the cost is unknown.
        public var costUSD: Decimal? { fromCache ? 0 : ledgerRecord?.costUSD }
    }

    public private(set) var calls: [Call] = []

    public init() {}

    mutating func append(_ call: Call) { calls.append(call) }

    /// Spend of the calls whose cost is known; a lower bound while ``unknownCostCount`` is above zero.
    public var knownCostUSD: Decimal { calls.reduce(Decimal(0)) { $0 + ($1.costUSD ?? 0) } }
    public var unknownCostCount: Int { calls.filter { $0.costUSD == nil }.count }
    public var cachedCount: Int { calls.filter(\.fromCache).count }
}

/// How one task's steps run.
public struct TaskRunSettings: Sendable {
    public var policy: EscalationPolicy
    /// Where a handoff goes; nil keeps every step local.
    public var handoffTarget: RemoteTarget?
    /// The on-device engine's window; its ``EngineBudget/contextWindow`` is the size-overflow reference.
    public var localBudget: EngineBudget
    public var maxTokens: Int
    public var systemPrompt: String?
    public var modelDomain: Model.Domain?
    public var temperature: Float?

    public init(
        policy: EscalationPolicy, handoffTarget: RemoteTarget?, localBudget: EngineBudget, maxTokens: Int = 1024,
        systemPrompt: String? = nil, modelDomain: Model.Domain? = nil, temperature: Float? = nil
    ) {
        self.policy = policy
        self.handoffTarget = handoffTarget
        self.localBudget = localBudget
        self.maxTokens = maxTokens
        self.systemPrompt = systemPrompt
        self.modelDomain = modelDomain
        self.temperature = temperature
    }
}

/// What happened to one step.
public struct StepOutcome: Sendable {
    public enum KeptLocalReason: Sendable, Equatable {
        /// No handoff target was configured.
        case noTarget
        /// The escalation policy kept it local (mode off, no trigger, cloud offline).
        case policyStayedLocal
        /// The user, or the consent gate, declined.
        case declined
        /// The target's circuit breaker is open; the next probe is admitted at `until` (nil: a probe is in flight).
        case breakerOpen(until: Date?)
        /// The remote call failed.
        case remoteFailed
        /// The step may not leave the device (`.local` engine, or no `allowsEgress`), whatever the rules chose.
        case egressNotAllowed
    }

    public enum Placement: Sendable, Equatable {
        case local
        case remote(fromCache: Bool)
        case keptLocal(KeptLocalReason)
    }

    public let stepID: TaskStepID
    /// The routing verdict that decided the step: the pre-draft one when it sent the step remote before any local
    /// run (size overflow), even if the step was then kept local; otherwise the one evaluated on the local draft.
    public let verdict: RoutingVerdict
    public let disposition: Placement
    /// The step's output as stored.
    public let output: TaskEntry
    /// The context built for the remote engine, when the step was routed there.
    public let egress: EgressPlan?
}

/// Runs an ``OrchestrationPlan`` over one ``TaskContextStore``: local steps through a ``StepExecutor``, handoffs
/// through `HybridEscalator` with an ``EgressPlan`` context (never the whole history), the ``TrifectaGuard`` before
/// every step and the ``CircuitBreakerRegistry`` before any offer or send.
@MainActor
public final class TaskOrchestrator {
    public let store: TaskContextStore
    /// The remote calls this task made.
    public private(set) var tally = TaskTally()

    private let executor: any StepExecutor
    private let escalator: HybridEscalator
    private let breakers: CircuitBreakerRegistry?
    private let rules: RoutingRuleTable
    private let builder: EgressPlanBuilder

    /// `escalator` must not be shared with another task: a failed call's cost is read from its `lastRecord`.
    public init(
        store: TaskContextStore,
        executor: any StepExecutor,
        escalator: HybridEscalator,
        breakers: CircuitBreakerRegistry? = nil,
        rules: RoutingRuleTable = .standard,
        builder: EgressPlanBuilder = EgressPlanBuilder()
    ) {
        self.store = store
        self.executor = executor
        self.escalator = escalator
        self.breakers = breakers
        self.rules = rules
        self.builder = builder
    }

    /// Validates `plan` against the entries in the store, then runs its steps in order.
    public func run(
        _ plan: OrchestrationPlan, question: String, settings: TaskRunSettings, consent: any ConsentGate,
        imageSteps: Set<TaskStepID> = []
    ) async throws -> [StepOutcome] {
        try plan.validate(sources: await store.entries)
        var outcomes: [StepOutcome] = []
        for step in plan.steps {
            outcomes.append(try await runStep(
                step, question: question, hasImage: imageSteps.contains(step.id), settings: settings,
                consent: consent))
        }
        return outcomes
    }

    /// Runs one step: guard, route before the attempt (size overflow), local draft, route after it (low
    /// confidence), handoff. A step kept local after a size overflow runs on the inputs that fit the local window.
    public func runStep(
        _ step: PlanStep, question: String, hasImage: Bool = false, settings: TaskRunSettings,
        consent: any ConsentGate
    ) async throws -> StepOutcome {
        if step.engine == .localWithHandoff && !step.allowsEgress {
            throw OrchestrationPlan.PlanError.handoffWithoutEgress(step.id)
        }
        let all = await store.entries
        var seen = Set<TaskEntryID>()
        let inputs = try step.inputs
            .flatMap { try OrchestrationPlan.resolve($0, for: step.id, in: all) }
            .filter { seen.insert($0.id).inserted }
        try TrifectaGuard.check(
            step: step.id, inputs: inputs.map(\.labels) + [step.toolLabels], channels: step.channels)
        let labels = EntryLabels.propagated(from: inputs.map(\.labels), floor: step.toolLabels)
        let promptTokens = ContextCompressor.estimateTokens(
            (settings.systemPrompt ?? "") + inputs.map(\.text).joined() + question)

        var routing = StepRoutingInput(
            engine: step.engine, hasImage: hasImage, isTainted: labels.isUntrusted, promptTokens: promptTokens,
            localContextWindow: settings.localBudget.contextWindow, modelDomain: settings.modelDomain)
        let before = rules.evaluate(routing)
        var localInputs = inputs
        if before.route != .local {
            let attempt = try await sendRemote(
                step, inputs: inputs, question: question, draft: nil, route: before.route, tainted: labels.isUntrusted,
                promptTokens: promptTokens, settings: settings, consent: consent)
            if case .sent(let output, let fromCache, let plan) = attempt {
                return StepOutcome(
                    stepID: step.id, verdict: before, disposition: .remote(fromCache: fromCache), output: output,
                    egress: plan)
            }
            localInputs = try await store.entries(fitting: settings.localBudget, among: inputs.map(\.id))
            let draft = try await runLocal(step, inputs: localInputs, question: question, floor: step.toolLabels)
            return StepOutcome(
                stepID: step.id, verdict: before, disposition: .keptLocal(attempt.keptReason), output: draft,
                egress: attempt.plan)
        }

        let draft = try await runLocal(step, inputs: localInputs, question: question, floor: step.toolLabels)
        routing.localDraft = draft.text
        let after = rules.evaluate(routing)
        guard after.route != .local else {
            return StepOutcome(stepID: step.id, verdict: after, disposition: .local, output: draft, egress: nil)
        }
        let attempt = try await sendRemote(
            step, inputs: inputs, question: question, draft: draft, route: after.route, tainted: labels.isUntrusted,
            promptTokens: promptTokens, settings: settings, consent: consent)
        switch attempt {
        case .sent(let output, let fromCache, let plan):
            return StepOutcome(
                stepID: step.id, verdict: after, disposition: .remote(fromCache: fromCache), output: output,
                egress: plan)
        case .kept(let reason, let plan):
            return StepOutcome(
                stepID: step.id, verdict: after, disposition: .keptLocal(reason), output: draft, egress: plan)
        }
    }

    // MARK: - Steps

    private func runLocal(
        _ step: PlanStep, inputs: [TaskEntry], question: String, floor: EntryLabels
    ) async throws -> TaskEntry {
        let execution = try await executor.run(step, inputs: inputs, question: question)
        return try await store.addOutput(
            execution.text, from: .local(engine: execution.engine), stepID: step.id, readFrom: inputs.map(\.id),
            floor: floor)
    }

    private enum RemoteAttempt {
        case sent(TaskEntry, fromCache: Bool, plan: EgressPlan)
        case kept(StepOutcome.KeptLocalReason, plan: EgressPlan?)

        var keptReason: StepOutcome.KeptLocalReason {
            if case .kept(let reason, _) = self { return reason }
            return .policyStayedLocal
        }

        var plan: EgressPlan? {
            switch self {
            case .sent(_, _, let plan): plan
            case .kept(_, let plan): plan
            }
        }
    }

    private func sendRemote(
        _ step: PlanStep, inputs: [TaskEntry], question: String, draft: TaskEntry?, route: StepRoute, tainted: Bool,
        promptTokens: Int, settings: TaskRunSettings, consent: any ConsentGate
    ) async throws -> RemoteAttempt {
        // Fails closed when a custom rule table routes a step that may not leave the device.
        guard step.engine == .localWithHandoff, step.allowsEgress else { return .kept(.egressNotAllowed, plan: nil) }
        guard let target = settings.handoffTarget else { return .kept(.noTarget, plan: nil) }
        let policy = settings.policy.forTaskEgress
        let plan = try builder.build(
            entries: inputs, question: question, systemPrompt: settings.systemPrompt, target: target,
            policy: policy, maxTokens: settings.maxTokens)
        let key = CircuitBreakerKey(target)
        let ticket: CircuitBreaker.Ticket?
        if let breakers {
            switch await breakers.admit(key) {
            case .refused(let until): return .kept(.breakerOpen(until: until), plan: plan)
            case .allowed(let admitted), .probe(let admitted): ticket = admitted
            }
        } else {
            ticket = nil
        }
        func report(_ verdict: CircuitBreaker.Verdict) async {
            guard let breakers, let ticket else { return }
            await breakers.record(verdict, ticket: ticket, for: key)
        }

        let result: HybridEscalator.Result?
        do {
            if let draft {
                // `tainted` is routeAndEscalate's only way to force an offer, which an `.offerRemote` row demands.
                var forcesOffer = tainted
                if case .offerRemote = route { forcesOffer = true }
                result = try await escalator.routeAndEscalate(
                    policy: policy, systemPrompt: settings.systemPrompt, context: plan.context, question: question,
                    domain: settings.modelDomain, localContextWindow: settings.localBudget.contextWindow,
                    localAnswer: draft.text, tainted: forcesOffer, consent: consent, maxTokens: settings.maxTokens,
                    targets: [target], temperature: settings.temperature)
            } else {
                result = try await offerWithoutDraft(
                    plan, to: target, policy: policy, promptTokens: promptTokens, settings: settings,
                    consent: consent)
            }
        } catch TonamoxError.escalationDeclined {
            await report(.neutral)
            return .kept(.declined, plan: plan)
        } catch {
            await report(CircuitBreaker.verdict(for: error))
            // Conservative: a failed request may have left the device.
            await store.recordEgress(plan, stepID: step.id)
            if let record = escalator.lastRecord {
                tally.append(TaskTally.Call(
                    stepID: step.id, destination: plan.destination, fromCache: false, ledgerRecord: record))
            }
            if error is CancellationError { throw error }
            return .kept(.remoteFailed, plan: plan)
        }

        guard let result else {
            await report(.neutral)
            return .kept(.policyStayedLocal, plan: plan)
        }
        // A cache hit says nothing about whether the target is reachable.
        await report(result.fromCache ? .neutral : .success)
        tally.append(TaskTally.Call(
            stepID: step.id, destination: plan.destination, fromCache: result.fromCache,
            ledgerRecord: result.costRecord))
        if !result.fromCache { await store.recordEgress(plan, stepID: step.id) }
        let output = try await store.addOutput(
            result.answer, from: .remote(provider: target.provider.id, model: target.modelID), stepID: step.id,
            readFrom: inputs.map(\.id), floor: step.toolLabels)
        return .sent(output, fromCache: result.fromCache, plan: plan)
    }

    /// Size overflow before any local draft: always asked, never sent automatically. Same rules and offer as
    /// `routeAndEscalate`, except that the router reads the raw prompt size, not the already-fitted context's.
    private func offerWithoutDraft(
        _ plan: EgressPlan, to target: RemoteTarget, policy: EscalationPolicy, promptTokens: Int,
        settings: TaskRunSettings, consent: any ConsentGate
    ) async throws -> HybridEscalator.Result? {
        let input = escalator.routingInput(
            policy: policy, target: target, promptTokens: promptTokens,
            pricedInputTokens: plan.payload.estimatedInputTokens, maxTokens: settings.maxTokens,
            localContextWindow: settings.localBudget.contextWindow, localAnswer: nil, domain: settings.modelDomain)
        let reason: EscalationReason
        switch EscalationRouter.decide(input) {
        case .stayLocal: return nil
        // An `.escalate` (LAN under auto mode) is asked too: this route is never sent without consent.
        case .offer(let offered), .escalate(let offered): reason = offered
        }
        let offer = EscalationOffer(
            reason: reason, projectedCostUSD: input.projectedCostUSD, sessionSpentUSD: input.sessionSpentUSD,
            unpricedRecordCount: input.unpricedRecordCount, costCapUSD: policy.costCapUSDPerSession,
            payload: plan.payload)
        guard await consent.requestConsent(target: target, preview: plan.payload.compression, offer: offer) else {
            throw TonamoxError.escalationDeclined
        }
        return try await escalator.escalate(plan.payload, to: target, temperature: settings.temperature)
    }
}
