import Foundation

/// The engine a turn runs on, as far as reasoning controls care. Mirrors the app's engine kinds; Apple Intelligence is
/// left out until its `reasoningLevel` ships.
public enum ReasoningEngineKind: String, Sendable, Equatable, Codable {
    case gguf
    /// An MLX text-category model.
    case mlx
    /// An MLX vision-category model: Core takes its budget as extra reply tokens and closes no block.
    case mlxVision
    case remote

    /// Core closes the reasoning block at a budget, and with thinking off at once: GGUF and MLX text models.
    public var closesReasoningBlock: Bool { self == .gguf || self == .mlx }

    /// An on-disk model's kind. `isTextModel` must match Core's MLX gate (`Model.category == .text`).
    public static func local(isGGUF: Bool, isTextModel: Bool) -> ReasoningEngineKind {
        isGGUF ? .gguf : isTextModel ? .mlx : .mlxVision
    }
}

/// The effort levels a model accepts, exactly as it documents them.
public struct EffortControl: Sendable, Equatable, Codable {
    /// In the model's own order; may include ``offValue``.
    public var values: [String]
    /// nil: the model decides and does not say which level it uses.
    public var defaultValue: String?
    /// The level that turns reasoning off (Inkling and Venice `none`, Hy3 `no_think`, Qwen4 `off`); the picker hides it.
    public var offValue: String?
    /// Titles that replace the shared level names for this model (Silk's `none` is a minimum, not «sin razonamiento»).
    public var valueTitles: [String: String]?

    public init(
        values: [String], defaultValue: String? = nil, offValue: String? = nil, valueTitles: [String: String]? = nil
    ) {
        self.values = values
        self.defaultValue = defaultValue
        self.offValue = offValue
        self.valueTitles = valueTitles
    }

    /// What the «Esfuerzo» picker lists.
    public var pickerValues: [String] { values.filter { $0 != offValue } }

    /// Canonical order of the common names; any other value keeps its place in ``values`` after them.
    static let canonicalOrder = ["none", "no_think", "off", "minimal", "low", "medium", "high", "xhigh", "max"]

    func rank(_ value: String) -> Int {
        if let index = Self.canonicalOrder.firstIndex(of: value) { return index }
        return Self.canonicalOrder.count + (values.firstIndex(of: value) ?? values.count)
    }
}

/// What a model lets the user choose about its reasoning, detected without loading weights.
public struct ReasoningCapability: Sendable, Equatable, Codable {
    public enum ThinkingSwitch: Sendable, Equatable, Codable {
        /// No switch: no chip.
        case unavailable
        /// nil default: the model decides (MiniCPM5).
        case switchable(defaultOn: Bool?)
        /// The engine cannot cut reasoning: chip shown locked.
        case alwaysOn
    }

    /// How «off» reaches the model when ``thinking`` is switchable.
    public enum OffRoute: String, Sendable, Equatable, Codable {
        /// A template variable or provider field (`enable_thinking`, `thinking.type`).
        case switchField
        /// Sent as ``EffortControl/offValue``.
        case effortValue
        /// GGUF and MLX text models: the reasoning block is closed as soon as it opens.
        case closeBlock
    }

    public enum Provenance: String, Sendable, Equatable, Codable {
        case template, catalogue, providerTable, veniceModels, unknown
    }

    public var thinking: ThinkingSwitch
    public var offMechanism: OffRoute
    /// nil: no «Esfuerzo» row.
    public var effort: EffortControl?
    /// Anthropic Opus 5 / Sonnet 5.5 / Haiku 5.5: with thinking off the effort may not exceed this level.
    public var offRequiresEffortAtMost: String?
    /// false: the effort only matters with thinking on, so it is not sent when off (DeepSeek).
    public var effortAppliesWhenOff: Bool
    /// The app's default when the user chose nothing, when it differs from the model's (DeepSeek off, owner Q6).
    public var preferredDefaultOn: Bool?
    /// The provider may keep a minimal reasoning even when asked for none (Venice, per its docs).
    public var offMayKeepMinimalReasoning: Bool
    /// Hy3: the template drops the effort line when tools are passed, so the row hides on such turns.
    public var effortIgnoredWithTools: Bool
    /// The template uses a reasoning variable the app does not drive (`thinking_budget`, `reasoning_mode`, …).
    public var hasUnsupportedControl: Bool
    public var origin: Provenance

    public init(
        thinking: ThinkingSwitch, offMechanism: OffRoute = .switchField, effort: EffortControl? = nil,
        offRequiresEffortAtMost: String? = nil, effortAppliesWhenOff: Bool = false, preferredDefaultOn: Bool? = nil,
        offMayKeepMinimalReasoning: Bool = false, effortIgnoredWithTools: Bool = false,
        hasUnsupportedControl: Bool = false, origin: Provenance
    ) {
        self.thinking = thinking
        self.offMechanism = offMechanism
        self.effort = effort
        self.offRequiresEffortAtMost = offRequiresEffortAtMost
        self.effortAppliesWhenOff = effortAppliesWhenOff
        self.preferredDefaultOn = preferredDefaultOn
        self.offMayKeepMinimalReasoning = offMayKeepMinimalReasoning
        self.effortIgnoredWithTools = effortIgnoredWithTools
        self.hasUnsupportedControl = hasUnsupportedControl
        self.origin = origin
    }

    /// No control shown and nothing sent: the engine keeps today's behaviour.
    public static let unknown = ReasoningCapability(thinking: .unavailable, origin: .unknown)

    /// Whether the composer shows the «Pensamiento» chip at all.
    public var showsChip: Bool {
        guard origin != .unknown else { return false }
        switch thinking {
        case .unavailable: return false
        case .switchable, .alwaysOn: return true
        }
    }

    /// Whether reply settings show the «Esfuerzo» picker.
    public var showsEffort: Bool {
        origin != .unknown && !(effort?.pickerValues.isEmpty ?? true)
    }

    /// The model's own default: true on, false off, nil unknown or not applicable.
    public var modelDefaultOn: Bool? {
        switch thinking {
        case .unavailable: nil
        case .switchable(let defaultOn): defaultOn
        case .alwaysOn: true
        }
    }
}
