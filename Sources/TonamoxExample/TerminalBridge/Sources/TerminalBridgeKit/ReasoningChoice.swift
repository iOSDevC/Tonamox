import Foundation

/// The user's reasoning choice for one model; nil fields mean «the model's default».
public struct ReasoningChoice: Sendable, Equatable, Codable {
    public var thinking: Bool?
    public var effort: String?

    public init(thinking: Bool? = nil, effort: String? = nil) {
        self.thinking = thinking
        self.effort = effort
    }

    public static let modelDefault = ReasoningChoice()
}

/// Per-model choices in UserDefaults, keyed by the model choice id.
public enum ReasoningChoiceArchive {
    public static let defaultsKey = "terminal.reasoningChoices"

    /// Empty for missing or unreadable data.
    public static func decode(_ data: Data?) -> [String: ReasoningChoice] {
        guard let data else { return [:] }
        return (try? JSONDecoder().decode([String: ReasoningChoice].self, from: data)) ?? [:]
    }

    public static func encode(_ entries: [String: ReasoningChoice]) -> Data? {
        try? JSONEncoder().encode(entries.filter { $0.value != .modelDefault })
    }

    /// The archive with `choice` stored for `modelID`; a default choice removes the entry.
    public static func updating(
        _ entries: [String: ReasoningChoice], modelID: String, choice: ReasoningChoice
    ) -> [String: ReasoningChoice] {
        var updated = entries
        updated[modelID] = choice == .modelDefault ? nil : choice
        return updated
    }
}

/// A remote model's capability snapshot (Venice), stored next to `remote.<id>.model` when the user picks it. The
/// model id travels with it, so a snapshot never applies to a model typed in later.
public enum ReasoningCapabilityArchive {
    public static func defaultsKey(for preset: ProviderPresetID) -> String {
        "remote.\(preset.rawValue).reasoningCapability"
    }

    private struct Snapshot: Codable {
        let modelID: String
        let capability: ReasoningCapability
    }

    /// nil for missing or unreadable data, or a snapshot taken for another model.
    public static func decode(_ data: Data?, modelID: String) -> ReasoningCapability? {
        guard let data, let stored = try? JSONDecoder().decode(Snapshot.self, from: data),
              stored.modelID == modelID else { return nil }
        return stored.capability
    }

    public static func encode(_ capability: ReasoningCapability, modelID: String) -> Data? {
        try? JSONEncoder().encode(Snapshot(modelID: modelID, capability: capability))
    }
}
