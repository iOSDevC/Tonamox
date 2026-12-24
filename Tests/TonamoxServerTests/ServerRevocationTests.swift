import Foundation
import Testing
@testable import TonamoxServer
import TonamoxTestSupport

@Suite("Revoked clients", .serialized)
@MainActor
struct ServerRevocationTests {
    private static let longStream = Bodies.stream(extra: #""max_tokens":500"#)

    private func slowModel() -> ScriptedChatModel {
        ScriptedChatModel(pieces: Array(repeating: "tick ", count: 200), delay: .milliseconds(20))
    }

    private func rest(of client: RawHTTPClient) async throws -> String {
        defer { client.close() }
        return String(decoding: try await client.receiveAll(), as: UTF8.self)
    }

    private func expectCut(_ text: String, code: String = "invalid_api_key") {
        #expect(events(text).last?.contains(#""code":"\#(code)""#) == true)
        #expect(!text.contains("[DONE]"))
    }

    @Test func revokingAKeyEndsItsStream() async throws {
        let model = slowModel()
        let harness = try await ServerHarness.started(model: model)
        let (client, _) = try await harness.openStream(Self.longStream)
        _ = try await client.receive(until: "tick")
        harness.server.revoke(try #require(harness.key).client.id)
        expectCut(try await rest(of: client))
        #expect(await eventually { model.running == 0 })
        #expect(model.cancelled == 1)
        await harness.server.stop()
    }

    @Test func revokingAKeyAnswersItsPlainRequestWith401() async throws {
        let model = slowModel()
        let harness = try await ServerHarness.started(model: model)
        let request = Task { try await harness.chat(Bodies.chat(extra: #""max_tokens":500"#)) }
        #expect(await eventually { model.running == 1 })
        harness.server.revoke(try #require(harness.key).client.id)
        let response = try await request.value
        #expect(response.status == 401)
        #expect(errorCode(response) == "invalid_api_key")
        await harness.server.stop()
    }

    @Test func revokingAQueuedClientNeverStartsItAndLeavesTheOtherAlone() async throws {
        let model = slowModel()
        model.pieces = Array(repeating: "tick ", count: 40)
        let harness = try await ServerHarness.started(model: model)
        let other = try harness.server.issueAPIKey(label: "other")
        let (running, _) = try await harness.openStream(Self.longStream)
        _ = try await running.receive(until: "tick")
        let (queued, _) = try await harness.openStream(Self.longStream, key: other.secret)
        #expect(await eventually { model.turnstile?.queuedCount == 1 })
        harness.server.revoke(other.client.id)
        expectCut(try await rest(of: queued))
        #expect(try await rest(of: running).contains("[DONE]"))
        #expect(model.started == 1)
        await harness.server.stop()
    }

    @Test(arguments: [true, false])
    func revokingAClientWithARunningAndAQueuedReplyStartsNeither(streams: Bool) async throws {
        let model = slowModel()
        let harness = try await ServerHarness.started(model: model)
        let (running, _) = try await harness.openStream(Self.longStream)
        _ = try await running.receive(until: "tick")
        let body = streams ? Self.longStream : Bodies.chat()
        let queued = Task { try await harness.chat(body) }
        #expect(await eventually { model.turnstile?.queuedCount == 1 })
        harness.server.revoke(try #require(harness.key).client.id)
        expectCut(try await rest(of: running))
        let second = try await queued.value
        #expect(second.text.contains(#""code":"invalid_api_key""#))
        #expect(await eventually { model.turnstile?.isBusy == false })
        #expect(model.started == 1, "the freed turn went to the revoked client")
        await harness.server.stop()
    }

    @Test func aKeyRevokedWhileItsBodyArrivesGetsNoReply() async throws {
        let model = ScriptedChatModel()
        let harness = try await ServerHarness.started(model: model)
        let id = try #require(harness.key).client.id
        let response = try await harness.exchange(from: "127.0.0.1", harness.chatRequest(Bodies.chat())) {
            await harness.server.revoke(id)
        }
        #expect(response.status == 401)
        #expect(errorCode(response) == "invalid_api_key")
        #expect(model.started == 0)
        await harness.server.stop()
    }

    enum SessionEnd: CaseIterable {
        case revoke, disconnectAll, logout
    }

    @Test(arguments: SessionEnd.allCases)
    func endingABrowserSessionEndsItsStreamAndNoOther(how: SessionEnd) async throws {
        let model = slowModel()
        model.pieces = Array(repeating: "tick ", count: 40)
        let second = ScriptedChatModel(id: "second", pieces: Array(repeating: "tock ", count: 40),
                                       delay: .milliseconds(20))
        let harness = ServerHarness(model: model, extraModels: [second.served], pairing: FakePairingPresenter()) {
            $0.features = ServerHarness.browserFeatures
        }
        try await harness.start()
        harness.server.openPairingWindow()
        let token = try await harness.pairBrowser()
        let session = try #require(harness.server.pairedBrowsers.first).id
        let (browser, _) = try await harness.openStream(Self.longStream, key: token)
        _ = try await browser.receive(until: "tick")
        let (untouched, _) = try await harness.openStream(
            Bodies.chat(model: "second", extra: #""stream":true,"max_tokens":500"#))
        _ = try await untouched.receive(until: "tock")
        switch how {
        case .revoke: harness.server.revoke(session)
        case .disconnectAll: harness.server.disconnectAllSessions()
        case .logout:
            let request = "POST /api/session/logout HTTP/1.1\r\nHost: \(harness.host)\r\n"
                + "Authorization: Bearer \(token)\r\nContent-Length: 0\r\n\r\n"
            #expect(try await harness.raw(request).status == 200)
        }
        expectCut(try await rest(of: browser))
        #expect(try await rest(of: untouched).contains("[DONE]"))
        await harness.server.stop()
    }

    @Test func aTokenUsedFromAnotherAddressEndsItsStream() async throws {
        let harness = try await ServerHarness.browser(FakePairingPresenter())
        harness.model.pieces = Array(repeating: "tick ", count: 200)
        harness.model.delay = .milliseconds(20)
        let token = try await harness.pairBrowser()
        let (browser, _) = try await harness.openStream(Self.longStream, key: token)
        _ = try await browser.receive(until: "tick")
        let copied = "GET /api/session HTTP/1.1\r\nHost: \(harness.host)\r\nAuthorization: Bearer \(token)\r\n\r\n"
        #expect(try await harness.exchange(from: "127.0.0.2", copied).status == 401)
        expectCut(try await rest(of: browser))
        await harness.server.stop()
    }

    @Test func anExpiredBrowserSessionEndsItsStreamAsExpired() async throws {
        let harness = try await ServerHarness.browser(FakePairingPresenter())
        harness.model.pieces = Array(repeating: "tick ", count: 200)
        harness.model.delay = .milliseconds(20)
        let token = try await harness.pairBrowser()
        let (browser, _) = try await harness.openStream(Self.longStream, key: token)
        _ = try await browser.receive(until: "tick")
        harness.shiftClock(by: .seconds(31 * 60))
        #expect(try await harness.session(token).status == 401)
        expectCut(try await rest(of: browser), code: "expired_api_key")
        await harness.server.stop()
    }
}
