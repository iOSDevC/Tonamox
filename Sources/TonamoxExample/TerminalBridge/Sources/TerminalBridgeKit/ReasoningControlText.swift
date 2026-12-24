import Foundation

/// Copy of the reasoning controls, the composer chip and the reply-settings rows, in ``AppLanguage/current``.
public enum ReasoningControlText {
    public static var chipTitle: String { AppLanguage.current.pick(es: "Pensamiento", en: "Thinking",
                                                                   ko: "생각하기", zh: "思考") }
    public static var effortTitle: String { AppLanguage.current.pick(es: "Esfuerzo", en: "Effort",
                                                                     ko: "추론 강도", zh: "推理强度") }
    public static var limitTitle: String {
        AppLanguage.current.pick(es: "Límite de razonamiento", en: "Reasoning Limit", ko: "추론 한도", zh: "推理上限")
    }
    public static var defaultMark: String { AppLanguage.current.pick(es: "(predeterminado)", en: "(default)",
                                                                     ko: "(기본값)", zh: "（默认）") }
    public static var lockedOnNote: String {
        AppLanguage.current.pick(es: "No se puede desactivar el razonamiento en este modelo",
                                 en: "Reasoning cannot be turned off for this model",
                                 ko: "이 모델에서는 추론을 끌 수 없습니다",
                                 zh: "此模型无法关闭推理")
    }
    public static var providerMayKeepMinimalNote: String {
        AppLanguage.current.pick(es: "El proveedor puede mantener un razonamiento mínimo",
                                 en: "The provider may keep a minimal amount of reasoning",
                                 ko: "제공업체가 최소한의 추론을 유지할 수 있습니다",
                                 zh: "提供商可能会保留最低限度的推理")
    }
    public static var unsupportedControlNote: String {
        AppLanguage.current.pick(es: "Este modelo usa un control de razonamiento que la app aún no maneja",
                                 en: "This model uses a reasoning control the app does not handle yet",
                                 ko: "이 모델은 앱에서 아직 지원하지 않는 추론 제어 방식을 사용합니다",
                                 zh: "此模型使用App尚不支持的推理控制方式")
    }
    public static var offClosesBlockNote: String {
        AppLanguage.current.pick(es: "Desactivado: el razonamiento se cierra nada más empezar.",
                                 en: "Off: the reasoning is closed as soon as it starts.",
                                 ko: "끔: 추론이 시작되자마자 종료됩니다.",
                                 zh: "关闭：推理一开始就会被结束。")
    }
    public static var globalThinkingOffTitle: String {
        AppLanguage.current.pick(es: "Pensamiento desactivado", en: "Thinking Off", ko: "생각하기 끔", zh: "思考已关闭")
    }

    /// "Medio", "Muy alto"; any value the app does not know is shown as the model names it.
    public static func levelName(_ value: String) -> String {
        let english = levelNamesEN[value] ?? value
        return AppLanguage.current.select(es: levelNamesES[value] ?? value, en: english,
                                          ko: levelNamesKO[value] ?? english, zh: levelNamesZH[value] ?? english)
    }

    public static func levelName(_ value: String, control: EffortControl?) -> String {
        guard let title = control?.valueTitles?[value] else { return levelName(value) }
        let english = customTitlesEN[title] ?? title
        return AppLanguage.current.select(es: title, en: english, ko: customTitlesKO[title] ?? english,
                                          zh: customTitlesZH[title] ?? english)
    }

    /// English for the Spanish titles a provider table sets on its own values (`RemoteReasoningTable`).
    private static let customTitlesEN = ["Mínimo del modelo": "Model minimum"]
    private static let customTitlesKO = ["Mínimo del modelo": "모델 최소"]
    private static let customTitlesZH = ["Mínimo del modelo": "模型最低"]

    private static let levelNamesES = [
        "none": "Sin razonamiento", "minimal": "Mínimo", "low": "Bajo", "medium": "Medio", "high": "Alto",
        "xhigh": "Muy alto", "max": "Máximo", "light": "Ligero", "moderate": "Moderado", "deep": "Profundo"
    ]
    private static let levelNamesEN = [
        "none": "No reasoning", "minimal": "Minimal", "low": "Low", "medium": "Medium", "high": "High",
        "xhigh": "Very high", "max": "Maximum", "light": "Light", "moderate": "Moderate", "deep": "Deep"
    ]
    private static let levelNamesKO = [
        "none": "추론 안 함", "minimal": "최소", "low": "낮음", "medium": "중간", "high": "높음",
        "xhigh": "매우 높음", "max": "최대", "light": "가볍게", "moderate": "보통", "deep": "깊게"
    ]
    private static let levelNamesZH = [
        "none": "不推理", "minimal": "最低", "low": "低", "medium": "中", "high": "高",
        "xhigh": "极高", "max": "最高", "light": "轻度", "moderate": "中度", "deep": "深度"
    ]

    /// A picker row; the model's default is marked.
    public static func pickerTitle(_ value: String, control: EffortControl) -> String {
        let name = levelName(value, control: control)
        guard value == control.defaultValue else { return name }
        return AppLanguage.current.pick(es: "\(name) \(defaultMark)", en: "\(name) \(defaultMark)",
                                        ko: "\(name)\(defaultMark)", zh: "\(name)\(defaultMark)")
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
        case true?: language.pick(es: "activado", en: "on", ko: "켬", zh: "打开")
        case false?: language.pick(es: "desactivado", en: "off", ko: "끔", zh: "关闭")
        case nil: language.pick(es: "lo decide el modelo", en: "the model decides", ko: "모델이 결정", zh: "由模型决定")
        }
        let parts = [chipTitle, state] + (resolved.isOn == false ? [] : resolved.effort.map {
            let name = levelName($0, control: control).lowercased()
            return [language.pick(es: "esfuerzo " + name, en: name + " effort",
                                  ko: "추론 강도 \(name)", zh: "推理强度：\(name)")]
        } ?? [])
        return parts.joined(separator: language.clauseComma)
    }

    public static func note(_ note: ResolvedReasoning.Note) -> String {
        switch (note, AppLanguage.current) {
        case (.lockedOn, _): lockedOnNote
        case (.storedEffortUnavailable(let value), .es):
            "El esfuerzo guardado (\(levelName(value))) ya no está disponible en este modelo; se usa el predeterminado."
        case (.storedEffortUnavailable(let value), .en):
            "The saved effort (\(levelName(value))) is no longer available for this model; the default is used."
        case (.storedEffortUnavailable(let value), .ko):
            "이 모델에서 저장된 추론 강도(\(levelName(value))) 설정을 더 이상 사용할 수 없어 기본값을 사용합니다."
        case (.storedEffortUnavailable(let value), .zhHans):
            "已保存的推理强度（\(levelName(value))）不再适用于此模型；将使用默认值。"
        case (.effortLowered(let value), .es):
            "Sin pensamiento, este modelo admite como máximo el esfuerzo \(levelName(value))."
        case (.effortLowered(let value), .en):
            "Without thinking, this model allows at most the \(levelName(value)) effort."
        case (.effortLowered(let value), .ko):
            "생각하기가 꺼져 있으면 이 모델은 ‘\(levelName(value))’ 추론 강도까지만 지원합니다."
        case (.effortLowered(let value), .zhHans):
            "关闭思考时，此模型最高支持“\(levelName(value))”推理强度。"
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
        case (.gguf, .ko), (.mlx, .ko):
            "모델의 템플릿에 적용됩니다. 추론 한도는 답변 길이에 더해집니다."
        case (.gguf, .zhHans), (.mlx, .zhHans):
            "应用于模型的模板。推理上限会与回答长度相加。"
        case (.mlxVision, .es):
            "Se aplica a la plantilla del modelo. Con el pensamiento activado se reservan más tokens de respuesta."
        case (.mlxVision, .en):
            "Applied to the model's template. With thinking on, more reply tokens are reserved."
        case (.mlxVision, .ko):
            "모델의 템플릿에 적용됩니다. 생각하기를 켜면 답변용 토큰을 더 많이 확보합니다."
        case (.mlxVision, .zhHans):
            "应用于模型的模板。打开思考后，会为回答预留更多token。"
        case (.remote, .es):
            "Se envía al proveedor con cada mensaje. Con el pensamiento activado se reservan más tokens de respuesta, "
                + "y el límite de coste lo incluye."
        case (.remote, .en):
            "Sent to the provider with each message. With thinking on, more reply tokens are reserved, and the "
                + "cost limit includes them."
        case (.remote, .ko):
            "메시지를 보낼 때마다 제공업체에 전송됩니다. 생각하기를 켜면 답변용 토큰을 더 많이 확보하며, 이 토큰은 비용 한도에도 포함됩니다."
        case (.remote, .zhHans):
            "随每条消息发送给提供商。打开思考后，会为回答预留更多token，这些token也计入费用上限。"
        }
    }
}
