import Foundation

/// The shared context of one task, in memory only. Every entry records who produced it, its trust and sensitivity
/// labels and where it was sent. A step's output inherits the labels of everything the step read, so a local summary
/// of a private or untrusted entry stays private or untrusted.
public actor TaskContextStore {

    public enum StoreError: Error, Sendable, Equatable {
        case unknownEntry(TaskEntryID)
    }

    public nonisolated let taskID: UUID
    private var storage: [TaskEntry] = []
    private var lastID = 0

    public init(taskID: UUID = UUID()) {
        self.taskID = taskID
    }

    /// All entries, oldest first.
    public var entries: [TaskEntry] { storage }

    public func entry(_ id: TaskEntryID) -> TaskEntry? {
        storage.first { $0.id == id }
    }

    /// The entries with these ids, in the order given; throws on an unknown id.
    public func entries(_ ids: [TaskEntryID]) throws -> [TaskEntry] {
        try ids.map { id in
            guard let found = entry(id) else { throw StoreError.unknownEntry(id) }
            return found
        }
    }

    /// Adds input from outside the plan (the user's request, a document, a tool or web result). `labels` can only
    /// raise what `origin` implies (``Provenance/minimumLabels``): a `.web` entry, or one from a tool that is not a
    /// ``ToolClass``, is untrusted whatever is passed.
    @discardableResult
    public func add(_ text: String, from origin: Provenance, labels: EntryLabels = .trustedShareable) -> TaskEntry {
        append(text, origin: origin, labels: labels.joined(with: origin.minimumLabels), stepID: nil, derivedFrom: [])
    }

    /// Adds what step `stepID` produced after reading `inputs`. Its labels are the join of the inputs' labels and
    /// `floor`; throws, adding nothing, when an input is unknown, so a lost reference cannot drop a label.
    @discardableResult
    public func addOutput(
        _ text: String, from origin: Provenance, stepID: TaskStepID, readFrom inputs: [TaskEntryID],
        floor: EntryLabels = .trustedShareable
    ) throws -> TaskEntry {
        let read = try entries(inputs)
        let labels = EntryLabels.propagated(from: read.map(\.labels), floor: floor.joined(with: origin.minimumLabels))
        return append(text, origin: origin, labels: labels, stepID: stepID, derivedFrom: inputs)
    }

    /// Run-time ``TrifectaGuard`` check for a step about to read `inputs` with `channels`.
    public func checkStep(_ stepID: TaskStepID, inputs: [TaskEntryID], channels: Set<EgressChannel>) throws {
        try TrifectaGuard.check(step: stepID, entries: entries(inputs), channels: channels)
    }

    /// The entries among `ids` that fit `budget`, newest first, returned in the order of `ids`. An entry larger than
    /// what is left is skipped, not cut; fitting text to a remote engine is ``EgressPlanBuilder``'s job.
    public func entries(fitting budget: EngineBudget, among ids: [TaskEntryID]) throws -> [TaskEntry] {
        let candidates = try entries(ids)
        var left = budget.contextTokens
        var kept = Set<TaskEntryID>()
        for candidate in candidates.sorted(by: { $0.id > $1.id }) where candidate.estimatedTokens <= left {
            left -= candidate.estimatedTokens
            kept.insert(candidate.id)
        }
        return candidates.filter { kept.contains($0.id) }
    }

    /// Records that `plan` was sent: every entry it did not omit gets an ``EgressRecord``.
    public func recordEgress(_ plan: EgressPlan, stepID: TaskStepID?, at date: Date = Date()) {
        let record = EgressRecord(destination: plan.destination, stepID: stepID, date: date)
        let sent = Set(plan.manifest.filter { $0.disposition != .omitted }.map(\.entryID))
        for index in storage.indices where sent.contains(storage[index].id) {
            storage[index].egress.append(record)
        }
    }

    private func append(
        _ text: String, origin: Provenance, labels: EntryLabels, stepID: TaskStepID?, derivedFrom: [TaskEntryID]
    ) -> TaskEntry {
        lastID += 1
        let added = TaskEntry(
            id: TaskEntryID(lastID), origin: origin, labels: labels, text: text,
            estimatedTokens: ContextCompressor.estimateTokens(text), stepID: stepID, derivedFrom: derivedFrom,
            egress: [])
        storage.append(added)
        return added
    }
}
