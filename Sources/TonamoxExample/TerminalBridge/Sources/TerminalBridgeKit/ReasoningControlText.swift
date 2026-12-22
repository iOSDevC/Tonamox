import Foundation

/// Copy of the reasoning controls, the composer chip and the reply-settings rows, in ``AppLanguage/current``.
public enum ReasoningControlText {
    public static var chipTitle: String { AppLanguage.current.pick(es: "Pensamiento", en: "Thinking") }
    public static var effortTitle: String { AppLanguage.current.pick(es: "Esfuerzo", en: "Effort") }
    public static var limitTitle: String {
        AppLanguage.current.pick(es: "Límite de razonamiento", en: "Reasoning Limit")
    }
    public static var defaultMark: String { AppLanguage.current.pick(es: "(predeterminado)", en: "(default)") }
    public static var lockedOnNote: String {
        AppLanguage.current.pick(es: "No se puede desactivar el razonamiento en este modelo",
                                 en: "Reasoning cannot be turned off for this model")
    }
    public static var providerMayKeepMinimalNote: String {
        AppLanguage.current.pick(es: "El proveedor puede mantener un razonamiento mínimo",
                                 en: "The provider may keep a minimal amount of reasoning")
    }
    public static var unsupportedControlNote: String {
        AppLanguage.current.pick(es: "Este modelo usa un control de razonamiento que la app aún no maneja",
                                 en: "This model uses a reasoning control the app does not handle yet")
    }
    public static var offClosesBlockNote: String {
        AppLanguage.current.pick(es: "Desactivado: el razonamiento se cierra nada más empezar.",
                                 en: "Off: the reasoning is closed as soon as it starts.")
    }
    public static var globalThinkingOffTitle: String {
        AppLanguage.current.pick(es: "Pensamiento desactivado", en: "Thinking Off")
    }

    /// "Medio", "Muy alto"; any value the app does not know is shown as the model names it.
    public static func levelName(_ value: String) -> String {
        let names = AppLanguage.current == .en ? levelNamesEN : levelNamesES
        return names[value] ?? value
    }

    public static func levelName(_ value: String, control: EffortControl?) -> String {
        guard let title = control?.valueTitles?[value] else { return levelName(value) }
        return AppLanguage.current == .en ? customTitlesEN[title] ?? title : title
    }

    /// English for the Spanish titles a provider table sets on its own values (`RemoteReasoningTable`).
    private static let customTitlesEN = ["Mínimo del modelo": "Model minimum"]

    private static let levelNamesES = [
        "none": "Sin razonamiento", "minimal": "Mínimo", "low": "Bajo", "medium": "Medio", "high": "Alto",
        "xhigh": "Muy alto", "max": "Máximo", "light": "Ligero", "moderate": "Moderado", "deep": "Profundo"
    ]
    private static let levelNamesEN = [
        "none": "No reasoning", "minimal": "Minimal", "low": "Low", "medium": "Medium", "high": "High",
        "xhigh": "Very high", "max": "Maximum", "light": "Light", "moderate": "Moderate", "deep": "Deep"
    ]

    /// A picker row; the model's default is marked.
    public static func pickerTitle(_ value: String, control: EffortControl) -> String {
        let name = levelName(value, control: control)
        return value == control.defaultValue ? "\(name) \(defaultMark)" : name
    }

    /// «Pensamiento» or «Pensamiento · Medio» when on with a known level.
    public static func chipLabel(_ resolved: ResolvedReasoning, control: EffortControl? = nil) -> String {
        guard resolved.isOn == true, let effort = resolved.effort else { return chipTitle }
        return "\(chipTitle) · \(levelName(effort, control: control))"
    }

    /// «Pensamiento, activado, esfuerzo medio».
    public static func accessibilityLabel(_ resolved: ResolvedReasoning, control: EffortControl? = nil) -> String {
        let language = AppLanguage.current
        let state = switch resolved.isOn {
        case true?: language.pick(es: "activado", en: "on")
        case false?: language.pick(es: "desactivado", en: "off")
        case nil: language.pick(es: "lo decide el modelo", en: "the model decides")
        }
        let parts = [chipTitle, state] + (resolved.isOn == false ? [] : resolved.effort.map {
            let name = levelName($0, control: control).lowercased()
            return [language.pick(es: "esfuerzo " + name, en: name + " effort")]
        } ?? [])
        return parts.joined(separator: ", ")
    }

    public static func note(_ note: ResolvedReasoning.Note) -> String {
        switch (note, AppLanguage.current) {
        case (.lockedOn, _): lockedOnNote
        case (.storedEffortUnavailable(let value), .es):
            "El esfuerzo guardado (\(levelName(value))) ya no está disponible en este modelo; se usa el predeterminado."
        case (.storedEffortUnavailable(let value), .en):
            "The saved effort (\(levelName(value))) is no longer available for this model; the default is used."
        case (.effortLowered(let value), .es):
            "Sin pensamiento, este modelo admite como máximo el esfuerzo \(levelName(value))."
        case (.effortLowered(let value), .en):
            "Without thinking, this model allows at most the \(levelName(value)) effort."
        case (.providerMayKeepMinimalReasoning, _): providerMayKeepMinimalNote
        case (.offClosesBlock, _): offClosesBlockNote
        }
    }

    /// The reply-settings footer: what reaches the engine.
    public static func footer(engine: ReasoningEngineKind) -> String {
        switch (engine, AppLanguage.current) {
        case (.gguf, .es), (.mlx, .es):
            "Se aplica a la plantilla del modelo. El límite de razonamiento se suma a la longitud de respuesta."
        case (.gguf, .en), (.mlx, .en):
            "Applied to the model's template. The reasoning limit is added to the reply length."
        case (.mlxVision, .es):
            "Se aplica a la plantilla del modelo. Con el pensamiento activado se reservan más tokens de respuesta."
        case (.mlxVision, .en):
            "Applied to the model's template. With thinking on, more reply tokens are reserved."
        case (.remote, .es):
            "Se envía al proveedor con cada mensaje. Con el pensamiento activado se reservan más tokens de respuesta, "
                + "y el límite de coste lo incluye."
        case (.remote, .en):
            "Sent to the provider with each message. With thinking on, more reply tokens are reserved, and the "
                + "cost limit includes them."
        }
    }
}
