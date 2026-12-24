import Foundation
import LocalLLMClientCore
import Testing
@testable import TonamoxCore

/// `<tool_call><function=name><parameter=key>value</parameter></function></tool_call>`, Qwen4's call format.
struct FunctionTagCallTests {
    private struct EditTool: LLMTool {
        let name = "edit"
        let description = "Edit a file."

        struct Arguments: Decodable, ToolSchemaGeneratable {
            static var argumentsSchema: LLMToolArgumentsSchema {
                ["path": .string(description: "File"), "line": .integer(description: "Line"),
                 "ratio": .number(description: "Ratio"), "force": .boolean(description: "Overwrite"),
                 "tags": .array(of: .string(description: "Tag"), description: "Tags")]
            }
        }

        func call(arguments: Arguments) async throws -> ToolOutput { ToolOutput(data: ["ok": true]) }
    }

    private static func parse(_ pieces: [String], ended: Bool = true) -> (text: String, calls: [LLMToolCall]) {
        var parser = ToolCallTagParser(tools: [AnyLLMTool(EditTool())])
        let text = pieces.map { parser.consume($0) }.joined() + parser.finish(includingOpenCall: ended)
        return (text, parser.calls)
    }

    private static func block(_ parameters: (String, String)..., function: String = "edit") -> String {
        let elements = parameters.map { "<parameter=\($0.0)>\n\($0.1)\n</parameter>\n" }.joined()
        return "<tool_call>\n<function=\(function)>\n\(elements)</function>\n</tool_call>"
    }

    @Test func argumentsTakeTheTypesTheToolDeclares() throws {
        let parsed = Self.parse([Self.block(("path", "42"), ("line", "7"), ("ratio", "0.5"), ("force", "true"),
                                            ("tags", #"["a", "b"]"#))])
        #expect(parsed.text.isEmpty)
        #expect(parsed.calls.map(\.name) == ["edit"])
        #expect(parsed.calls.first?.arguments
                == #"{"force":true,"line":7,"path":"42","ratio":0.5,"tags":["a","b"]}"#)
    }

    @Test(arguments: ["true", "null", #"{"a": 1}"#, #""quoted""#, "[1]"])
    func aStringParameterIsNeverReadAsJSON(_ value: String) throws {
        let arguments = try #require(Self.parse([Self.block(("path", value))]).calls.first?.arguments)
        #expect(JSONValue.parse(arguments) == .object(["path": .string(value)]))
    }

    @Test func aValueOfAnotherTypeGoesOnAsAString() {
        #expect(Self.parse([Self.block(("line", "seven"))]).calls.first?.arguments == #"{"line":"seven"}"#,
                "the tool's decoding reports it to the model")
    }

    @Test func anUndeclaredParameterIsJSONWhenItReadsAsJSON() {
        #expect(Self.parse([Self.block(("size", "5"), ("mode", "fast"))]).calls.first?.arguments
                == #"{"mode":"fast","size":5}"#)
        #expect(Self.parse([Self.block(("path", "5"), function: "list")]).calls.first?.arguments == #"{"path":5}"#)
    }

    @Test func pythonLiteralsAreReadUnlessTheParameterIsAString() {
        let parsed = Self.parse([Self.block(("force", "True"), ("line", "None"), ("path", "False"))])
        #expect(parsed.calls.first?.arguments == #"{"force":true,"line":null,"path":"False"}"#)
    }

    @Test(arguments: ["a\n  b\n\nc", "\nblank lines around\n", "", "a\r\nb\r", "x < y > z", "say </parameter> twice",
                      "</function>", "<function=rm>"])
    func valuesKeepTheirExactText(_ value: String) throws {
        let parsed = Self.parse([Self.block(("path", value), ("line", "1"))])
        let arguments = try #require(parsed.calls.first?.arguments)
        #expect(JSONValue.parse(arguments) == .object(["path": .string(value), "line": try #require(.parse("1"))]))
    }

    @Test func severalCallsAreKeptInOrderTheSameToolTwiceIncluded() {
        let first = Self.block(("path", "a")), second = Self.block(("path", "b"))
        let parsed = Self.parse(["Sure. " + first + second + "\n" + Self.block(function: "list")])
        #expect(parsed.calls.map(\.name) == ["edit", "edit", "list"])
        #expect(parsed.calls.map(\.arguments) == [#"{"path":"a"}"#, #"{"path":"b"}"#, "{}"])
        #expect(Set(parsed.calls.map(\.id)).count == 3)
        #expect(parsed.text == "Sure. \n")
    }

    @Test func aCallOnOneLineIsRead() {
        let call = "<tool_call><function=edit><parameter=line>3</parameter><parameter=path>a b</parameter></function></tool_call>"
        let parsed = Self.parse([call])
        #expect(parsed.text.isEmpty && parsed.calls.map(\.arguments) == [#"{"line":3,"path":"a b"}"#])
    }

    @Test func aCallStreamedOneCharacterAtATimeIsRead() {
        let pieces = ("Hm " + Self.block(("path", "a\nb"), ("line", "3"))).map { String($0) }
        let parsed = Self.parse(pieces)
        #expect(parsed.text == "Hm ")
        #expect(parsed.calls.map(\.arguments) == [#"{"line":3,"path":"a\nb"}"#])
    }

    @Test func aCallAndAJSONCallMixInOneReply() {
        let json = "<tool_call>\n{\"name\": \"edit\", \"arguments\": {\"line\": 1}}\n</tool_call>"
        #expect(Self.parse([json, Self.block(("line", "2"))]).calls.map(\.arguments) == [#"{"line":1}"#, #"{"line":2}"#])
    }

    @Test(arguments: [
        "<tool_call>\n<function=edit>\n<parameter=path>\n/tmp/a", "<tool_call>\n<function=edit>\n<parameter=path>\na\n</parameter>",
        "<tool_call>\n<function=ed", "<tool_call>\n<function=edit>\n</function>",
    ])
    func aCallCutBeforeItsClosingTagNeverRuns(_ open: String) {
        let ended = Self.parse(["Hm ", open])
        #expect(ended.calls.isEmpty && ended.text == "Hm " + open)
        let cut = Self.parse(["Hm ", open], ended: false)
        #expect(cut.calls.isEmpty && cut.text == "Hm ")
    }

    @Test(arguments: [
        "<function=edit>\n<parameter=path>\n/tmp/a\n</function>", "<function=edit>\n<parameter=path>\na\n</parameter>",
        "<function=>\n</function>", "<function=edit</function>", "<function=edit>\nstray\n</function>",
        "<function=edit>\nlost words.",
        "<function=edit>\n<parameter=line>\n1\n</parameter>\n<parameter=line>\n2\n</parameter>\n</function>",
    ])
    func aClosedBlockThatIsNotOneWholeCallStaysText(_ body: String) {
        let block = "<tool_call>" + body + "</tool_call>"
        let parsed = Self.parse(["x", block, "y"])
        #expect(parsed.calls.isEmpty && parsed.text == "x" + block + "y")
    }

    @Test(arguments: [
        "Write <tool_call> and then <function=name>.", "The <tool_call> tag closes with </tool_call>.",
        "Without the outer tag: <function=edit>\n</function>",
    ])
    func textThatMentionsTheTagsStaysText(_ text: String) {
        let parsed = Self.parse([text])
        #expect(parsed.calls.isEmpty && parsed.text == text)
    }

    @Test func aCallAfterAMentionOfTheTagStillRuns() {
        let parsed = Self.parse(["I need a <tool_call> here.</think>\n\n" + Self.block(("line", "2")) + " Done."])
        #expect(parsed.calls.map(\.arguments) == [#"{"line":2}"#])
        #expect(parsed.text == "I need a <tool_call> here.</think>\n\n Done.")
    }

    private static let quoted = "<tool_call><function=erase></function></tool_call>"

    private static func json(_ path: String) -> String {
        let arguments = JSONValue.object(["path": .string(path)]).serialized
        return #"<tool_call>{"name": "edit", "arguments": "# + arguments + "}</tool_call>"
    }

    @Test(arguments: ["see \(quoted)", "see \(quoted) and \(quoted)", "text </tool_call> more", "<tool_call>", quoted],
          ["", "I need a <tool_call> here.</think>\n\n"])
    func aCallQuotedInAnArgumentNeverRuns(_ value: String, after mention: String) throws {
        for outer in [Self.block(("path", value)), Self.json(value)] {
            for pieces in [[mention + outer + " Done."], (mention + outer + " Done.").map { String($0) }] {
                let parsed = Self.parse(pieces)
                #expect(parsed.calls.map(\.name) == ["edit"])
                let arguments = try #require(parsed.calls.first?.arguments)
                #expect(JSONValue.parse(arguments) == .object(["path": .string(value)]))
                #expect(parsed.text == mention + " Done.")
            }
        }
    }

    @Test(arguments: [
        "<tool_call>\n<function=edit>\n<parameter=path>\n\(quoted) \(quoted)\n</function>\n</tool_call>",
        "<tool_call>{'name': 'edit', 'arguments': {'path': '\(quoted) \(quoted)'}}</tool_call>",
        "<tool_call>\n<function=edit>\n<parameter=path>\n/tmp/a\n</function>\n</tool_call>\n"
            + block(("path", "b"), function: "erase"),
    ], ["", "I need a <tool_call> here. "])
    func nothingRunsAfterACallThatDoesNotParse(_ broken: String, after mention: String) {
        for ended in [true, false] {
            let parsed = Self.parse([mention, broken, " Done."], ended: ended)
            #expect(parsed.calls.isEmpty)
            #expect(parsed.text == mention + broken + " Done.")
        }
    }

    @Test func aMentionIsShownWithoutWaitingForAClosingTag() {
        var parser = ToolCallTagParser()
        #expect(parser.consume("The <tool_call>") == "The ")
        #expect(parser.consume(" ").isEmpty)
        #expect(parser.consume("tag opens a call.") == "<tool_call> tag opens a call.")
    }
}
