import Foundation

/// ``ReasoningOptions`` as an MLX generation applies them: chat-template variables for `UserInput.additionalContext`,
/// the reply's token limit and the plan ``BudgetedDecode`` runs. A text model gets its budget enforced, as GGUF does.
/// A vision model closes no block (a VLM prefill on a continued cache is unproven), so its budget is added to the
/// limit instead, and only on a template that can reason.
struct MLXReasoningContext: Equatable {
    /// `enable_thinking`, only where the template reacts to the value.
    let thinking: Bool?
    /// `reasoning_effort`, only a value the template accepts.
    let effort: String?
    /// Pieces the reply may produce, a forced close included.
    let tokenLimit: Int
    /// Answer pieces allowed after the reasoning; `nil` leaves only ``tokenLimit``.
    let answerTokens: Int?
    /// What the decode enforces: no budget without ``ReasoningCapabilities/enforcesBudget``.
    let plan: ReasoningPlan

    /// `profile` defaults to `template` with no opened tags.
    init(options: ReasoningOptions, template: ChatTemplateReasoning?, profile: GGUFReasoningProfile? = nil,
         maxTokens: Int, enforcesBudget: Bool) {
        let resolved = (profile ?? GGUFReasoningProfile(probed: template ?? .none, openedTags: [:])).plan(for: options)
        thinking = resolved.thinkingSwitch
        effort = resolved.effort
        if enforcesBudget {
            plan = resolved
            tokenLimit = ReasoningPlan.pieceLimit(maxTokens: maxTokens, budget: resolved.budget)
            answerTokens = resolved.budget == nil ? nil : maxTokens
            return
        }
        plan = ReasoningPlan(rendersWithoutThinking: resolved.rendersWithoutThinking, budget: nil,
                             openedTag: resolved.openedTag, rendersWithThinking: resolved.rendersWithThinking,
                             effort: resolved.effort)
        answerTokens = nil
        let allowance = Self.allowance(options, template: template, thinking: thinking, effort: effort)
        tokenLimit = ReasoningPlan.pieceLimit(maxTokens: maxTokens, budget: allowance)
    }

    /// The budget as extra tokens, only where the reply may reason.
    private static func allowance(_ options: ReasoningOptions, template: ChatTemplateReasoning?, thinking: Bool?,
                                  effort: String?) -> Int? {
        guard let template, options.thinking != .disabled else { return nil }
        let reasons = template.thinkingDefault != nil || template.openedTag != nil || !template.effortValues.isEmpty
        // An off-by-default template left undefined (Gemma 4 with `.automatic`) renders thinking off.
        let rendersOff = thinking == false
            || (thinking == nil && template.thinkingDefault == .off && template.openedTag == nil && effort == nil)
        return reasons && !rendersOff ? options.budget : nil
    }

    /// `nil` when nothing is set, so the template renders as before reasoning control existed.
    var additionalContext: [String: any Sendable]? {
        MLXReasoningProfile.variables(for: GGUFReasoningProfile.RenderKey(thinking: thinking, effort: effort))
    }
}
