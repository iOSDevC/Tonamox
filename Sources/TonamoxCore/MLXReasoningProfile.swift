import Foundation

/// The reasoning tags an MLX chat template opens in the prompt, read at load by rendering the generation prompt with
/// the tokenizer's own template (the renderer MLX really uses) for every switch and effort the template allows.
struct MLXReasoningProfile: Sendable, Equatable {
    /// Renders `[user: "Hi"]` with a key's variables, with or without tools; returns the prompt as text.
    typealias Render = (_ key: GGUFReasoningProfile.RenderKey, _ withTools: Bool) throws -> String

    let plain: GGUFReasoningProfile
    /// A list-shaped `chat_template` may name a different template for turns with tools.
    let withTools: GGUFReasoningProfile

    init(plain: GGUFReasoningProfile, withTools: GGUFReasoningProfile) {
        self.plain = plain
        self.withTools = withTools
    }

    /// A render that throws gives no tag for that key.
    init(probed: ChatTemplateReasoning?, toolsProbed: ChatTemplateReasoning?, render: Render) {
        self.init(plain: Self.profile(probed ?? .none, withTools: false, render: render),
                  withTools: Self.profile(toolsProbed ?? probed ?? .none, withTools: true, render: render))
    }

    func profile(tools: Bool) -> GGUFReasoningProfile {
        tools ? withTools : plain
    }

    private static func profile(_ probed: ChatTemplateReasoning, withTools: Bool,
                                render: Render) -> GGUFReasoningProfile {
        let tags = GGUFReasoningProfile.renderKeys(probed).reduce(into: [GGUFReasoningProfile.RenderKey: String]()) {
            tags, key in
            tags[key] = (try? render(key, withTools)).flatMap(GGUFReasoningProfile.tagOpened(byPrompt:))
        }
        return GGUFReasoningProfile(probed: probed, openedTags: tags)
    }

    /// The template variables a key renders with; `nil` when it sets none.
    static func variables(for key: GGUFReasoningProfile.RenderKey) -> [String: any Sendable]? {
        var variables: [String: any Sendable] = [:]
        if let thinking = key.thinking { variables["enable_thinking"] = thinking }
        if let effort = key.effort { variables["reasoning_effort"] = effort }
        return variables.isEmpty ? nil : variables
    }
}
