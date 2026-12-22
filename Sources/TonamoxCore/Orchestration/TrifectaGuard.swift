import Foundation

/// A way a step's output can leave the step's control.
public enum EgressChannel: String, Sendable, Hashable, Codable, CaseIterable {
    /// The step runs on, or hands off to, a remote engine.
    case remoteEngine
    /// The step may call a web search tool (its query leaves the device).
    case webSearch
    /// The step may write to the computer (a terminal command). No v1 step has one.
    case writeChannel
}

/// Refuses any step that combines untrusted input, private input and egress (the "lethal trifecta").
/// Deterministic and without an override: consent is not a boundary, so nothing here takes one.
public enum TrifectaGuard {

    public enum Violation: Error, Sendable, Equatable {
        /// The step reads untrusted and private entries and has these egress channels.
        case trifecta(step: TaskStepID, channels: Set<EgressChannel>)
        /// A planned step names an input that is neither a source nor an earlier step.
        case unresolvedInput(step: TaskStepID, input: TaskStepID)
    }

    /// One input of a planned step.
    public enum PlannedInput: Sendable, Hashable {
        /// An entry that exists before the plan runs, with its labels.
        case source(EntryLabels)
        /// The output of an earlier step.
        case output(of: TaskStepID)
    }

    /// A step as the guard sees it at plan time.
    public struct PlannedStep: Sendable, Hashable {
        public let id: TaskStepID
        public let inputs: [PlannedInput]
        public let channels: Set<EgressChannel>

        public init(id: TaskStepID, inputs: [PlannedInput], channels: Set<EgressChannel>) {
            self.id = id
            self.inputs = inputs
            self.channels = channels
        }
    }

    /// Run time: throws when `inputs` hold an untrusted and a private entry and `channels` is not empty.
    public static func check(step: TaskStepID, inputs: [EntryLabels], channels: Set<EgressChannel>) throws {
        let labels = EntryLabels.propagated(from: inputs)
        if labels.isUntrusted, labels.isPrivate, !channels.isEmpty {
            throw Violation.trifecta(step: step, channels: channels)
        }
    }

    /// Run time, from the entries a step is about to read.
    public static func check(step: TaskStepID, entries: [TaskEntry], channels: Set<EgressChannel>) throws {
        try check(step: step, inputs: entries.map(\.labels), channels: channels)
    }

    /// Plan time: propagates labels through the steps in order (an output carries the join of its inputs) and checks
    /// each step. A reference to a later or unknown step is refused, because its labels cannot be known.
    /// Returns the labels of every step's output.
    @discardableResult
    public static func check(plan: [PlannedStep]) throws -> [TaskStepID: EntryLabels] {
        var outputs: [TaskStepID: EntryLabels] = [:]
        for step in plan {
            let labels = try resolve(step.inputs, of: step.id, known: outputs)
            try check(step: step.id, inputs: labels, channels: step.channels)
            outputs[step.id] = EntryLabels.propagated(from: labels)
        }
        return outputs
    }

    private static func resolve(
        _ inputs: [PlannedInput], of step: TaskStepID, known: [TaskStepID: EntryLabels]
    ) throws -> [EntryLabels] {
        try inputs.map { input in
            switch input {
            case .source(let labels):
                return labels
            case .output(let earlier):
                guard let labels = known[earlier] else {
                    throw Violation.unresolvedInput(step: step, input: earlier)
                }
                return labels
            }
        }
    }
}
