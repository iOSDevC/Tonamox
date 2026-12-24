import Foundation

/// What a battery report records about reasoning: `think=on|off|auto;effort=<v>|default|-;limit=<n>|-`, written from
/// the resolved values, so a model default and an explicit choice of the same value read the same.
public struct ReasoningLabel: Sendable, Hashable {
    public enum ThinkState: String, Sendable, Hashable {
        case enabled = "on"
        case disabled = "off"
        /// The model decides and its default is unknown.
        case auto
    }

    public enum EffortState: Sendable, Hashable {
        /// No effort control, or not sent.
        case absent
        /// The model has a control but its default is not documented.
        case modelDefault
        case level(String)
    }

    public var think: ThinkState
    public var effort: EffortState
    public var limit: Int?

    public init(think: ThinkState, effort: EffortState = .absent, limit: Int? = nil) {
        self.think = think
        self.effort = effort
        self.limit = limit
    }

    public init(resolved: ResolvedReasoning, capability: ReasoningCapability) {
        think = switch resolved.isOn {
        case true?: .enabled
        case false?: .disabled
        case nil: .auto
        }
        if let value = resolved.effort {
            effort = .level(value)
        } else if capability.effort != nil, resolved.isOn != false {
            effort = .modelDefault
        } else {
            effort = .absent
        }
        limit = resolved.budget
    }

    public var text: String {
        let effortText = switch effort {
        case .absent: "-"
        case .modelDefault: "default"
        case .level(let value): value
        }
        return "think=\(think.rawValue);effort=\(effortText);limit=\(limit.map(String.init) ?? "-")"
    }

    /// Reads a stored label, the pre-per-model ones included: `off` is «thinking off»; `auto:<n>` only reads when the
    /// caller passes `legacyDefaults`, the template's default label, because it knows the new code renders that
    /// template exactly as the old one did. nil otherwise, so the old report is not reused.
    public static func parse(_ label: String?, legacyDefaults: ReasoningLabel? = nil) -> ReasoningLabel? {
        guard let label else { return nil }
        if label == legacyOff { return ReasoningLabel(think: .disabled) }
        if label.hasPrefix(legacyAutomaticPrefix) {
            guard var defaults = legacyDefaults, let tokens = Int(label.dropFirst(legacyAutomaticPrefix.count)) else {
                return nil
            }
            defaults.limit = tokens
            return defaults
        }
        let fields = Dictionary(
            label.split(separator: ";").compactMap(field), uniquingKeysWith: { first, _ in first })
        guard fields.count == 3, let think = fields["think"].flatMap(ThinkState.init(rawValue:)),
              let effortText = fields["effort"], let limitText = fields["limit"] else { return nil }
        let effort: EffortState = switch effortText {
        case "-": .absent
        case "default": .modelDefault
        default: .level(effortText)
        }
        if limitText == "-" { return ReasoningLabel(think: think, effort: effort) }
        guard let limit = Int(limitText) else { return nil }
        return ReasoningLabel(think: think, effort: effort, limit: limit)
    }

    /// Whether a saved report ran with the same reasoning as the current settings.
    public static func sameRun(saved: String?, current: ReasoningLabel, legacyDefaults: ReasoningLabel? = nil) -> Bool {
        parse(saved, legacyDefaults: legacyDefaults) == current
    }

    static let legacyOff = "off"
    static let legacyAutomaticPrefix = "auto:"

    private static func field(_ part: Substring) -> (String, String)? {
        let pair = part.split(separator: "=", maxSplits: 1)
        guard pair.count == 2 else { return nil }
        return (String(pair[0]), String(pair[1]))
    }

    /// The results-page line.
    public var reportText: String {
        let (title, details) = (ReasoningSetting.sectionTitle, shortText)
        return AppLanguage.current.pick(es: "\(title): \(details).", en: "\(title): \(details).",
                                        ko: "\(title): \(details).", zh: "\(title)：\(details)。")
    }

    /// The PDF settings cell: ``reportText`` without its prefix.
    public var shortText: String {
        let language = AppLanguage.current
        let state = switch think {
        case .enabled: language.pick(es: "activado", en: "on", ko: "켬", zh: "已打开")
        case .disabled: language.pick(es: "desactivado", en: "off", ko: "끔", zh: "已关闭")
        case .auto: language.pick(es: "según el modelo", en: "as the model decides",
                                   ko: "자동(모델이 결정)", zh: "由模型决定")
        }
        var parts = [language.pick(es: "Pensamiento \(state)", en: "Thinking \(state)",
                                   ko: "생각하기 \(state)", zh: "思考\(state)")]
        switch effort {
        case .absent: break
        case .modelDefault: parts.append(language.pick(es: "esfuerzo predeterminado", en: "default effort",
                                                       ko: "기본 추론 강도", zh: "默认推理强度"))
        case .level(let value):
            let name = ReasoningControlText.levelName(value).lowercased()
            parts.append(language.pick(es: "esfuerzo " + name, en: name + " effort",
                                       ko: "추론 강도 \(name)", zh: "推理强度：\(name)"))
        }
        if let limit { parts.append(language.pick(es: "hasta \(limit) tokens", en: "up to \(limit) tokens",
                                                  ko: "최대 \(limit)토큰", zh: "最多\(limit)个token")) }
        return parts.joined(separator: language.clauseComma)
    }

    /// A stored label in today's spelling, so comparisons do not tell a legacy `off` from the same run labelled
    /// now; a label that does not parse is returned as it is.
    public static func normalized(_ label: String?) -> String? {
        parse(label)?.text ?? label
    }
}

// MARK: - Battery

/// The reasoning a battery run uses: the chat's per-model choice, resolved, and the label its report
/// records.
public struct BatteryReasoning: Sendable, Equatable {
    public let resolved: ResolvedReasoning
    /// nil for engines without reasoning control (Apple Intelligence, Echo) and for remote models whose capability is
    /// unknown, which are sent nothing.
    public let label: ReasoningLabel?
    /// What a pre-per-model `auto:<n>` report of this model reads as; nil when today's prompt differs from the one
    /// that report ran with.
    public let legacyDefaults: ReasoningLabel?

    public init(capability: ReasoningCapability, choice: ReasoningChoice, globalThinkingOff: Bool,
                level: ReasoningSetting, engine: ReasoningEngineKind?) {
        guard let engine else {
            resolved = ResolvedReasoning()
            label = nil
            legacyDefaults = nil
            return
        }
        let resolved = ReasoningResolution.resolve(capability: capability, choice: choice,
                                                   globalThinkingOff: globalThinkingOff, level: level, engine: engine)
        self.resolved = resolved
        guard engine.closesReasoningBlock || capability.origin != .unknown else {
            label = nil
            legacyDefaults = nil
            return
        }
        let current = ReasoningLabel(resolved: resolved, capability: capability)
        label = current
        // Old GGUF runs set no template variable; a default effort renders like an unset one (the probe's rule).
        let rendersAsBefore = resolved.thinking == .automatic && resolved.isOn != false
            && (resolved.effort == nil || resolved.effort == capability.effort?.defaultValue)
        legacyDefaults = engine == .gguf && rendersAsBefore ? current : nil
    }

    /// As ``CapabilityReport/reasoning`` stores it.
    public var labelText: String? { label?.text }

    /// Reasoning tokens a reply may add to the answer: the local limit, or the remote allowance.
    public var extraTokens: Int? { resolved.budget ?? resolved.allowance }

    /// The battery start sheet's line; nil when the run sends no reasoning control.
    public var startLine: String? {
        label.map { AppLanguage.current.sentences([$0.reportText, Self.fromChatNote]) }
    }

    public static var fromChatNote: String {
        AppLanguage.current.pick(es: "Es lo elegido en el chat para este modelo.",
                                 en: "It is the chat's choice for this model.",
                                 ko: "대화에서 이 모델에 대해 선택한 설정입니다.",
                                 zh: "这是在对话中为此模型选择的设置。")
    }
}
