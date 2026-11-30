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
        case .recommended: "Recomendada del modelo"
        case .custom: "Personalizada"
        }
    }
}

/// What an engine does with the sampling values.
public enum ChatSamplingEngine: Equatable, Sendable {
    /// A model on this device: temperature and top_p, both fixed when the model loads.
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

/// Copy for the chat's temperature setting in «Configuración».
public enum ChatSamplingText {
    public static let pickerTitle = "Temperatura"

    private static let decimal: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    /// «1,0», «0,95».
    public static func number(_ value: Double) -> String {
        decimal.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// The effective values for the selected model: «Recomendada: 1,0 · top_p 0,95», «Sin recomendación: 0,2».
    public static func summary(_ sampling: ChatSampling) -> String {
        guard let temperature = sampling.temperature else { return notApplicable }
        let lead = switch sampling.origin {
        case .recommended: "Recomendada: "
        case .fallback: "Sin recomendación: "
        case .custom, .notApplicable: "Personalizada: "
        }
        var text = lead + number(temperature)
        if let topP = sampling.topP { text += " · top_p " + number(topP) }
        if sampling.topPDropped { text += " · top_p no se envía a este motor" }
        return text
    }

    public static let notApplicable = "Temperatura: no aplica. Este proveedor no recibe la temperatura."

    public static let sliderAccessibilityLabel = "Temperatura del chat"

    public static let footer = "«Recomendada del modelo» usa la temperatura y el top_p de la ficha del modelo, o 0,2 "
        + "si no tiene. «Personalizada» cambia solo la temperatura. Un modelo del dispositivo se vuelve a cargar al "
        + "cambiarla. Apple Intelligence y los motores remotos reciben solo la temperatura, sin top_p. La batería de "
        + "pruebas y el servidor web usan sus propios valores."
}
