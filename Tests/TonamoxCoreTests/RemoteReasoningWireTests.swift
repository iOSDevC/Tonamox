import Foundation
import Synchronization
import XCTest
@testable import TonamoxCore

/// `RemoteRequest.reasoning` per provider dialect, through `makeRequest` only (no network), and its cache key.
@MainActor
final class RemoteReasoningWireTests: XCTestCase {
    private static let fakeKey = "test-not-a-real-key"
    private static let endpoint = URL(string: "https://api.example.test/v1")!

    private func openAIBody(
        _ provider: OpenAICompatibleProvider, _ reasoning: RemoteReasoning?
    ) throws -> [String: Any] {
        let request = try provider.makeRequest(RemoteRequest(
            model: "m", messages: [["role": "user", "content": "hola"]], maxTokens: 200, reasoning: reasoning))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private func anthropicBody(
        model: String, _ reasoning: RemoteReasoning?, maxTokens: Int = 10_000
    ) throws -> [String: Any] {
        let request = try AnthropicProvider(apiKey: Self.fakeKey).makeRequest(RemoteRequest(
            model: model, messages: [["role": "user", "content": "hola"]], maxTokens: maxTokens, temperature: 0.3,
            reasoning: reasoning))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private func provider(
        _ wire: OpenAICompatibleProvider.ReasoningWire, defaultReasoning: RemoteReasoning? = nil,
        extraBodyFields: [String: String] = [:]
    ) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(
            id: "cloud.test", displayName: "Test", baseURL: Self.endpoint, apiKey: Self.fakeKey,
            extraBodyFields: extraBodyFields, reasoningDialect: wire, defaultReasoning: defaultReasoning)
    }

    private static let baseKeys: Set<String> = [
        "model", "messages", "max_tokens", "stream", "stream_options", "temperature",
    ]

    // MARK: - OpenAI-compatible dialects

    func testOmittedWireSendsNoReasoningField() throws {
        let sent = try openAIBody(provider(.omitted), RemoteReasoning(thinking: false, effort: "high"))
        XCTAssertEqual(Set(sent.keys), Self.baseKeys)
        XCTAssertEqual(provider(.omitted, defaultReasoning: RemoteReasoning(thinking: false)).cacheIdentity,
                       "cloud.test@https://api.example.test:443/v1")
    }

    func testVeniceSendsTheEffortAsReasoningEffort() throws {
        let sent = try openAIBody(provider(.venice), RemoteReasoning(effort: "none"))
        XCTAssertEqual(sent["reasoning_effort"] as? String, "none")
        XCTAssertNil(sent["venice_parameters"])
    }

    func testVeniceEffortWinsOverThinkingOff() throws {
        let sent = try openAIBody(provider(.venice), RemoteReasoning(thinking: false, effort: "low"))
        XCTAssertEqual(sent["reasoning_effort"] as? String, "low")
        XCTAssertNil(sent["venice_parameters"])
    }

    func testVeniceThinkingOffWithoutEffortDisablesThinking() throws {
        let sent = try openAIBody(provider(.venice), RemoteReasoning(thinking: false))
        let parameters = try XCTUnwrap(sent["venice_parameters"] as? [String: Any])
        XCTAssertEqual(parameters["disable_thinking"] as? Bool, true)
        XCTAssertNil(sent["reasoning_effort"])
    }

    func testVeniceThinkingOnWithoutEffortKeepsTheModelDefault() throws {
        XCTAssertEqual(Set(try openAIBody(provider(.venice), RemoteReasoning(thinking: true)).keys), Self.baseKeys)
        XCTAssertEqual(Set(try openAIBody(provider(.venice), nil).keys), Self.baseKeys)
    }

    func testDeepSeekThinkingOffSendsDisabledAndNoEffort() throws {
        let sent = try openAIBody(
            provider(.reasoningEffortWithThinkingObject), RemoteReasoning(thinking: false, effort: "high"))
        XCTAssertEqual((sent["thinking"] as? [String: Any])?["type"] as? String, "disabled")
        XCTAssertNil(sent["reasoning_effort"])
    }

    func testDeepSeekThinkingOnSendsEnabledAndTheEffort() throws {
        let sent = try openAIBody(
            provider(.reasoningEffortWithThinkingObject), RemoteReasoning(thinking: true, effort: "max"))
        XCTAssertEqual((sent["thinking"] as? [String: Any])?["type"] as? String, "enabled")
        XCTAssertEqual(sent["reasoning_effort"] as? String, "max")
    }

    func testDeepSeekDefaultReasoningAppliesWhenTheRequestHasNone() throws {
        let deepSeek = provider(.reasoningEffortWithThinkingObject, defaultReasoning: RemoteReasoning(thinking: false))
        let byDefault = try openAIBody(deepSeek, nil)
        XCTAssertEqual((byDefault["thinking"] as? [String: Any])?["type"] as? String, "disabled")

        let chosen = try openAIBody(deepSeek, RemoteReasoning(thinking: true, effort: "high"))
        XCTAssertEqual((chosen["thinking"] as? [String: Any])?["type"] as? String, "enabled")
        XCTAssertEqual(chosen["reasoning_effort"] as? String, "high")
    }

    func testEffortWireSendsOnlyTheTopLevelEffort() throws {
        let sent = try openAIBody(provider(.reasoningEffort), RemoteReasoning(thinking: true, effort: "low"))
        XCTAssertEqual(sent["reasoning_effort"] as? String, "low")
        XCTAssertEqual(Set(sent.keys), Self.baseKeys.union(["reasoning_effort"]))
    }

    func testEffortWireSendsNothingWithoutAnEffortOrWithThinkingOff() throws {
        XCTAssertEqual(Set(try openAIBody(provider(.reasoningEffort), RemoteReasoning(thinking: true)).keys),
                       Self.baseKeys)
        XCTAssertEqual(Set(try openAIBody(provider(.reasoningEffort), RemoteReasoning(thinking: false, effort: "low"))
            .keys), Self.baseKeys)
        XCTAssertEqual(Set(try openAIBody(provider(.reasoningEffort), nil).keys), Self.baseKeys)
    }

    func testEffortWireDefaultAppliesWhenTheRequestHasNoneAndKeysTheCache() throws {
        let zAI = provider(.reasoningEffort, defaultReasoning: RemoteReasoning(effort: "low"),
                           extraBodyFields: ["reasoning_effort": "max"])
        XCTAssertEqual(try openAIBody(zAI, nil)["reasoning_effort"] as? String, "low")
        XCTAssertEqual(try openAIBody(zAI, RemoteReasoning(effort: "high"))["reasoning_effort"] as? String, "high")
        XCTAssertEqual(zAI.cacheIdentity,
                       "cloud.test@https://api.example.test:443/v1+reasoning_effort=max#reasoningEffort/r-3:low")
        XCTAssertNil(zAI.cacheKeyReasoning(RemoteReasoning(effort: "low")))
        XCTAssertEqual(zAI.cacheKeyReasoning(RemoteReasoning(effort: "max")), RemoteReasoning(effort: "max"))
    }

    func testAWrittenReasoningDropsTheExtraFieldItOwns() throws {
        let deepSeek = provider(.reasoningEffortWithThinkingObject, defaultReasoning: RemoteReasoning(thinking: false),
                                extraBodyFields: ["reasoning_effort": "none", "prompt_mode": "x"])
        let sent = try openAIBody(deepSeek, nil)
        XCTAssertNil(sent["reasoning_effort"], "the legacy preset field must not ride along with thinking disabled")
        XCTAssertEqual(sent["prompt_mode"] as? String, "x")
    }

    func testExtraFieldsStayWhenTheWireWritesNothing() throws {
        let venice = provider(.venice, extraBodyFields: ["reasoning_effort": "none"])
        XCTAssertEqual(try openAIBody(venice, nil)["reasoning_effort"] as? String, "none")
    }

    func testWireAndDefaultReasoningKeyTheProviderIdentity() {
        let base = "cloud.test@https://api.example.test:443/v1"
        XCTAssertEqual(provider(.venice).cacheIdentity, base + "#venice")
        XCTAssertEqual(
            provider(.reasoningEffortWithThinkingObject, defaultReasoning: RemoteReasoning(thinking: false))
                .cacheIdentity,
            base + "#reasoningEffortWithThinkingObject/r0-")
    }

    // MARK: - Anthropic

    private func thinkingType(_ body: [String: Any]) -> String? {
        (body["thinking"] as? [String: Any])?["type"] as? String
    }

    private func effort(_ body: [String: Any]) -> String? {
        (body["output_config"] as? [String: Any])?["effort"] as? String
    }

    func testSonnet55OffIsBetweenToolsWithEffortAndNoSampling() throws {
        let sent = try anthropicBody(model: "claude-sonnet-5-5", RemoteReasoning(thinking: false, effort: "high"))
        XCTAssertEqual(thinkingType(sent), "between_tools")
        XCTAssertEqual(effort(sent), "high")
        XCTAssertNil(sent["temperature"])
    }

    func testOpus55NeverSendsThinkingButTakesEffort() throws {
        let off = try anthropicBody(model: "claude-opus-5-5", RemoteReasoning(thinking: false, effort: "max"))
        XCTAssertNil(off["thinking"], "disabled is a 400 on a locked-on model")
        XCTAssertEqual(effort(off), "max")
        XCTAssertNil(try anthropicBody(model: "claude-opus-5-5", RemoteReasoning(thinking: true))["thinking"])
    }

    func testOpus5AndHaiku55TurnOffWithDisabled() throws {
        XCTAssertEqual(thinkingType(try anthropicBody(model: "claude-opus-5", RemoteReasoning(thinking: false))),
                       "disabled")
        XCTAssertEqual(
            thinkingType(try anthropicBody(model: "claude-opus-5-20260301", RemoteReasoning(thinking: false))),
            "disabled", "a dated snapshot of Opus 5")
        XCTAssertEqual(thinkingType(try anthropicBody(model: "claude-haiku-5-5", RemoteReasoning(thinking: false))),
                       "disabled")
        XCTAssertNil(try anthropicBody(model: "claude-opus-5", RemoteReasoning(thinking: true))["thinking"])
    }

    func testOpus47And48NeedExplicitAdaptiveAndNeverTakeTemperature() throws {
        for model in ["claude-opus-4-7", "claude-opus-4-8"] {
            let on = try anthropicBody(model: model, RemoteReasoning(thinking: true, effort: "xhigh"))
            XCTAssertEqual(thinkingType(on), "adaptive", model)
            XCTAssertEqual(effort(on), "xhigh", model)
            XCTAssertNil(on["temperature"], model)
            XCTAssertNil(try anthropicBody(model: model, nil)["temperature"], "\(model) rejects sampling parameters")
            XCTAssertEqual(thinkingType(try anthropicBody(model: model, RemoteReasoning(thinking: false))), "disabled")
        }
    }

    func testOpus46OmitsTemperatureOnlyWhileThinking() throws {
        let on = try anthropicBody(model: "claude-opus-4-6", RemoteReasoning(thinking: true))
        XCTAssertEqual(thinkingType(on), "adaptive")
        XCTAssertNil(on["temperature"])

        let off = try anthropicBody(model: "claude-sonnet-4-6", RemoteReasoning(thinking: false, effort: "low"))
        XCTAssertEqual(thinkingType(off), "disabled")
        XCTAssertEqual(effort(off), "low")
        XCTAssertEqual(try XCTUnwrap(off["temperature"] as? Double), 0.3, accuracy: 1e-6)
    }

    func testSonnet45ThinkingIsABudgetAndNoEffortField() throws {
        let sent = try anthropicBody(
            model: "claude-sonnet-4-5-20250929", RemoteReasoning(thinking: true, effort: "medium"), maxTokens: 6000)
        let thinking = try XCTUnwrap(sent["thinking"] as? [String: Any])
        XCTAssertEqual(thinking["type"] as? String, "enabled")
        XCTAssertEqual(thinking["budget_tokens"] as? Int, 4096)
        XCTAssertNil(sent["output_config"], "Sonnet 4.5 rejects output_config.effort")
        XCTAssertNil(sent["temperature"])
    }

    func testOpus45BudgetStaysUnderMaxTokensAndTakesEffort() throws {
        let sent = try anthropicBody(model: "claude-opus-4-5", RemoteReasoning(thinking: true, effort: "high"),
                                     maxTokens: 3000)
        XCTAssertEqual((sent["thinking"] as? [String: Any])?["budget_tokens"] as? Int, 2999)
        XCTAssertEqual(effort(sent), "high")
    }

    func testA45BudgetBelowTheMinimumRequestsNoThinking() throws {
        let sent = try anthropicBody(model: "claude-haiku-4-5", RemoteReasoning(thinking: true), maxTokens: 1000)
        XCTAssertNil(sent["thinking"])
        XCTAssertNotNil(sent["temperature"])
    }

    func testUnknownClaudeModelGetsNoReasoningField() throws {
        for model in ["claude-3-7-sonnet-latest", "claude-opus-5-1", "claude-sonnet-4-5-preview"] {
            let sent = try anthropicBody(model: model, RemoteReasoning(thinking: false, effort: "low"))
            XCTAssertNil(sent["thinking"], model)
            XCTAssertNil(sent["output_config"], model)
        }
    }

    /// Same ids and verdicts as TerminalBridgeKit's `remoteTableAgreesWithCoreAnthropicMatching`: the app must not
    /// offer a control Core never sends.
    static let anthropicIDsSharedWithTheKit: [(model: String, known: Bool)] = [
        ("claude-fable-5-2", true), ("claude-fable-5-1", true), ("claude-mythos-5-1", true), ("claude-fable-5", true),
        (" Claude-Haiku-4-5 ", true), ("claude-opus-4-7-20260101", true), ("claude-opus-5-5", true),
        ("claude-opus-5-1", false), ("claude-sonnet-4-5-preview", false), ("claude-fable-6", false),
        ("claude-3-opus", false),
    ]

    func testAnthropicMatchingAgreesWithTheKitTable() throws {
        for (model, known) in Self.anthropicIDsSharedWithTheKit {
            XCTAssertEqual(AnthropicProvider.reasoningProfile(model) != nil, known, model)
        }
        let fable = try anthropicBody(model: "claude-fable-5-2", RemoteReasoning(effort: "max"))
        XCTAssertEqual(effort(fable), "max")
    }

    // MARK: - Allowance and cache key

    func testOutputAllowanceFollowsTheEffort() {
        XCTAssertEqual(RemoteReasoning(thinking: false, effort: "high").outputAllowance, 0)
        XCTAssertEqual(RemoteReasoning(effort: "none").outputAllowance, 0)
        XCTAssertEqual(RemoteReasoning(effort: "minimal").outputAllowance, 1024)
        XCTAssertEqual(RemoteReasoning(effort: "low").outputAllowance, 1024)
        XCTAssertEqual(RemoteReasoning(effort: "medium").outputAllowance, 4096)
        XCTAssertEqual(RemoteReasoning(effort: "high").outputAllowance, 8192)
        XCTAssertEqual(RemoteReasoning(effort: "max").outputAllowance, 8192)
        XCTAssertEqual(RemoteReasoning(thinking: true).outputAllowance, 8192)
    }

    func testReasoningIsPartOfTheResponseCacheKey() {
        let cache = ResponseCache()
        let payload = EscalationPayload(
            systemPrompt: nil, userMessage: "q", maxTokens: 64, redactionEnabled: false, redactedPIICount: 0,
            compression: ContextCompressor().compress(context: "", question: "q", budgetTokens: 256))
        cache.insert("plain", provider: "p", model: "m", payload: payload)
        cache.insert("off", provider: "p", model: "m", payload: payload, reasoning: RemoteReasoning(thinking: false))

        XCTAssertEqual(cache.lookup(provider: "p", model: "m", payload: payload), "plain")
        XCTAssertEqual(cache.lookup(provider: "p", model: "m", payload: payload,
                                    reasoning: RemoteReasoning(thinking: false)), "off")
        XCTAssertNil(cache.lookup(provider: "p", model: "m", payload: payload,
                                  reasoning: RemoteReasoning(thinking: false, effort: "low")))
    }

    func testReasoningReachesTheProviderAndSplitsTheCache() async throws {
        let provider = ReasoningCapturingProvider()
        let target = RemoteTarget(provider: provider, modelID: "m", contextLength: 8192, origin: .cloud)
        let escalator = HybridEscalator(ledger: CostLedger())
        let payload = escalator.preparePayload(for: target, context: "", question: "q \(UUID().uuidString)")
        let high = RemoteReasoning(thinking: true, effort: "high")

        let cold = try await escalator.escalate(payload, to: target, reasoning: high)
        let warm = try await escalator.escalate(payload, to: target, reasoning: high)
        let other = try await escalator.escalate(payload, to: target, reasoning: RemoteReasoning(thinking: false))
        let none = try await escalator.escalate(payload, to: target)

        XCTAssertFalse(cold.fromCache)
        XCTAssertTrue(warm.fromCache)
        XCTAssertFalse(other.fromCache)
        XCTAssertFalse(none.fromCache)
        XCTAssertEqual(provider.seen(), [high, RemoteReasoning(thinking: false), nil])
    }

    func testRouteAndEscalatePassesTheReasoning() async throws {
        let provider = ReasoningCapturingProvider()
        let target = RemoteTarget(provider: provider, modelID: "m", contextLength: 8192,
                                  origin: .localNetwork(.llamaServer))
        _ = try await HybridEscalator(ledger: CostLedger()).routeAndEscalate(
            policy: EscalationPolicy(mode: .askEachTime), context: "short", question: "q \(UUID().uuidString)",
            localAnswer: "I'm not sure, I cannot help with that.", consent: AllowAllGate(),
            targets: [target], reasoning: RemoteReasoning(effort: "low"))
        XCTAssertEqual(provider.seen(), [RemoteReasoning(effort: "low")])
    }

    func testReasoningThatWritesNoFieldButDropsTheDefaultKeysApart() {
        let deepSeek = provider(.reasoningEffortWithThinkingObject, defaultReasoning: RemoteReasoning(thinking: false))
        XCTAssertEqual(deepSeek.cacheKeyReasoning(RemoteReasoning()), RemoteReasoning())
        XCTAssertNil(deepSeek.cacheKeyReasoning(RemoteReasoning(thinking: false, effort: "high")),
                     "the same body as the default")

        let venice = provider(.venice, defaultReasoning: RemoteReasoning(thinking: false))
        XCTAssertEqual(venice.cacheKeyReasoning(RemoteReasoning(thinking: true)), RemoteReasoning(thinking: true))
        XCTAssertNil(provider(.venice).cacheKeyReasoning(RemoteReasoning(thinking: true)))
    }

    func testBundledProvidersKeyOnlyTheReasoningTheySend() {
        let reasoning = RemoteReasoning(thinking: false)
        func key(_ provider: any RemoteLLMProvider, model: String = "m") -> RemoteReasoning? {
            HybridEscalator.cacheKeyReasoning(
                reasoning, target: RemoteTarget(provider: provider, modelID: model, origin: .cloud))
        }
        XCTAssertNil(key(provider(.omitted)), "a server that gets no reasoning field answers the same request")
        XCTAssertNil(key(provider(.reasoningEffortWithThinkingObject, defaultReasoning: reasoning)),
                     "the default is already in cacheIdentity")
        XCTAssertEqual(key(provider(.venice)), reasoning)
        XCTAssertNil(key(AnthropicProvider(apiKey: Self.fakeKey), model: "claude-3-7-sonnet-latest"))
        XCTAssertEqual(key(AnthropicProvider(apiKey: Self.fakeKey), model: "claude-opus-4-7"), reasoning)
        XCTAssertEqual(key(ReasoningCapturingProvider()), reasoning)
    }
}

private struct AllowAllGate: ConsentGate {
    func requestConsent(target: RemoteTarget, preview: CompressionResult, projectedCostUSD: Decimal?) async -> Bool {
        true
    }
}

private final class ReasoningCapturingProvider: RemoteLLMProvider, Sendable {
    let id = "test.reasoning"
    let displayName = "Reasoning"
    let retentionNote = "test"
    private let requests = Mutex<[RemoteReasoning?]>([])

    func seen() -> [RemoteReasoning?] { requests.withLock { $0 } }

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        requests.withLock { $0.append(request.reasoning) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.token("ok"))
            continuation.yield(.usage(TokenUsage(inputTokens: 1, outputTokens: 1)))
            continuation.finish()
        }
    }
}
