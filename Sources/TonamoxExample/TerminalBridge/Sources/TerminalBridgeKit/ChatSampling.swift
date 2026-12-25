import Foundation

/// Where the chat takes its temperature from. The capability battery and the web server keep their own values.
public enum ChatTemperatureMode: String, CaseIterable, Sendable {
    /// The model card's `recommendedTemperature` and `recommendedTopP`; 0,2 when the model has none.
    case recommended
    /// The user's temperature («Avanzada»); top_p stays the recommended one.
    case custom

    public static let defaultsKey = "chat.temperatureMode"
    public static let customValueKey = "chat.customTemperature"

    public static func stored(_ raw: String?) -> Self {
        raw.flatMap(Self.init(rawValue:)) ?? .recommended
    }

    public var title: String {
        switch self {
        case .recommended: AppLanguage.current.pick(es: "Recomendada del modelo", en: "Model Recommended",
                                                    ko: "모델 권장값", zh: "模型推荐值")
        case .custom: AppLanguage.current.pick(es: "Personalizada", en: "Custom", ko: "사용자화", zh: "自定义")
        }
    }
}

/// What an engine does with the sampling values.
public enum ChatSamplingEngine: Equatable, Sendable {
    /// A model on this device: temperature and top_p. An MLX model reloads when they change, a GGUF does not.
    case onDevice
    /// Apple Intelligence or a remote engine that sends a temperature: no top_p.
    case temperatureOnly
    /// A remote preset that sends no temperature (`ProviderPreset.honoursTemperature` false).
    case ignoresTemperature
}

/// The temperature and top_p a chat turn uses.
public struct ChatSampling: Equatable, Sendable {
    public enum Origin: Equatable, Sendable {
        case recommended
        /// The model records no temperature.
        case fallback
        case custom
        case notApplicable
    }

    /// The chat's temperature for a model without a recommendation (`ReplyEngines.defaultTemperature` in the app).
    public static let fallbackTemperature = 0.2

    public let origin: Origin
    /// Nil when the engine sends no temperature.
    public let temperature: Double?
    /// Nil keeps the engine's default: none recommended, or the engine takes no top_p.
    public let topP: Double?
    /// The model recommends a top_p this engine cannot take.
    public let topPDropped: Bool

    /// An out-of-range recommendation (negative or non-finite temperature, top_p outside 0 < p ≤ 1) counts as absent.
    public static func effective(recommendedTemperature: Double?, recommendedTopP: Double?, mode: ChatTemperatureMode,
                                 customTemperature: Double, engine: ChatSamplingEngine) -> ChatSampling {
        guard engine != .ignoresTemperature else {
            return ChatSampling(origin: .notApplicable, temperature: nil, topP: nil, topPDropped: false)
        }
        let recommendedTemperature = recommendedTemperature.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let recommendedTopP = recommendedTopP.flatMap { $0.isFinite && $0 > 0 && $0 <= 1 ? $0 : nil }
        let takesTopP = engine == .onDevice
        let topP = takesTopP ? recommendedTopP : nil
        let dropped = !takesTopP && recommendedTopP != nil
        switch mode {
        case .custom:
            return ChatSampling(origin: .custom, temperature: TemperatureText.snapped(customTemperature), topP: topP,
                                topPDropped: dropped)
        case .recommended:
            if let recommendedTemperature {
                return ChatSampling(origin: .recommended, temperature: recommendedTemperature, topP: topP,
                                    topPDropped: dropped)
            }
            return ChatSampling(origin: .fallback, temperature: fallbackTemperature, topP: topP, topPDropped: dropped)
        }
    }
}

/// Copy for the chat's temperature setting in «Configuración», in ``AppLanguage/current``.
public enum ChatSamplingText {
    public static var pickerTitle: String { AppLanguage.current.pick(es: "Temperatura", en: "Temperature",
                                                                     ko: "온도", zh: "温度") }

    private static let decimalES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static let decimalEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static var decimal: NumberFormatter {
        AppLanguage.current.select(es: decimalES, en: decimalEN, ko: decimalEN, zh: decimalEN)
    }

    /// «1,0», «0,95».
    public static func number(_ value: Double) -> String {
        decimal.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// The effective values for the selected model: «Recomendada: 1,0 · top_p 0,95», «Sin recomendación: 0,2».
    public static func summary(_ sampling: ChatSampling) -> String {
        guard let temperature = sampling.temperature else { return notApplicable }
        let language = AppLanguage.current
        let lead = switch sampling.origin {
        case .recommended: language.pick(es: "Recomendada: ", en: "Recommended: ", ko: "권장: ", zh: "推荐：")
        case .fallback: language.pick(es: "Sin recomendación: ", en: "No recommendation: ",
                                      ko: "권장값 없음: ", zh: "无推荐值：")
        case .custom, .notApplicable: language.pick(es: "Personalizada: ", en: "Custom: ", ko: "사용자화: ", zh: "自定义：")
        }
        var text = lead + number(temperature)
        if let topP = sampling.topP { text += " · top_p " + number(topP) }
        if sampling.topPDropped {
            text += language.pick(es: " · top_p no se envía a este motor", en: " · top_p is not sent to this engine",
                                  ko: " · 이 실행 엔진에는 top_p를 보내지 않음", zh: " · 不会向此运行引擎发送top_p")
        }
        return text
    }

    public static var notApplicable: String {
        AppLanguage.current.pick(es: "Temperatura: no aplica. Este proveedor no recibe la temperatura.",
                                 en: "Temperature: not applicable. This provider does not receive the temperature.",
                                 ko: "온도: 해당 없음. 이 제공업체는 온도를 받지 않습니다.",
                                 zh: "温度：不适用。此提供商不接收温度。")
    }

    public static var sliderAccessibilityLabel: String {
        AppLanguage.current.pick(es: "Temperatura del chat", en: "Chat temperature", ko: "대화 온도", zh: "对话温度")
    }

    public static var footer: String {
        AppLanguage.current.pick(
            es: "«Recomendada del modelo» usa la temperatura y el top_p de la ficha del modelo, o 0,2 si no tiene. "
                + "«Personalizada» cambia solo la temperatura. Un modelo MLX del dispositivo se vuelve a cargar al "
                + "cambiarla; uno GGUF no. Apple Intelligence y los motores remotos reciben solo la temperatura, sin "
                + "top_p. La batería de pruebas y el servidor web usan sus propios valores.",
            en: "“Model recommended” uses the temperature and top_p from the model's card, or 0.2 if it has none. "
                + "“Custom” changes only the temperature. An on-device MLX model is reloaded when it changes; a GGUF "
                + "one is not. Apple Intelligence and remote engines receive only the temperature, without top_p. The "
                + "test battery and the web server use their own values.",
            ko: """
                ‘\(ChatTemperatureMode.recommended.title)’ 옵션은 모델 카드의 온도와 top_p를 사용하며, 값이 없으면 0.2를 사용합니다. \
                ‘\(ChatTemperatureMode.custom.title)’ 옵션은 온도만 변경합니다. 온도를 변경하면 온디바이스 MLX 모델은 다시 로드하지만 \
                GGUF 모델은 다시 로드하지 않습니다. Apple Intelligence와 원격 실행 엔진은 top_p 없이 온도만 받습니다. 테스트 모음과 웹 서버는 자체 값을 사용합니다.
                """,
            zh: """
                “\(ChatTemperatureMode.recommended.title)”使用模型卡片中的温度和top_p；如果没有，则使用0.2。\
                “\(ChatTemperatureMode.custom.title)”只更改温度。更改温度后，设备端MLX模型会重新加载，GGUF模型不会。Apple智能和远程引擎只接收温度，不接收top_p。测试套件和网页服务器使用各\
                自的值。
                """)
    }
}
