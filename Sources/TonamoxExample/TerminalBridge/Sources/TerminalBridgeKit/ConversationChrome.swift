import Foundation

/// The two ways to start a conversation, offered by the top-right menu in this order.
public enum NewConversationChoice: CaseIterable, Hashable, Sendable {
    case standard
    case temporary

    /// Identifier of the top-right menu button; its items append `.new` or `.temporary`.
    public static let menuIdentifier = "terminal.newConversationMenu"

    /// VoiceOver hint for the menu: why its items are dimmed. A visible reason row truncated in the menu.
    public static func menuAccessibilityHint(canSwitch: Bool) -> String {
        canSwitch ? "" : TerminalHistoryText.switchBlocked
    }

    public var title: String {
        switch self {
        case .standard: TerminalHistoryText.newConversation
        case .temporary: TerminalHistoryText.temporaryConversation
        }
    }

    public var symbol: String {
        switch self {
        case .standard: TerminalHistoryText.newConversationSymbol
        case .temporary: TerminalHistoryText.temporarySymbol
        }
    }

    public var isTemporary: Bool {
        self == .temporary
    }

    public var menuItemIdentifier: String {
        Self.menuIdentifier + "." + suffix
    }

    private var suffix: String {
        switch self {
        case .standard: "new"
        case .temporary: "temporary"
        }
    }
}

/// A status dot: green while something works, orange when it needs the user.
public enum StatusDot: Hashable, Sendable {
    case active
    case problem
}

/// The status the drawer button and the drawer's «Teclado Bluetooth» row show for the web server and the keyboard.
public enum DrawerStatus {
    /// Spoken for a keyboard that is on and ready.
    public static var keyboardReadyValue: String {
        AppLanguage.current.pick(es: "listo", en: "ready", ko: "준비됨", zh: "已就绪")
    }

    /// A keyboard problem shows on the drawer button, so it stays visible from the chat. Typing (`.busy`) is
    /// normal work, not a problem.
    public static func keyboardNeedsAttention(_ keyboard: KeyboardReadiness) -> Bool {
        switch keyboard {
        case .ready, .off, .busy: false
        case .bluetoothUnavailable, .waitingForHost, .multipleHosts, .capsLockOn: true
        }
    }

    /// Nil hides the dot; a problem of either wins over a running web server.
    public static func drawerButtonDot(webServer: WebServerStatus, keyboard: KeyboardReadiness) -> StatusDot? {
        if webServer.isProblem || keyboardNeedsAttention(keyboard) { return .problem }
        return webServer.isActive ? .active : nil
    }

    public static func drawerButtonAccessibilityValue(webServer: WebServerStatus,
                                                      keyboard: KeyboardReadiness) -> String {
        let language = AppLanguage.current
        let colon = language.pick(es: ": ", en: ": ", ko: ": ", zh: "：")
        var parts: [String] = []
        if webServer.isActive || webServer.isProblem {
            parts.append(SettingsMenuEntry.webServer.title + colon + webServer.title)
        }
        if keyboardNeedsAttention(keyboard), let message = keyboard.message {
            parts.append(SettingsMenuEntry.keyboard.title + colon + message)
        }
        return parts.joined(separator: language.pick(es: "; ", en: "; ", ko: "; ", zh: "；"))
    }

    /// Only while the keyboard is on: green when ready, orange otherwise, typing included.
    public static func keyboardRowDot(_ keyboard: KeyboardReadiness) -> StatusDot? {
        switch keyboard {
        case .off: nil
        case .ready: .active
        default: .problem
        }
    }

    /// The line under «Teclado Bluetooth»: why the keyboard cannot type now; nil when off or ready.
    public static func keyboardRowCaption(_ keyboard: KeyboardReadiness) -> String? {
        keyboard == .off ? nil : keyboard.message
    }

    public static func keyboardRowAccessibilityValue(_ keyboard: KeyboardReadiness) -> String {
        guard keyboard != .off else { return "" }
        return keyboard.message ?? keyboardReadyValue
    }
}
