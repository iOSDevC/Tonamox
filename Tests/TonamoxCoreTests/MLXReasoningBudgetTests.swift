import Foundation
import Testing
@testable import TonamoxCore

/// The opened-tag profile MLX renders at load, with fake renderers. No model.
struct MLXReasoningProfileTests {
    private static let qwen = ChatTemplateReasoningProbe.probe(template: ReasoningTemplateFixtures.qwen35)

    /// Qwen3.5 as its template renders: `<think>` opened, or closed when thinking is off.
    private static func qwenRender(_ key: GGUFReasoningProfile.RenderKey, _ withTools: Bool) -> String {
        let head = withTools ? "<|im_start|>system\n# Tools<|im_end|>\n" : ""
        let tail = key.thinking == false ? "<think>\n\n</think>\n\n" : "<think>\n"
        return head + "<|im_start|>user\nHi<|im_end|>\n<|im_start|>assistant\n" + tail
    }

    @Test func tagsFollowTheRenderedTail() {
        let profile = MLXReasoningProfile(probed: Self.qwen, toolsProbed: Self.qwen, render: Self.qwenRender)

        #expect(profile.plain.plan(for: .automatic).openedTag == "<think>")
        #expect(profile.plain.plan(for: .disabled).openedTag == nil)
        #expect(profile.plain.canDisableThinking)
        #expect(profile.plain.plan(for: .disabled).rendersWithoutThinking)
    }

    @Test func aThrowingRenderGivesNoTag() {
        struct Refused: Error {}
        let profile = MLXReasoningProfile(probed: Self.qwen, toolsProbed: Self.qwen) { key, withTools in
            guard key.thinking != nil else { throw Refused() }
            return Self.qwenRender(key, withTools)
        }

        #expect(profile.plain.plan(for: .automatic).openedTag == nil)
        #expect(profile.plain.plan(for: .disabled).openedTag == nil)
    }

    @Test func theToolsProfileUsesTheToolsRender() {
        let profile = MLXReasoningProfile(probed: Self.qwen, toolsProbed: Self.qwen) { key, withTools in
            withTools ? "<|im_start|>assistant\n" : Self.qwenRender(key, false)
        }

        #expect(profile.profile(tools: false).openedTag == "<think>")
        #expect(profile.profile(tools: true).openedTag == nil)
    }

    @Test func everyAllowedKeyIsRenderedWithItsVariables() {
        var seen: [[String: String]] = []
        _ = MLXReasoningProfile(probed: Self.qwen, toolsProbed: nil) { key, _ in
            let variables = MLXReasoningProfile.variables(for: key) ?? [:]
            seen.append(variables.mapValues { "\($0)" })
            return ""
        }

        #expect(seen.filter { $0.isEmpty }.count == 2, "one render without variables per profile")
        #expect(seen.contains(["enable_thinking": "false"]))
    }

    /// The tail rule GGUF already used, now shared.
    @Test func tailRuleMatchesTheGGUFRenderer() {
        #expect(GGUFReasoningProfile.tagOpened(byPrompt: "assistant\n<THOUGHT>\n") == "<thought>")
        #expect(GGUFReasoningProfile.tagOpened(byPrompt: "<think>\n\n</think>\n\n") == nil)
        #expect(LlamaPromptRenderer(template: ReasoningTemplateFixtures.qwen35).reasoningTagOpenedByPrompt
                == "<think>")
    }
}

#if canImport(MLXLLM)
import MLXLMCommon

/// ``MLXTokenPieces`` under ``BudgetedDecode`` with a scripted token stream and vocabulary. No model, no Metal.
struct MLXTokenPiecesTests {
    private static let stop = 0
    private static let vocabulary = [
        1: "<think>", 2: "hmm", 3: " ok", 4: "</think>", 5: "Answer", 6: "\n", 8: "<tool_call>",
        9: #"{"name": "echo", "arguments": {"text": "hi"}}"#, 10: "</tool_call>", 11: " <tool", 12: " The",
    ]
    /// Encoded forced text, whatever it says.
    private static let forcedIDs = [900, 901, 902]

    private static func decode(_ ids: [Int]) -> String {
        ids.map { vocabulary[$0] ?? "" }.joined()
    }

    private struct Script: MLXTokenStream {
        var tokens: [Int]
        var failsToFeed = false

        mutating func next() -> Int? {
            tokens.isEmpty ? nil : tokens.removeFirst()
        }

        mutating func feed(_ ids: [Int]) throws {
            struct Refused: Error {}
            if failsToFeed { throw Refused() }
        }
    }

    private final class Shown: @unchecked Sendable {
        var all: [String] = []
    }

    private static func source(_ tokens: [Int], tools: Bool = false, failsToFeed: Bool = false,
                               shown: Shown = Shown()) -> MLXTokenPieces<Script> {
        let specs: [[String: any Sendable]]? = tools ? [["type": "function", "function": ["name": "echo"]]] : nil
        return MLXTokenPieces(
            stream: Script(tokens: tokens, failsToFeed: failsToFeed), stops: [stop],
            reply: MLXReplyText(decode: decode, toolCallFormat: nil, toolSpecs: specs),
            encode: { _ in forcedIDs }, deliver: { shown.all.append($0) })
    }

    private static func request(_ plan: ReasoningPlan, maxPieces: Int = 64, answerTokens: Int? = nil,
                                spent: Int = 0) -> MLXDecodeRequest {
        MLXDecodeRequest(maxPieces: maxPieces, toolSpecs: nil, earlierText: "", reusesCache: true, reasoning: plan,
                         answerTokens: answerTokens, reasoningSpent: spent)
    }

    @Test func theBudgetClosesTheBlockOnceAndHidesTheSentence() async throws {
        let shown = Shown()
        var source = Self.source([1, 2, 3, 2, 5, Self.stop], shown: shown)
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 2, openedTag: nil)
        let outcome = try await MLXDecodeLoop.decode(&source, request: Self.request(plan, answerTokens: 16))

        #expect(source.reply.visible == "<think>hmm\n</think>\n\n okhmmAnswer")
        #expect(!(shown.all.last ?? "").contains("Considering"))
        #expect(source.fed == [1, 2] + Self.forcedIDs + [3, 2, 5, Self.stop], "sampled, forced, sampled, in order")
        #expect(outcome.turn.wasCut)
        #expect(outcome.turn.reasoningTokens == 2)
        #expect(source.reachedStop)
        #expect(source.reply.generated == 5, "forced ids are not generated tokens")
        #expect(source.forcedTokens == Self.forcedIDs.count)
        #expect(source.pieces == 6, "five sampled pieces and one forced")
    }

    /// Thinking off on a template without the switch: a block the model opens is closed right after its tag.
    @Test func budgetZeroClosesWithTheBareTagAndIsNoCut() async throws {
        var source = Self.source([1, 5, Self.stop])
        let plan = GGUFReasoningProfile(probed: .none, openedTags: [:]).plan(for: .disabled)
        let outcome = try await MLXDecodeLoop.decode(&source, request: Self.request(plan))

        #expect(plan.budget == 0)
        #expect(source.reply.visible == "<think></think>\n\nAnswer")
        #expect(source.fed == [1] + Self.forcedIDs + [5, Self.stop])
        #expect(!outcome.turn.wasCut)
        #expect(outcome.turn.answerTokens == 1)
    }

    @Test func aBlockThePromptOpenedClosesBeforeTheFirstPiece() async throws {
        var source = Self.source([5, Self.stop])
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 0, openedTag: "<think>")
        _ = try await MLXDecodeLoop.decode(&source, request: Self.request(plan))

        #expect(source.reply.visible == "</think>\n\nAnswer")
        #expect(source.fed == Self.forcedIDs + [5, Self.stop])
    }

    /// A later tool round starts with the reasoning earlier rounds spent.
    @Test func earlierRoundsSpendTheSameBudget() async throws {
        var source = Self.source([2, 5, Self.stop])
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 4, openedTag: "<think>")
        let outcome = try await MLXDecodeLoop.decode(&source, request: Self.request(plan, spent: 3))

        #expect(outcome.turn.wasCut)
        #expect(source.fed == [2] + Self.forcedIDs + [5, Self.stop])
    }

    @Test func theAnswerLimitEndsTheReply() async throws {
        var source = Self.source([1, 2, 5, 5, 5, Self.stop])
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 1, openedTag: nil)
        let outcome = try await MLXDecodeLoop.decode(&source, request: Self.request(plan, answerTokens: 2))

        #expect(!source.reachedStop)
        #expect(!outcome.endedByItself)
        #expect(outcome.turn.answerTokens == 2)
    }

    @Test func aFailedFeedEndsTheReplyAndMarksTheCacheInexact() async throws {
        var source = Self.source([1, 2, 5, Self.stop], failsToFeed: true)
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 1, openedTag: nil)
        let outcome = try await MLXDecodeLoop.decode(&source, request: Self.request(plan))

        #expect(!outcome.endedByItself)
        #expect(!source.cacheIsExact)
        #expect(source.fed == [1])
    }

    /// Forced text is shown but never parsed for calls; the sampled call after it is.
    @Test func withToolsTheForcedCloseIsShownAndNotParsed() async throws {
        var source = Self.source([1, 2, 8, 9, 10, Self.stop], tools: true)
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 2, openedTag: nil)
        _ = try await MLXDecodeLoop.decode(&source, request: Self.request(plan))
        var reply = source.reply
        let calls = reply.finish()

        #expect(source.reply.visible == "<think>hmm\n</think>\n\n")
        #expect(calls.map(\.function.name) == ["echo"])
    }

    @Test func withToolsTextTheParserHeldStaysBeforeTheForcedClose() async throws {
        var source = Self.source([1, 11, 12, Self.stop], tools: true)
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 2, openedTag: nil)
        _ = try await MLXDecodeLoop.decode(&source, request: Self.request(plan))

        #expect(source.reply.visible == "<think> <tool\n</think>\n\n The")
    }

    @Test func withToolsACallStartedInTheBlockDoesNotSwallowTheAnswer() async throws {
        var source = Self.source([1, 8, 5, Self.stop], tools: true)
        let plan = ReasoningPlan(rendersWithoutThinking: false, budget: 2, openedTag: nil)
        _ = try await MLXDecodeLoop.decode(&source, request: Self.request(plan))
        var reply = source.reply

        #expect(source.reply.visible == "<think><tool_call>\n</think>\n\nAnswer")
        #expect(reply.finish().isEmpty)
    }

    /// A token that ends inside a character gives an empty piece, which the meter never closes after.
    @Test func aSplitCharacterGivesAnEmptyPiece() {
        let decode = { (ids: [Int]) -> String in
            ids == [7] ? "\u{fffd}" : ids == [7, 8] ? "é" : ""
        }
        var pieces = MLXPieceDecoder(decode: decode)

        #expect(pieces.piece(after: 7) == "")
        #expect(pieces.piece(after: 8) == "é")
    }

    /// The next tool reply gets what earlier replies left of the pieces, the answer and the budget.
    @Test @MainActor func theNextToolRequestSubtractsEarlierReplies() {
        let applied = MLXReasoningContext(options: .budgeted(10), template: nil, maxTokens: 20, enforcesBudget: true)
        let first = MLXDecodeOutcome(
            text: "a", calls: [], generatedTokens: 9, pieces: 9, finished: true, promptTokens: 4, reusedTokens: 0,
            promptTime: 0, timeToFirstToken: 0, decodeTime: 0, overflow: nil,
            turn: ReasoningTurn(renderedWithoutThinking: false, budget: 10, reasoningTokens: 6, answerTokens: 3,
                                wasCut: false))
        let next = MLXBackend.nextRequest(after: [first], applied: applied, toolSpecs: [], reusesCache: true)

        #expect(next.maxPieces == 20 + 10 + 1 - 9)
        #expect(next.answerTokens == 20 - 3)
        #expect(next.reasoningSpent == 6)
        #expect(next.reasoning.budget == 10)
        #expect(next.earlierText == "a")
    }
}

/// What an MLX backend reports with a profile as a load would render it. No model.
@MainActor
struct MLXReasoningHostTests {
    private static let qwen = ChatTemplateReasoningProbe.probe(template: ReasoningTemplateFixtures.qwen35)
    private static let profile = MLXReasoningProfile(
        plain: GGUFReasoningProfile(probed: qwen, openedTags: [.init(thinking: nil, effort: nil): "<think>"]),
        withTools: GGUFReasoningProfile(probed: qwen, openedTags: [:]))

    private static func model(_ category: Model.Category) -> Model {
        Model(id: "synthetic_mlx_\(category)", repoID: "synthetic/mlx-\(category)", displayName: "Synthetic MLX",
              category: category, domain: nil, docTags: false, format: .mlx, approximateSizeMB: 400,
              isUncensored: false, license: nil, ggufFilename: nil, defaultDocumentPrompt: nil, numLayers: 28,
              kvHeads: 8, headDim: 128, kvLayers: nil, experts: nil, maxContextLength: nil, downloadURL: nil,
              localFileURL: nil)
    }

    @Test func aTextModelReportsTheOpenedTagAndEnforcesTheBudget() {
        let backend = MLXBackend(model: Self.model(.text), templateReasoning: Self.qwen, reasoningProfile: Self.profile)

        #expect(backend.promptOpenedReasoningTag(for: .automatic) == "<think>")
        #expect(backend.promptOpenedReasoningTag(for: .disabled) == nil)
        #expect(backend.reasoningSupport.enforcesBudget)
        #expect(backend.reasoningSupport.canDisableThinking)
    }

    @Test func aVisionModelReportsTheTagButKeepsTheAllowance() {
        let backend = MLXBackend(model: Self.model(.vision), templateReasoning: Self.qwen,
                                 reasoningProfile: Self.profile)

        #expect(backend.promptOpenedReasoningTag(for: .automatic) == "<think>")
        #expect(!backend.reasoningSupport.enforcesBudget)
    }

    @Test func withoutAProfileNothingIsReported() {
        let backend = MLXBackend(model: Self.model(.text))

        #expect(backend.promptOpenedReasoningTag(for: .automatic) == nil)
        #expect(backend.reasoningSupport == .unsupported)
        #expect(backend.lastReasoningTurn == nil)
    }
}
#endif
