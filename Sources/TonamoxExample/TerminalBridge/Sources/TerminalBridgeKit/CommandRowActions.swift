import Foundation

/// A channel a command row's send button types through.
public enum SendChannel: String, CaseIterable, Hashable, Sendable {
    /// The phone acting as a Bluetooth keyboard.
    case keyboard
    /// The Mac helper over USB.
    case helper

    /// Distinct per channel so the owner sees where the line goes before tapping.
    public var symbol: String {
        switch self {
        case .keyboard: "keyboard"
        case .helper: "cable.connector"
        }
    }

    public func accessibilityLabel(_ phase: CommandIconPhase) -> String {
        let language = AppLanguage.current
        return switch (self, phase) {
        case (.keyboard, .ready):
            language.pick(es: "Escribir con el teclado Bluetooth", en: "Type with the Bluetooth keyboard",
                          ko: "Bluetooth 키보드로 입력", zh: "用蓝牙键盘输入")
        case (.keyboard, .inFlight):
            language.pick(es: "Tecleando con el teclado Bluetooth", en: "Typing with the Bluetooth keyboard",
                          ko: "Bluetooth 키보드로 입력 중", zh: "正在用蓝牙键盘输入")
        case (.keyboard, .done):
            language.pick(es: "Escribir de nuevo con el teclado Bluetooth", en: "Type again with the Bluetooth keyboard",
                          ko: "Bluetooth 키보드로 다시 입력", zh: "用蓝牙键盘再次输入")
        case (.keyboard, .failed):
            language.pick(es: "Reintentar con el teclado Bluetooth", en: "Retry with the Bluetooth keyboard",
                          ko: "Bluetooth 키보드로 재시도", zh: "用蓝牙键盘重试")
        case (.helper, .ready):
            language.pick(es: "Escribir por USB", en: "Type over USB", ko: "USB로 입력", zh: "通过USB输入")
        case (.helper, .inFlight):
            language.pick(es: "Enviando por USB", en: "Sending over USB", ko: "USB로 보내는 중", zh: "正在通过USB发送")
        case (.helper, .done):
            language.pick(es: "Escribir de nuevo por USB", en: "Type again over USB",
                          ko: "USB로 다시 입력", zh: "通过USB再次输入")
        case (.helper, .failed):
            language.pick(es: "Reintentar por USB", en: "Retry over USB", ko: "USB로 재시도", zh: "通过USB重试")
        }
    }
}

/// What a row's icon button shows for its channel's state.
public enum CommandIconPhase: Hashable, Sendable {
    case ready
    case inFlight
    case done
    case failed

    public init(helper: CommandSendState) {
        switch helper {
        case .idle, .confirming: self = .ready
        case .sending: self = .inFlight
        case .sent: self = .done
        case .failed: self = .failed
        }
    }

    public init(keyboard: KeyboardSendState) {
        switch keyboard {
        case .idle, .confirming: self = .ready
        case .typing: self = .inFlight
        case .typed: self = .done
        case .failed: self = .failed
        }
    }

    public init(clipboard: ClipboardCopyState) {
        switch clipboard {
        case .idle, .confirming: self = .ready
        case .copied: self = .done
        case .failed: self = .failed
        }
    }
}

/// Which send buttons a row shows. Every available channel gets its own button, never a silent choice.
public struct SendChannelOffer: Hashable, Sendable {
    public let channels: [SendChannel]
    /// Set when no channel can send: `channels` is then `[.helper]`, shown disabled with this text.
    public let unavailableReason: String?

    public static var noChannelReason: String {
        AppLanguage.current.sentences([CommandWriteFlow.disconnectedReason, KeyboardReadiness.off.message ?? ""])
    }

    /// A channel busy with this line stays offered after it goes away, so its progress is never hidden.
    public static func make(
        helperConnected: Bool,
        helperInFlight: Bool,
        keyboardActive: Bool,
        keyboardInFlight: Bool
    ) -> SendChannelOffer {
        var channels: [SendChannel] = []
        if keyboardActive || keyboardInFlight { channels.append(.keyboard) }
        if helperConnected || helperInFlight { channels.append(.helper) }
        guard channels.isEmpty else { return SendChannelOffer(channels: channels, unavailableReason: nil) }
        return SendChannelOffer(channels: [.helper], unavailableReason: noChannelReason)
    }
}

/// Labels, symbols and success markers of a command row's icon cluster.
public enum CommandRowActions {
    public static let copySymbol = "doc.on.doc"
    public static var copyLabel: String { AppLanguage.current.pick(es: "Copiar para pegar", en: "Copy to Paste",
                                                                   ko: "붙여넣기용으로 복사", zh: "拷贝以便粘贴") }
    public static var copiedAnnouncement: String { AppLanguage.current.pick(es: "Copiado", en: "Copied",
                                                                            ko: "복사됨", zh: "已拷贝") }
    public static let moreSymbol = "ellipsis.circle"
    public static var moreLabel: String { AppLanguage.current.pick(es: "Más opciones", en: "More Options",
                                                                   ko: "추가 옵션", zh: "更多选项") }
    public static let successSymbol = "checkmark"

    public static func isInFlight(helper: CommandSendState) -> Bool {
        switch helper {
        case .confirming, .sending: true
        case .idle, .sent, .failed: false
        }
    }

    public static func isInFlight(keyboard: KeyboardSendState) -> Bool {
        switch keyboard {
        case .confirming, .typing: true
        case .idle, .typed, .failed: false
        }
    }

    /// Only a verified fresh write earns the checkmark: an unverified or repeated one shows its warning instead.
    public static func successID(helper: CommandSendState) -> UUID? {
        guard case .sent(let writeID, let ack, _) = helper, ack.result == .typed, ack.verified else { return nil }
        return writeID
    }

    public static func successID(keyboard: KeyboardSendState) -> UUID? {
        guard case .typed(let jobID, _, _, let unverified) = keyboard, unverified.isEmpty else { return nil }
        return jobID
    }

    /// The keyboard status (and its dialog) stays visible after the keyboard stops while the line still has a
    /// pending dialog, a typing job or a failure telling the owner to clear half-typed text.
    public static func showsKeyboardStatus(keyboardActive: Bool, keyboard: KeyboardSendState) -> Bool {
        if keyboardActive || isInFlight(keyboard: keyboard) { return true }
        if case .failed = keyboard { return true }
        return false
    }

    public static func successID(clipboard: ClipboardCopyState) -> UUID? {
        guard case .copied(let copyID, _, _) = clipboard else { return nil }
        return copyID
    }
}
