import Foundation
import Testing
@testable import TonamoxCore

/// Minimal templates that reproduce how each family reads its reasoning variables (llama.cpp b12655 templates).
enum ReasoningTemplateFixtures {
    static let turns = """
    {%- for message in messages -%}{{- '<|im_start|>' + message.role + '\\n' + message.content + '<|im_end|>\\n' -}}\
    {%- endfor -%}
    """

    /// Qwen3.5: thinking on unless `enable_thinking` is false.
    static let qwen35 = turns + """
    {%- if add_generation_prompt -%}{{- '<|im_start|>assistant\\n' -}}\
    {%- if enable_thinking is defined and enable_thinking is false -%}{{- '<think>\\n\\n</think>\\n\\n' -}}\
    {%- else -%}{{- '<think>\\n' -}}{%- endif -%}{%- endif -%}
    """

    /// Gemma 4: off by default; `true` adds `<|think|>` to a system turn.
    static let gemma4 = """
    {%- if enable_thinking is defined and enable_thinking -%}{{- '<|turn>system\\n<|think|>\\n<turn|>\\n' -}}\
    {%- endif -%}
    {%- for message in messages -%}{{- '<|turn>' + message.role + '\\n' + message.content + '<turn|>\\n' -}}\
    {%- endfor -%}
    {%- if add_generation_prompt -%}{{- '<|turn>model\\n' -}}\
    {%- if not enable_thinking | default(false) -%}{{- '<|channel>thought\\n<channel|>' -}}{%- endif -%}{%- endif -%}
    """

    /// LFM3: a `true` default set in the template.
    static let lfm3 = """
    {%- set enable_thinking = enable_thinking | default(true) -%}
    """ + turns + """
    {%- if add_generation_prompt -%}{{- '<|im_start|>assistant\\n' -}}\
    {%- if enable_thinking -%}{{- '<think>' -}}{%- else -%}{{- '<think></think>' -}}{%- endif -%}{%- endif -%}
    """

    /// MiniCPM5: undefined, `false` and `true` all render differently.
    static let miniCPM5 = turns + """
    {%- if add_generation_prompt -%}{{- '<|im_start|>assistant\\n' -}}\
    {%- if enable_thinking is defined -%}{%- if enable_thinking is false -%}{{- '<think>\\n\\n</think>\\n\\n' -}}\
    {%- elif enable_thinking is true -%}{{- '<think>\\n' -}}{%- endif -%}{%- endif -%}{%- endif -%}
    """

    /// Inkling 2 Mini: a fixed effort map, an unknown value raises, undefined renders 0.9.
    static let inkling = """
    {%- set effort_map = {"none": 0.0, "minimal": 0.1, "low": 0.2, "medium": 0.7, "high": 0.9, "max": 0.99} -%}
    {%- macro emit_thinking_effort() -%}
        {%- set eff = reasoning_effort if reasoning_effort is defined and reasoning_effort is not none else 0.9 -%}
        {%- if eff is string -%}
            {%- set key = eff | trim -%}
            {%- if key not in effort_map -%}
                {{- raise_exception("Unknown reasoning_effort: " ~ eff) -}}
            {%- endif -%}
            {%- set num = effort_map[key] -%}
        {%- else -%}
            {%- set num = eff | float -%}
        {%- endif -%}
        {{- "<|message_system|><|content_text|>Thinking effort level: " -}}
        {%- if num == 0.0 -%}0{%- else -%}{{ num }}{%- endif -%}
        {{- "<|end_message|>" -}}
    {%- endmacro -%}
    {{- emit_thinking_effort() -}}
    {%- for message in messages -%}{{- '<|message_' + message.role + '|>' + message.content + '<|end_message|>' -}}\
    {%- endfor -%}
    {%- if add_generation_prompt -%}{{- '<|message_model|>' -}}{%- endif -%}
    """

    /// Muse Glimmer 1.5: a `default('xhigh', true)` effort, anything outside the map raises, no thinking switch.
    static let muse = """
    {%- set reasoning_effort = reasoning_effort | default('xhigh', true) -%}
    {%- set reasoning_effort_map = {'low': 8, 'medium': 32, 'high': 256, 'xhigh': 512} -%}
    {%- if not (reasoning_effort is string and reasoning_effort in reasoning_effort_map) -%}
        {{- raise_exception('Unsupported reasoning_effort: ' ~ reasoning_effort) -}}
    {%- endif -%}
    {{- '<|start|>system<|message|>Reasoning strength: ' ~ reasoning_effort_map[reasoning_effort] ~ '.<|eot|>' -}}
    {%- for message in messages -%}
        {%- if message.role == 'assistant' -%}{%- generation %}\
    {{- '<|start|>assistant to=user<|message|>' + message.content + '<|eot|>' -}}{%- endgeneration %}
        {%- else -%}{{- '<|start|>' + message.role + '<|message|>' + message.content + '<|eot|>' -}}{%- endif -%}
    {%- endfor -%}
    {%- if add_generation_prompt -%}{{- '<|start|>assistant' -}}{%- endif -%}
    """

    /// Hy3: its own values, `no_think` when undefined, and the effort line only without tools.
    static let hy3 = """
    {%- if not reasoning_effort is defined -%}{%- set reasoning_effort = 'no_think' -%}\
    {%- elif reasoning_effort not in ['high', 'low', 'no_think'] -%}\
    {{- raise_exception('reasoning_effort error : ' + reasoning_effort) -}}{%- endif -%}
    {%- if tools -%}{{- '<tools>' -}}{%- endif -%}
    {%- if reasoning_effort is string and not tools -%}{{- '<mode>reasoning_effort:' + reasoning_effort -}}\
    {%- endif -%}
    """ + turns + """
    {%- if add_generation_prompt -%}{{- '<|im_start|>assistant\\n' -}}{%- endif -%}
    """

    /// DeepSeek-V4: `thinking` follows `enable_thinking`, and `max` acts only while thinking.
    static let deepSeekV4 = """
    {%- if not thinking is defined -%}{%- if enable_thinking is defined -%}{%- set thinking = enable_thinking -%}\
    {%- else -%}{%- set thinking = false -%}{%- endif -%}{%- endif -%}
    {%- if thinking and reasoning_effort is defined and reasoning_effort == 'max' -%}{{- 'Reasoning Effort: max.' -}}\
    {%- endif -%}
    """ + turns + """
    {%- if add_generation_prompt -%}{{- '<|Assistant|>' -}}\
    {%- if thinking -%}{{- '<think>' -}}{%- else -%}{{- '</think>' -}}{%- endif -%}{%- endif -%}
    """

    /// gpt-oss: any string, `medium` when undefined.
    static let gptOSS = """
    {%- if reasoning_effort is not defined -%}{%- set reasoning_effort = 'medium' -%}{%- endif -%}
    {{- '<|start|>system<|message|>Reasoning: ' + reasoning_effort + '<|end|>' -}}
    """ + turns + """
    {%- if add_generation_prompt -%}{{- '<|start|>assistant' -}}{%- endif -%}
    """

    static let chatML = turns + """
    {%- if add_generation_prompt -%}{{- '<|im_start|>assistant\\n' -}}{%- endif -%}
    """
}

@Suite("Chat template reasoning probe")
struct ChatTemplateReasoningProbeTests {
    typealias Fixtures = ReasoningTemplateFixtures

    @Test func qwen35DefaultsOnAndCanBeSwitchedOff() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.qwen35)
        #expect(probed.canDisableThinking)
        #expect(!probed.canEnableThinking)
        #expect(probed.thinkingDefault == .on)
        #expect(probed.openedTag == "<think>")
        #expect(probed.effortValues.isEmpty)
    }

    @Test func gemma4DefaultsOffAndCanBeSwitchedOn() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.gemma4)
        #expect(!probed.canDisableThinking)
        #expect(probed.canEnableThinking)
        #expect(probed.thinkingDefault == .off)
    }

    @Test func lfm3DefaultSetInsideTheTemplateIsOn() {
        #expect(ChatTemplateReasoningProbe.probe(template: Fixtures.lfm3).thinkingDefault == .on)
    }

    @Test func miniCPM5LetsTheModelDecide() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.miniCPM5)
        #expect(probed.thinkingDefault == .modelDecides)
        #expect(probed.canDisableThinking && probed.canEnableThinking)
    }

    @Test func inklingListsItsMapAndRejectsXhigh() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.inkling)
        #expect(probed.effortValues == ["none", "minimal", "low", "medium", "high", "max"])
        #expect(!probed.effortValues.contains("xhigh"))
        #expect(probed.effortDefault == "high")
        #expect(!probed.effortIsFreeForm)
        #expect(probed.thinkingDefault == nil)
    }

    @Test func museListsItsFourEffortsWithXhighAsTheDefaultAndNoOff() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.muse)
        #expect(probed.effortValues == ["low", "medium", "high", "xhigh"])
        #expect(probed.effortDefault == "xhigh")
        #expect(!probed.effortIsFreeForm)
        #expect(probed.thinkingDefault == nil)
        #expect(probed.openedTag == nil)
    }

    @Test func unknownEffortRaisingIsNotAccepted() {
        let template = """
        {%- if reasoning_effort is defined and reasoning_effort not in ['low', 'high'] -%}\
        {{- raise_exception('bad effort') -}}{%- endif -%}
        {%- if reasoning_effort is defined -%}{{- 'effort=' + reasoning_effort -}}{%- endif -%}
        """ + Fixtures.chatML
        let probed = ChatTemplateReasoningProbe.probe(template: template)
        #expect(probed.effortValues == ["low", "high"])
        #expect(probed.effortDefault == nil)
    }

    @Test func hy3OwnLiteralIsACandidateAndToolsHideTheEffort() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.hy3)
        #expect(probed.effortValues == ["low", "high", "no_think"])
        #expect(probed.effortDefault == "no_think")
        #expect(probed.effortIgnoredWithTools)
        #expect(ChatTemplateReasoningProbe.effortLiterals(in: Fixtures.hy3) == ["high", "low", "no_think"])
    }

    @Test func deepSeekV4EffortActsOnlyWhileThinking() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.deepSeekV4)
        #expect(probed.canEnableThinking)
        #expect(probed.thinkingDefault == .off)
        #expect(probed.effortRequiresThinking)
        #expect(probed.effortValues.contains("max"))
        #expect(probed.unsupportedVariables.isEmpty)
    }

    @Test func valuesThatRenderLikeNoEffortAreNotPublishedAsAnEffort() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.deepSeekV4)
        #expect(probed.effortValues == ["max"])
        #expect(probed.effortDefault == nil)

        let namesItsDefault = """
        {%- if reasoning_effort is defined and reasoning_effort != 'none' and reasoning_effort in ['low', 'high'] -%}\
        {{- 'effort=' + reasoning_effort -}}{%- endif -%}
        """ + Fixtures.chatML
        let named = ChatTemplateReasoningProbe.probe(template: namesItsDefault)
        #expect(named.effortValues == ["none", "low", "high"])
        #expect(named.effortDefault == "none")
    }

    @Test func effortUnderAnUndrivenVariableIsReported() {
        let template = """
        {%- if thinking is defined and thinking and reasoning_effort is defined and reasoning_effort == 'max' -%}\
        {{- 'Reasoning Effort: max.' -}}{%- endif -%}
        """ + Fixtures.chatML
        let probed = ChatTemplateReasoningProbe.probe(template: template)
        #expect(probed.effortValues.isEmpty)
        #expect(probed.unsupportedVariables == ["thinking"])
    }

    @Test func gptOSSIsFreeForm() {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.gptOSS)
        #expect(probed.effortIsFreeForm)
        #expect(probed.effortValues == ["low", "medium", "high"])
        #expect(probed.effortDefault == "medium")
    }

    @Test func thinkTagOpenedByThePromptWithoutAnySwitch() {
        let template = Fixtures.chatML.replacingOccurrences(of: "'<|im_start|>assistant\\n'",
                                                            with: "'<|im_start|>assistant\\n<think>\\n'")
        let probed = ChatTemplateReasoningProbe.probe(template: template)
        #expect(probed.openedTag == "<think>")
        #expect(probed.thinkingDefault == nil)
        #expect(probed.effortValues.isEmpty)
    }

    @Test func unknownReasoningVariableIsReportedNotDriven() {
        let template = """
        {%- if thinking_budget is defined -%}{{- 'budget=' ~ thinking_budget -}}{%- endif -%}
        """ + Fixtures.chatML
        let probed = ChatTemplateReasoningProbe.probe(template: template)
        #expect(probed.unsupportedVariables == ["thinking_budget"])
        #expect(probed.thinkingDefault == nil)
    }

    @Test func variablesNamedOnlyInACommentYieldNothing() {
        let template = "{# enable_thinking reasoning_effort thinking_budget reasoning #}" + Fixtures.chatML
        #expect(ChatTemplateReasoningProbe.probe(template: template) == .none)
    }

    @Test func probeRendersAFixedClock() throws {
        let template = "{{- strftime_now('%d %b %Y %H:%M:%S') -}}" + Fixtures.qwen35
        let renderer = LlamaPromptRenderer(template: template).withFixedClock
        #expect(try renderer.render([.user("Hi")]).hasPrefix("01 Jan 2026"))
        #expect(ChatTemplateReasoningProbe.probe(template: template).thinkingDefault == .on)
    }

    @Test func identifierMatchIgnoresLongerNames() {
        #expect(!ChatTemplateReasoningProbe.mentions("reasoning", in: "reasoning_effort reasoning_content"))
        #expect(ChatTemplateReasoningProbe.mentions("thinking", in: "message.thinking"))
    }

    @Test func snapshotTemplateIsReadFromTokenizerConfig() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tnx probe \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let config = try JSONSerialization.data(withJSONObject: ["chat_template": Fixtures.gemma4])
        try config.write(to: folder.appending(path: "tokenizer_config.json"))

        #expect(ChatTemplateReasoningProbe.template(inSnapshot: folder) == Fixtures.gemma4)
        #expect(ChatTemplateReasoningProbe.probe(mlxSnapshotAt: folder)?.thinkingDefault == .off)

        try "{{ 'jinja' }}".write(to: folder.appending(path: "chat_template.jinja"), atomically: true, encoding: .utf8)
        #expect(ChatTemplateReasoningProbe.template(inSnapshot: folder) == "{{ 'jinja' }}")
    }

    @Test func toolTurnsProbeTheToolUseTemplateOfAList() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tnx probe \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let list: [[String: String]] = [["name": "default", "template": Fixtures.gemma4],
                                        ["name": "tool_use", "template": Fixtures.inkling]]
        let config = try JSONSerialization.data(withJSONObject: ["chat_template": list])
        try config.write(to: folder.appending(path: "tokenizer_config.json"))

        #expect(ChatTemplateReasoningProbe.template(inSnapshot: folder) == Fixtures.gemma4)
        #expect(ChatTemplateReasoningProbe.template(inSnapshot: folder, withTools: true) == Fixtures.inkling)
        let tools = ChatTemplateReasoningProbe.probe(mlxSnapshotAt: folder, withTools: true)
        #expect(tools?.effortValues.contains("low") == true)
        #expect(ChatTemplateReasoningProbe.probe(mlxSnapshotAt: folder)?.effortValues.isEmpty == true)
    }

    @Test func resultRoundTripsThroughCodable() throws {
        let probed = ChatTemplateReasoningProbe.probe(template: Fixtures.inkling)
        let decoded = try JSONDecoder().decode(ChatTemplateReasoning.self, from: JSONEncoder().encode(probed))
        #expect(decoded == probed)
    }

    @Test func downloadedGGUFIsProbedFromItsHeaderAndAMissingOneIsNot() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tnx probe \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "gemma 4.gguf")
        let model = try #require(Model.from(.localFile(file)))
        #expect(ChatTemplateReasoningProbe.templateFile(of: model) == nil)
        #expect(ChatTemplateReasoningProbe.probe(downloaded: model) == nil)

        try GGUFFixture.make(strings: [("tokenizer.chat_template", Fixtures.gemma4)], ids: [], tokens: ["<unk>"])
            .write(to: file)
        #expect(ChatTemplateReasoningProbe.templateFile(of: model) == file)
        #expect(ChatTemplateReasoningProbe.probe(downloaded: model)?.thinkingDefault == .off)
    }
}

@Suite("Reasoning control: thinking on and effort")
struct ReasoningEffortRenderTests {
    typealias Fixtures = ReasoningTemplateFixtures

    @Test func gemma4EnabledRendersTheThinkToken() throws {
        let renderer = LlamaPromptRenderer(template: Fixtures.gemma4)
        let profile = GGUFReasoningProfile(renderer: renderer)
        let on = try renderer.applying(profile.plan(for: .enabled)).render([.user("Hi")])
        let automatic = try renderer.applying(profile.plan(for: .automatic)).render([.user("Hi")])

        #expect(renderer.canEnableThinking)
        #expect(on.contains("<|think|>"))
        #expect(!on.contains("<|channel>thought"))
        #expect(!automatic.contains("<|think|>"))
        #expect(profile.plan(for: .enabled).rendersWithThinking)
    }

    @Test func enabledOnATemplateWithoutTheSwitchIsTheDefault() throws {
        let renderer = LlamaPromptRenderer(template: Fixtures.qwen35)
        let profile = GGUFReasoningProfile(renderer: renderer)

        #expect(profile.plan(for: .enabled) == profile.plan(for: .automatic))
        #expect(try renderer.applying(profile.plan(for: .enabled)).render([.user("Hi")])
                == renderer.render([.user("Hi")]))
    }

    @Test func inklingEffortLowRendersItsLevel() throws {
        let renderer = LlamaPromptRenderer(template: Fixtures.inkling)
        let profile = GGUFReasoningProfile(renderer: renderer)
        let low = try renderer.applying(profile.plan(for: ReasoningOptions(effort: "low"))).render([.user("Hi")])

        #expect(low.contains("Thinking effort level: 0.2"))
        #expect(try renderer.render([.user("Hi")]).contains("Thinking effort level: 0.9"))
    }

    @Test func effortTheTemplateRejectsIsNotRendered() throws {
        let renderer = LlamaPromptRenderer(template: Fixtures.inkling)
        let plan = GGUFReasoningProfile(renderer: renderer).plan(for: ReasoningOptions(effort: "xhigh"))

        #expect(plan.effort == nil)
        #expect(try renderer.applying(plan).render([.user("Hi")]).contains("Thinking effort level: 0.9"))
    }

    @Test func effortThatNeedsThinkingIsSentOnlyWithIt() {
        let profile = GGUFReasoningProfile(renderer: LlamaPromptRenderer(template: Fixtures.deepSeekV4))

        #expect(profile.plan(for: ReasoningOptions(effort: "max")).effort == nil)
        let plan = profile.plan(for: ReasoningOptions(thinking: .enabled, effort: "max"))
        #expect(plan.effort == "max")
        #expect(plan.openedTag == "<think>")
    }

    @Test func profileAgreesWithTheProbe() {
        let templates = [Fixtures.qwen35, Fixtures.gemma4, Fixtures.lfm3, Fixtures.miniCPM5, Fixtures.inkling,
                         Fixtures.hy3, Fixtures.deepSeekV4, Fixtures.gptOSS, Fixtures.chatML]
        for template in templates {
            expectProfileAgrees(with: template)
        }
    }

    private func expectProfileAgrees(with template: String) {
        let profile = GGUFReasoningProfile(renderer: LlamaPromptRenderer(template: template))
        let probed = ChatTemplateReasoningProbe.probe(template: template)
        let support = profile.capabilities(enforcesBudget: true)
        #expect(support.canDisableThinking == probed.canDisableThinking)
        #expect(support.canEnableThinking == probed.canEnableThinking)
        #expect(support.effortValues == probed.effortValues)
        #expect(support.effortDefault == probed.effortDefault)
        #expect(profile.openedTag == probed.openedTag)
    }

    @Test func budgetCapKeepsThinkingAndEffort() {
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 1024, openedTag: "<think>",
                                 rendersWithThinking: true, effort: "low")
        #expect(plan.cappingBudget(at: 64)
                == ReasoningPlan(rendersWithoutThinking: false, budget: 64, openedTag: "<think>",
                                 rendersWithThinking: true, effort: "low"))
    }

    @Test func optionsDecodeWithoutAnEffort() throws {
        let stored = Data(#"{"thinking":"disabled","budget":64}"#.utf8)
        let decoded = try JSONDecoder().decode(ReasoningOptions.self, from: stored)
        #expect(decoded == ReasoningOptions(thinking: .disabled, budget: 64))
        #expect(decoded.effort == nil)
    }

    @Test func mlxVisionContextSwitchesThinkingOnWithAnAllowance() {
        let gemma = ChatTemplateReasoningProbe.probe(template: Fixtures.gemma4)
        let on = MLXReasoningContext(options: ReasoningOptions(thinking: .enabled, budget: 512), template: gemma,
                                     maxTokens: 256, enforcesBudget: false)

        #expect(on.thinking == true)
        #expect(on.tokenLimit == 256 + 512 + 1)
        #expect(on.plan.budget == nil, "a vision model closes no block")
        #expect(on.answerTokens == nil)
        #expect(on.additionalContext?["enable_thinking"] as? Bool == true)
    }

    @Test func mlxTextContextEnforcesTheBudget() {
        let gemma = ChatTemplateReasoningProbe.probe(template: Fixtures.gemma4)
        let on = MLXReasoningContext(options: ReasoningOptions(thinking: .enabled, budget: 512), template: gemma,
                                     maxTokens: 256, enforcesBudget: true)

        #expect(on.thinking == true)
        #expect(on.plan.budget == 512)
        #expect(on.plan.rendersWithThinking)
        #expect(on.tokenLimit == 256 + 512 + 1)
        #expect(on.answerTokens == 256)
    }

    @Test func mlxVisionContextGivesNoAllowanceWhenAnOffByDefaultTemplateStaysOff() {
        let gemma = ChatTemplateReasoningProbe.probe(template: Fixtures.gemma4)
        let automatic = MLXReasoningContext(options: .budgeted(512), template: gemma, maxTokens: 256,
                                            enforcesBudget: false)

        #expect(automatic.thinking == nil)
        #expect(automatic.additionalContext == nil)
        #expect(automatic.tokenLimit == 256)
    }

    @Test func mlxContextSendsOnlyWhatTheTemplateTakes() {
        let inkling = ChatTemplateReasoningProbe.probe(template: Fixtures.inkling)
        let low = MLXReasoningContext(options: ReasoningOptions(effort: "low"), template: inkling, maxTokens: 64,
                                      enforcesBudget: true)
        let xhigh = MLXReasoningContext(options: ReasoningOptions(effort: "xhigh"), template: inkling, maxTokens: 64,
                                        enforcesBudget: true)

        #expect(low.additionalContext?["reasoning_effort"] as? String == "low")
        #expect(low.additionalContext?["enable_thinking"] == nil)
        #expect(xhigh.additionalContext == nil)
    }

    @Test func mlxVisionContextLeavesNonReasoningTemplatesAlone() {
        let chatML = ChatTemplateReasoningProbe.probe(template: Fixtures.chatML)
        let context = MLXReasoningContext(options: ReasoningOptions(thinking: .enabled, budget: 512), template: chatML,
                                          maxTokens: 128, enforcesBudget: false)
        #expect(context.additionalContext == nil)
        #expect(context.tokenLimit == 128)
        #expect(MLXReasoningContext(options: .budgeted(512), template: nil, maxTokens: 128,
                                    enforcesBudget: false).tokenLimit == 128)
    }

    /// As on GGUF: a budget is the reasoning's own, on any template, since a model may reason without a switch.
    @Test func mlxTextContextKeepsTheBudgetOnAnyTemplate() {
        let chatML = ChatTemplateReasoningProbe.probe(template: Fixtures.chatML)
        let context = MLXReasoningContext(options: .budgeted(512), template: chatML, maxTokens: 128,
                                          enforcesBudget: true)
        #expect(context.additionalContext == nil)
        #expect(context.tokenLimit == 128 + 512 + 1)
        #expect(context.answerTokens == 128)
    }

    @Test func mlxVisionContextDisabledGivesNoAllowance() {
        let qwen = ChatTemplateReasoningProbe.probe(template: Fixtures.qwen35)
        let off = MLXReasoningContext(options: ReasoningOptions(thinking: .disabled, budget: 512), template: qwen,
                                      maxTokens: 128, enforcesBudget: false)
        #expect(off.thinking == false)
        #expect(off.tokenLimit == 128)
    }

    /// A template without the switch still closes any block at once (budget 0), as GGUF does.
    @Test func mlxTextContextDisabledWithoutASwitchClosesAtOnce() {
        let chatML = ChatTemplateReasoningProbe.probe(template: Fixtures.chatML)
        let off = MLXReasoningContext(options: .disabled, template: chatML, maxTokens: 128, enforcesBudget: true)
        #expect(off.thinking == nil)
        #expect(off.plan.budget == 0)
        #expect(off.tokenLimit == 128 + 1)
    }
}
