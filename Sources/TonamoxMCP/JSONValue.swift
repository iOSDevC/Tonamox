import Foundation

/// A JSON document as parsed from or written to the wire.
public enum JSONValue: Sendable, Hashable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var objectValue: [String: JSONValue]? {
        if case .object(let members) = self { return members }
        return nil
    }

    public var stringValue: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    public subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let flag = try? container.decode(Bool.self) {
            self = .bool(flag)
        } else if let integer = try? container.decode(Int64.self) {
            self = .int(integer)
        } else if let number = try? container.decode(Double.self) {
            self = .double(number)
        } else if let text = try? container.decode(String.self) {
            self = .string(text)
        } else if let elements = try? container.decode([JSONValue].self) {
            self = .array(elements)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let flag): try container.encode(flag)
        case .int(let integer): try container.encode(integer)
        case .double(let number): try container.encode(number)
        case .string(let text): try container.encode(text)
        case .array(let elements): try container.encode(elements)
        case .object(let members): try container.encode(members)
        }
    }
}

enum JSONWire {
    private static let decoder = JSONDecoder()

    // Sorted keys keep output deterministic; the encoder never emits a raw newline, which the framing relies on.
    private static let encoder: JSONEncoder = {
        let configured = JSONEncoder()
        configured.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return configured
    }()

    static func decode(_ bytes: Data) throws -> JSONValue {
        try decoder.decode(JSONValue.self, from: bytes)
    }

    static func encode(_ value: JSONValue) throws -> Data {
        try encoder.encode(value)
    }

    private static let quote = UInt8(ascii: "\"")
    private static let backslash = UInt8(ascii: "\\")
    private static let openers: Set<UInt8> = [UInt8(ascii: "["), UInt8(ascii: "{")]
    private static let closers: Set<UInt8> = [UInt8(ascii: "]"), UInt8(ascii: "}")]

    /// True when arrays and objects nest deeper than `limit`. Scans bytes only, so a hostile document is refused
    /// before Foundation's recursive parser sees it.
    static func nestingExceeds(_ bytes: Data, limit: Int) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for byte in bytes {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == backslash {
                    escaped = true
                } else if byte == quote {
                    inString = false
                }
            } else if byte == quote {
                inString = true
            } else if openers.contains(byte) {
                depth += 1
                if depth > limit { return true }
            } else if closers.contains(byte) {
                depth -= 1
            }
        }
        return false
    }
}
