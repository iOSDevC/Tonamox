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

    /// An option gives the next load more than ``effectiveTokens``.
    public var hasLargerOption: Bool {
        options.contains { ($0.chosenTokens ?? 0) > effectiveTokens }
    }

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

/// Copy for the «Contexto» picker.
public enum ContextWindowText {
    public static var title: String { AppLanguage.current.pick(es: "Contexto", en: "Context", ko: "컨텍스트", zh: "上下文") }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Cuántos tokens caben entre el mensaje, el razonamiento y la respuesta. Automático lo "
                + "calcula con la memoria libre al cargar el modelo. Se aplica la próxima vez que se cargue el modelo.",
            en: "How many tokens fit across the message, the reasoning and the reply. Automatic works it out from the "
                + "memory free when the model loads. Applies the next time the model loads.",
            ko: "메시지, 추론, 답변을 합쳐 들어갈 수 있는 토큰 수입니다. ‘자동’은 모델을 로드할 때의 여유 메모리를 기준으로 계산합니다. 다음에 모델을 로드할 때 적용됩니다.",
            zh: "消息、推理和回答合计可容纳的token数量。“自动”会根据加载模型时的可用内存计算。下次加载模型时生效。")
    }

    public static func optionTitle(_ setting: ContextWindowSetting, automatic: Int) -> String {
        let language = AppLanguage.current
        return switch setting {
        case .automatic:
            language.pick(es: "Automático (\(automatic) tokens)", en: "Automatic (\(automatic) tokens)",
                          ko: "자동(\(automatic)토큰)", zh: "自动（\(automatic)个token）")
        case .tokens(let tokens): language.pick(es: "\(tokens) tokens", en: "\(tokens) tokens",
                                                ko: "\(tokens)토큰", zh: "\(tokens)个token")
        }
    }

    /// `nil` when the difference rounds to nothing.
    public static func memoryNote(deltaMegabytes: Int) -> String? {
        if deltaMegabytes > 0 {
            return AppLanguage.current.pick(
                es: "Usa ~\(deltaMegabytes) MB más de memoria; con poca memoria iOS puede cerrar la app.",
                en: "Uses ~\(deltaMegabytes) MB more memory; when memory is low, iOS may close the app.",
                ko: "메모리를 약 \(deltaMegabytes) MB 더 사용합니다. 메모리가 부족하면 iOS에서 앱을 종료할 수 있습니다.",
                zh: "多占用约\(deltaMegabytes) MB内存；内存不足时，iOS可能会关闭App。")
        }
        if deltaMegabytes < 0 {
            return AppLanguage.current.pick(es: "Usa ~\(-deltaMegabytes) MB menos de memoria.",
                                            en: "Uses ~\(-deltaMegabytes) MB less memory.",
                                            ko: "메모리를 약 \(-deltaMegabytes) MB 덜 사용합니다.",
                                            zh: "少占用约\(-deltaMegabytes) MB内存。")
        }
        return nil
    }

    public static func aboveRecommendation(automatic: Int) -> String {
        AppLanguage.current.pick(es: "Por encima de lo recomendado para este iPhone (\(automatic) tokens).",
                                 en: "Above what is recommended for this iPhone (\(automatic) tokens).",
                                 ko: "이 iPhone의 권장값(\(automatic)토큰)보다 높습니다.", zh: "高于此iPhone的推荐值（\(automatic)个token）。")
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
