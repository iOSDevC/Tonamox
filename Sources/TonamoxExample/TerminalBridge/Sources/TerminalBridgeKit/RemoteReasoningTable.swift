import Foundation

/// Reasoning capability of remote models (owner Q8: Venice, DeepSeek and Anthropic; 2026-12-03: the always-reasoning
/// Silk Compute, Z.ai, Morse and Bedrock). A model id not listed
/// is ``ReasoningCapability/unknown``: no control and nothing sent, rather than a guess that ends in a 400.
public enum RemoteReasoningTable {
    /// - Parameter veniceSnapshot: the capability stored when the user picked the Venice model from its list.
    public static func capability(
        preset: ProviderPresetID, model: String, veniceSnapshot: ReasoningCapability? = nil
    ) -> ReasoningCapability {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch preset {
        case .venice: return veniceSnapshot ?? .unknown
        case .deepSeek: return row(in: deepSeekRows, id: id)
        case .anthropic: return row(in: anthropicRows, id: id)
        case .silkCompute: return id.isEmpty ? .unknown : silkCapability
        case .zAI: return row(in: zAIRows, id: id)
        case .morse: return row(in: morseRows, id: id)
        case .bedrock: return row(in: bedrockRows, id: id)
        case .openAI, .gemini, .xAI, .mistral, .miniMax, .openRouter, .orcaRouter: return .unknown
        }
    }

    /// Venice publishes per-model capabilities in `GET /models`. Reasoning models without effort options are locked on
    /// (owner Q4); `none` among the options is the off switch, which Venice may still map to a minimal effort.
    public static func capability(venice entry: ProviderModelEntry) -> ReasoningCapability {
        guard entry.supportsReasoning else {
            return ReasoningCapability(thinking: .unavailable, origin: .veniceModels)
        }
        let options = entry.supportsReasoningEffort ? entry.reasoningEffortOptions : []
        guard !options.isEmpty else { return ReasoningCapability(thinking: .alwaysOn, origin: .veniceModels) }
        let listedDefault = entry.defaultReasoningEffort.flatMap { options.contains($0) ? $0 : nil }
        guard options.contains(veniceOff) else {
            return ReasoningCapability(
                thinking: .alwaysOn, effort: EffortControl(values: options, defaultValue: listedDefault),
                origin: .veniceModels)
        }
        return ReasoningCapability(
            thinking: .switchable(defaultOn: listedDefault.map { $0 != veniceOff }), offMechanism: .effortValue,
            effort: EffortControl(values: options, defaultValue: listedDefault, offValue: veniceOff),
            offMayKeepMinimalReasoning: true, origin: .veniceModels)
    }

    private static let veniceOff = "none"

    /// Matches as Core's `AnthropicProvider.reasoningProfile` does: the exact id, the id plus a `-YYYYMMDD`
    /// snapshot, or, with `anyVersion`, any `-` suffix. A looser match would show a control Core never sends.
    struct Row {
        let prefix: String
        var anyVersion = false
        let capability: ReasoningCapability

        func matches(_ id: String) -> Bool {
            guard id.hasPrefix(prefix + "-") else { return id == prefix }
            let suffix = id.dropFirst(prefix.count + 1)
            if anyVersion { return !suffix.isEmpty }
            return suffix.count == 8 && suffix.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }

    /// First match wins.
    private static func row(in rows: [Row], id: String) -> ReasoningCapability {
        rows.first { $0.matches(id) }?.capability ?? .unknown
    }

    private static let fullEffort = ["low", "medium", "high", "xhigh", "max"]

    private static func anthropic(
        _ thinking: ReasoningCapability.ThinkingSwitch, effort: [String]?, defaultEffort: String = "high",
        offCap: String? = nil
    ) -> ReasoningCapability {
        ReasoningCapability(
            thinking: thinking, effort: effort.map { EffortControl(values: $0, defaultValue: defaultEffort) },
            offRequiresEffortAtMost: offCap, effortAppliesWhenOff: true, origin: .providerTable)
    }

    // Anthropic thinking/effort reference, read 2026-12-01 (plan 2026-12-01-reasoning-controls, Design §2).
    static let anthropicRows: [Row] = [
        Row(prefix: "claude-opus-5-5", capability: anthropic(.alwaysOn, effort: fullEffort, defaultEffort: "medium")),
        Row(prefix: "claude-fable-5", anyVersion: true, capability: anthropic(.alwaysOn, effort: fullEffort)),
        Row(prefix: "claude-mythos-5", anyVersion: true, capability: anthropic(.alwaysOn, effort: fullEffort)),
        Row(prefix: "claude-sonnet-5-5",
            capability: anthropic(.switchable(defaultOn: true), effort: fullEffort, offCap: "high")),
        Row(prefix: "claude-haiku-5-5",
            capability: anthropic(.switchable(defaultOn: true), effort: fullEffort, defaultEffort: "medium",
                                  offCap: "high")),
        Row(prefix: "claude-opus-5",
            capability: anthropic(.switchable(defaultOn: true), effort: fullEffort, offCap: "high")),
        Row(prefix: "claude-sonnet-5", capability: anthropic(.switchable(defaultOn: true), effort: fullEffort)),
        // Opus 4.6-4.8 think only with an explicit `adaptive`; omitting it runs without thinking.
        Row(prefix: "claude-opus-4-8", capability: anthropic(.switchable(defaultOn: false), effort: fullEffort)),
        Row(prefix: "claude-opus-4-7", capability: anthropic(.switchable(defaultOn: false), effort: fullEffort)),
        Row(prefix: "claude-opus-4-6",
            capability: anthropic(.switchable(defaultOn: false), effort: ["low", "medium", "high", "max"])),
        Row(prefix: "claude-sonnet-4-6",
            capability: anthropic(.switchable(defaultOn: false), effort: ["low", "medium", "high", "max"])),
        Row(prefix: "claude-opus-4-5",
            capability: anthropic(.switchable(defaultOn: false), effort: ["low", "medium", "high"])),
        // Sonnet/Haiku 4.5 reject an effort; «on» is `enabled` + `budget_tokens` (owner Q7).
        Row(prefix: "claude-sonnet-4-5", capability: anthropic(.switchable(defaultOn: false), effort: nil)),
        Row(prefix: "claude-haiku-4-5", capability: anthropic(.switchable(defaultOn: false), effort: nil))
    ]

    // DeepSeek thinking-mode docs, read 2026-12-01: on by default at high; off through `thinking: {type: disabled}`,
    // which the app uses by default (owner Q6).
    static let deepSeekRows: [Row] = ["deepseek-flash", "deepseek-v4-pro"].map { prefix in
        Row(prefix: prefix, capability: ReasoningCapability(
            thinking: .switchable(defaultOn: true),
            effort: EffortControl(values: ["low", "high", "max"], defaultValue: "high"),
            preferredDefaultOn: false, origin: .providerTable))
    }

    /// Always on, with the app's default effort preselected and sent: the provider's own default (Z.ai `max`, Silk
    /// `high`) would spend the reply length on reasoning.
    static func alwaysOn(_ values: [String], sending defaultValue: String, titles: [String: String]? = nil)
        -> ReasoningCapability {
        ReasoningCapability(
            thinking: .alwaysOn,
            effort: EffortControl(values: values, defaultValue: defaultValue, valueTitles: titles),
            origin: .providerTable)
    }

    // silkcompute.com/docs/reasoning, read 2026-12-03: every model reasons; `none` is the least the model allows,
    // not off. Documented for the platform, so it applies to any model id.
    static let silkCapability = alwaysOn(
        ["none", "low", "high", "max"], sending: "none", titles: ["none": "Mínimo del modelo"])

    // docs.z.ai chat-completion and thinking-mode, read 2026-12-03: forced thinking, effort low/high/max, default max.
    static let zAIRows: [Row] = ["glm-5.4", "glm-5.3", "glm-5.3-flash"].map {
        Row(prefix: $0, capability: alwaysOn(["low", "high", "max"], sending: "low"))
    }

    // trymorse.ai/inference/models pages, read 2026-12-03. DeepSeek and Kimi also list `none`, whose effect is not
    // documented: left out until a live test (owner, 2026-12-03).
    static let morseRows: [Row] = ["deepseek/deepseek-v4.1-flash", "moonshotai/kimi-k3.1-pro", "z-ai/glm-5.3-flash"]
        .map { Row(prefix: $0, capability: alwaysOn(["low", "high", "max"], sending: "low")) }

    // AWS Ergo-1.0 model card, read 2026-12-01: always reasons, rejects `none` with a 400.
    static let bedrockRows: [Row] = ["global.amazon.ergo-1.0", "us.amazon.ergo-1.0"].map {
        Row(prefix: $0, capability: alwaysOn(["low", "medium", "high", "xhigh", "max"], sending: "low"))
    }
}
