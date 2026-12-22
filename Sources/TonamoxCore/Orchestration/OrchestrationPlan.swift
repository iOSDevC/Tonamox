import Foundation

/// What a plan step is for; shown to the user and passed to the ``StepExecutor``.
public enum StepRole: String, Sendable, Hashable, Codable {
    case extract
    case draft
    case summarize
    case review
    case answer
}

/// Where a step may run.
public enum EngineChoice: String, Sendable, Hashable, Codable {
    /// On-device only; nothing leaves the device.
    case local
    /// On-device first; the routing table may hand off to a remote engine.
    case localWithHandoff
}

/// A kind of tool a step may call. Each kind implies labels for what it returns.
public enum ToolClass: String, Sendable, Hashable, Codable, CaseIterable {
    /// The user's documents (private).
    case documents
    /// Recall over saved conversations (private).
    case recall
    /// Web search (untrusted, and its query leaves the device).
    case webSearch
    /// Terminal output the user pasted (untrusted).
    case pastedOutput

    /// The labels anything this tool returns carries at least.
    public var impliedLabels: EntryLabels {
        switch self {
        case .documents, .recall: EntryLabels(sensitivityLevel: .private)
        case .webSearch, .pastedOutput: EntryLabels(trustLevel: .untrusted)
        }
    }
}

/// Which task entries a step reads.
public enum InputSelector: Sendable, Hashable, Codable {
    /// Entries the user typed before the plan ran.
    case userRequest
    /// Every entry that came from outside the plan (user, documents, tools, web).
    case sources
    /// The latest output of an earlier step.
    case output(of: TaskStepID)
}

/// One step of an ``OrchestrationPlan``.
public struct PlanStep: Sendable, Hashable, Codable, Identifiable {
    public let id: TaskStepID
    public let role: StepRole
    public let engine: EngineChoice
    public let inputs: [InputSelector]
    public let allowedTools: Set<ToolClass>
    /// Whether this step's context may leave the device (a handoff to a remote engine).
    public let allowsEgress: Bool

    public init(
        id: TaskStepID, role: StepRole, engine: EngineChoice = .local, inputs: [InputSelector],
        allowedTools: Set<ToolClass> = [], allowsEgress: Bool = false
    ) {
        self.id = id
        self.role = role
        self.engine = engine
        self.inputs = inputs
        self.allowedTools = allowedTools
        self.allowsEgress = allowsEgress
    }

    /// The ways this step's data can leave its control, as ``TrifectaGuard`` counts them.
    public var channels: Set<EgressChannel> {
        var channels: Set<EgressChannel> = []
        if allowsEgress { channels.insert(.remoteEngine) }
        if allowedTools.contains(.webSearch) { channels.insert(.webSearch) }
        return channels
    }

    /// The labels the step's tools add to what it reads, whether or not it calls them.
    public var toolLabels: EntryLabels {
        EntryLabels.propagated(from: allowedTools.map(\.impliedLabels))
    }
}

/// A task's steps as data, run in order. Written in code (fixed templates) in v1; never by a model that has read
/// untrusted content.
public struct OrchestrationPlan: Sendable, Hashable, Codable {

    public enum PlanError: Error, Sendable, Equatable {
        case empty
        case duplicateStep(TaskStepID)
        /// A `.localWithHandoff` step without `allowsEgress`.
        case handoffWithoutEgress(TaskStepID)
        /// At run time, `.output(of:)` names a step that has produced nothing yet.
        case missingOutput(step: TaskStepID, of: TaskStepID)
    }

    public let steps: [PlanStep]

    public init(steps: [PlanStep]) {
        self.steps = steps
    }

    /// Checks the plan before it runs against the entries that exist now: unique ids, handoffs only with egress,
    /// inputs that name earlier steps, and ``TrifectaGuard`` on every step (tools count as inputs).
    public func validate(sources: [TaskEntry]) throws {
        guard !steps.isEmpty else { throw PlanError.empty }
        var seen = Set<TaskStepID>()
        for step in steps {
            guard seen.insert(step.id).inserted else { throw PlanError.duplicateStep(step.id) }
            if step.engine == .localWithHandoff && !step.allowsEgress {
                throw PlanError.handoffWithoutEgress(step.id)
            }
        }
        try TrifectaGuard.check(plan: guardSteps(sources: sources))
    }

    /// The plan as ``TrifectaGuard`` sees it.
    public func guardSteps(sources: [TaskEntry]) -> [TrifectaGuard.PlannedStep] {
        steps.map { step in
            var planned = step.inputs.flatMap { Self.plannedInputs($0, sources: sources) }
            planned.append(contentsOf: step.allowedTools.map { .source($0.impliedLabels) })
            return TrifectaGuard.PlannedStep(id: step.id, inputs: planned, channels: step.channels)
        }
    }

    private static func plannedInputs(
        _ selector: InputSelector, sources: [TaskEntry]
    ) -> [TrifectaGuard.PlannedInput] {
        switch selector {
        case .output(let earlier):
            [.output(of: earlier)]
        case .userRequest, .sources:
            select(selector, from: sources).map { .source($0.labels) }
        }
    }

    /// The entries `selector` picks from `entries` at run time; throws when an earlier step has no output.
    static func resolve(
        _ selector: InputSelector, for step: TaskStepID, in entries: [TaskEntry]
    ) throws -> [TaskEntry] {
        if case .output(let earlier) = selector {
            guard let latest = entries.last(where: { $0.stepID == earlier }) else {
                throw PlanError.missingOutput(step: step, of: earlier)
            }
            return [latest]
        }
        return select(selector, from: entries)
    }

    private static func select(_ selector: InputSelector, from entries: [TaskEntry]) -> [TaskEntry] {
        switch selector {
        case .userRequest:
            entries.filter { $0.stepID == nil && $0.origin == .user }
        case .sources:
            entries.filter { $0.stepID == nil }
        case .output(let earlier):
            entries.filter { $0.stepID == earlier }
        }
    }
}
