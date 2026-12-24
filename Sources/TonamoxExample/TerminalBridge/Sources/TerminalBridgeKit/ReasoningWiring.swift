import Foundation

// MARK: - Provider dialects

/// How a preset's OpenAI-compatible server takes reasoning fields. Raw values match Core's
/// `OpenAICompatibleProvider.ReasoningWire`.
public enum ProviderReasoningDialect: String, Sendable, Equatable {
    case omitted
    case venice
    case reasoningEffortWithThinkingObject
    case reasoningEffort
}

extension ProviderPreset {
    /// Venice and DeepSeek, and the always-reasoning presets. Anthropic encodes reasoning in
    /// its own provider; the rest send nothing.
    public var reasoningDialect: ProviderReasoningDialect {
        switch id {
        case .venice: .venice
        case .deepSeek: .reasoningEffortWithThinkingObject
        case .silkCompute, .zAI, .morse, .bedrock: .reasoningEffort
        case .anthropic, .openAI, .gemini, .xAI, .mistral, .miniMax, .openRouter, .orcaRouter: .omitted
        }
    }

    /// Sent when a request carries no reasoning (generated test sets): DeepSeek's thinking off, or the effort the
    /// reasoning table preselects. nil for a model id the table does not list.
    public func defaultRemoteReasoning(model: String) -> RemoteReasoningFields? {
        if sendsThinkingOffByDefault(model: model) { return RemoteReasoningFields(thinking: false) }
        guard reasoningDialect == .reasoningEffort,
              let effort = RemoteReasoningTable.capability(preset: id, model: model).effort?.defaultValue
        else { return nil }
        return RemoteReasoningFields(effort: effort)
    }

    /// DeepSeek thinks unless told not to. A model id the reasoning table does not list gets nothing.
    public func sendsThinkingOffByDefault(model: String) -> Bool {
        id == .deepSeek && RemoteReasoningTable.capability(preset: id, model: model).origin != .unknown
    }
}

// MARK: - Local capability

/// What the chat-template probe found, copied from Core's `ChatTemplateReasoning` so the Kit stays Core-free.
public struct TemplateReasoningFacts: Sendable, Equatable, Codable {
    public var canDisableThinking: Bool
    public var canEnableThinking: Bool
    public var effortValues: [String]
    public var effortDefault: String?
    public var effortRequiresThinking: Bool
    public var effortIgnoredWithTools: Bool
    /// The default generation prompt ends with an opening think tag.
    public var opensReasoningBlock: Bool
    public var hasUnsupportedControl: Bool

    public init(
        canDisableThinking: Bool = false, canEnableThinking: Bool = false, effortValues: [String] = [],
        effortDefault: String? = nil, effortRequiresThinking: Bool = false, effortIgnoredWithTools: Bool = false,
        opensReasoningBlock: Bool = false, hasUnsupportedControl: Bool = false
    ) {
        self.canDisableThinking = canDisableThinking
        self.canEnableThinking = canEnableThinking
        self.effortValues = effortValues
        self.effortDefault = effortDefault
        self.effortRequiresThinking = effortRequiresThinking
        self.effortIgnoredWithTools = effortIgnoredWithTools
        self.opensReasoningBlock = opensReasoningBlock
        self.hasUnsupportedControl = hasUnsupportedControl
    }
}

extension ReasoningCapability {
    /// Effort values that turn reasoning off when a template lists them (Inkling `none`, Hy3 `no_think`, Qwen4 `off`).
    static let effortOffValues = ["none", "no_think", "off"]

    /// A GGUF or MLX model's capability from its template. nil `facts`: no template on disk, so
    /// only the catalogue's `thinkingByDefault` can say anything.
    public static func local(
        template facts: TemplateReasoningFacts?, catalogueThinkingByDefault: Bool?, engine: ReasoningEngineKind
    ) -> ReasoningCapability {
        guard let facts else {
            guard catalogueThinkingByDefault == true else { return .unknown }
            return reasoningWithoutSwitch(engine: engine, effort: nil, origin: .catalogue)
        }
        let effort = effortControl(facts)
        var capability: ReasoningCapability
        if facts.canDisableThinking || facts.canEnableThinking {
            let defaultOn: Bool? = facts.canDisableThinking && facts.canEnableThinking ? nil : facts.canDisableThinking
            capability = ReasoningCapability(thinking: .switchable(defaultOn: defaultOn), effort: effort,
                                             origin: .template)
        } else if let effort, let off = effort.offValue {
            capability = ReasoningCapability(
                thinking: .switchable(defaultOn: effort.defaultValue.map { $0 != off }), offMechanism: .effortValue,
                effort: effort, origin: .template)
        } else if facts.opensReasoningBlock {
            capability = reasoningWithoutSwitch(engine: engine, effort: effort, origin: .template)
        } else if catalogueThinkingByDefault == true {
            capability = reasoningWithoutSwitch(engine: engine, effort: effort, origin: .catalogue)
        } else {
            capability = ReasoningCapability(thinking: .unavailable, effort: effort, origin: .template)
        }
        capability.effortIgnoredWithTools = facts.effortIgnoredWithTools
        capability.hasUnsupportedControl = facts.hasUnsupportedControl
        return capability
    }

    /// A local engine turns such a model off by closing its block at once.
    private static func reasoningWithoutSwitch(
        engine: ReasoningEngineKind, effort: EffortControl?, origin: Provenance
    ) -> ReasoningCapability {
        guard engine.closesReasoningBlock else {
            return ReasoningCapability(thinking: .alwaysOn, effort: effort, origin: origin)
        }
        return ReasoningCapability(thinking: .switchable(defaultOn: true), offMechanism: .closeBlock, effort: effort,
                                   origin: origin)
    }

    private static func effortControl(_ facts: TemplateReasoningFacts) -> EffortControl? {
        guard !facts.effortValues.isEmpty else { return nil }
        guard facts.effortRequiresThinking else {
            return EffortControl(values: facts.effortValues, defaultValue: facts.effortDefault,
                                 offValue: facts.effortValues.first { effortOffValues.contains($0) })
        }
        // Under effort-needs-thinking the default entry is the model's default, not an off switch, so it is offered
        // as «Predeterminado del modelo» (probe v1 named it `none` on DeepSeek-V4).
        let values = facts.effortValues.filter { $0 != facts.effortDefault }
        return values.isEmpty ? nil : EffortControl(values: values)
    }
}

/// Probe results per model choice in UserDefaults, so the chip appears without probing the template again.
public enum TemplateReasoningArchive {
    public static let defaultsKey = "terminal.templateReasoning.v1"

    public struct Entry: Sendable, Equatable, Codable {
        public var fingerprint: String
        /// nil: the weights carry no template.
        public var facts: TemplateReasoningFacts?

        public init(fingerprint: String, facts: TemplateReasoningFacts?) {
            self.fingerprint = fingerprint
            self.facts = facts
        }
    }

    /// A new file, a re-download or a new probe version probes again.
    public static func fingerprint(size: Int64?, modified: Date?, probeVersion: Int) -> String {
        let milliseconds = modified.map { String(Int64(($0.timeIntervalSince1970 * 1000).rounded())) } ?? "-"
        return "\(size.map(String.init) ?? "-")/\(milliseconds)/v\(probeVersion)"
    }

    /// Empty for missing or unreadable data.
    public static func decode(_ data: Data?) -> [String: Entry] {
        guard let data else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    public static func encode(_ entries: [String: Entry]) -> Data? {
        try? JSONEncoder().encode(entries)
    }

    /// The stored entry for `id` when it was probed from the same file; nil means probe again.
    public static func entry(in entries: [String: Entry], id: String, fingerprint: String) -> Entry? {
        entries[id].flatMap { $0.fingerprint == fingerprint ? $0 : nil }
    }
}

// MARK: - Editing a choice

extension ReasoningChoice {
    /// `on` stored only where it differs from what the model does without a choice, so a later global or default
    /// change still reaches it.
    public func settingThinking(
        _ on: Bool, capability: ReasoningCapability, globalThinkingOff: Bool, level: ReasoningSetting
    ) -> ReasoningChoice {
        var updated = self
        updated.thinking = nil
        let fallback = ReasoningResolution.resolve(capability: capability, choice: updated,
                                                   globalThinkingOff: globalThinkingOff, level: level,
                                                   engine: .remote).isOn
        updated.thinking = on == fallback ? nil : on
        return updated
    }

    /// The chip's tap: the opposite of the effective state. A locked or switchless model keeps its choice.
    public func toggled(
        capability: ReasoningCapability, globalThinkingOff: Bool, level: ReasoningSetting
    ) -> ReasoningChoice {
        guard case .switchable = capability.thinking else { return self }
        let current = ReasoningResolution.resolve(capability: capability, choice: self,
                                                  globalThinkingOff: globalThinkingOff, level: level,
                                                  engine: .remote).isOn ?? false
        return settingThinking(!current, capability: capability, globalThinkingOff: globalThinkingOff, level: level)
    }

    /// nil `value`: the model's default level. Choosing a level while off, or while the model decides, turns thinking
    /// on, unless the model takes an effort with thinking off too (Anthropic): an effort that acts only with thinking
    /// on (DeepSeek-V4) would otherwise be dropped.
    public func choosingEffort(
        _ value: String?, capability: ReasoningCapability, globalThinkingOff: Bool, level: ReasoningSetting
    ) -> ReasoningChoice {
        var updated = self
        updated.effort = value == capability.effort?.defaultValue ? nil : value
        guard value != nil, !capability.effortAppliesWhenOff, case .switchable = capability.thinking,
              ReasoningResolution.resolve(capability: capability, choice: updated,
                                          globalThinkingOff: globalThinkingOff, level: level,
                                          engine: .remote).isOn != true else { return updated }
        return updated.settingThinking(true, capability: capability, globalThinkingOff: globalThinkingOff,
                                       level: level)
    }
}

// MARK: - Engine requests

/// What a local backend is asked for on one turn: Core's `ReasoningOptions` without the Core dependency.
public struct LocalReasoningRequest: Sendable, Equatable {
    public var thinking: ResolvedReasoning.ThinkingRequest
    /// The reasoning budget, bounded by the window when the backend enforces it; an MLX vision model takes it as
    /// extra reply tokens. nil: none.
    public var budget: Int?
    public var effort: String?

    public init(thinking: ResolvedReasoning.ThinkingRequest, budget: Int?, effort: String?) {
        self.thinking = thinking
        self.budget = budget
        self.effort = effort
    }
}

extension ReplyBudget {
    /// ``planned(answer:reasoning:enforcesBudget:window:promptTokens:)`` for a resolved per-model choice: GGUF and
    /// MLX get the resolved limit, remote engines the effort allowance on top of the answer.
    public static func planned(
        answer: Int, resolved: ResolvedReasoning, engine: ReasoningEngineKind, enforcesBudget: Bool, window: Int?,
        promptTokens: Int
    ) -> (budget: ReplyBudget, request: LocalReasoningRequest) {
        let tokens = engine.closesReasoningBlock ? resolved.budget : resolved.allowance
        let budget = fitting(answer: answer, reasoning: enforcesBudget ? tokens : nil, window: window,
                             promptTokens: promptTokens)
        // «Off» is always sent as disabled locally, so a block the model still opens is closed at once.
        let thinking: ResolvedReasoning.ThinkingRequest = resolved.isOn == false ? .disabled : resolved.thinking
        return (budget, LocalReasoningRequest(thinking: thinking, budget: tokens.map { budget.reasoningTokens ?? $0 },
                                              effort: resolved.effort))
    }
}

/// The reasoning fields of one remote request: Core's `RemoteReasoning` without the Core dependency.
public struct RemoteReasoningFields: Sendable, Equatable {
    public var thinking: Bool?
    public var effort: String?

    public init(thinking: Bool? = nil, effort: String? = nil) {
        self.thinking = thinking
        self.effort = effort
    }
}

extension ResolvedReasoning {
    /// nil when nothing is to be sent: the provider's default stands.
    public var remoteFields: RemoteReasoningFields? {
        let switchValue: Bool? = switch thinking {
        case .automatic: nil
        case .disabled: false
        case .enabled: true
        }
        guard switchValue != nil || effort != nil else { return nil }
        return RemoteReasoningFields(thinking: switchValue, effort: effort)
    }
}

// MARK: - Settings rows

/// Which reasoning rows the reply settings show for the selected model, and the lines under them.
public struct ReasoningControlRows: Sendable, Equatable {
    public var showsThinking: Bool
    public var thinkingLocked: Bool
    public var showsEffort: Bool
    /// «Límite de razonamiento»: GGUF and MLX text models, the engines that enforce a budget.
    public var showsLimit: Bool
    public var notes: [String]
    public var footer: String?

    /// nil `engine`: an engine with no reasoning control (Apple Intelligence, Echo).
    public init(capability: ReasoningCapability, resolved: ResolvedReasoning, engine: ReasoningEngineKind?,
                hasTools: Bool = false) {
        guard let engine else {
            self.init(showsThinking: false, thinkingLocked: false, showsEffort: false, showsLimit: false, notes: [],
                      footer: nil)
            return
        }
        let locked = capability.thinking == .alwaysOn && capability.showsChip
        let effortHidden = capability.effortIgnoredWithTools && hasTools
        let showsEffort = capability.showsEffort && !effortHidden
            && (resolved.isOn != false || capability.effortAppliesWhenOff)
        let showsLimit = engine.closesReasoningBlock && resolved.isOn != false
        let lockedNote = locked ? [ReasoningControlText.lockedOnNote] : []
        let resolvedNotes = resolved.notes.filter { $0 != .lockedOn }.map(ReasoningControlText.note)
        let unsupported = capability.hasUnsupportedControl ? [ReasoningControlText.unsupportedControlNote] : []
        let showsAny = capability.showsChip || showsEffort || showsLimit
        self.init(showsThinking: capability.showsChip, thinkingLocked: locked, showsEffort: showsEffort,
                  showsLimit: showsLimit, notes: lockedNote + resolvedNotes + unsupported,
                  footer: showsAny ? ReasoningControlText.footer(engine: engine) : nil)
    }

    public init(showsThinking: Bool, thinkingLocked: Bool, showsEffort: Bool, showsLimit: Bool, notes: [String],
                footer: String?) {
        self.showsThinking = showsThinking
        self.thinkingLocked = thinkingLocked
        self.showsEffort = showsEffort
        self.showsLimit = showsLimit
        self.notes = notes
        self.footer = footer
    }
}

/// One row of the «Esfuerzo» picker; nil `value` is the model's own default.
public struct EffortOption: Sendable, Equatable, Identifiable {
    public let value: String?
    public let title: String

    public var id: String { value ?? "" }

    public init(value: String?, title: String) {
        self.value = value
        self.title = title
    }
}

extension ReasoningControlText {
    public static var modelDefaultEffort: String {
        AppLanguage.current.pick(es: "Predeterminado del modelo", en: "Model Default", ko: "모델 기본값", zh: "模型默认值")
    }
    public static let chipSymbol = "atom"
    public static let lockSymbol = "lock.fill"
    public static var chipHint: String {
        AppLanguage.current.pick(es: "Activa o desactiva el razonamiento de este modelo.",
                                 en: "Turns this model's reasoning on or off.",
                                 ko: "이 모델의 추론을 켜거나 끕니다.",
                                 zh: "打开或关闭此模型的推理。")
    }
    public static var chipEffortHint: String {
        AppLanguage.current.pick(es: "Activa o desactiva el razonamiento. Mantén pulsado para elegir el esfuerzo.",
                                 en: "Turns reasoning on or off. Touch and hold to choose the effort.",
                                 ko: "추론을 켜거나 끕니다. 길게 터치하면 추론 강도를 선택할 수 있습니다.",
                                 zh: "打开或关闭推理。按住可选择推理强度。")
    }
    public static var globalThinkingOffFooter: String {
        AppLanguage.current.pick(
            es: "Viene del antiguo «Razonamiento: Desactivado». Se aplica a los modelos que permiten desactivarlo y "
                + "en los que no elegiste otra cosa.",
            en: "Carried over from the former “Reasoning: Off”. It applies to models that allow turning it off and "
                + "where you did not choose otherwise.",
            ko: "이전 설정인 ‘추론: 끔’에서 가져온 것입니다. 추론을 끌 수 있는 모델 중 따로 선택하지 않은 모델에 적용됩니다.",
            zh: "沿用自以前的“推理：关闭”设置。适用于允许关闭推理且你没有另行选择的模型。")
    }

    /// The picker rows: the levels the model lists, its default marked; «Predeterminado del modelo» first when the
    /// default is not one of them.
    public static func effortOptions(_ control: EffortControl) -> [EffortOption] {
        let listed = control.pickerValues.map { EffortOption(value: $0, title: pickerTitle($0, control: control)) }
        guard control.defaultValue == nil || control.defaultValue == control.offValue else { return listed }
        return [EffortOption(value: nil, title: modelDefaultEffort)] + listed
    }

    /// The consent sheet's line when reasoning tokens were added to the maximum output.
    public static func consentAllowanceLine(tokens: Int) -> String {
        switch AppLanguage.current {
        case .es: "La salida máxima incluye \(tokens) tokens de margen para el razonamiento del modelo."
        case .en: "The maximum output includes \(tokens) extra tokens for the model's reasoning."
        case .ko: "최대 출력에는 모델의 추론을 위한 여유분 \(tokens)토큰이 포함됩니다."
        case .zhHans: "最大输出包含为模型推理额外预留的\(tokens)个token。"
        }
    }
}
