import Foundation
import Testing
import TonamoxCore
@testable import TonamoxServer

@Suite("Cached prompt tokens in usage", .serialized)
@MainActor
struct ServerCachedTokensTests {
    @Test func summaryCarriesTheBackendsCachedTokens() {
        let stats = GenerationStats(backend: .mlx, source: .runtime, promptTokens: 9, generatedTokens: 2,
                                    promptTime: 0.1, timeToFirstToken: 0.1, decodeTime: 0.1, cachedPromptTokens: 4)
        #expect(LocalServedModel.summary(stats, maxTokens: 64).1
                == ServedUsage(promptTokens: 9, completionTokens: 2, cachedPromptTokens: 4))
        #expect(ServedUsage(promptTokens: 1, completionTokens: 1).cachedPromptTokens == nil)
    }

    @Test func knownCachedTokensAreSentInBothUsageShapes() async throws {
        let model = ScriptedChatModel(usage: ServedUsage(promptTokens: 5, completionTokens: 3, cachedPromptTokens: 2))
        let harness = try await ServerHarness.started(model: model)
        let plain = try await harness.chat(Bodies.chat())
        let usage = json(plain.body)["usage"] as? [String: Any]
        #expect((usage?["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int == 2)
        #expect(usage?["prompt_tokens"] as? Int == 5)
        let streamed = try await harness.chat(Bodies.stream(includeUsage: true))
        #expect(events(streamed.text).contains { $0.contains(#""prompt_tokens_details":{"cached_tokens":2}"#) })
        await harness.server.stop()
    }

    @Test func unknownCachedTokensLeaveTheMemberOut() async throws {
        let harness = try await ServerHarness.started()
        let plain = try await harness.chat(Bodies.chat())
        let usage = json(plain.body)["usage"] as? [String: Any]
        #expect(usage?["prompt_tokens"] as? Int == 5)
        #expect(usage?["prompt_tokens_details"] == nil)
        let streamed = try await harness.chat(Bodies.stream(includeUsage: true))
        #expect(!streamed.text.contains("prompt_tokens_details"))
        await harness.server.stop()
    }
}
