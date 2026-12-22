import Foundation

/// A local GGUF's context window: Tonamox's own sizing for the memory free at load, or a fixed tier.
public enum ContextWindowSetting: Hashable, Sendable {
    case automatic
    case tokens(Int)

    /// The fixed windows offered, smallest first.
    public static let tiers = [2048, 4096, 8192]

    /// Automático, then every tier within `ceiling` (the platform's and the model's own maximum).
    public static func options(ceiling: Int) -> [ContextWindowSetting] {
        [.automatic] + tiers.filter { $0 <= ceiling }.map(ContextWindowSetting.tokens)
    }

    /// `stored` when it is still one of ``options(ceiling:)``, else Automático.
    public static func resolved(_ stored: ContextWindowSetting?, ceiling: Int) -> ContextWindowSetting {
        guard let stored, options(ceiling: ceiling).contains(stored) else { return .automatic }
        return stored
    }

    /// The window to load with; `nil` lets the backend size it.
    public var chosenTokens: Int? {
        if case .tokens(let tokens) = self { return tokens }
        return nil
    }

    /// `"auto"` or the token count.
    public var rawValue: String {
        chosenTokens.map(String.init) ?? Self.automaticRaw
    }

    /// Only Automático and the listed tiers decode.
    public init?(rawValue: String) {
        if rawValue == Self.automaticRaw {
            self = .automatic
        } else if let tokens = Int(rawValue), Self.tiers.contains(tokens) {
            self = .tokens(tokens)
        } else {
            return nil
        }
    }

    private static let automaticRaw = "auto"
}

/// What the «Contexto» picker shows for one model.
public struct ContextWindowSummary: Equatable, Sendable {
    public let options: [ContextWindowSetting]
    public let selected: ContextWindowSetting
    /// The window the next load uses.
    public let effectiveTokens: Int
    /// The KV cache difference against Automático; `nil` on Automático or without a KV estimate.
    public let memoryNote: String?
    /// Set when the chosen window is larger than Automático's.
    public let warning: String?

    /// `kvMegabytes` estimates the KV cache at a window, `nil` without KV metadata. `automatic` is what the backend
    /// would pick now; `ceiling` the largest window the model and the platform accept.
    public init(stored: ContextWindowSetting?, automatic: Int, ceiling: Int, kvMegabytes: (Int) -> Int?) {
        options = ContextWindowSetting.options(ceiling: ceiling)
        selected = ContextWindowSetting.resolved(stored, ceiling: ceiling)
        effectiveTokens = selected.chosenTokens ?? automatic
        if selected == .automatic {
            memoryNote = nil
            warning = nil
        } else {
            let delta = kvMegabytes(effectiveTokens).flatMap { chosen in kvMegabytes(automatic).map { chosen - $0 } }
            memoryNote = delta.flatMap(ContextWindowText.memoryNote(deltaMegabytes:))
            warning = effectiveTokens > automatic ? ContextWindowText.aboveRecommendation(automatic: automatic) : nil
        }
    }
}

/// Spanish copy for the «Contexto» picker.
public enum ContextWindowText {
    public static let title = "Contexto"
    public static let footer = "Cuántos tokens caben entre el mensaje, el razonamiento y la respuesta. Automático "
        + "lo calcula con la memoria libre al cargar el modelo. Se aplica la próxima vez que se cargue el modelo."

    public static func optionTitle(_ setting: ContextWindowSetting, automatic: Int) -> String {
        switch setting {
        case .automatic: "Automático (\(automatic) tokens)"
        case .tokens(let tokens): "\(tokens) tokens"
        }
    }

    /// `nil` when the difference rounds to nothing.
    public static func memoryNote(deltaMegabytes: Int) -> String? {
        if deltaMegabytes > 0 {
            return "Usa ~\(deltaMegabytes) MB más de memoria; con poca memoria iOS puede cerrar la app."
        }
        if deltaMegabytes < 0 {
            return "Usa ~\(-deltaMegabytes) MB menos de memoria."
        }
        return nil
    }

    public static func aboveRecommendation(automatic: Int) -> String {
        "Por encima de lo recomendado para este iPhone (\(automatic) tokens)."
    }
}

/// The chosen window per local model, keyed by the model's id (`local__<file>`), which survives the app's container
/// moving between installs.
public struct ContextWindowPreferences {
    public static let defaultsKey = "terminal.contextWindow.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func setting(for modelID: String) -> ContextWindowSetting? {
        stored()[modelID].flatMap(ContextWindowSetting.init(rawValue:))
    }

    /// Automático removes the entry.
    public func set(_ setting: ContextWindowSetting, for modelID: String) {
        var values = stored()
        values[modelID] = setting == .automatic ? nil : setting.rawValue
        defaults.set(values, forKey: Self.defaultsKey)
    }

    private func stored() -> [String: String] {
        defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }
}
