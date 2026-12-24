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
        case (.terminal, .ko): "터미널 사용"
        case (.logic, .ko): "논리"
        case (.terminal, .zhHans): "使用终端"
        case (.logic, .zhHans): "逻辑"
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
                + " always without it, whatever the chat setting.",
            ko: "\(terminal) 테스트는 항상 터미널 컨텍스트와 함께 실행되고, \(logic) 테스트는 항상 터미널 컨텍스트 없이 실행됩니다. 대화 설정과는 관계가 없습니다.",
            zh: "\(terminal)始终在有终端上下文的情况下运行，\(logic)始终在没有终端上下文的情况下运行，与对话设置无关。")
    }
}
