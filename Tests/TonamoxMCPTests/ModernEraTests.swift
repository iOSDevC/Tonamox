import Foundation
import Testing
@testable import TonamoxMCP

@Suite("Modern era (2026-07-28) over stdio")
struct ModernEraTests {
    @Test func discoverAdvertisesVersionsCapabilitiesAndIdentity() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.modern(1, "server/discover"))
        let reply = try #require(await pipes.next())
        let result = try #require(reply["result"])
        #expect(reply["id"] == .int(1))
        #expect(result["resultType"] == .string("complete"))
        #expect(result["supportedVersions"] == .array([.string("2026-07-28")]))
        #expect(result["capabilities"] == .object(["tools": .object([:])]))
        #expect(result["_meta"]?[MCPProtocol.serverInfoKey]?["name"] == .string("tonamox"))
        #expect(result["ttlMs"] == .int(MCPProtocol.listTTLMilliseconds))
        #expect(result["cacheScope"] == .string("private"))
        #expect(result["instructions"] == nil)
        #expect(await pipes.finish() == .inputEnded)
    }

    @Test func toolsCallWorksWithoutInitialize() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        pipes.send(Wire.call(2, "instant"))
        let reply = try #require(await pipes.next())
        #expect(reply.resultText == "instant ok")
        #expect(reply["result"]?["isError"] == .bool(false))
        #expect(reply["result"]?["resultType"] == .string("complete"))
        _ = await pipes.finish()
    }

    @Test func everyModernResultCarriesResultTypeAndServerInfo() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        let requests: [JSONValue] = [Wire.modern(1, "server/discover"), Wire.modern(2, "tools/list"),
                                     Wire.call(3, "instant"), Wire.call(4, "instant", ["fail": .bool(true)]),
                                     Wire.modern(5, "ping")]
        requests.forEach(pipes.send)
        // Tool calls run concurrently, so replies may arrive out of request order.
        var answered: Set<JSONValue?> = []
        for _ in 1...5 {
            let reply = try #require(await pipes.next())
            answered.insert(reply["id"])
            #expect(reply["result"]?["resultType"] == .string("complete"))
            #expect(reply["result"]?["_meta"]?[MCPProtocol.serverInfoKey] != nil)
        }
        #expect(answered == [.int(1), .int(2), .int(3), .int(4), .int(5)])
        _ = await pipes.finish()
    }

    @Test func unsupportedVersionListsSupportedAndRequested() async throws {
        let pipes = try PipeSession()
        let meta: JSONValue = .object([MCPProtocol.protocolVersionKey: .string("1900-01-01"),
                                       MCPProtocol.clientCapabilitiesKey: .object([:])])
        pipes.send(Wire.request(7, "tools/list", ["_meta": meta]))
        let reply = try #require(await pipes.next())
        #expect(reply.errorCode == -32022)
        #expect(reply["error"]?["data"]?["supported"] == .array([.string("2026-07-28")]))
        #expect(reply["error"]?["data"]?["requested"] == .string("1900-01-01"))
        _ = await pipes.finish()
    }

    @Test func legacyVersionInModernMetaIsUnsupported() async throws {
        let pipes = try PipeSession()
        let meta: JSONValue = .object([MCPProtocol.protocolVersionKey: .string("2025-11-25"),
                                       MCPProtocol.clientCapabilitiesKey: .object([:])])
        pipes.send(Wire.request(8, "server/discover", ["_meta": meta]))
        let reply = try #require(await pipes.next())
        #expect(reply.errorCode == -32022)
        #expect(reply["error"]?["data"]?["supported"] == .array([.string("2026-07-28")]))
        _ = await pipes.finish()
    }

    @Test(arguments: [
        [MCPProtocol.protocolVersionKey: JSONValue.string("2026-07-28")],
        [MCPProtocol.clientCapabilitiesKey: JSONValue.object([:])],
        [MCPProtocol.protocolVersionKey: .int(20_260_728), MCPProtocol.clientCapabilitiesKey: .object([:])],
        [MCPProtocol.protocolVersionKey: .string("2026-07-28"), MCPProtocol.clientCapabilitiesKey: .string("x")],
    ])
    func incompleteMetaIsInvalidParams(meta: [String: JSONValue]) async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.request(9, "tools/list", ["_meta": .object(meta)]))
        let reply = try #require(await pipes.next())
        #expect(reply.errorCode == -32602)
        #expect(reply["result"] == nil)
        _ = await pipes.finish()
    }

    @Test func modernRequestsNeedNoHandshakeEvenAfterLegacyInitialize() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        pipes.send(Wire.request(1, "initialize", ["protocolVersion": .string("2025-11-25")]))
        _ = await pipes.next()
        pipes.send(Wire.call(2, "instant"))
        #expect(await pipes.next()?.resultText == "instant ok")
        _ = await pipes.finish()
    }

    @Test func initializeIsNotAModernMethod() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.modern(3, "initialize", ["protocolVersion": .string("2025-11-25")]))
        #expect(await pipes.next()?.errorCode == -32601)
        _ = await pipes.finish()
    }

    @Test func toolsListPublishesSchemasAndReadOnlyAnnotationsInOrder() async throws {
        let pipes = try PipeSession(tools: [InstantTool(), GatedTool()])
        pipes.send(Wire.modern(4, "tools/list"))
        let result = try #require(await pipes.next()?["result"])
        guard case .array(let tools)? = result["tools"] else {
            Issue.record("tools missing")
            return
        }
        #expect(tools.map { $0["name"] } == [.string("instant"), .string("gated")])
        for tool in tools {
            #expect(tool["inputSchema"]?["additionalProperties"] == .bool(false))
            #expect(tool["annotations"]?["readOnlyHint"] == .bool(true))
            #expect(tool["annotations"]?["openWorldHint"] == .bool(false))
            #expect(tool["description"]?.stringValue?.isEmpty == false)
        }
        #expect(result["nextCursor"] == nil)
        #expect(result["ttlMs"] != nil)
        _ = await pipes.finish()
    }

    @Test func standardCatalogListsTheFourToolsInOrder() async throws {
        let fixture = try FixtureRoot()
        let pipes = try PipeSession(tools: MCPToolCatalog.standard(files: try fixture.sandbox()))
        pipes.send(Wire.modern(5, "tools/list"))
        guard case .array(let tools)? = await pipes.next()?["result"]?["tools"] else {
            Issue.record("no tools array")
            return
        }
        #expect(tools.map { $0["name"] } == ["ocr", "document_text", "text_similarity", "models_check"].map(JSONValue.string))
        #expect(tools.allSatisfy { $0["inputSchema"]?["additionalProperties"] == .bool(false) })
        _ = await pipes.finish()
    }
}
