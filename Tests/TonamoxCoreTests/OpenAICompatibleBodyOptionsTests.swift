import Foundation
import XCTest
@testable import TonamoxCore

/// `OpenAICompatibleProvider`'s `sendsTemperature` and `extraBodyFields`, through `makeRequest` only: no network.
final class OpenAICompatibleBodyOptionsTests: XCTestCase {
    private static let fakeKey = "test-not-a-real-key"
    private static let endpoint = URL(string: "https://api.example.test/v1")!

    private func body(of provider: OpenAICompatibleProvider) throws -> [String: Any] {
        let request = try provider.makeRequest(
            RemoteRequest(model: "m", messages: [["role": "user", "content": "hola"]], maxTokens: 200, temperature: 0.3))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    func testDefaultsSendTemperatureAndNoExtraFields() throws {
        let provider = OpenAICompatibleProvider(id: "cloud.test", displayName: "Test", baseURL: Self.endpoint,
                                                apiKey: Self.fakeKey)
        let sent = try body(of: provider)
        XCTAssertTrue(provider.sendsTemperature)
        XCTAssertTrue(provider.extraBodyFields.isEmpty)
        XCTAssertEqual(Set(sent.keys), ["model", "messages", "max_tokens", "stream", "stream_options", "temperature"])
        XCTAssertEqual(provider.cacheIdentity, "cloud.test@https://api.example.test:443/v1")
    }

    func testTemperatureCanBeLeftOutFromTheInitializer() throws {
        let provider = OpenAICompatibleProvider(id: "cloud.test", displayName: "Test", baseURL: Self.endpoint,
                                                apiKey: Self.fakeKey, sendsTemperature: false)
        XCTAssertNil(try body(of: provider)["temperature"])
        XCTAssertFalse(provider.sendsTemperature)
    }

    func testExtraFieldsAreSentAndKeyTheCache() throws {
        let provider = OpenAICompatibleProvider(
            id: "cloud.test", displayName: "Test", baseURL: Self.endpoint, apiKey: Self.fakeKey,
            extraBodyFields: ["reasoning_effort": "none"])
        let sent = try body(of: provider)
        XCTAssertEqual(sent["reasoning_effort"] as? String, "none")
        XCTAssertEqual(sent["model"] as? String, "m")
        XCTAssertEqual(provider.cacheIdentity, "cloud.test@https://api.example.test:443/v1+reasoning_effort=none")
        XCTAssertFalse(provider.cacheIdentity.contains(Self.fakeKey))
    }

    func testCacheIdentityDistinguishesSeparatorsInValues() {
        let joined = OpenAICompatibleProvider(
            id: "cloud.test", displayName: "Test", baseURL: Self.endpoint, apiKey: Self.fakeKey,
            extraBodyFields: ["a": "b&c=d"])
        let split = OpenAICompatibleProvider(
            id: "cloud.test", displayName: "Test", baseURL: Self.endpoint, apiKey: Self.fakeKey,
            extraBodyFields: ["a": "b", "c": "d"])
        XCTAssertNotEqual(joined.cacheIdentity, split.cacheIdentity)
    }

    func testReservedFieldsAreNeverOverridden() throws {
        let provider = OpenAICompatibleProvider(
            id: "cloud.test", displayName: "Test", baseURL: Self.endpoint, apiKey: Self.fakeKey,
            sendsTemperature: false,
            extraBodyFields: ["model": "other", "stream": "false", "temperature": "2", "max_tokens": "9",
                              "messages": "x", "stream_options": "x", "prompt_mode": "reasoning"])
        let sent = try body(of: provider)
        XCTAssertEqual(provider.extraBodyFields, ["prompt_mode": "reasoning"])
        XCTAssertEqual(sent["model"] as? String, "m")
        XCTAssertEqual(sent["stream"] as? Bool, true)
        XCTAssertEqual(sent["max_tokens"] as? Int, 200)
        XCTAssertNil(sent["temperature"])
        XCTAssertEqual(sent["prompt_mode"] as? String, "reasoning")
    }

    func testGeminiPresetStillLeavesTemperatureOut() throws {
        let provider = try XCTUnwrap(
            RemoteTarget.gemini(apiKey: Self.fakeKey, model: "m").provider as? OpenAICompatibleProvider)
        XCTAssertFalse(provider.sendsTemperature)
        XCTAssertTrue(provider.extraBodyFields.isEmpty)
    }
}
