import Foundation
import LocalLLMClientCore

// MARK: - ToolParameterTypes

/// The JSON type each tool declares for its parameters.
struct ToolParameterTypes: Sendable {
    private var declared: [String: [String: String]] = [:]

    init(_ tools: [AnyLLMTool] = []) {
        for tool in tools {
            let properties = tool.argumentsSchema["properties"] as? [String: any Sendable] ?? [:]
            declared[tool.name] = properties.compactMapValues { ($0 as? [String: any Sendable])?["type"] as? String }
        }
    }

    /// `text` as the parameter's declared type. Templates write strings bare, so only the schema tells the string `42`
    /// from the number. A value that is not JSON goes on as a string, and the tool's decoding reports it to the model.
    func value(of text: String, for parameter: String, of tool: String) -> JSONValue {
        guard declared[tool]?[parameter] != "string" else { return .string(text) }
        return JSONValue.parse(text) ?? Self.pythonLiterals[text] ?? .string(text)
    }

    /// Qwen3-Coder's and Qwen3.5's templates write these three with Python's `string` filter.
    private static let pythonLiterals: [String: JSONValue] = ["True": .bool(true), "False": .bool(false), "None": .null]
}

// MARK: - FunctionTagCall

/// The body of a `<tool_call>` block as Qwen3-Coder, Qwen3.5 and Qwen4 write it: `<function=name>`, one
/// `<parameter=key>` element per argument with the value on lines of its own, `</function>`.
enum FunctionTagCall {
    private static let open = "<function="
    private static let close = "</function>"
    private static let parameterOpen = "<parameter="
    private static let parameterClose = "</parameter>"

    /// `nil` unless `body` is exactly one complete element: a call cut short must not run with half its arguments.
    static func parse(_ body: String, types: ToolParameterTypes) -> LLMToolCall? {
        let element = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard element.hasPrefix(open), element.hasSuffix(close), !runsIntoNextBlock(element) else { return nil }
        guard let (name, content) = tagged(element.dropLast(close.count), by: open) else { return nil }
        var arguments: [String: JSONValue] = [:]
        var rest = trimmingStart(content)
        while !rest.isEmpty {
            guard let (key, tail) = tagged(rest, by: parameterOpen), arguments[key] == nil,
                  let end = parameterEnd(in: tail) else { return nil }
            arguments[key] = types.value(of: value(tail[..<end.lowerBound]), for: key, of: name)
            rest = trimmingStart(tail[end.upperBound...])
        }
        return LLMToolCall(id: UUID().uuidString, name: name, arguments: JSONValue.object(arguments).serialized)
    }

    /// Whether `text` starts like a call, or could once more of it arrives.
    static func mayStart(_ text: String) -> Bool {
        let start = trimmingStart(text[...]).prefix(open.count)
        return start == open || open.hasPrefix(start)
    }

    /// Whether a block closes in `element` and another opens after it: a call that lost its own closing tags would
    /// otherwise take the next call as its argument's text.
    private static func runsIntoNextBlock(_ element: String) -> Bool {
        var depth = 0
        var from = element.startIndex
        while let close = element.range(of: ToolCallTagParser.closeTag, range: from..<element.endIndex) {
            depth += element[from..<close.lowerBound].ranges(of: ToolCallTagParser.openTag).count - 1
            from = close.upperBound
            if depth < 0 { return element[from...].contains(ToolCallTagParser.openTag) }
        }
        return false
    }

    /// The name in the tag `text` starts with, and what follows the tag.
    private static func tagged(_ text: Substring, by tag: String) -> (name: String, rest: Substring)? {
        guard text.hasPrefix(tag), let end = text.firstIndex(of: ">") else { return nil }
        let name = text[..<end].dropFirst(tag.count).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains(where: { $0.isWhitespace || $0 == "<" }) else { return nil }
        return (name, text[text.index(after: end)...])
    }

    /// The first closing tag that another parameter or the end follows; a value may hold the tag itself.
    private static func parameterEnd(in text: Substring) -> Range<Substring.Index>? {
        var from = text.startIndex
        while let found = text.range(of: parameterClose, options: .literal, range: from..<text.endIndex) {
            let next = trimmingStart(text[found.upperBound...])
            if next.isEmpty || next.hasPrefix(parameterOpen) { return found }
            from = found.upperBound
        }
        return nil
    }

    /// Without the one newline the template puts on each side; by scalar, since `\r\n` is a single `Character`.
    private static func value(_ text: Substring) -> String {
        var scalars = text.unicodeScalars
        if scalars.first == "\n" { scalars.removeFirst() }
        if scalars.last == "\n" { scalars.removeLast() }
        return String(Substring(scalars))
    }

    private static func trimmingStart(_ text: Substring) -> Substring { text.drop(while: \.isWhitespace) }
}
