import Foundation

/// What an engine is asked for on one turn, from the stored choice, the model's capability and the global limit.
public struct ResolvedReasoning: Sendable, Equatable {
    public enum ThinkingRequest: String, Sendable, Equatable {
        /// Nothing set: the model's default, which is also what the user wants.
        case automatic
        case disabled
        case enabled
    }

    public enum Note: Sendable, Equatable {
        /// The stored «off» was ignored: the model always reasons.
        case lockedOn
        /// The stored effort is no longer offered by the model; its default was used.
        case storedEffortUnavailable(String)
        /// Thinking off on this model caps the effort.
        case effortLowered(String)
        case providerMayKeepMinimalReasoning
        case offClosesBlock
    }

    public var thinking: ThinkingRequest
    /// The effective state: true on, false off, nil the model decides.
    public var isOn: Bool?
    public var effort: String?
    /// Local reasoning limit in tokens (GGUF and MLX text models, the engines that enforce one).
    public var budget: Int?
    /// Extra generation tokens for engines that count reasoning against the answer (remote).
    public var allowance: Int?
    public var notes: [Note]

    public init(
        thinking: ThinkingRequest = .automatic, isOn: Bool? = nil, effort: String? = nil, budget: Int? = nil,
        allowance: Int? = nil, notes: [Note] = []
    ) {
        self.thinking = thinking
        self.isOn = isOn
        self.effort = effort
        self.budget = budget
        self.allowance = allowance
        self.notes = notes
    }
}

/// Tokens added to the generation limit when reasoning is on and the engine does not enforce a budget (owner Q5).
public enum ReasoningAllowance {
    public static let low = 1024
    public static let medium = 4096
    public static let high = 8192

    /// nil effort: the model's unknown default, budgeted as medium.
    public static func tokens(effort: String?) -> Int {
        switch effort {
        // `none` reaches here only from a model that still reasons at it (Silk Compute's minimum).
        case "none", "minimal", "low", "light": low
        case nil, "medium", "moderate": medium
        default: high
        }
    }

    /// Remote budgets an unknown default as high: Core's `RemoteReasoning.outputAllowance` does, and Anthropic 4.5
    /// takes that value as `budget_tokens`, which must stay under the `max_tokens` this allowance is added to.
    public static func tokens(effort: String?, engine: ReasoningEngineKind) -> Int {
        engine == .remote && effort == nil ? high : tokens(effort: effort)
    }
}

public enum ReasoningResolution {
    /// - Parameters:
    ///   - globalThinkingOff: the migrated global «Pensamiento desactivado» (owner Q2); applies only to switchable
    ///     models without a per-model choice.
    ///   - level: the global «Límite de razonamiento»; a legacy ``ReasoningSetting/disabled`` counts as global off.
    ///   - hasTools: the turn passes tools, which some templates read instead of the effort.
    public static func resolve(
        capability: ReasoningCapability, choice: ReasoningChoice, globalThinkingOff: Bool = false,
        level: ReasoningSetting, engine: ReasoningEngineKind, hasTools: Bool = false
    ) -> ResolvedReasoning {
        let globalOff = globalThinkingOff || level == .disabled
        guard capability.origin != .unknown else {
            return untouched(level: level, globalOff: globalOff, engine: engine)
        }
        var notes: [ResolvedReasoning.Note] = []
        let isOn = state(capability.thinking, choice: choice, globalOff: globalOff,
                         preferred: capability.preferredDefaultOn)
        if capability.thinking == .alwaysOn, choice.thinking == false { notes.append(.lockedOn) }
        var effort = resolvedEffort(capability, choice: choice, isOn: isOn, notes: &notes)
        if capability.effortIgnoredWithTools, hasTools, isOn != false { effort = nil }
        if isOn == false {
            if capability.offMayKeepMinimalReasoning { notes.append(.providerMayKeepMinimalReasoning) }
            if capability.offMechanism == .closeBlock { notes.append(.offClosesBlock) }
        }
        let reasons = isOn != false
        let budget = engine.closesReasoningBlock && reasons ? (level.budget ?? ReasoningSetting.medium.budget) : nil
        // An effort row without a switch (gpt-oss, IFM-K2-Horizon) still reasons.
        let allowance = !engine.closesReasoningBlock && reasons
            && (capability.thinking != .unavailable || capability.effort != nil)
            ? ReasoningAllowance.tokens(effort: effort, engine: engine) : nil
        return ResolvedReasoning(
            thinking: request(capability, isOn: isOn), isOn: isOn, effort: effort, budget: budget,
            allowance: allowance, notes: notes)
    }

    /// No capability known: the local budget only, as GGUF always had it.
    private static func untouched(
        level: ReasoningSetting, globalOff: Bool, engine: ReasoningEngineKind
    ) -> ResolvedReasoning {
        guard engine.closesReasoningBlock else { return ResolvedReasoning() }
        if globalOff { return ResolvedReasoning(thinking: .disabled, isOn: false) }
        return ResolvedReasoning(budget: level.budget)
    }

    private static func state(
        _ thinking: ReasoningCapability.ThinkingSwitch, choice: ReasoningChoice, globalOff: Bool, preferred: Bool?
    ) -> Bool? {
        switch thinking {
        case .unavailable: return nil
        case .alwaysOn: return true
        case .switchable(let defaultOn):
            if let chosen = choice.thinking { return chosen }
            if globalOff { return false }
            return preferred ?? defaultOn
        }
    }

    private static func request(_ capability: ReasoningCapability, isOn: Bool?) -> ResolvedReasoning.ThinkingRequest {
        // Effort-backed models are switched by the effort value alone.
        guard case .switchable(let defaultOn) = capability.thinking, capability.offMechanism != .effortValue,
              let isOn, isOn != defaultOn else { return .automatic }
        return isOn ? .enabled : .disabled
    }

    private static func resolvedEffort(
        _ capability: ReasoningCapability, choice: ReasoningChoice, isOn: Bool?, notes: inout [ResolvedReasoning.Note]
    ) -> String? {
        guard let control = capability.effort else { return nil }
        if isOn == false {
            if capability.offMechanism == .effortValue { return control.offValue }
            guard capability.effortAppliesWhenOff else { return nil }
        }
        var effort = selectedEffort(control, choice: choice, isOn: isOn, notes: &notes)
        if isOn == false, let cap = capability.offRequiresEffortAtMost, let current = effort,
           control.rank(current) > control.rank(cap) {
            effort = control.pickerValues.last { control.rank($0) <= control.rank(cap) }
            if let effort { notes.append(.effortLowered(effort)) }
        }
        return effort
    }

    private static func selectedEffort(
        _ control: EffortControl, choice: ReasoningChoice, isOn: Bool?, notes: inout [ResolvedReasoning.Note]
    ) -> String? {
        if let stored = choice.effort {
            if control.pickerValues.contains(stored) { return stored }
            notes.append(.storedEffortUnavailable(stored))
        }
        guard let fallback = control.defaultValue, fallback != control.offValue else {
            // Default is «off» but the user turned it on: some level must be sent.
            guard isOn == true, control.defaultValue != nil else { return nil }
            return control.pickerValues.contains("medium") ? "medium" : control.pickerValues.first
        }
        return fallback
    }
}
