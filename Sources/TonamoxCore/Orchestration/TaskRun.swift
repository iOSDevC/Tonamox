import Foundation

/// A fixed plan and what to do when one of its remote steps is not answered remotely.
public struct TaskTemplate: Sendable, Hashable {
    public enum Fallback: Sendable, Hashable {
        /// Run nothing: the output of this earlier step stays the task's answer.
        case keepPrevious(TaskStepID)
        /// Run the step on the device, as ``PlanStep/keptOnDevice``.
        case runOnDevice
    }

    public let plan: OrchestrationPlan
    private let fallbacks: [TaskStepID: Fallback]

    /// A remote step missing from `fallbacks` runs on the device. After `.keepPrevious` the step has no output, so no
    /// later step may read it.
    public init(plan: OrchestrationPlan, fallbacks: [TaskStepID: Fallback] = [:]) {
        self.plan = plan
        self.fallbacks = fallbacks
    }

    public func fallback(for stepID: TaskStepID) -> Fallback {
        fallbacks[stepID] ?? .runOnDevice
    }

    /// `borrador` answers the request on the device, `revision` corrects it remotely; unsent, the draft is the answer.
    public static let draftAndReview = TaskTemplate(
        plan: OrchestrationPlan(steps: [
            PlanStep(id: "borrador", role: .draft, inputs: []),
            PlanStep(id: "revision", role: .review, engine: .localWithHandoff, inputs: [.output(of: "borrador")],
                     allowsEgress: true),
        ]),
        fallbacks: ["revision": .keepPrevious("borrador")])

    /// `extracto` reads the pasted output on the device, `respuesta` explains the extract remotely; unsent, it runs on
    /// the device. Only the extract may leave, never the paste.
    public static let diagnoseOutput = TaskTemplate(
        plan: OrchestrationPlan(steps: [
            PlanStep(id: "extracto", role: .extract, inputs: [.sources]),
            PlanStep(id: "respuesta", role: .answer, engine: .localWithHandoff, inputs: [.output(of: "extracto")],
                     allowsEgress: true),
        ]),
        fallbacks: ["respuesta": .runOnDevice])
}

extension PlanStep {
    /// The same step for the on-device engine only, with no egress.
    public var keptOnDevice: PlanStep {
        PlanStep(id: id, role: role, engine: .local, inputs: inputs, allowedTools: allowedTools)
    }
}

extension RemoteTarget {
    /// A copy whose window leaves about `contextTokens` of context after an answer of `answerTokens`, so a task sends
    /// little even to a large model; a smaller known window stays. Pass the run's `maxTokens` and
    /// ``EscalationPolicy/keepRatio``. Provider and model do not change, so neither do breaker and cache keys.
    public func cappedForTask(contextTokens: Int = 2000, answerTokens: Int, keepRatio: Double) -> RemoteTarget {
        // Without a ratio the budget is already its minimum.
        guard keepRatio > 0 else { return self }
        let needed = Int((Double(contextTokens + answerTokens) / keepRatio).rounded(.up))
        return RemoteTarget(
            provider: provider, modelID: modelID, contextLength: contextLength.map { min($0, needed) } ?? needed,
            origin: origin)
    }
}

/// What a step cost, so an unknown cost is never shown as zero.
public enum TaskStepCostState: Sendable, Equatable {
    case onDevice
    case cached
    case known(Decimal)
    case unknown
}

/// One step of a ``TaskRun``: its output, or why it has none.
public struct TaskStepRecord: Sendable {
    public let stepID: TaskStepID
    public let role: StepRole
    /// Nil when the step produced nothing: kept with ``TaskTemplate/Fallback/keepPrevious(_:)``, stopped or failed.
    public let output: TaskEntry?
    /// What the remote attempt did; nil for a step planned to run on the device.
    public let remoteAttempt: RemoteStepResult?
    /// The tokens of the local run that wrote ``output``.
    public let localUsage: TokenUsage?
    /// ``output`` is a local text that ends at the answer limit.
    public let isCut: Bool
    /// Cancelled or interrupted before it finished.
    public let isStopped: Bool
    /// The error that ended the step or, when it went on without the remote answer, the remote call's.
    public let failure: (any Error)?

    init(
        _ step: PlanStep, output: TaskEntry? = nil, remoteAttempt: RemoteStepResult? = nil,
        localUsage: TokenUsage? = nil, isCut: Bool = false, isStopped: Bool = false, failure: (any Error)? = nil
    ) {
        self.stepID = step.id
        self.role = step.role
        self.output = output
        self.remoteAttempt = remoteAttempt
        self.localUsage = localUsage
        self.isCut = isCut
        self.isStopped = isStopped
        self.failure = failure ?? remoteAttempt?.failure
    }

    public var origin: Provenance? { output?.origin }
    public var labels: EntryLabels? { output?.labels }
    public var text: String? { output?.text }
    /// Tokens of the engine that wrote ``output``, or of a billed call that gave none; nil when not reported.
    public var usage: TokenUsage? { localUsage ?? (isLocalOutput ? nil : remoteAttempt?.costRecord?.usage) }

    /// The remote call's cost, also under a local ``output``: `.unknown` when it was made and left no record. Nil when
    /// nothing ran to the end.
    public var costState: TaskStepCostState? {
        if let record = remoteAttempt?.costRecord { return record.costUSD.map { .known($0) } ?? .unknown }
        if remoteAttempt?.isFromCache == true { return .cached }
        if remoteAttempt?.wasCalled == true { return .unknown }
        return isLocalOutput ? .onDevice : nil
    }

    public var keptReason: StepOutcome.KeptLocalReason? {
        guard case .kept(let reason)? = remoteAttempt?.disposition else { return nil }
        return reason
    }

    /// What was sent, or would have been: see ``RemoteStepResult/wasCalled``.
    public var manifest: [EgressManifestEntry] { remoteAttempt?.egress?.manifest ?? [] }

    private var isLocalOutput: Bool {
        guard case .local? = output?.origin else { return false }
        return true
    }
}

/// Progress of a ``TaskRun``.
public enum TaskRunEvent: Sendable {
    /// Sent again with `isRemote` false when a remote step falls back to the device.
    case started(TaskStepID, isRemote: Bool)
    /// Once per started step, also when it was stopped or failed.
    case finished(TaskStepRecord)
}

/// How a ``TaskRun`` ended and everything it produced, in memory only.
public struct TaskRunResult: Sendable {
    public enum Completion: Sendable {
        case finished
        /// Cancelled, or interrupted by the background or the device guard.
        case stopped
        case failed(any Error)
    }

    public let ending: Completion
    /// The last completed output, also when the run stopped or failed; nil when no step completed.
    public let answer: TaskEntry?
    /// A `.review` step was answered remotely. Always false for a template without one.
    public let isReviewed: Bool
    public let steps: [TaskStepRecord]
    public let tally: TaskTally
    public let trace: RunTrace
}

/// Runs a ``TaskTemplate`` once: local steps on the device, remote ones through
/// ``TaskOrchestrator/offerStep(_:question:settings:consent:)`` and then the template's fallback. The user's request is
/// the question of every step, never a store entry; put only outside content (a paste) in the store first.
///
/// ``TaskTemplate/draftAndReview`` and ``TaskTemplate/diagnoseOutput`` make at most one remote call each, so with them
/// an ``AllowanceConsentGate`` never reaches a second call or its limit question; nor do they reach the
/// ``EscalationTrigger`` rows, which act on `.localWithHandoff` steps run through `runStep`.
@MainActor
public final class TaskRun {
    private let template: TaskTemplate
    private let orchestrator: TaskOrchestrator
    private let instructions: [TaskStepID: String]
    private let settings: @MainActor () -> TaskRunSettings
    private let gate: any TaskConsentGate

    private var trace: RunTrace
    private var steps: [TaskStepRecord] = []
    private var answer: TaskEntry?
    private var isReviewed = false

    /// `instructions` are the system prompts by step; a step without one keeps the settings' own. `settings` is read
    /// right before each step, so a target or permission removed while a step runs already counts for the next one.
    public init(
        template: TaskTemplate, orchestrator: TaskOrchestrator, instructions: [TaskStepID: String] = [:],
        settings: @escaping @MainActor () -> TaskRunSettings, gate: any TaskConsentGate
    ) {
        self.template = template
        self.orchestrator = orchestrator
        self.instructions = instructions
        self.settings = settings
        self.gate = gate
        self.trace = RunTrace(taskID: orchestrator.store.taskID)
    }

    /// Call it once per instance.
    public func run(
        question: String, onEvent: @escaping @MainActor (TaskRunEvent) -> Void = { _ in }
    ) async -> TaskRunResult {
        let ending: TaskRunResult.Completion
        do {
            trace.recordTask(goal: question)
            let sources = await orchestrator.store.entries
            for source in sources { trace.recordStep(source) }
            try template.plan.validate(sources: sources)
            for step in template.plan.steps {
                try Task.checkCancellation()
                if step.engine == .localWithHandoff {
                    try await runRemote(step, question: question, onEvent: onEvent)
                } else {
                    onEvent(.started(step.id, isRemote: false))
                    try await runOnDevice(step, question: question, onEvent: onEvent)
                }
            }
            ending = .finished
        } catch {
            ending = Self.isStop(error) ? .stopped : .failed(error)
        }
        return TaskRunResult(
            ending: ending, answer: answer, isReviewed: isReviewed, steps: steps, tally: orchestrator.tally,
            trace: trace)
    }

    private func runRemote(
        _ step: PlanStep, question: String, onEvent: @MainActor (TaskRunEvent) -> Void
    ) async throws {
        let current = stepSettings(step)
        let hasTarget = current.handoffTarget != nil
        onEvent(.started(step.id, isRemote: hasTarget))
        let attempt: RemoteStepResult
        do {
            attempt = try await orchestrator.offerStep(step, question: question, settings: current, consent: gate)
        } catch {
            finish(TaskStepRecord(step, isStopped: Self.isStop(error), failure: error), onEvent)
            throw error
        }
        record(attempt, of: step)
        switch attempt.disposition {
        case .sent(let output, _):
            answer = output
            if step.role == .review { isReviewed = true }
            finish(TaskStepRecord(step, output: output, remoteAttempt: attempt), onEvent)
        case .stopped:
            finish(TaskStepRecord(step, remoteAttempt: attempt, isStopped: true), onEvent)
            throw CancellationError()
        case .kept:
            switch template.fallback(for: step.id) {
            case .keepPrevious(let earlier):
                answer = steps.last { $0.stepID == earlier }?.output ?? answer
                finish(TaskStepRecord(step, remoteAttempt: attempt), onEvent)
            case .runOnDevice:
                if hasTarget { onEvent(.started(step.id, isRemote: false)) }
                try await runOnDevice(step.keptOnDevice, after: attempt, question: question, onEvent: onEvent)
            }
        }
    }

    private func runOnDevice(
        _ step: PlanStep, after attempt: RemoteStepResult? = nil, question: String,
        onEvent: @MainActor (TaskRunEvent) -> Void
    ) async throws {
        let current = stepSettings(step)
        let outcome: StepOutcome
        do {
            outcome = try await orchestrator.runStep(
                step, question: question, settings: current, consent: DenyingConsentGate())
        } catch {
            finish(TaskStepRecord(step, remoteAttempt: attempt, isStopped: Self.isStop(error), failure: error), onEvent)
            throw error
        }
        answer = outcome.output
        if case .local(let engine) = outcome.output.origin {
            trace.recordLLMCall(
                stepID: step.id, engine: engine, systemPrompt: current.systemPrompt,
                source: .engine(ledgerRecordID: nil, usage: outcome.localUsage))
        }
        trace.recordStep(outcome.output)
        finish(TaskStepRecord(step, output: outcome.output, remoteAttempt: attempt, localUsage: outcome.localUsage,
                              isCut: outcome.isCut), onEvent)
    }

    private func finish(_ stepRecord: TaskStepRecord, _ onEvent: @MainActor (TaskRunEvent) -> Void) {
        steps.append(stepRecord)
        onEvent(.finished(stepRecord))
    }

    private func record(_ attempt: RemoteStepResult, of step: PlanStep) {
        guard let plan = attempt.egress else { return }
        if attempt.wasCalled {
            trace.recordLLMCall(
                stepID: step.id, engine: "\(plan.destination.providerName) \(plan.destination.modelID)",
                systemPrompt: plan.payload.systemPrompt,
                source: attempt.isFromCache
                    ? .cache
                    : .engine(ledgerRecordID: attempt.costRecord?.id, usage: attempt.costRecord?.usage))
        }
        if case .sent(let output, _) = attempt.disposition { trace.recordStep(output) }
        trace.recordEgress(stepID: step.id, plan: plan, consent: attempt.consent)
    }

    private func stepSettings(_ step: PlanStep) -> TaskRunSettings {
        var current = settings()
        if let instruction = instructions[step.id] { current.systemPrompt = instruction }
        return current
    }

    /// `GenerationInterrupted` is the background or the device guard; a cancelled engine may throw anything.
    private static func isStop(_ error: any Error) -> Bool {
        error is CancellationError || error is GenerationInterrupted || Task.isCancelled
    }
}
