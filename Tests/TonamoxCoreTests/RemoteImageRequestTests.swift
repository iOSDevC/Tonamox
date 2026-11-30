import Foundation
import Synchronization
import XCTest
@testable import TonamoxCore

/// An image attached to a remote turn: the OpenAI-compatible and Anthropic bodies, the cost estimate and the cache.
@MainActor
final class RemoteImageRequestTests: XCTestCase {
    private static let image = RemoteImage(data: Data([0xFF, 0xD8, 0xFF, 0xD9]))

    private func json(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    func testOpenAICompatibleSendsTextThenADataURL() throws {
        let provider = OpenAICompatibleProvider(id: "test.image", displayName: "Image",
                                                baseURL: URL(string: "http://127.0.0.1:9/v1")!)
        let request = try provider.makeRequest(RemoteRequest(
            model: "m", system: "sys", messages: [["role": "user", "content": "¿Qué pone?"]], image: Self.image))
        let messages = try XCTUnwrap(json(request)["messages"] as? [[String: Any]])

        XCTAssertEqual(messages.first?["content"] as? String, "sys", "the system message stays text")
        let parts = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual(parts.first?["type"] as? String, "text")
        XCTAssertEqual(parts.first?["text"] as? String, "¿Qué pone?")
        XCTAssertEqual(parts.last?["type"] as? String, "image_url")
        let url = try XCTUnwrap((parts.last?["image_url"] as? [String: Any])?["url"] as? String)
        XCTAssertEqual(url, "data:image/jpeg;base64," + Self.image.data.base64EncodedString())
    }

    func testOpenAICompatibleWithoutAnImageKeepsStringContent() throws {
        let provider = OpenAICompatibleProvider(id: "test.image", displayName: "Image",
                                                baseURL: URL(string: "http://127.0.0.1:9/v1")!)
        let request = try provider.makeRequest(RemoteRequest(model: "m", messages: [["role": "user", "content": "hi"]]))
        let messages = try XCTUnwrap(json(request)["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.last?["content"] as? String, "hi")
    }

    func testAnthropicSendsABase64ImageBlockBeforeTheText() throws {
        let provider = AnthropicProvider(apiKey: "test-not-a-real-key")
        let request = try provider.makeRequest(RemoteRequest(
            model: "claude-sonnet-4-5", system: "sys", messages: [["role": "user", "content": "¿Qué pone?"]],
            image: Self.image))
        let body = try json(request)
        XCTAssertEqual(body["system"] as? String, "sys")
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let parts = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual(parts.map { $0["type"] as? String }, ["image", "text"])
        let source = try XCTUnwrap(parts.first?["source"] as? [String: Any])
        XCTAssertEqual(source["type"] as? String, "base64")
        XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
        XCTAssertEqual(source["data"] as? String, Self.image.data.base64EncodedString())
        XCTAssertEqual(parts.last?["text"] as? String, "¿Qué pone?")
    }

    func testThePayloadPricesTheImage() {
        let target = RemoteTarget(provider: ImageCapturingProvider(), modelID: "m", contextLength: 8192, origin: .cloud)
        let escalator = HybridEscalator(ledger: CostLedger())
        let text = escalator.preparePayload(for: target, context: "", question: "q")
        let withImage = escalator.preparePayload(for: target, context: "", question: "q", image: Self.image)
        XCTAssertEqual(withImage.estimatedInputTokens - text.estimatedInputTokens, RemoteImage.estimatedInputTokens)
        XCTAssertEqual(withImage.image, Self.image)
    }

    func testATurnWithAnImageReachesTheProviderAndSkipsTheCache() async throws {
        let provider = ImageCapturingProvider()
        let target = RemoteTarget(provider: provider, modelID: "m", contextLength: 8192, origin: .cloud)
        let escalator = HybridEscalator(ledger: CostLedger())
        let payload = escalator.preparePayload(for: target, context: "", question: "q \(UUID().uuidString)",
                                               image: Self.image)

        let first = try await escalator.escalate(payload, to: target)
        let second = try await escalator.escalate(payload, to: target)

        XCTAssertFalse(first.fromCache)
        XCTAssertFalse(second.fromCache, "the cache keys on text only")
        XCTAssertEqual(provider.images(), [Self.image, Self.image])
    }
}

private final class ImageCapturingProvider: RemoteLLMProvider, Sendable {
    let id = "test.image-capture"
    let displayName = "Image capture"
    let retentionNote = "test"
    private let seen = Mutex<[RemoteImage?]>([])

    func images() -> [RemoteImage?] { seen.withLock { $0 } }

    func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        seen.withLock { $0.append(request.image) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.token("ok"))
            continuation.finish()
        }
    }
}
