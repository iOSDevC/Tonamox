import Foundation
import Testing
@testable import TonamoxMCP

@Suite("Legacy era (initialize handshake) over stdio")
struct LegacyEraTests {
    private func initialize(_ pipes: PipeSession, version: JSONValue? = .string("2025-11-25")) async -> JSONValue? {
        var params: [String: JSONValue] = ["capabilities": .object([:]),
                                           "clientInfo": .object(["name": .string("t"), "version": .string("0")])]
        params["protocolVersion"] = version
        pipes.send(Wire.request(1, "initialize", params))
        return await pipes.next()
    }

    @Test func scriptedSession() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        let hello = try #require(await initialize(pipes))
        let result = try #require(hello["result"])
        #expect(result["protocolVersion"] == .string("2025-11-25"))
        #expect(result["capabilities"] == .object(["tools": .object([:])]))
        #expect(result["serverInfo"] == MCPProtocol.serverInfo)
        #expect(result["instructions"] == nil)
        #expect(result["resultType"] == nil)

        pipes.send(Wire.notification("notifications/initialized"))
        pipes.send(Wire.request(2, "tools/list"))
        let listed = try #require(await pipes.next())
        #expect(listed["result"]?["tools"] != nil)
        #expect(listed["result"]?["resultType"] == nil)
        #expect(listed["result"]?["ttlMs"] == nil)

        pipes.send(Wire.request(3, "tools/call", ["name": .string("instant")]))
        let called = try #require(await pipes.next())
        #expect(called.resultText == "instant ok")
        #expect(called["result"]?["resultType"] == nil)
        #expect(called["result"]?["_meta"] == nil)

        pipes.send(Wire.request(4, "ping"))
        #expect(await pipes.next()?["result"] == .object([:]))
        #expect(await pipes.finish() == .inputEnded)
    }

    @Test func requestBeforeInitializedIsRefusedButPingIsAnswered() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        _ = await initialize(pipes)
        pipes.send(Wire.request(2, "tools/list"))
        #expect(await pipes.next()?.errorCode == -32600)
        pipes.send(Wire.request(3, "ping"))
        #expect(await pipes.next()?["result"] == .object([:]))
        pipes.send(Wire.notification("notifications/initialized"))
        pipes.send(Wire.request(4, "tools/list"))
        #expect(await pipes.next()?["result"] != nil)
        _ = await pipes.finish()
    }

    @Test(arguments: ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"])
    func supportedVersionIsEchoed(version: String) async throws {
        let pipes = try PipeSession()
        #expect(await initialize(pipes, version: .string(version))?["result"]?["protocolVersion"] == .string(version))
        _ = await pipes.finish()
    }

    @Test(arguments: ["2026-07-28", "1999-01-01"])
    func unsupportedVersionGetsLatestLegacy(version: String) async throws {
        let pipes = try PipeSession()
        #expect(await initialize(pipes, version: .string(version))?["result"]?["protocolVersion"]
                == .string(MCPProtocol.fallbackLegacyVersion))
        _ = await pipes.finish()
    }

    @Test func missingVersionIsInvalidParams() async throws {
        let pipes = try PipeSession()
        #expect(await initialize(pipes, version: nil)?.errorCode == -32602)
        // A failed initialize leaves the server unselected, so a correct one still works.
        #expect(await initialize(pipes)?["result"] != nil)
        _ = await pipes.finish()
    }

    @Test func secondInitializeIsRefused() async throws {
        let pipes = try PipeSession()
        _ = await initialize(pipes)
        #expect(await initialize(pipes)?.errorCode == -32600)
        _ = await pipes.finish()
    }

    @Test func requestWithNeitherMetaNorInitializeNamesSupportedVersions() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.request(5, "tools/list"))
        let reply = try #require(await pipes.next())
        #expect(reply.errorCode == -32602)
        #expect(reply["error"]?["data"]?["supported"] == MCPProtocol.supportedVersionsJSON)
        _ = await pipes.finish()
    }

    @Test func discoverIsNotALegacyMethod() async throws {
        let pipes = try PipeSession()
        _ = await initialize(pipes)
        pipes.send(Wire.notification("notifications/initialized"))
        pipes.send(Wire.request(6, "server/discover"))
        #expect(await pipes.next()?.errorCode == -32601)
        _ = await pipes.finish()
    }
}
