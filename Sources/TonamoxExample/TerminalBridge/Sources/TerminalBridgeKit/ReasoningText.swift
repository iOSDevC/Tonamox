import Foundation

/// Text for the collapsible reasoning block above a reply, in ``AppLanguage/current``.
public enum ReasoningText {
    /// Header while the model is still reasoning.
    public static var live: String { AppLanguage.current.pick(es: "Pensando…", en: "Thinking…",
                                                              ko: "생각 중…", zh: "正在思考…") }

    /// Shown instead of an answer when the token limit ended the turn inside the reasoning.
    public static var unfinishedNote: String {
        AppLanguage.current.pick(
            es: "El modelo no terminó de razonar dentro del límite de tokens, así que no hay respuesta.",
            en: "The model did not finish reasoning within the token limit, so there is no answer.",
            ko: "모델이 토큰 한도 안에서 추론을 끝내지 못해 답변이 없습니다.",
            zh: "模型未能在token上限内完成推理，因此没有回答。")
    }

    /// Header when a stop or an error ended the turn while the model was still reasoning.
    public static var interrupted: String {
        AppLanguage.current.pick(es: "Razonamiento interrumpido", en: "Reasoning interrupted",
                                 ko: "추론 중단됨", zh: "推理已中断")
    }

    public static var expandHint: String {
        AppLanguage.current.pick(es: "Muestra el razonamiento del modelo.", en: "Shows the model's reasoning.",
                                 ko: "모델의 추론을 표시합니다.", zh: "显示模型的推理过程。")
    }
    public static var collapseHint: String {
        AppLanguage.current.pick(es: "Oculta el razonamiento del modelo.", en: "Hides the model's reasoning.",
                                 ko: "모델의 추론을 가립니다.", zh: "隐藏模型的推理过程。")
    }
    public static var expandedValue: String { AppLanguage.current.pick(es: "Desplegado", en: "Expanded",
                                                                       ko: "펼쳐짐", zh: "已展开") }
    public static var collapsedValue: String { AppLanguage.current.pick(es: "Plegado", en: "Collapsed",
                                                                        ko: "접힘", zh: "已折叠") }

    /// Header once the reasoning ended: whole seconds, rounded, with the right plural; under one second, no number.
    public static func header(thoughtFor duration: Duration) -> String {
        let parts = duration.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        guard seconds >= 1 else { return AppLanguage.current.pick(es: "Pensó un momento", en: "Thought briefly",
                                                                  ko: "잠시 생각함", zh: "思考了片刻") }
        let whole = Int(seconds.rounded())
        return switch (AppLanguage.current, whole == 1) {
        case (.es, true): "Pensó durante 1 segundo"
        case (.es, false): "Pensó durante \(whole) segundos"
        case (.en, true): "Thought for 1 second"
        case (.en, false): "Thought for \(whole) seconds"
        case (.ko, _): "\(whole)초 동안 생각함"
        case (.zhHans, _): "思考了\(whole)秒"
        }
    }

    /// Header when the reasoning budget closed the block for the model, as ``header(thoughtFor:)`` otherwise.
    public static func header(cutAfter duration: Duration) -> String {
        let parts = duration.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        guard seconds >= 1 else {
            return AppLanguage.current.pick(es: "Razonamiento recortado", en: "Reasoning cut short",
                                            ko: "추론이 도중에 잘림", zh: "推理被截断")
        }
        let whole = Int(seconds.rounded())
        return switch (AppLanguage.current, whole == 1) {
        case (.es, true): "Razonamiento recortado tras 1 segundo"
        case (.es, false): "Razonamiento recortado tras \(whole) segundos"
        case (.en, true): "Reasoning cut short after 1 second"
        case (.en, false): "Reasoning cut short after \(whole) seconds"
        case (.ko, _): "\(whole)초 후 추론이 잘림"
        case (.zhHans, _): "推理在\(whole)秒后被截断"
        }
    }

    /// The reasoning as the block shows it: without the blank lines models put around it.
    public static func shown(_ reasoning: String) -> String {
        reasoning.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
