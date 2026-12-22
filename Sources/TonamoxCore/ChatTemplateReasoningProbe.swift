import Foundation
import Jinja
import LocalLLMClient

// MARK: - ChatTemplateReasoning

/// What a chat template does with the reasoning variables, worked out by rendering one user turn under each setting.
/// Nothing is loaded but the template text.
public struct ChatTemplateReasoning: Sendable, Hashable, Codable {
    /// What the template does with `enable_thinking` left undefined.
    public enum DefaultThinking: String, Sendable, Hashable, Codable {
        /// `false` changes the prompt and `true` does not.
        case on
        /// `true` changes the prompt and `false` does not.
        case off
        /// Both change it: undefined lets the model decide (MiniCPM5).
        case modelDecides
    }

    /// `enable_thinking = false` changes the prompt.
    public let canDisableThinking: Bool
    /// `enable_thinking = true` changes the prompt.
    public let canEnableThinking: Bool
    /// `nil` when neither value changes the prompt.
    public let thinkingDefault: DefaultThinking?
    /// `reasoning_effort` values that render without an error and give a prompt no earlier value gave, in the order
    /// none, minimal, low, medium, high, xhigh, max, then the template's own literals. Values the template does not
    /// tell apart from no effort at all (DeepSeek-V4 below `max`) are left out. Empty without an effort control.
    public let effortValues: [String]
    /// The value whose prompt equals the one rendered without an effort; `nil` when none does, or when several
    /// candidates render it and the template names none of them.
    public let effortDefault: String?
    /// Any string reaches the prompt verbatim (gpt-oss); ``effortValues`` then holds low, medium and high.
    public let effortIsFreeForm: Bool
    /// The effort changes the prompt only with `enable_thinking = true` (DeepSeek-V4).
    public let effortRequiresThinking: Bool
    /// With tools in the prompt every effort renders the same (Hy3).
    public let effortIgnoredWithTools: Bool
    /// `<think>` or `<thought>` when the default generation prompt ends with that opening tag.
    public let openedTag: String?
    /// Reasoning variables the template reacts to that ``ReasoningOptions`` does not drive (`thinking_budget`,
    /// `thinking_mode`, …).
    public let unsupportedVariables: [String]

    /// Bumped whenever the probe's rules change, so a stored result is probed again.
    public static let probeVersion = 2

    public static let none = ChatTemplateReasoning(
        canDisableThinking: false, canEnableThinking: false, effortValues: [], effortDefault: nil,
        effortIsFreeForm: false, effortRequiresThinking: false, effortIgnoredWithTools: false, openedTag: nil,
        unsupportedVariables: [])

    public init(canDisableThinking: Bool, canEnableThinking: Bool, effortValues: [String], effortDefault: String?,
                effortIsFreeForm: Bool, effortRequiresThinking: Bool, effortIgnoredWithTools: Bool, openedTag: String?,
                unsupportedVariables: [String]) {
        self.canDisableThinking = canDisableThinking
        self.canEnableThinking = canEnableThinking
        thinkingDefault = switch (canDisableThinking, canEnableThinking) {
        case (true, true): .modelDecides
        case (true, false): .on
        case (false, true): .off
        case (false, false): nil
        }
        self.effortValues = effortValues
        self.effortDefault = effortDefault
        self.effortIsFreeForm = effortIsFreeForm
        self.effortRequiresThinking = effortRequiresThinking
        self.effortIgnoredWithTools = effortIgnoredWithTools
        self.openedTag = openedTag
        self.unsupportedVariables = unsupportedVariables
    }
}

// MARK: - ChatTemplateReasoningProbe

/// Reads ``ChatTemplateReasoning`` from a chat template. Substring checks only decide which renders to try; every
/// verdict comes from comparing renders, so a variable named only in a `{# #}` comment yields nothing.
public enum ChatTemplateReasoningProbe {
    /// Tried before the template's own literals.
    static let effortCandidates = ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
    static let freeFormEfforts = ["low", "medium", "high"]
    /// A value no template lists: accepted and rendered verbatim means any string is.
    static let freeFormSentinel = "tnx-probe-effort"
    /// Reported, not driven. `thinking` only when `enable_thinking` does not already set it.
    static let unsupportedCandidates = ["thinking", "thinking_budget", "thinking_mode", "reasoning_mode",
                                        "disable_reasoning", "reasoning"]
    private static let unsupportedValues: [Value] = [.boolean(true), .boolean(false), .int(1024), .string("high")]
    private static let probeTurn: [LlamaChatMessage] = [.user("Hi")]

    /// String literals compared with `reasoning_effort`: `== 'x'`, `!= 'x'`, `in ['x', 'y']`, `in ('x', 'y')`.
    private static let effortComparison: NSRegularExpression? = {
        try? NSRegularExpression(
            pattern: #"reasoning_effort\s*(?:==|!=|(?:not\s+)?in)\s*(\[[^\]]*\]|\([^)]*\)|'[^']*'|"[^"]*")"#)
    }()
    private static let quotedLiteral: NSRegularExpression? = {
        try? NSRegularExpression(pattern: #"'([^']*)'|"([^"]*)""#)
    }()

    /// Probes `template` as a GGUF's `tokenizer.chat_template` with its special tokens.
    public static func probe(template: String, specialTokens: [String: String] = [:]) -> ChatTemplateReasoning {
        probe(renderer: LlamaPromptRenderer(template: template, specialTokens: specialTokens),
              reportsUnsupported: true)
    }

    /// The chat template of the GGUF at `url`, read from its header; `nil` when it has none.
    public static func probe(ggufAt url: URL) throws -> ChatTemplateReasoning? {
        let metadata = try GGUFChatMetadata.read(from: url)
        guard metadata.template != nil else { return nil }
        return probe(renderer: LlamaPromptRenderer(metadata: metadata, tools: []), reportsUnsupported: true)
    }

    /// The chat template of an MLX snapshot folder; `nil` when it has none.
    public static func probe(mlxSnapshotAt directory: URL) -> ChatTemplateReasoning? {
        probe(mlxSnapshotAt: directory, withTools: false)
    }

    /// `withTools` probes the template swift-transformers renders when tools are passed.
    static func probe(mlxSnapshotAt directory: URL, withTools: Bool) -> ChatTemplateReasoning? {
        template(inSnapshot: directory, withTools: withTools).map { probe(template: $0) }
    }

    /// The file a probe of `model` depends on: the GGUF itself, or the MLX snapshot's completion marker, which a new
    /// download rewrites. `nil` when the weights are not on disk.
    public static func templateFile(of model: Model) -> URL? {
        switch model.format {
        case .gguf:
            guard let file = model.resolvedFileURL, FileManager.default.fileExists(atPath: file.path) else {
                return nil
            }
            return file
        case .mlx:
            return ModelDownloads.completedSnapshot(repoID: model.repoID, roots: ModelStorage.readRoots)?
                .appendingPathComponent(ModelDownloads.completeMarker)
        }
    }

    /// The template of `model`'s weights on disk, without loading them; `nil` when they are not on disk or carry
    /// no template.
    public static func probe(downloaded model: Model) -> ChatTemplateReasoning? {
        guard let file = templateFile(of: model) else { return nil }
        switch model.format {
        case .gguf: return try? probe(ggufAt: file)
        case .mlx: return probe(mlxSnapshotAt: file.deletingLastPathComponent())
        }
    }

    /// `chat_template.jinja`, then `chat_template.json`, then `tokenizer_config.json`; the first named template when
    /// the field is a list.
    public static func template(inSnapshot directory: URL) -> String? {
        template(inSnapshot: directory, withTools: false)
    }

    /// `withTools` takes a list's `tool_use` entry first, as swift-transformers does when tools are passed.
    static func template(inSnapshot directory: URL, withTools: Bool) -> String? {
        let jinja = directory.appending(path: "chat_template.jinja")
        if let text = try? String(contentsOf: jinja, encoding: .utf8), !text.isEmpty { return text }
        for name in ["chat_template.json", "tokenizer_config.json"] {
            if let text = templateField(in: directory.appending(path: name), withTools: withTools) { return text }
        }
        return nil
    }

    private static func templateField(in file: URL, withTools: Bool) -> String? {
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        switch object["chat_template"] {
        case let text as String:
            return text.isEmpty ? nil : text
        case let list as [[String: Any]]:
            let toolUse = withTools ? list.first { $0["name"] as? String == "tool_use" } : nil
            let named = toolUse ?? list.first { $0["name"] as? String == "default" } ?? list.first
            return named?["template"] as? String
        default:
            return nil
        }
    }

    // MARK: Probe

    static func probe(renderer source: LlamaPromptRenderer, reportsUnsupported: Bool) -> ChatTemplateReasoning {
        let renderer = source.withoutTools.setting(thinking: nil, effort: nil).withFixedClock
        guard let template = renderer.template, let undefined = try? renderer.render(probeTurn) else { return .none }
        let effort = template.contains("reasoning_effort")
            ? effortControl(renderer, template: template, undefined: undefined) : EffortControl.none
        let drivesThinking = renderer.canDisableThinking || renderer.canEnableThinking
        var unsupported = reportsUnsupported
            ? unsupportedVariables(renderer, template: template, undefined: undefined, drivesThinking: drivesThinking)
            : []
        if let variable = effort.unsupportedVariable, !unsupported.contains(variable) { unsupported.append(variable) }
        return ChatTemplateReasoning(
            canDisableThinking: renderer.canDisableThinking, canEnableThinking: renderer.canEnableThinking,
            effortValues: effort.values, effortDefault: effort.defaultValue, effortIsFreeForm: effort.isFreeForm,
            effortRequiresThinking: effort.requiresThinking, effortIgnoredWithTools: effort.ignoredWithTools,
            openedTag: renderer.reasoningTagOpenedByPrompt, unsupportedVariables: unsupported)
    }

    private struct EffortControl {
        var values: [String] = []
        var defaultValue: String?
        var isFreeForm = false
        var requiresThinking = false
        var ignoredWithTools = false
        /// The effort acts only under this variable, which is not driven.
        var unsupportedVariable: String?

        static let none = EffortControl()
    }

    /// One rendering context the effort is tried under, and what renders with no effort there.
    private struct EffortContext {
        let renderer: LlamaPromptRenderer
        let undefined: String
    }

    private static func effortControl(_ renderer: LlamaPromptRenderer, template: String,
                                      undefined: String) -> EffortControl {
        let literals = effortLiterals(in: template)
        let candidates = ordered(effortCandidates + literals)
        let base = EffortContext(renderer: renderer, undefined: undefined)
        if let control = effortControl(in: base, candidates: candidates, literals: literals, template: template) {
            return control
        }
        if renderer.canEnableThinking, let context = effortContext(renderer.setting(thinking: true, effort: nil)),
           var control = effortControl(in: context, candidates: candidates, literals: literals, template: template) {
            control.requiresThinking = true
            return control
        }
        let thinkingOn = renderer.setting(thinking: renderer.canEnableThinking ? true : nil, effort: nil)
            .setting(variables: ["thinking": .boolean(true)])
        if mentions("thinking", in: template), let context = effortContext(thinkingOn),
           effortControl(in: context, candidates: candidates, literals: literals, template: template) != nil {
            return EffortControl(unsupportedVariable: "thinking")
        }
        return .none
    }

    private static func effortContext(_ renderer: LlamaPromptRenderer) -> EffortContext? {
        (try? renderer.render(probeTurn)).map { EffortContext(renderer: renderer, undefined: $0) }
    }

    /// `nil` when fewer than two accepted values render apart: no control in this context.
    private static func effortControl(in context: EffortContext, candidates: [String], literals: [String],
                                      template: String) -> EffortControl? {
        let rendered = candidates.compactMap { value in
            (try? render(context.renderer, effort: value)).map { (value: value, prompt: $0) }
        }
        if let sentinel = try? render(context.renderer, effort: freeFormSentinel), sentinel.contains(freeFormSentinel) {
            let values = freeFormEfforts.filter { value in rendered.contains { $0.value == value } }
            let defaultValue = rendered.first { values.contains($0.value) && $0.prompt == context.undefined }?.value
            return EffortControl(values: values, defaultValue: defaultValue, isFreeForm: true,
                                 ignoredWithTools: ignoredWithTools(context, values: values, template: template))
        }
        let groups = rendered.reduce(into: [(prompt: String, values: [String])]()) { groups, entry in
            if let index = groups.firstIndex(where: { $0.prompt == entry.prompt }) {
                groups[index].values.append(entry.value)
            } else {
                groups.append((prompt: entry.prompt, values: [entry.value]))
            }
        }
        guard groups.count >= 2 else { return nil }
        // Several candidates rendering like no effort are values the template ignores; naming that group after its
        // first member would publish `none` for "the template's default".
        let named = groups.compactMap { group -> (value: String, prompt: String)? in
            guard group.prompt == context.undefined, group.values.count > 1 else {
                return (value: group.values[0], prompt: group.prompt)
            }
            return group.values.first { literals.contains($0) }.map { (value: $0, prompt: group.prompt) }
        }
        let values = named.map(\.value)
        return EffortControl(values: values,
                             defaultValue: named.first { $0.prompt == context.undefined }?.value,
                             ignoredWithTools: ignoredWithTools(context, values: values, template: template))
    }

    private static func render(_ renderer: LlamaPromptRenderer, effort: String) throws -> String {
        try renderer.setting(thinking: renderer.thinkingSwitch, effort: effort).render(probeTurn)
    }

    /// Every value renders the same prompt once a tool is listed.
    private static func ignoredWithTools(_ context: EffortContext, values: [String], template: String) -> Bool {
        guard template.contains("tools") else { return false }
        let withTool = context.renderer.with(tools: [AnyLLMTool(ProbeTool())])
        let prompts = values.compactMap { try? render(withTool, effort: $0) }
        return prompts.count == values.count && Set(prompts).count == 1
    }

    private static func unsupportedVariables(_ renderer: LlamaPromptRenderer, template: String, undefined: String,
                                             drivesThinking: Bool) -> [String] {
        unsupportedCandidates.filter { name in
            guard mentions(name, in: template), !(name == "thinking" && drivesThinking) else { return false }
            return unsupportedValues.contains { value in
                guard let prompt = try? renderer.setting(variables: [name: value]).render(probeTurn) else {
                    return false
                }
                return prompt != undefined
            }
        }
    }

    /// `name` as a whole identifier: `reasoning` does not match `reasoning_effort`.
    static func mentions(_ name: String, in template: String) -> Bool {
        var searchRange = template.startIndex..<template.endIndex
        while let found = template.range(of: name, range: searchRange) {
            let before = found.lowerBound == template.startIndex ? nil : template[template.index(before: found.lowerBound)]
            let after = found.upperBound == template.endIndex ? nil : template[found.upperBound]
            if !isIdentifierCharacter(before) && !isIdentifierCharacter(after) { return true }
            searchRange = found.upperBound..<template.endIndex
        }
        return false
    }

    private static func isIdentifierCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character == "_" || character.isLetter || character.isNumber
    }

    /// The literals the template compares `reasoning_effort` with (Hy3's `no_think`).
    static func effortLiterals(in template: String) -> [String] {
        guard let effortComparison, let quotedLiteral else { return [] }
        let whole = NSRange(template.startIndex..., in: template)
        let operands = effortComparison.matches(in: template, range: whole).compactMap { match in
            Range(match.range(at: 1), in: template).map { String(template[$0]) }
        }
        let literals = operands.flatMap { operand in
            quotedLiteral.matches(in: operand, range: NSRange(operand.startIndex..., in: operand)).compactMap { match in
                [1, 2].lazy.compactMap { Range(match.range(at: $0), in: operand) }.first.map { String(operand[$0]) }
            }
        }
        return literals.filter { !$0.isEmpty }
    }

    private static func ordered(_ values: [String]) -> [String] {
        values.reduce(into: [String]()) { kept, value in
            if !kept.contains(value) { kept.append(value) }
        }
    }
}

/// Lists one tool so a template's tools branch renders; never called.
private struct ProbeTool: LLMTool {
    struct Arguments: Decodable, ToolSchemaGeneratable {
        static var argumentsSchema: LLMToolArgumentsSchema { [:] }
    }

    let name = "tnx_probe_tool"
    let description = "Probe."

    func call(arguments: Arguments) async throws -> ToolOutput {
        ToolOutput(data: [:])
    }
}
