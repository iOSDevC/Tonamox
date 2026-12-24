import Foundation

/// What a local step produced.
public struct StepExecution: Sendable, Equatable {
    public let text: String
    /// The on-device engine that wrote it, recorded as ``Provenance/local(engine:)``.
    public let engine: String
    /// The tokens the engine counted; nil when it reports none.
    public let usage: TokenUsage?
    /// The text ends at the answer limit, not where the model finished.
    public let isCut: Bool

    public init(text: String, engine: String, usage: TokenUsage? = nil, isCut: Bool = false) {
        self.text = text
        self.engine = engine
        self.usage = usage
        self.isCut = isCut
    }
}

/// Runs one plan step on an on-device engine. The app adapts its engines (GGUF, MLX, Apple Intelligence) to this;
/// tests use a fake. Remote work never goes through it: handoffs go through ``TaskOrchestrator``.
public protocol StepExecutor: Sendable {
    /// Runs `step` over `inputs` for the user's `question`. The inputs are raw: the executor fits them to its window
    /// (only after a size overflow are they already the entries that fit). Throw when cancelled or interrupted:
    /// whatever is returned is stored as the step's finished output.
    func run(_ step: PlanStep, inputs: [TaskEntry], question: String) async throws -> StepExecution
}

/// The remote calls of one task, so its spend can be shown on its own.
public struct TaskTally: Sendable {
    public struct Call: Sendable {
        public let stepID: TaskStepID
        public let destination: EgressDestination
        /// Answered by ``ResponseCache``: nothing was sent and nothing billed.
        public let fromCache: Bool
        /// The ledger record; nil for a cache hit, and for a call that failed or was stopped before any output, whose
        /// cost is then unknown.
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
    /// The reasoning a remote call asks for; add its ``RemoteReasoning/outputAllowance`` to ``maxTokens`` first.
    public var reasoning: RemoteReasoning?
    /// False neither reads nor writes ``ResponseCache`` in any remote call of the task.
    public var usesResponseCache: Bool

    public init(
        policy: EscalationPolicy, handoffTarget: RemoteTarget?, localBudget: EngineBudget, maxTokens: Int = 1024,
        systemPrompt: String? = nil, modelDomain: Model.Domain? = nil, temperature: Float? = nil,
        reasoning: RemoteReasoning? = nil, usesResponseCache: Bool = true
    ) {
        self.policy = policy
        self.handoffTarget = handoffTarget
        self.localBudget = localBudget
        self.maxTokens = maxTokens
        self.systemPrompt = systemPrompt
        self.modelDomain = modelDomain
        self.temperature = temperature
        self.reasoning = reasoning
        self.usesResponseCache = usesResponseCache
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
        /// `EscalationRouter.decideUserRequested` refused the send; nothing was asked.
        case refused(UserRequestRefusal)
        /// The remote answer was blank once its reasoning was removed; the call may have been billed.
        case emptyAnswer
        /// The gate could not ask (another request is on screen), so nobody declined.
        case consentUnavailable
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
    /// The tokens of the step's local run, also when a remote answer then replaced its draft; nil when nothing ran
    /// on the device or its engine reported none.
    public let localUsage: TokenUsage?
    /// ``output`` is a local text that ends at the answer limit.
    public let isCut: Bool

    init(
        stepID: TaskStepID, verdict: RoutingVerdict, disposition: Placement, output: TaskEntry, egress: EgressPlan?,
        localUsage: TokenUsage? = nil, isCut: Bool = false
    ) {
        self.stepID = stepID
        self.verdict = verdict
        self.disposition = disposition
        self.output = output
        self.egress = egress
        self.localUsage = localUsage
        self.isCut = isCut
    }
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
    /// The last entry the trigger rows have seen.
    private var checkedThrough: TaskEntryID?
    /// The escalator's, so every remote route of the task reads the same state.
    var isOnline: @MainActor () -> Bool {
        get { escalator.isOnline }
        set { escalator.isOnline = newValue }
    }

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

    /// Runs one step: guard, route before the attempt (size overflow), local draft, route after it (low confidence
    /// or an ``EscalationTrigger``), handoff. A step kept local after a size overflow runs on the inputs that fit
    /// the local window.
    public func runStep(
        _ step: PlanStep, question: String, hasImage: Bool = false, settings: TaskRunSettings,
        consent: any ConsentGate
    ) async throws -> StepOutcome {
        let (inputs, labels) = try await prepare(step)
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
            // A gate closed by a cancel answers like a declined one; it must not start local work.
            try Task.checkCancellation()
            let (draft, run) = try await runLocal(
                step, inputs: localInputs, question: question, floor: step.toolLabels)
            return StepOutcome(
                stepID: step.id, verdict: before, disposition: .keptLocal(attempt.keptReason), output: draft,
                egress: attempt.plan, localUsage: run.usage, isCut: run.isCut)
        }

        try Task.checkCancellation()
        let (draft, run) = try await runLocal(step, inputs: localInputs, question: question, floor: step.toolLabels)
        routing.localDraft = draft.text
        let recorded = await store.entries
        routing.progress = TaskProgress(entries: recorded, checkedThrough: checkedThrough)
        let after = rules.evaluate(routing)
        // A row that kept the step local may sit above the trigger rows: what was due stays due for the next step.
        if after.route != .local || after.ruleName == nil { checkedThrough = recorded.last?.id }
        guard after.route != .local else {
            return StepOutcome(stepID: step.id, verdict: after, disposition: .local, output: draft, egress: nil,
                               localUsage: run.usage, isCut: run.isCut)
        }
        let attempt = try await sendRemote(
            step, inputs: inputs, question: question, draft: draft, route: after.route, tainted: labels.isUntrusted,
            hasFiredTrigger: after.firedTrigger != nil, promptTokens: promptTokens, settings: settings,
            consent: consent)
        switch attempt {
        case .sent(let output, let fromCache, let plan):
            return StepOutcome(
                stepID: step.id, verdict: after, disposition: .remote(fromCache: fromCache), output: output,
                egress: plan, localUsage: run.usage)
        case .kept(let reason, let plan):
            return StepOutcome(
                stepID: step.id, verdict: after, disposition: .keptLocal(reason), output: draft, egress: plan,
                localUsage: run.usage, isCut: run.isCut)
        }
    }

    // MARK: - Steps remote by design

    /// Offers `step` to the handoff target without a local draft and without the routing table, for a step planned to
    /// be remote. Nothing here runs on the device: when the step is not sent the caller picks the fallback. The gate is
    /// asked on every call the policy, the cost cap and the breaker let through, also under `.autoWithConsentMemory`.
    /// A cancel is returned as ``RemoteStepResult/Placement/stopped``, not thrown, so what was built and billed is not
    /// lost. Throws a plan or guard violation, or the ``EgressPlanBuilder``'s error.
    public func offerStep(
        _ step: PlanStep, question: String, settings: TaskRunSettings, consent: any TaskConsentGate
    ) async throws -> RemoteStepResult {
        let (inputs, labels) = try await prepare(step)
        guard step.engine == .localWithHandoff, step.allowsEgress else {
            return RemoteStepResult(disposition: .kept(.egressNotAllowed))
        }
        guard let target = settings.handoffTarget else { return RemoteStepResult(disposition: .kept(.noTarget)) }
        let tainted = labels.isUntrusted
        let policy = settings.policy.forTaskEgress
        let plan = try builder.build(
            entries: inputs, question: question, systemPrompt: settings.systemPrompt, target: target,
            policy: policy, maxTokens: settings.maxTokens)

        let input = escalator.routingInput(
            policy: policy, target: target, promptTokens: plan.payload.estimatedInputTokens,
            maxTokens: settings.maxTokens, localContextWindow: settings.localBudget.contextWindow, localAnswer: nil,
            domain: settings.modelDomain, tainted: tainted)
        let reason: EscalationReason
        switch EscalationRouter.decideUserRequested(input) {
        case .refuse(let refusal): return RemoteStepResult(disposition: .kept(.refused(refusal)), egress: plan)
        case .ask(let asked): reason = asked
        // Asked too: a policy that sends to the LAN on its own does not approve a task.
        case .send: reason = .userRequested
        }

        let pass: BreakerPass
        switch await admit(target) {
        case .refused(let until): return RemoteStepResult(disposition: .kept(.breakerOpen(until: until)), egress: plan)
        case .admitted(let admitted): pass = admitted
        }
        if Task.isCancelled {
            await pass.report(.neutral)
            return RemoteStepResult(disposition: .stopped, egress: plan)
        }
        let answer = await consent.requestConsent(TaskConsentRequest(
            target: target, stepID: step.id, egress: plan,
            offer: EscalationOffer(
                reason: reason, projectedCostUSD: input.projectedCostUSD, sessionSpentUSD: input.sessionSpentUSD,
                unpricedRecordCount: input.unpricedRecordCount, costCapUSD: policy.costCapUSDPerSession,
                payload: plan.payload),
            isTainted: tainted))
        // Whatever the gate answered: a cancel closes it with an answer the user never gave.
        if Task.isCancelled {
            await pass.report(.neutral)
            return RemoteStepResult(disposition: .stopped, egress: plan)
        }
        switch answer {
        case .approved:
            break
        case .notRequired where !tainted:
            break
        case .notRequired, .declined:
            await pass.report(.neutral)
            return RemoteStepResult(disposition: .kept(.declined), egress: plan, consent: .declined)
        case .notAsked:
            await pass.report(.neutral)
            return RemoteStepResult(disposition: .kept(.consentUnavailable), egress: plan)
        }

        let result: HybridEscalator.Result
        do {
            result = try await escalator.escalate(
                plan.payload, to: target, temperature: settings.temperature, reasoning: settings.reasoning,
                usesResponseCache: settings.usesResponseCache)
        } catch {
            // A cancelled transport can surface as any error, `URLError(.cancelled)` included.
            let isStopped = Task.isCancelled || error is CancellationError
            let billed = await settleFailure(
                plan, stepID: step.id, verdict: isStopped ? .neutral : CircuitBreaker.verdict(for: error), pass: pass,
                countsUnrecorded: true)
            return RemoteStepResult(
                disposition: isStopped ? .stopped : .kept(.remoteFailed), egress: plan, consent: answer,
                failure: isStopped ? nil : error, costRecord: billed)
        }
        await settleSuccess(result, plan: plan, stepID: step.id, pass: pass)
        guard let text = result.visibleAnswer else {
            return RemoteStepResult(
                disposition: .kept(.emptyAnswer), egress: plan, consent: answer, costRecord: result.costRecord)
        }
        let output = try await store.addOutput(
            text, from: .remote(provider: target.provider.id, model: target.modelID), stepID: step.id,
            readFrom: inputs.map(\.id), floor: step.toolLabels)
        return RemoteStepResult(
            disposition: .sent(output: output, fromCache: result.fromCache), egress: plan, consent: answer,
            costRecord: result.costRecord)
    }

    // MARK: - Steps

    /// The step's resolved inputs and the labels of what it will read, once its plan shape and ``TrifectaGuard`` pass.
    private func prepare(_ step: PlanStep) async throws -> (inputs: [TaskEntry], labels: EntryLabels) {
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
        return (inputs, EntryLabels.propagated(from: inputs.map(\.labels), floor: step.toolLabels))
    }

    private func runLocal(
        _ step: PlanStep, inputs: [TaskEntry], question: String, floor: EntryLabels
    ) async throws -> (output: TaskEntry, run: StepExecution) {
        let execution = try await executor.run(step, inputs: inputs, question: question)
        let output = try await store.addOutput(
            execution.text, from: .local(engine: execution.engine), stepID: step.id, readFrom: inputs.map(\.id),
            floor: floor)
        return (output, execution)
    }

    /// One admitted call; every admission must be reported once, or a probe keeps its slot.
    private struct BreakerPass {
        let registry: CircuitBreakerRegistry?
        let admission: CircuitBreaker.Ticket?
        let key: CircuitBreakerKey

        func report(_ verdict: CircuitBreaker.Verdict) async {
            guard let registry, let admission else { return }
            await registry.record(verdict, ticket: admission, for: key)
        }
    }

    private enum BreakerAnswer {
        case admitted(BreakerPass)
        case refused(until: Date?)
    }

    private func admit(_ target: RemoteTarget) async -> BreakerAnswer {
        let key = CircuitBreakerKey(target)
        guard let breakers else { return .admitted(BreakerPass(registry: nil, admission: nil, key: key)) }
        switch await breakers.admit(key) {
        case .refused(let until):
            return .refused(until: until)
        case .allowed(let ticket), .probe(let ticket):
            return .admitted(BreakerPass(registry: breakers, admission: ticket, key: key))
        }
    }

    /// Accounts for an answered call.
    private func settleSuccess(
        _ result: HybridEscalator.Result, plan: EgressPlan, stepID: TaskStepID, pass: BreakerPass
    ) async {
        // A cache hit says nothing about whether the target is reachable.
        await pass.report(result.fromCache ? .neutral : .success)
        tally.append(TaskTally.Call(
            stepID: stepID, destination: plan.destination, fromCache: result.fromCache,
            ledgerRecord: result.costRecord))
        if !result.fromCache { await store.recordEgress(plan, stepID: stepID) }
    }

    /// Accounts for a call that threw and returns its ledger record, if anything was billed. `countsUnrecorded` tallies
    /// it without one too; false where the error may come from before the send.
    private func settleFailure(
        _ plan: EgressPlan, stepID: TaskStepID, verdict: CircuitBreaker.Verdict, pass: BreakerPass,
        countsUnrecorded: Bool = false
    ) async -> CostLedger.Record? {
        await pass.report(verdict)
        // Conservative: a failed request may have left the device.
        await store.recordEgress(plan, stepID: stepID)
        let record = escalator.lastRecord
        guard record != nil || countsUnrecorded else { return nil }
        tally.append(TaskTally.Call(
            stepID: stepID, destination: plan.destination, fromCache: false, ledgerRecord: record))
        return record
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
        hasFiredTrigger: Bool = false, promptTokens: Int, settings: TaskRunSettings, consent: any ConsentGate
    ) async throws -> RemoteAttempt {
        // Fails closed when a custom rule table routes a step that may not leave the device.
        guard step.engine == .localWithHandoff, step.allowsEgress else { return .kept(.egressNotAllowed, plan: nil) }
        guard let target = settings.handoffTarget else { return .kept(.noTarget, plan: nil) }
        let policy = settings.policy.forTaskEgress
        let plan = try builder.build(
            entries: inputs, question: question, systemPrompt: settings.systemPrompt, target: target,
            policy: policy, maxTokens: settings.maxTokens)
        let pass: BreakerPass
        switch await admit(target) {
        case .refused(let until): return .kept(.breakerOpen(until: until), plan: plan)
        case .admitted(let admitted): pass = admitted
        }

        let result: HybridEscalator.Result?
        do {
            if let draft {
                // `tainted` is routeAndEscalate's only way to force an offer, which an `.offerRemote` row demands.
                var forcesOffer = tainted
                if case .offerRemote = route { forcesOffer = true }
                // The router only reads the answer to judge it: an empty one gets a trigger the low-confidence verdict.
                let judgedAnswer = hasFiredTrigger ? "" : draft.text
                result = try await escalator.routeAndEscalate(
                    policy: policy, systemPrompt: settings.systemPrompt, context: plan.context, question: question,
                    domain: settings.modelDomain, localContextWindow: settings.localBudget.contextWindow,
                    localAnswer: judgedAnswer, tainted: forcesOffer, consent: consent, maxTokens: settings.maxTokens,
                    targets: [target], temperature: settings.temperature,
                    reasoning: settings.reasoning, usesResponseCache: settings.usesResponseCache)
            } else {
                result = try await offerWithoutDraft(
                    plan, to: target, policy: policy, promptTokens: promptTokens, settings: settings,
                    consent: consent)
            }
        } catch TonamoxError.escalationDeclined {
            await pass.report(.neutral)
            return .kept(.declined, plan: plan)
        } catch {
            _ = await settleFailure(
                plan, stepID: step.id, verdict: CircuitBreaker.verdict(for: error), pass: pass)
            if error is CancellationError { throw error }
            return .kept(.remoteFailed, plan: plan)
        }

        guard let result else {
            await pass.report(.neutral)
            return .kept(.policyStayedLocal, plan: plan)
        }
        await settleSuccess(result, plan: plan, stepID: step.id, pass: pass)
        guard let text = result.visibleAnswer else { return .kept(.emptyAnswer, plan: plan) }
        let output = try await store.addOutput(
            text, from: .remote(provider: target.provider.id, model: target.modelID), stepID: step.id,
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
        return try await escalator.escalate(
            plan.payload, to: target, temperature: settings.temperature, reasoning: settings.reasoning,
            usesResponseCache: settings.usesResponseCache)
    }
}
