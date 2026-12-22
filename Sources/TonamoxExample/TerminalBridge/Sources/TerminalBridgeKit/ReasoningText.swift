import Foundation

/// Text for the collapsible reasoning block above a reply, in ``AppLanguage/current``.
public enum ReasoningText {
    /// Header while the model is still reasoning.
    public static var live: String { AppLanguage.current.pick(es: "Pensando…", en: "Thinking…") }

    /// Shown instead of an answer when the token limit ended the turn inside the reasoning.
    public static var unfinishedNote: String {
        AppLanguage.current.pick(
            es: "El modelo no terminó de razonar dentro del límite de tokens, así que no hay respuesta.",
            en: "The model did not finish reasoning within the token limit, so there is no answer.")
    }

    /// Header when a stop or an error ended the turn while the model was still reasoning.
    public static var interrupted: String {
        AppLanguage.current.pick(es: "Razonamiento interrumpido", en: "Reasoning interrupted")
    }

    public static var expandHint: String {
        AppLanguage.current.pick(es: "Muestra el razonamiento del modelo.", en: "Shows the model's reasoning.")
    }
    public static var collapseHint: String {
        AppLanguage.current.pick(es: "Oculta el razonamiento del modelo.", en: "Hides the model's reasoning.")
    }
    public static var expandedValue: String { AppLanguage.current.pick(es: "Desplegado", en: "Expanded") }
    public static var collapsedValue: String { AppLanguage.current.pick(es: "Plegado", en: "Collapsed") }

    /// Header once the reasoning ended: whole seconds, rounded, with the right plural; under one second, no number.
    public static func header(thoughtFor duration: Duration) -> String {
        let parts = duration.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        guard seconds >= 1 else { return AppLanguage.current.pick(es: "Pensó un momento", en: "Thought briefly") }
        let whole = Int(seconds.rounded())
        return switch (AppLanguage.current, whole == 1) {
        case (.es, true): "Pensó durante 1 segundo"
        case (.es, false): "Pensó durante \(whole) segundos"
        case (.en, true): "Thought for 1 second"
        case (.en, false): "Thought for \(whole) seconds"
        }
    }

    /// Header when the reasoning budget closed the block for the model, as ``header(thoughtFor:)`` otherwise.
    public static func header(cutAfter duration: Duration) -> String {
        let parts = duration.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        guard seconds >= 1 else {
            return AppLanguage.current.pick(es: "Razonamiento recortado", en: "Reasoning cut short")
        }
        let whole = Int(seconds.rounded())
        return switch (AppLanguage.current, whole == 1) {
        case (.es, true): "Razonamiento recortado tras 1 segundo"
        case (.es, false): "Razonamiento recortado tras \(whole) segundos"
        case (.en, true): "Reasoning cut short after 1 second"
        case (.en, false): "Reasoning cut short after \(whole) seconds"
        }
    }

    /// The reasoning as the block shows it: without the blank lines models put around it.
    public static func shown(_ reasoning: String) -> String {
        reasoning.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
