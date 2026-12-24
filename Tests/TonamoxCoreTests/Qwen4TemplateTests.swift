import Foundation
import LocalLLMClientCore
import Testing
@testable import TonamoxCore

/// Qwen4's real chat template, rendered as the GGUF engine does.
struct Qwen4TemplateTests {
    private struct NoteTool: LLMTool {
        let name = "save_note"
        let description = "Save a note."

        struct Arguments: Decodable, ToolSchemaGeneratable {
            static var argumentsSchema: LLMToolArgumentsSchema {
                ["body": .string(description: "Text"), "count": .integer(description: "Copies"),
                 "pinned": .boolean(description: "Keep on top")]
            }
        }

        func call(arguments: Arguments) async throws -> ToolOutput { ToolOutput(data: ["ok": true]) }
    }

    private static let plain = LlamaPromptRenderer(template: Qwen4Fixture.template)
    private static let withTools = LlamaPromptRenderer(template: Qwen4Fixture.template, tools: [AnyLLMTool(NoteTool())])

    private static let calls = [
        LLMToolCall(id: "1", name: "save_note", arguments: #"{"body":"a\n  b","count":2,"pinned":true}"#),
        LLMToolCall(id: "2", name: "save_note", arguments: #"{"body":"42"}"#),
    ]

    /// The calls as the template writes them, one block right after the other.
    private static let written = """
    <tool_call>
    <function=save_note>
    <parameter=body>
    a
      b
    </parameter>
    <parameter=count>
    2
    </parameter>
    <parameter=pinned>
    true
    </parameter>
    </function>
    </tool_call><tool_call>
    <function=save_note>
    <parameter=body>
    42
    </parameter>
    </function>
    </tool_call>
    """

    @Test func theFixtureIsTheWholeTemplate() {
        #expect(Qwen4Fixture.template.utf8.count == 11_670)
    }

    @Test func aConversationRendersExactly() throws {
        let turns: [LlamaChatMessage] = [.system("Be brief."), .user("Hi"), .assistant("Hello."), .user("Again")]
        let body = """
        <|im_start|>system
        Be brief.<|im_end|>
        <|im_start|>user
        Hi<|im_end|>
        <|im_start|>assistant
        <think></think>Hello.<|im_end|>
        <|im_start|>user
        Again<|im_end|>
        <|im_start|>assistant
        <think>
        """
        func opening(_ effort: String) -> String {
            "<|im_start|>system\nReasoning effort is set to \(effort).<|im_end|>\n"
        }
        #expect(try Self.plain.render(turns) == opening("high") + body)
        #expect(try Self.plain.setting(thinking: nil, effort: "low").render(turns) == opening("low") + body)
        #expect(try Self.plain.thinking(disabled: true).render(turns) == opening("off") + body + "</think>")
    }

    @Test func reasoningControlsAreReadFromTheTemplate() {
        #expect(Self.plain.canDisableThinking)
        #expect(Self.plain.reasoningTagOpenedByPrompt == "<think>")
        #expect(!Self.plain.accepts(thinking: false, effort: "low"))
        let profile = GGUFReasoningProfile(renderer: Self.plain)
        #expect(Set(profile.effortValues) == ["low", "high", "xhigh", "off"] && profile.effortDefault == "high")
    }

    @Test func toolsAndAToolRoundRenderInTheTemplatesOwnFormat() throws {
        let round: [LlamaChatMessage] = [.user("Save it"), .assistant("", toolCalls: Self.calls), .tool("r1"), .tool("r2")]
        let rendered = try Self.withTools.render(round)
        #expect(rendered.hasPrefix("<|im_start|>system\nReasoning effort is set to high.\n\n# Tools\n"))
        #expect(rendered.contains("<tools>\n{") && rendered.contains(#""name":"save_note""#))
        #expect(rendered.hasSuffix("<|im_start|>assistant\n<think></think>" + Self.written + "<|im_end|>\n"
            + "<|im_start|>tool\nr1\n<|im_end|>\n<|im_start|>tool\nr2\n<|im_end|>\n<|im_start|>assistant\n<think>"),
                "\(rendered)")
    }

    @Test func callsReadBackAsTheTemplateWroteThem() throws {
        var parser = try #require(Self.withTools.toolCallParser)
        #expect(parser.consume(Self.written).isEmpty)
        #expect(parser.calls.map(\.name) == Self.calls.map(\.name))
        #expect(parser.calls.map(\.arguments) == Self.calls.map(\.arguments))
        #expect(Self.plain.toolCallParser == nil)
    }

    /// The round as the engine records it: the reply as written, then a tool turn.
    @Test func theNextRoundExtendsTheReplyOnlyWithoutReasoning() throws {
        let reuse = GGUFPromptReuse(boundaries: ["<|im_start|>", "<|im_end|>"])
        func rest(after reply: String, with renderer: LlamaPromptRenderer) throws -> String? {
            let held = try renderer.render([.user("Save it")], toolRoundsRemain: true) + reply
            let next = try renderer.render([.user("Save it"), .assistant(reply), .tool("r1")], toolRoundsRemain: true)
            return reuse.suffix(of: next, after: held)
        }
        #expect(try rest(after: Self.written, with: Self.withTools.thinking(disabled: true))?
            .hasPrefix("<|im_end|>\n<|im_start|>tool\nr1\n") == true)
        #expect(try rest(after: "hmm</think>\n\n" + Self.written, with: Self.withTools) == nil,
                "the template closes an empty reasoning block before a reply that carries its own")
    }

    @Test func itsToolCallsRunOnTheEngineWithItsOwnContext() async {
        #expect(Self.withTools.asksForTaggedToolCalls)
        #expect(await GGUFTurnEngines.plan(for: Self.withTools, boundaries: nil).ownsContext,
                "the other engine refuses the expert cache and keeps one call per tool name")
    }
}
