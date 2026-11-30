import Foundation

/// Whether a battery probe or a Test Mode question runs with the terminal context. Fixed per test, never the chat's
/// «Contexto de terminal» setting: a terminal test graded without the context fails for the wrong reason.
public enum TerminalContextGroup: String, CaseIterable, Hashable, Sendable {
    case terminal
    case logic

    public var title: String {
        switch self {
        case .terminal: "Uso de la terminal"
        case .logic: "Lógica"
        }
    }

    public var usesTerminalContext: Bool { self == .terminal }

    public var systemPrompt: String { TerminalSystemPrompt.prompt(terminalContext: usesTerminalContext) }

    public static let footer = "«Uso de la terminal» se ejecuta siempre con el contexto de terminal y «Lógica» "
        + "siempre sin él, sea cual sea el ajuste del chat."
}
