import Foundation

/// Why a line cannot be typed.
public enum CommandTextViolation: Hashable, Sendable {
    case empty
    case tooLong(bytes: Int)
    case leadingSpace
    case trailingSpace
    /// `offset` counts Unicode scalars from 0.
    case disallowedCharacter(scalar: UInt32, offset: Int)

    /// Spanish in every language: the graders, the Mac helper and the task catalogue read it.
    public var message: String {
        switch self {
        case .empty:
            "La orden está vacía."
        case .tooLong(let bytes):
            "La orden ocupa \(bytes) bytes; el máximo es \(BridgeConstants.maxTextBytes)."
        case .leadingSpace:
            "Empieza con un espacio."
        case .trailingSpace:
            "Termina con un espacio."
        case .disallowedCharacter(let scalar, let offset):
            "\(Self.characterName(scalar)) \(Self.codePoint(scalar)) en la posición \(offset + 1)"
        }
    }

    /// `message` in the app's language.
    public var displayMessage: String {
        let language = AppLanguage.current
        switch self {
        case .empty:
            return language.pick(es: message, en: "The command is empty.", ko: "명령어가 비어 있습니다.", zh: "命令为空。")
        case .tooLong(let bytes):
            let limit = BridgeConstants.maxTextBytes
            return language.pick(es: message, en: "The command takes \(bytes) bytes, over the maximum of \(limit).",
                                 ko: "명령어 크기(\(bytes)바이트)가 최대 크기(\(limit)바이트)를 초과합니다.",
                                 zh: "命令占用\(bytes)字节，超过\(limit)字节的上限。")
        case .leadingSpace:
            return language.pick(es: message, en: "It starts with a space.", ko: "공백으로 시작합니다.", zh: "以空格开头。")
        case .trailingSpace:
            return language.pick(es: message, en: "It ends with a space.", ko: "공백으로 끝납니다.", zh: "以空格结尾。")
        case .disallowedCharacter(let scalar, let offset):
            let (name, code, position) = (Self.characterCopy(scalar).text, Self.codePoint(scalar), offset + 1)
            return language.pick(es: message, en: "\(name) \(code) at position \(position)",
                                 ko: "\(position)번째 위치의 \(name)(\(code))",
                                 zh: "第\(position)个字符为\(name)（\(code)）")
        }
    }

    /// Several reasons in one sentence, without their final marks.
    static func joinedReasons(_ reasons: [String]) -> String {
        reasons.map { $0.hasSuffix(".") || $0.hasSuffix("。") ? String($0.dropLast()) : $0 }
            .joined(separator: AppLanguage.current.pick(es: "; ", en: "; ", ko: "; ", zh: "；"))
    }

    /// Spanish keeps each reason's own full stop.
    static func lineRulesReason(_ violations: [CommandTextViolation]) -> String {
        let reasons = joinedReasons(violations.map(\.displayMessage))
        let spanish = violations.map(\.message).joined(separator: "; ")
        return AppLanguage.current.pick(es: "La línea no cumple las reglas de texto: \(spanish).",
                                        en: "The line does not meet the text rules: \(reasons).",
                                        ko: "줄이 텍스트 규칙에 맞지 않음: \(reasons).", zh: "此行不符合文本规则：\(reasons)。")
    }

    static func codePoint(_ scalar: UInt32) -> String {
        let hex = String(scalar, radix: 16, uppercase: true)
        return "U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }

    static func characterName(_ value: UInt32) -> String { characterCopy(value).es }

    private static func characterCopy(_ value: UInt32) -> LocalizedCopy {
        switch value {
        case 0x0A: return LocalizedCopy(es: "Salto de línea", en: "Line break", ko: "줄바꿈", zh: "换行符")
        case 0x0D: return LocalizedCopy(es: "Retorno de carro", en: "Carriage return", ko: "캐리지 리턴", zh: "回车符")
        case 0x09: return LocalizedCopy(es: "Tabulador", en: "Tab", ko: "탭", zh: "制表符")
        case 0x1B: return LocalizedCopy(es: "Escape", en: "Escape", ko: "Esc 문자", zh: "转义字符")
        default: break
        }
        guard let scalar = Unicode.Scalar(value) else {
            return LocalizedCopy(es: "Carácter no válido", en: "Invalid character", ko: "잘못된 문자", zh: "无效字符")
        }
        switch scalar.properties.generalCategory {
        case .control:
            return LocalizedCopy(es: "Carácter de control", en: "Control character", ko: "제어 문자", zh: "控制字符")
        case .format:
            return LocalizedCopy(es: "Carácter invisible", en: "Invisible character", ko: "보이지 않는 문자", zh: "不可见字符")
        case .spaceSeparator:
            return LocalizedCopy(es: "Espacio especial", en: "Special space", ko: "특수 공백", zh: "特殊空格")
        case .lineSeparator, .paragraphSeparator:
            return LocalizedCopy(es: "Separador de línea", en: "Line separator", ko: "줄 구분 문자", zh: "行分隔符")
        default:
            return LocalizedCopy(es: "Carácter no ASCII", en: "Non-ASCII character", ko: "ASCII가 아닌 문자", zh: "非ASCII字符")
        }
    }
}

/// v1 text policy, enforced on both sides: one line of printable ASCII (0x20-0x7E),
/// 1...512 bytes, no leading or trailing space. It only validates, never rewrites.
public enum CommandTextPolicy {
    public static let maxBytes = BridgeConstants.maxTextBytes
    /// Enough to explain the problem without flooding the UI on a large paste.
    public static let maxReportedCharacters = 16

    public static func validate(_ text: String) -> [CommandTextViolation] {
        guard !text.isEmpty else { return [.empty] }
        var violations: [CommandTextViolation] = []
        var reported = 0
        for (offset, scalar) in text.unicodeScalars.enumerated() where !isAllowed(scalar.value) {
            if reported < maxReportedCharacters {
                violations.append(characterViolation(scalar.value, offset: offset))
            }
            reported += 1
        }
        if text.unicodeScalars.first == " " { violations.append(.leadingSpace) }
        if text.unicodeScalars.last == " " { violations.append(.trailingSpace) }
        let byteCount = text.utf8.count
        if byteCount > maxBytes { violations.append(.tooLong(bytes: byteCount)) }
        return violations
    }

    public static func isValid(_ text: String) -> Bool {
        validate(text).isEmpty
    }

    /// Byte-level check that does not go through String; the helper runs it right before stuffing.
    public static func isValid<Bytes: BidirectionalCollection>(bytes: Bytes) -> Bool where Bytes.Element == UInt8 {
        guard !bytes.isEmpty, bytes.count <= maxBytes else { return false }
        guard bytes.first != 0x20, bytes.last != 0x20 else { return false }
        return bytes.allSatisfy { (0x20...0x7E).contains($0) }
    }

    static func isAllowed(_ value: UInt32) -> Bool {
        (0x20...0x7E).contains(value)
    }

    private static func characterViolation(_ value: UInt32, offset: Int) -> CommandTextViolation {
        .disallowedCharacter(scalar: value, offset: offset)
    }
}
