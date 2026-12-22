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

    public static var sectionTitle: String { AppLanguage.current.pick(es: "Razonamiento", en: "Reasoning") }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Solo para modelos locales GGUF. El modelo razona hasta el límite elegido, que se suma a la longitud de "
                + "respuesta, y después responde. Desactivado: se le pide que responda directamente; si su plantilla "
                + "no lo permite, el razonamiento se cierra nada más empezar.",
            en: "Local GGUF models only. The model reasons up to the chosen limit, which is added to the reply length, "
                + "and then answers. Off: it is asked to answer directly; if its template does not allow that, the "
                + "reasoning is closed as soon as it starts.")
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

    /// Where the migrated global «Pensamiento desactivado» lives (owner Q2): the default of every switchable model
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
        case .disabled: language.pick(es: "Desactivado", en: "Off")
        case .short: language.pick(es: "Corto (256 tokens)", en: "Short (256 tokens)")
        case .medium: language.pick(es: "Medio (512 tokens)", en: "Medium (512 tokens)")
        case .long: language.pick(es: "Largo (1024 tokens)", en: "Long (1024 tokens)")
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
                                 en: "Reasoning: not recorded (earlier report or engine without control).")
        }
        if label.hasPrefix("think="), let parsed = ReasoningLabel.parse(label) { return parsed.reportText }
        let lead = language.pick(es: "Razonamiento: ", en: "Reasoning: ")
        if label == ReasoningSetting.disabled.reportLabel { return lead + language.pick(es: "desactivado.",
                                                                                        en: "off.") }
        if label.hasPrefix("auto:"), let tokens = Int(label.dropFirst(5)) {
            return lead + language.pick(es: "hasta \(tokens) tokens.", en: "up to \(tokens) tokens.")
        }
        return lead + label + "."
    }
}
