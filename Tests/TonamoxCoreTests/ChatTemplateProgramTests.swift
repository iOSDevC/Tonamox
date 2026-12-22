import Foundation
import Jinja
import Testing
@testable import TonamoxCore

/// Block words of swift-jinja used as variable names, which Python's Jinja allows.
struct ChatTemplateProgramTests {

    private func render(_ source: String, _ context: [String: Value] = [:]) throws -> String {
        try ChatTemplateProgram(source).render(context, environment: Environment())
    }

    @Test(arguments: ["call", "filter", "macro", "generation"])
    func aBlockWordCanNameAVariable(_ word: String) throws {
        let source = "{% for \(word) in items %}{{ \(word) }}{% if \(word) == 'a' and \(word) is string %}!{% endif %}{% endfor %}"
        #expect(try render(source, ["items": .array([.string("a"), .string("b")])]) == "a!b")
        #expect(try render("{% set \(word) = 'x' %}{{ \(word) ~ [\(word)][0] }}") == "xx")
    }

    @Test func aBlockWordCanNameAMember() throws {
        let item = try Value(any: ["call": "c", "filter": "f"])
        #expect(try render("{{ item.call }}{{ item.filter }}", ["item": item]) == "cf")
    }

    @Test func theBlocksThemselvesStillWork() throws {
        #expect(try render("{% macro twice(x) %}{{ x }}{{ x }}{% endmacro %}{{ twice('a') }}") == "aa")
        #expect(try render("{% filter upper %}abc{% endfilter %}") == "ABC")
        #expect(try render("{%- generation -%}reply{%- endgeneration -%}") == "reply")
        #expect(try render("{% macro box() %}[{{ caller() }}]{% endmacro %}{% call box() %}in{% endcall %}") == "[in]")
    }

    @Test func textAndStringsAreLeftAlone() throws {
        #expect(try render("call filter {{ 'call macro' }}") == "call filter call macro")
    }

    @Test func aBrokenTemplateStillThrows() {
        #expect(throws: (any Error).self) { try ChatTemplateProgram("{% for in items %}{% endfor %}") }
    }

    /// The constructs of Qwen4's template that no earlier template used: `for call in`, a namespace sorted by position,
    /// and a `generation` block.
    private static let qwen4Style = """
    {%- set enable_thinking = enable_thinking | default(none) -%}
    {%- set reasoning_effort = reasoning_effort | default(none) -%}
    {%- if reasoning_effort is not none and reasoning_effort not in ('xhigh', 'high', 'low', 'off') -%}
        {{- raise_exception('unexpected effort') -}}
    {%- endif -%}
    {%- if enable_thinking == false and reasoning_effort is not none and reasoning_effort != 'off' -%}
        {{- raise_exception('conflicting settings') -}}
    {%- endif -%}
    {%- set effort = 'off' if enable_thinking == false else (reasoning_effort or 'high') -%}
    {{- '<|im_start|>system\\nEffort ' + effort + '.<|im_end|>\\n' -}}
    {%- set order = namespace(messages=[], ids=[], pending=[]) -%}
    {%- for message in messages + [none] -%}
        {%- if message is none or message.get('role') != 'tool' -%}
            {%- set order.pending = order.pending | sort(attribute='position') -%}
            {%- for item in order.pending -%}{%- set order.messages = order.messages + [item.message] -%}{%- endfor -%}
            {%- set order.pending = [] -%}
            {%- if message is not none -%}
                {%- set order.ids = [] -%}
                {%- for call in message.get('tool_calls') or [] -%}
                    {%- if call is mapping and call.get('id') is not none -%}
                        {%- set order.ids = order.ids + [call.id | string] -%}
                    {%- endif -%}
                {%- endfor -%}
                {%- set order.messages = order.messages + [message] -%}
            {%- endif -%}
        {%- else -%}
            {%- set order.pending = order.pending + [{'position': order.pending | length, 'message': message}] -%}
        {%- endif -%}
    {%- endfor -%}
    {%- for message in order.messages -%}
        {%- if message.role == 'assistant' -%}
            {{- '<|im_start|>assistant\\n<think></think>' -}}{%- generation -%}{{- message.content + '<|im_end|>' -}}{%- endgeneration -%}{{- '\\n' -}}
        {%- else -%}
            {{- '<|im_start|>' + message.role + '\\n' + message.content + '<|im_end|>\\n' -}}
        {%- endif -%}
    {%- endfor -%}
    {%- if add_generation_prompt -%}{{- '<|im_start|>assistant\\n<think>' -}}{%- if effort == 'off' -%}{{- '</think>' -}}{%- endif -%}{%- endif -%}
    """

    @Test func aQwen4StyleTemplateRendersAConversation() throws {
        let renderer = LlamaPromptRenderer(template: Self.qwen4Style)
        let turns: [LlamaChatMessage] = [.user("Hi"), .assistant("Hello."), .user("Again")]
        let body = "<|im_start|>user\nHi<|im_end|>\n<|im_start|>assistant\n<think></think>Hello.<|im_end|>\n"
            + "<|im_start|>user\nAgain<|im_end|>\n<|im_start|>assistant\n<think>"
        #expect(try renderer.render(turns) == "<|im_start|>system\nEffort high.<|im_end|>\n" + body)
        #expect(renderer.canDisableThinking)
        #expect(try renderer.thinking(disabled: true).render(turns)
                == "<|im_start|>system\nEffort off.<|im_end|>\n" + body + "</think>")
    }

    @Test func toolCallsAreReadByALoopOverCall() throws {
        let source = "{%- for m in messages -%}{%- for call in m.get('tool_calls') or [] -%}"
            + "{%- if call is mapping and call.get('id') is not none -%}[{{ call.id }}:{{ call.function.name }}]"
            + "{%- endif -%}{%- endfor -%}{%- endfor -%}"
        func call(_ id: String, _ name: String) -> Value {
            .object(["id": .string(id), "function": .object(["name": .string(name)])])
        }
        let messages = Value.array([
            .object(["role": .string("user")]),
            .object(["role": .string("assistant"), "tool_calls": .array([call("1", "weather"), call("2", "time")])])
        ])
        #expect(try render(source, ["messages": messages]) == "[1:weather][2:time]")
    }

    @Test func aLevelTheTemplateRefusesWithThinkingOffIsDropped() throws {
        let renderer = LlamaPromptRenderer(template: Self.qwen4Style)
        let profile = GGUFReasoningProfile(renderer: renderer)
        #expect(Set(profile.effortValues) == ["low", "high", "xhigh", "off"] && profile.effortDefault == "high")
        let disabled = profile.plan(for: ReasoningOptions(thinking: .disabled, effort: "low"))
        #expect(disabled.rendersWithoutThinking && disabled.effort == nil)
        #expect(try renderer.applying(disabled).render([.user("Hi")]).hasSuffix("</think>"))
        #expect(profile.plan(for: ReasoningOptions(effort: "low")).effort == "low")
    }
}
