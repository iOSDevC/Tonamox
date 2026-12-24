import Foundation
import LocalLLMClientCore

// MARK: - ToolCallTagParser

/// Splits a streamed reply into the text a reader sees and the calls written as
/// `<tool_call>{"name": …, "arguments": {…}}</tool_call>`: the format of Qwen2.5, Qwen3 and Hermes templates and of
/// the tool instructions sent to templates without tool support. A block may hold a ``FunctionTagCall`` instead
/// (Qwen4).
///
/// Every call is kept, two to the same tool included. A tag that neither form follows is a mention, and text. A block
/// ends at the first closing tag that makes it one whole call, so an argument may quote the tags; when none does, it
/// stays text to the end of the reply, because a call in there may be one an argument quotes.
/// Arguments come out as compact JSON with sorted keys.
struct ToolCallTagParser {
    static let openTag = "<tool_call>"
    static let closeTag = "</tool_call>"

    /// Text that may still be the start of a tag, or what follows the opening tag of a call.
    private var held = ""
    private var insideCall = false
    /// UTF-8 length of the start of `held` whose closing tags did not complete the call.
    private var searched = 0
    private(set) var calls: [LLMToolCall] = []
    private let types: ToolParameterTypes

    /// `tools` give the arguments of a ``FunctionTagCall`` their types; JSON calls carry their own.
    init(tools: [AnyLLMTool] = []) {
        types = ToolParameterTypes(tools)
    }

    /// The text `piece` completes; text that may still open a tag, and a call still open, are held back.
    mutating func consume(_ piece: String) -> String {
        held += piece
        var visible = ""
        while true {
            if insideCall {
                guard Self.mayStartCall(held) else {
                    visible += Self.openTag
                    insideCall = false
                    continue
                }
                guard takeCall() else { return visible }
                insideCall = false
            } else if let open = held.range(of: Self.openTag) {
                visible += Self.text(of: held, upTo: open.lowerBound)
                held = Self.text(of: held, from: open.upperBound)
                insideCall = true
                searched = 0
            } else {
                let kept = Self.partialTagLength(at: held)
                visible += Self.text(of: held, droppingLast: kept)
                held = Self.text(of: held, keepingLast: kept)
                return visible
            }
        }
    }

    /// The text still held back once the reply is over. A call left open is text when the reply ended inside it
    /// (`includingOpenCall`), and dropped when the reply was cut there. A block that closed without being a call is
    /// text either way, with everything after it.
    mutating func finish(includingOpenCall: Bool) -> String {
        defer {
            held = ""
            insideCall = false
            searched = 0
        }
        guard insideCall else { return held }
        return includingOpenCall || searched > 0 ? Self.openTag + held : ""
    }

    /// Records the call `held` starts with and drops its text; false while no closing tag completes one.
    private mutating func takeCall() -> Bool {
        while let close = held.range(of: Self.closeTag, range: held.utf8Index(searched)..<held.endIndex) {
            let body = Self.text(of: held, upTo: close.lowerBound)
            if let call = Self.call(in: body) ?? FunctionTagCall.parse(body, types: types) {
                calls.append(call)
                held = Self.text(of: held, from: close.upperBound)
                return true
            }
            searched = held.utf8.distance(from: held.startIndex, to: close.upperBound)
        }
        return false
    }

    /// Whether what follows an opening tag starts a call in either form, or is still too short to tell.
    private static func mayStartCall(_ text: String) -> Bool {
        guard let first = text.first(where: { !$0.isWhitespace }) else { return true }
        return first == "{" || FunctionTagCall.mayStart(text)
    }

    /// `{"name": …, "arguments": …}`; arguments given as a JSON string holding an object are unwrapped.
    static func call(in body: String) -> LLMToolCall? {
        guard case .object(let fields)? = JSONValue.parse(body),
              case .string(let name)? = fields["name"], !name.isEmpty else { return nil }
        let id: String = if case .string(let given)? = fields["id"], !given.isEmpty { given } else { UUID().uuidString }
        return LLMToolCall(id: id, name: name, arguments: arguments(fields["arguments"]))
    }

    private static func arguments(_ value: JSONValue?) -> String {
        guard let value, value != .null else { return "{}" }
        if case .string(let text) = value, let parsed = JSONValue.parse(text), case .object = parsed {
            return parsed.serialized
        }
        return value.serialized
    }

    // MARK: Text helpers

    /// How many characters at the end of `text` could begin ``openTag``.
    private static func partialTagLength(at text: String) -> Int {
        let longest = min(text.count, openTag.count - 1)
        guard longest > 0 else { return 0 }
        return (1...longest).reversed().first { text.hasSuffix(openTag.prefix($0)) } ?? 0
    }

    private static func text(of text: String, upTo end: String.Index) -> String {
        String(text[..<end])
    }

    private static func text(of text: String, from start: String.Index) -> String {
        String(text[start...])
    }

    private static func text(of text: String, droppingLast count: Int) -> String {
        String(text.dropLast(count))
    }

    private static func text(of text: String, keepingLast count: Int) -> String {
        String(text.suffix(count))
    }
}

extension String {
    fileprivate func utf8Index(_ offset: Int) -> Index { utf8.index(startIndex, offsetBy: offset) }
}

extension LlamaPromptRenderer {
    /// What reads one reply's calls; `nil` without tools.
    var toolCallParser: ToolCallTagParser? { tools.isEmpty ? nil : ToolCallTagParser(tools: tools) }
}
