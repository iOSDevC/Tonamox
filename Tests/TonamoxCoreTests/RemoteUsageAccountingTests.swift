import Foundation
import Synchronization
import XCTest
@testable import TonamoxCore

/// Header allow-list, usage completeness and the escalator's ledger record (feat-057). Every body and header set here
/// is doc-derived (docs.venice.ai and platform.claude.com, read 2026-12-01), not a recorded capture.
@MainActor
final class RemoteUsageAccountingTests: XCTestCase {

    // MARK: Header capture

    func testOnlyAllowListedHeadersReachTheUsageWhateverTheirCase() async throws {
        let usage = try await veniceUsage(status: 200, headers: [
            "X-Venice-Balance-USD": "4.5742",
            "x-venice-balance-diem": "0",
            "X-RateLimit-Remaining-Requests": "48",
            "Authorization": "Bearer sk-should-never-appear",
            "Set-Cookie": "session=secret",
            "X-Unlisted": "1",
        ], body: Fixtures.veniceStreamWithUsageAndCost)

        let info = try XCTUnwrap(usage.responseInfo)
        XCTAssertEqual(info.statusCode, 200)
        XCTAssertEqual(info.value("x-venice-balance-usd"), "4.5742")
        XCTAssertEqual(info.value("X-RATELIMIT-REMAINING-REQUESTS"), "48")
        XCTAssertEqual(Set(info.headers.keys),
                       ["x-venice-balance-usd", "x-venice-balance-diem", "x-ratelimit-remaining-requests"])
        XCTAssertFalse(info.headers.values.contains { $0.contains("secret") })
    }

    func testResponseInfoIsLeftOutOfEquality() {
        let plain = TokenUsage(inputTokens: 5, outputTokens: 3)
        let withInfo = TokenUsage(inputTokens: 5, outputTokens: 3,
                                  responseInfo: RemoteResponseInfo(statusCode: 200, headers: ["request-id": "r"]))
        XCTAssertEqual(plain, withInfo)
        XCTAssertEqual(plain.hashValue, withInfo.hashValue)
        XCTAssertNotEqual(plain, TokenUsage(inputTokens: 5, outputTokens: 3, providerCost: ReportedCost(usd: 1)))
    }

    func testTheAllowListHasNoWildcardAndNamesBothProviders() {
        let names = RemoteResponseInfo.allowedHeaders
        XCTAssertFalse(names.contains { $0.contains("*") })
        XCTAssertTrue(names.contains("anthropic-ratelimit-output-tokens-reset"))
        XCTAssertTrue(names.contains("x-ratelimit-reset-tokens"))
        XCTAssertFalse(names.contains("authorization"))
        XCTAssertFalse(names.contains("set-cookie"))
        XCTAssertEqual(RemoteResponseInfo(statusCode: 200, headers: ["Cookie": "x"]).headers, [:])
    }

    func testAnErrorStatusStillThrowsWithTheProviderBody() async throws {
        do {
            _ = try await veniceUsage(status: 402, headers: ["CF-RAY": "8f00"], body: Fixtures.venice402Balance)
            XCTFail("a 402 must throw")
        } catch TonamoxError.remoteFailed(let status, let body) {
            XCTAssertEqual(status, 402)
            XCTAssertTrue(body.contains("INSUFFICIENT_BALANCE"))
        }
    }

    // MARK: Venice cost

    func testVeniceStreamCarriesTheReportedCostAndReasoningTokens() async throws {
        let usage = try await veniceUsage(status: 200, headers: [:], body: Fixtures.veniceStreamWithUsageAndCost)
        XCTAssertEqual(usage.inputTokens, 1240)
        XCTAssertEqual(usage.outputTokens, 380)
        XCTAssertEqual(usage.cachedInputTokens, 900)
        XCTAssertEqual(usage.reasoningTokens, 120)
        XCTAssertEqual(usage.providerCost, ReportedCost(usd: Decimal(string: "0.0042")!, diem: 0))
    }

    func testACostChunkAfterTheUsageChunkIsAttachedToTheUsage() async throws {
        let usage = try await veniceUsage(status: 200, headers: [:], body: Fixtures.veniceStreamCostAfterUsage)
        XCTAssertEqual(usage.providerCost?.diem, Decimal(string: "0.12"))
        XCTAssertEqual(usage.inputTokens, 10)
    }

    func testAStreamWithoutCostLeavesItNil() async throws {
        let usage = try await veniceUsage(status: 200, headers: [:], body: Fixtures.veniceStreamUsageOnly)
        XCTAssertNil(usage.providerCost)
        XCTAssertEqual(usage.outputTokens, 5)
    }

    func testAMalformedCostDoesNotDropTheText() async throws {
        let events = try await collect(veniceProvider(status: 200, headers: [:], body: Fixtures.veniceStreamBadCost))
        XCTAssertEqual(events.tokens, "Hola")
        XCTAssertNil(events.usage?.providerCost)
    }

    @MainActor
    func testANegativeCostIsIgnoredAndTheTablePricesTheCall() async throws {
        let usage = try await veniceUsage(status: 200, headers: [:], body: Fixtures.veniceStreamNegativeCost)
        XCTAssertNil(usage.providerCost)
        let ledger = CostLedger()
        ledger.setPrice(TokenPrice(inputUSDPerMillion: 1_000_000, outputUSDPerMillion: 1_000_000), provider: "p")
        let entry = ledger.record(provider: "p", usage: usage, origin: .cloud, compressionRatio: nil)
        XCTAssertEqual(entry.costUSD, 8)
        XCTAssertEqual(entry.costOrigin, .priceTable)
    }

    func testVeniceNonStreamCompletionCarriesCostAndHeaders() async throws {
        let provider = veniceProvider(status: 200, headers: ["x-venice-balance-usd": "10.00"],
                                      body: Fixtures.veniceCompletion, streaming: false)
        let events = try await collect(provider)
        XCTAssertEqual(events.tokens, "Hola")
        let usage = try XCTUnwrap(events.usage)
        XCTAssertEqual(usage.providerCost, ReportedCost(usd: Decimal(string: "0.0021")!, diem: Decimal(string: "0.5")!))
        XCTAssertEqual(usage.responseInfo?.value("x-venice-balance-usd"), "10.00")
    }

    // MARK: Anthropic usage and errors

    func testAnthropicFoldsCacheFieldsIntoTheInputTotal() async throws {
        let events = try await collect(anthropicProvider(status: 200, headers: [
            "anthropic-ratelimit-requests-remaining": "48", "request-id": "req_01",
        ], body: Fixtures.anthropicStreamWithCache))
        let usage = try XCTUnwrap(events.usage)
        XCTAssertEqual(usage.inputTokens, 100 + 2000 + 3000)
        XCTAssertEqual(usage.cachedInputTokens, 3000)
        XCTAssertEqual(usage.cacheWriteInputTokens, 2000)
        XCTAssertEqual(usage.outputTokens, 503)
        XCTAssertEqual(usage.reasoningTokens, 200)
        XCTAssertEqual(usage.responseInfo?.value("anthropic-ratelimit-requests-remaining"), "48")
        XCTAssertEqual(events.tokens, "Hola")
    }

    func testAnthropicMidStreamErrorFailsTheTurn() async throws {
        do {
            _ = try await collect(anthropicProvider(status: 200, headers: [:], body: Fixtures.anthropicOverloaded))
            XCTFail("an overloaded_error event must fail the stream")
        } catch TonamoxError.remoteFailed(let status, let body) {
            XCTAssertEqual(status, -1)
            XCTAssertTrue(body.contains("overloaded_error"))
        }
    }

    // MARK: Ledger and escalator

    func testReportedCostBeatsThePriceTable() {
        let ledger = CostLedger()
        ledger.setPrice(TokenPrice(inputUSDPerMillion: 1_000_000, outputUSDPerMillion: 1_000_000), provider: "p")
        let entry = ledger.record(
            provider: "p", usage: TokenUsage(inputTokens: 10, outputTokens: 10,
                                             providerCost: ReportedCost(usd: Decimal(string: "0.01")!, diem: 2)),
            origin: .cloud, compressionRatio: nil)
        XCTAssertEqual(entry.costUSD, Decimal(string: "0.01"))
        XCTAssertEqual(entry.reportedCostDiem, 2)
        XCTAssertEqual(entry.costOrigin, .reported)
        XCTAssertEqual(ledger.sessionCostUSD, Decimal(string: "0.01"))
    }

    func testCostSourceFollowsTheStoredFields() {
        let ledger = CostLedger()
        ledger.setPrice(TokenPrice(inputUSDPerMillion: 1, outputUSDPerMillion: 1), provider: "priced")
        let table = ledger.record(provider: "priced", usage: TokenUsage(inputTokens: 1, outputTokens: 1),
                                  origin: .cloud, compressionRatio: nil)
        let estimate = ledger.record(provider: "priced", usage: nil,
                                     estimatedUsage: TokenUsage(inputTokens: 1, outputTokens: 1),
                                     origin: .cloud, compressionRatio: nil)
        let unknown = ledger.record(provider: "unpriced", usage: TokenUsage(inputTokens: 1, outputTokens: 1),
                                    origin: .cloud, compressionRatio: nil)
        let local = ledger.record(provider: "unpriced", usage: TokenUsage(
            inputTokens: 1, outputTokens: 1, providerCost: ReportedCost(usd: 5)),
                                  origin: .localNetwork(.llamaServer), compressionRatio: nil)
        XCTAssertEqual(table.costOrigin, .priceTable)
        XCTAssertEqual(estimate.costOrigin, .estimate)
        XCTAssertEqual(unknown.costOrigin, .unknown)
        XCTAssertEqual(local.costOrigin, .localNetwork)
        XCTAssertEqual(local.costUSD, 0, "the user's own machine is free even if it reports a cost")
    }

    func testSessionCostPerProviderExcludesOtherProviders() {
        let ledger = CostLedger()
        ledger.record(provider: "a", usage: TokenUsage(inputTokens: 1, outputTokens: 1, providerCost: ReportedCost(usd: 1)),
                      origin: .cloud, compressionRatio: nil)
        ledger.record(provider: "b", usage: TokenUsage(inputTokens: 1, outputTokens: 1, providerCost: ReportedCost(usd: 2)),
                      origin: .cloud, compressionRatio: nil)
        XCTAssertEqual(ledger.sessionCostUSD(provider: "a"), 1)
        XCTAssertEqual(ledger.sessionCostUSD, 3)
        let before = ledger.sessionID
        ledger.startNewSession()
        XCTAssertNotEqual(ledger.sessionID, before)
        XCTAssertEqual(ledger.sessionCostUSD(provider: "a"), 0)
    }

    func testOneEscalationIsExactlyOneRecordAndACacheHitIsNone() async throws {
        let ledger = CostLedger()
        let target = RemoteTarget(provider: ScriptedProvider(failAfterUsage: false), modelID: "m",
                                  contextLength: 8192, origin: .cloud)
        let escalator = HybridEscalator(ledger: ledger)
        let payload = escalator.preparePayload(for: target, context: "", question: "q \(UUID().uuidString)")

        let first = try await escalator.escalate(payload, to: target)
        XCTAssertEqual(ledger.records.count, 1)
        XCTAssertEqual(first.costRecord?.id, ledger.records.last?.id)
        XCTAssertEqual(first.costRecord?.costOrigin, .reported)
        XCTAssertEqual(first.responseInfo?.statusCode, 200)

        let cached = try await escalator.escalate(payload, to: target)
        XCTAssertTrue(cached.fromCache)
        XCTAssertNil(cached.costRecord)
        XCTAssertNil(escalator.lastRecord)
        XCTAssertEqual(ledger.records.count, 1, "a response-cache hit records nothing")
    }

    func testAFailureAfterUsageKeepsItsRecordReadable() async throws {
        let ledger = CostLedger()
        let target = RemoteTarget(provider: ScriptedProvider(failAfterUsage: true), modelID: "m",
                                  contextLength: 8192, origin: .cloud)
        let escalator = HybridEscalator(ledger: ledger)
        let payload = escalator.preparePayload(for: target, context: "", question: "q \(UUID().uuidString)")
        do {
            _ = try await escalator.escalate(payload, to: target)
            XCTFail("the scripted provider throws")
        } catch TonamoxError.remoteFailed {}
        XCTAssertEqual(ledger.records.count, 1)
        XCTAssertEqual(escalator.lastRecord?.id, ledger.records.last?.id)
        XCTAssertEqual(escalator.lastRecord?.costUSD, Decimal(string: "0.5"))
    }

    func testTheDefaultClaudeModelIsCurrentAndPriced() {
        XCTAssertEqual(RemoteTarget.defaultAnthropicModel, "claude-sonnet-5-5")
        XCTAssertEqual(CostLedger().price(provider: "cloud.anthropic", model: RemoteTarget.defaultAnthropicModel),
                       TokenPrice(inputUSDPerMillion: 2, outputUSDPerMillion: 10))
    }

    // MARK: Helpers

    private struct Collected {
        var tokens = ""
        var usage: TokenUsage?
    }

    private func veniceProvider(status: Int, headers: [String: String], body: String, streaming: Bool = true)
        -> OpenAICompatibleProvider {
        var provider = OpenAICompatibleProvider(
            id: "cloud.venice", displayName: "Venice AI", baseURL: URL(string: "https://api.venice.ai/api/v1")!,
            apiKey: "sk-should-never-appear", streaming: streaming)
        provider.makeSession = { ScriptedHTTPProtocol.session(status: status, headers: headers, body: body) }
        return provider
    }

    private func anthropicProvider(status: Int, headers: [String: String], body: String) -> AnthropicProvider {
        var provider = AnthropicProvider(apiKey: "sk-ant-should-never-appear")
        provider.makeSession = { ScriptedHTTPProtocol.session(status: status, headers: headers, body: body) }
        return provider
    }

    private func veniceUsage(status: Int, headers: [String: String], body: String) async throws -> TokenUsage {
        let collected = try await collect(veniceProvider(status: status, headers: headers, body: body))
        return try XCTUnwrap(collected.usage)
    }

    private func collect(_ provider: any RemoteLLMProvider) async throws -> Collected {
        var collected = Collected()
        let request = RemoteRequest(model: "m", messages: [["role": "user", "content": "hola"]])
        for try await event in provider.stream(request) {
            switch event {
            case .token(let text): collected.tokens += text
            case .reasoning: break
            case .usage(let usage): collected.usage = usage
            }
        }
        return collected
    }
}

/// Doc-derived bodies (shapes from the providers' reference pages, values invented).
private enum Fixtures {
    static let veniceStreamWithUsageAndCost = sse([
        #"{"choices":[{"delta":{"content":"Hola"}}]}"#,
        #"{"choices":[],"usage":{"prompt_tokens":1240,"completion_tokens":380,"prompt_tokens_details":{"cached_tokens":900},"completion_tokens_details":{"reasoning_tokens":120}},"cost":{"usd":0.0042,"diem":0}}"#,
    ])
    static let veniceStreamCostAfterUsage = sse([
        #"{"choices":[{"delta":{"content":"Hola"}}]}"#,
        #"{"choices":[],"usage":{"prompt_tokens":10,"completion_tokens":2}}"#,
        #"{"choices":[],"cost":{"usd":0,"diem":0.12}}"#,
    ])
    static let veniceStreamUsageOnly = sse([
        #"{"choices":[{"delta":{"content":"Hola"}}]}"#,
        #"{"choices":[],"usage":{"prompt_tokens":3,"completion_tokens":5}}"#,
    ])
    static let veniceStreamBadCost = sse([
        #"{"choices":[{"delta":{"content":"Hola"}}],"cost":"n/a"}"#,
        #"{"choices":[],"usage":{"prompt_tokens":3,"completion_tokens":5},"cost":{"usd":"x"}}"#,
    ])
    static let veniceStreamNegativeCost = sse([
        #"{"choices":[{"delta":{"content":"Hola"}}]}"#,
        #"{"choices":[],"usage":{"prompt_tokens":3,"completion_tokens":5},"cost":{"usd":-5,"diem":0}}"#,
    ])
    static let veniceCompletion = #"{"choices":[{"message":{"content":"Hola"}}],"usage":{"prompt_tokens":20,"completion_tokens":4},"cost":{"usd":0.0021,"diem":0.5}}"#
    static let venice402Balance = #"{"error":"Insufficient balance","code":"INSUFFICIENT_BALANCE"}"#
    static let anthropicStreamWithCache = [
        "event: message_start",
        #"data: {"type":"message_start","message":{"usage":{"input_tokens":100,"cache_creation_input_tokens":2000,"cache_read_input_tokens":3000,"output_tokens":1}}}"#,
        "",
        "event: content_block_delta",
        #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hola"}}"#,
        "",
        "event: message_delta",
        #"data: {"type":"message_delta","usage":{"output_tokens":503,"output_tokens_details":{"thinking_tokens":200}}}"#,
        "",
    ].joined(separator: "\n") + "\n"
    static let anthropicOverloaded = [
        "event: content_block_delta",
        #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Ho"}}"#,
        "",
        "event: error",
        #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#,
        "",
    ].joined(separator: "\n") + "\n"

    static func sse(_ chunks: [String]) -> String {
        chunks.map { "data: \($0)\n\n" }.joined() + "data: [DONE]\n\n"
    }
}

/// Answers with a fixed status, header set and body; no network.
private final class ScriptedHTTPProtocol: URLProtocol, @unchecked Sendable {
    private struct Script {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
    }

    private static let script = Mutex(Script())

    static func session(status: Int, headers: [String: String], body: String) -> URLSession {
        script.withLock { $0 = Script(status: status, headers: headers, body: body) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedHTTPProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let current = Self.script.withLock { $0 }
        let response = HTTPURLResponse(url: url, statusCode: current.status, httpVersion: "HTTP/1.1",
                                       headerFields: current.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(current.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Reports usage with a cost and response info, then either finishes or fails.
private struct ScriptedProvider: RemoteLLMProvider {
    let id = "test.scripted"
    let displayName = "Scripted"
    let retentionNote = "test"
    let failAfterUsage: Bool

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        let fails = failAfterUsage
        return AsyncThrowingStream { continuation in
            continuation.yield(.token("ok"))
            continuation.yield(.usage(TokenUsage(
                inputTokens: 1, outputTokens: 1, providerCost: ReportedCost(usd: Decimal(string: "0.5")!),
                responseInfo: RemoteResponseInfo(statusCode: 200, headers: ["x-venice-balance-usd": "3"]))))
            if fails {
                continuation.finish(throwing: TonamoxError.remoteFailed(-1, "dropped"))
            } else {
                continuation.finish()
            }
        }
    }
}
