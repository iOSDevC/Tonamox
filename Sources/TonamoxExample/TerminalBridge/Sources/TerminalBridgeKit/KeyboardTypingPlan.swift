import Foundation

/// Keystrokes to input reports, pressed as a person types: modifier first, released before the next key.
public enum HIDReportSequencer {
    /// Unmodified: [key], [released]. Modified: [mod], [mod+key], [mod], [released].
    public static func reports(for keystroke: HIDKeystroke) -> [HIDKeyboardReport] {
        let modifiers = keystroke.modifiers.rawValue
        let usage = keystroke.usage.rawValue
        guard modifiers != 0 else {
            return [report(0, usage), .released]
        }
        return [report(modifiers, 0), report(modifiers, usage), report(modifiers, 0), .released]
    }

    public static func reports(for keystrokes: [HIDKeystroke]) -> [HIDKeyboardReport] {
        keystrokes.flatMap { reports(for: $0) }
    }

    private static func report(_ modifiers: UInt8, _ usage: UInt8) -> HIDKeyboardReport {
        HIDKeyboardReport(modifierByte: modifiers, keyUsage: usage)
    }
}

/// Why a command was not typed. Every case is decided before the first report is sent.
public enum KeyboardTypingRefusal: Error, Hashable, Sendable {
    case policy([CommandTextViolation])
    case unacknowledgedWarnings([RiskyRule])
    /// The line's web mark or network/install class was not confirmed in a dialog.
    case unconfirmedCaution
    case unmappable([UnmappableCharacter], layoutTitle: String)
    /// The layout differs from the one the confirmation dialog showed.
    case layoutChanged
    /// Unreachable while the tables pass their tests.
    case unsafeReport

    /// Spanish in every language, except the reason of `unconfirmedCaution`, and always ends with "No se ha enviado
    /// nada."; the screen shows ``displayMessage``.
    public var message: String {
        let reason: String
        switch self {
        case .policy(let violations):
            reason = "No se puede teclear: " + Self.list(violations.map(\.message)) + "."
        case .unacknowledgedWarnings(let rules):
            reason = "Faltan por confirmar los avisos: " + rules.map(\.titleCopy.es).joined(separator: ", ") + "."
        case .unconfirmedCaution:
            reason = LineCautionText.unconfirmed
        case .unmappable(let characters, let layoutTitle):
            reason = "La distribución «\(layoutTitle)» no puede escribir: "
                + Self.list(characters.map(\.message)) + "."
        case .layoutChanged:
            reason = "La distribución cambió después de confirmar."
        case .unsafeReport:
            reason = "Se generó una pulsación no permitida."
        }
        return reason + " " + Self.nothingSent
    }

    /// `message` in the app's language.
    public var displayMessage: String {
        let language = AppLanguage.current
        let reason: String
        switch self {
        case .policy(let violations):
            let reasons = CommandTextViolation.joinedReasons(violations.map(\.displayMessage))
            reason = language.pick(es: "No se puede teclear: \(reasons).", en: "It cannot be typed: \(reasons).",
                                   ko: "입력할 수 없음: \(reasons).", zh: "无法输入：\(reasons)。")
        case .unacknowledgedWarnings(let rules):
            let titles = RiskyRule.joinedTitles(rules)
            reason = language.pick(es: "Faltan por confirmar los avisos: \(titles).",
                                   en: "Warnings still to confirm: \(titles).",
                                   ko: "아직 확인하지 않은 경고: \(titles).", zh: "尚未确认的警告：\(titles)。")
        case .unconfirmedCaution:
            reason = LineCautionText.unconfirmed
        case .unmappable(let characters, let layoutTitle):
            let reasons = CommandTextViolation.joinedReasons(characters.map(\.displayMessage))
            reason = language.pick(es: "La distribución «\(layoutTitle)» no puede escribir: \(reasons).",
                                   en: "The “\(layoutTitle)” layout cannot type: \(reasons).",
                                   ko: "‘\(layoutTitle)’ 키보드 레이아웃으로 입력할 수 없음: \(reasons).",
                                   zh: "“\(layoutTitle)”键盘布局无法输入：\(reasons)。")
        case .layoutChanged:
            reason = language.pick(es: "La distribución cambió después de confirmar.",
                                   en: "The layout changed after you confirmed.",
                                   ko: "확인한 뒤 키보드 레이아웃이 변경되었습니다.", zh: "确认后，键盘布局发生了更改。")
        case .unsafeReport:
            reason = language.pick(es: "Se generó una pulsación no permitida.",
                                   en: "A key press that is not allowed was generated.",
                                   ko: "허용되지 않는 키 입력이 생성되었습니다.", zh: "生成了不允许的按键。")
        }
        return language.sentences([reason, Self.nothingSentNote])
    }

    static let nothingSent = "No se ha enviado nada."

    static var nothingSentNote: String {
        AppLanguage.current.pick(es: nothingSent, en: "Nothing was sent.", ko: "아무것도 보내지 않았습니다.",
                                 zh: "未发送任何内容。")
    }

    private static func list(_ messages: [String]) -> String {
        messages.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }.joined(separator: "; ")
    }
}

/// Every report for one command, built only after every safeguard passed.
public struct KeyboardTypingPlan: Hashable, Sendable {
    public let text: String
    public let layoutID: HostKeyboardLayoutID
    public let keystrokeCount: Int
    /// Starts and ends with `.released`.
    public let reports: [HIDKeyboardReport]
    /// The layout's set, for the peripheral's last check before `updateValue`.
    public let permittedModifiers: HIDModifierSet
    public let unverifiedCharacters: [Character]
    /// A macOS plan with at least one Option chord (Terminal "Option as Meta" turns these into ESC + key).
    public let usesOptionChords: Bool

    /// Policy, unacknowledged risky rules, an unconfirmed `caution`, encoder, sequencer, then the per-layout
    /// allow-list on every report. `caution` is the outgoing line's; `confirmedCaution` the one its dialog showed.
    public static func make(
        text: String,
        layout: HostKeyboardLayout,
        acknowledged: [String],
        caution: LineCaution,
        confirmedCaution: LineCaution?
    ) -> Result<KeyboardTypingPlan, KeyboardTypingRefusal> {
        let violations = CommandTextPolicy.validate(text)
        guard violations.isEmpty else { return .failure(.policy(violations)) }
        let pending = RiskyCommandRules.unacknowledged(in: text, acknowledged: acknowledged)
        guard pending.isEmpty else { return .failure(.unacknowledgedWarnings(pending)) }
        guard caution.isSatisfied(by: confirmedCaution) else { return .failure(.unconfirmedCaution) }
        let keystrokes: [HIDKeystroke]
        switch HIDTextEncoder.encode(text, layout: layout) {
        case .success(let encoded):
            keystrokes = encoded
        case .failure(.policy(let encoderViolations)):
            return .failure(.policy(encoderViolations))
        case .failure(.unmappable(let characters)):
            return .failure(.unmappable(characters, layoutTitle: layout.title))
        }
        let reports = [HIDKeyboardReport.released] + HIDReportSequencer.reports(for: keystrokes) + [.released]
        guard reports.allSatisfy({ $0.isPermitted(within: layout.permittedModifiers) }) else {
            return .failure(.unsafeReport)
        }
        let usesOption = layout.host == .macOS && keystrokes.contains { $0.modifiers.contains(.leftAlt) }
        return .success(KeyboardTypingPlan(
            text: text,
            layoutID: layout.id,
            keystrokeCount: keystrokes.count,
            reports: reports,
            permittedModifiers: layout.permittedModifiers,
            unverifiedCharacters: layout.verification.unverifiedCharacters(in: text),
            usesOptionChords: usesOption
        ))
    }
}
