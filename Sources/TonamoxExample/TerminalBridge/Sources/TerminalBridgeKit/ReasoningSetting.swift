import Foundation

/// The Terminal chat's reasoning choice ("Razonamiento" in the model sheet), kept in UserDefaults. Applies to local
/// GGUF models only: MLX, Apple Intelligence and remote engines ignore it.
public enum ReasoningSetting: String, CaseIterable, Sendable {
    /// The template is rendered with thinking off; where it cannot be, any reasoning block is closed at once.
    case disabled
    /// This and the next two: thinking as the template sets it, closed after ``budget`` tokens.
    case short
    case medium
    case long

    public static let defaultsKey = "terminal.reasoning"
    /// Stored by builds whose only budget was today's ``medium``.
    static let legacyAutomatic = "automatic"

    public static var sectionTitle: String { AppLanguage.current.pick(es: "Razonamiento", en: "Reasoning",
                                                                      ko: "추론", zh: "推理") }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Solo para modelos locales GGUF. El modelo razona hasta el límite elegido, que se suma a la longitud de "
                + "respuesta, y después responde. Desactivado: se le pide que responda directamente; si su plantilla "
                + "no lo permite, el razonamiento se cierra nada más empezar.",
            en: "Local GGUF models only. The model reasons up to the chosen limit, which is added to the reply length, "
                + "and then answers. Off: it is asked to answer directly; if its template does not allow that, the "
                + "reasoning is closed as soon as it starts.",
            ko: """
                로컬 GGUF 모델에만 적용됩니다. 모델은 선택한 한도까지 추론한 뒤 답변하며, 이 한도는 답변 길이에 더해집니다. 끔: 모델에 바로 답변하도록 요청합니다. 템플릿에서 허용하지 \
                않으면 추론이 시작되자마자 종료됩니다.
                """,
            zh: "仅适用于本地GGUF模型。模型会先推理，直到达到所选上限，然后回答；该上限会与回答长度相加。关闭：要求模型直接回答；如果其模板不允许，推理一开始就会被结束。")
    }

    /// The stored value; ``medium`` when nothing valid is stored.
    public static func stored(_ raw: String?) -> ReasoningSetting {
        if raw == legacyAutomatic { return .medium }
        return raw.flatMap(ReasoningSetting.init(rawValue:)) ?? .medium
    }

    /// The value to write back for one stored by an older build, so the picker shows it; `nil` when none is needed.
    public static func migratedRawValue(_ raw: String?) -> String? {
        raw == legacyAutomatic ? ReasoningSetting.medium.rawValue : nil
    }

    public static func migrate(_ defaults: UserDefaults) {
        if let value = migratedRawValue(defaults.string(forKey: defaultsKey)) {
            defaults.set(value, forKey: defaultsKey)
        }
    }

    /// Where the migrated global «Pensamiento desactivado» lives: the default of every switchable model
    /// without a per-model choice.
    public static let thinkingOffDefaultsKey = "terminal.thinkingOffByDefault"

    /// The «Límite de razonamiento» picker: thinking on/off moved to the per-model «Pensamiento» control.
    public static let limitCases: [ReasoningSetting] = [.short, .medium, .long]

    /// What a stored value becomes once thinking is per model: `disabled` turns into the medium limit plus the global
    /// «Pensamiento desactivado»; nil `limit` leaves the stored value as it is.
    public static func perModelMigration(_ raw: String?) -> (limit: String?, thinkingOff: Bool) {
        switch raw {
        case ReasoningSetting.disabled.rawValue: (ReasoningSetting.medium.rawValue, true)
        case legacyAutomatic: (ReasoningSetting.medium.rawValue, false)
        default: (nil, false)
        }
    }

    /// Runs once when the per-model controls ship; a second run finds nothing to change.
    public static func migrateToPerModelThinking(_ defaults: UserDefaults) {
        let step = perModelMigration(defaults.string(forKey: defaultsKey))
        if let limit = step.limit { defaults.set(limit, forKey: defaultsKey) }
        if step.thinkingOff { defaults.set(true, forKey: thinkingOffDefaultsKey) }
    }

    /// Reasoning tokens on top of the answer's limit; `nil` when disabled. At LFM3's ~50 tokens/s on an iPhone 17
    /// Pro the medium budget is about 10 s; enough for a short plan, not for the loops small models fall into.
    public var budget: Int? {
        switch self {
        case .disabled: nil
        case .short: 256
        case .medium: 512
        case .long: 1024
        }
    }

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .disabled: language.pick(es: "Desactivado", en: "Off", ko: "끔", zh: "关闭")
        case .short: language.pick(es: "Corto (256 tokens)", en: "Short (256 tokens)",
                                   ko: "짧게(256토큰)", zh: "短（256个token）")
        case .medium: language.pick(es: "Medio (512 tokens)", en: "Medium (512 tokens)",
                                    ko: "보통(512토큰)", zh: "中（512个token）")
        case .long: language.pick(es: "Largo (1024 tokens)", en: "Long (1024 tokens)",
                                  ko: "길게(1024토큰)", zh: "长（1024个token）")
        }
    }

    /// What a ``CapabilityReport`` recorded before the per-model controls; ``BatteryReasoning`` writes today's label
    /// and old ones are still read.
    public var reportLabel: String {
        budget.map { "auto:\($0)" } ?? "off"
    }

    /// The line the results page shows for a report's ``CapabilityReport/reasoning``.
    public static func reportText(_ label: String?) -> String {
        let language = AppLanguage.current
        guard let label else {
            return language.pick(es: "Razonamiento: sin dato (informe anterior o motor sin control).",
                                 en: "Reasoning: not recorded (earlier report or engine without control).",
                                 ko: "추론: 데이터 없음(이전 보고서이거나 제어 기능이 없는 실행 엔진).",
                                 zh: "推理：无数据（早期报告，或运行引擎不支持推理控制）。")
        }
        if label.hasPrefix("think="), let parsed = ReasoningLabel.parse(label) { return parsed.reportText }
        let lead = language.pick(es: "Razonamiento: ", en: "Reasoning: ", ko: "추론: ", zh: "推理：")
        if label == ReasoningSetting.disabled.reportLabel { return lead + language.pick(es: "desactivado.",
                                                                                        en: "off.",
                                                                                        ko: "끔.",
                                                                                        zh: "关闭。") }
        if label.hasPrefix("auto:"), let tokens = Int(label.dropFirst(5)) {
            return lead + language.pick(es: "hasta \(tokens) tokens.", en: "up to \(tokens) tokens.",
                                        ko: "최대 \(tokens)토큰.", zh: "最多\(tokens)个token。")
        }
        return lead + label + language.pick(es: ".", en: ".", ko: ".", zh: "。")
    }
}
