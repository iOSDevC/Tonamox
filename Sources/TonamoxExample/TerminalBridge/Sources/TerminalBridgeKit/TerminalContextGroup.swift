import Foundation

/// Whether a battery probe or a Test Mode question runs with the terminal context. Fixed per test, never the chat's
/// «Contexto de terminal» setting: a terminal test graded without the context fails for the wrong reason.
public enum TerminalContextGroup: String, CaseIterable, Hashable, Sendable {
    case terminal
    case logic

    public var title: String {
        switch (self, AppLanguage.current) {
        case (.terminal, .es): "Uso de la terminal"
        case (.terminal, .en): "Terminal Use"
        case (.logic, .es): "Lógica"
        case (.logic, .en): "Logic"
        }
    }

    public var usesTerminalContext: Bool { self == .terminal }

    public var systemPrompt: String { TerminalSystemPrompt.prompt(terminalContext: usesTerminalContext) }

    public static var footer: String {
        let language = AppLanguage.current
        let terminal = language.quoted(TerminalContextGroup.terminal.title)
        let logic = language.quoted(TerminalContextGroup.logic.title)
        return language.pick(
            es: terminal + " se ejecuta siempre con el contexto de terminal y " + logic
                + " siempre sin él, sea cual sea el ajuste del chat.",
            en: terminal + " always runs with the terminal context and " + logic
                + " always without it, whatever the chat setting.")
    }
}
