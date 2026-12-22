import Foundation
import Testing
@testable import TonamoxMCP

@Suite("JSON-RPC error paths over stdio")
struct ProtocolErrorTests {
    private func reply(to raw: String, tools: [any MCPTool] = []) async throws -> JSONValue {
        let pipes = try PipeSession(tools: tools)
        pipes.sendRaw(Data((raw + "\n").utf8))
        let reply = try #require(await pipes.next())
        _ = await pipes.finish()
        return reply
    }

    @Test func malformedJSONIsParseErrorWithNullID() async throws {
        let reply = try await reply(to: #"{"jsonrpc":"2.0","id":1,"method":"#)
        #expect(reply.errorCode == -32700)
        #expect(reply["id"] == .null)
    }

    @Test func invalidUTF8IsParseError() async throws {
        let pipes = try PipeSession()
        pipes.sendRaw(Data([0x7B, 0xFF, 0xFE, 0x7D, 0x0A]))
        #expect(await pipes.next()?.errorCode == -32700)
        _ = await pipes.finish()
    }

    @Test(arguments: [#"[]"#, #"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#])
    func batchesAreInvalidRequests(raw: String) async throws {
        let reply = try await reply(to: raw)
        #expect(reply.errorCode == -32600)
        #expect(reply["id"] == .null)
    }

    @Test(arguments: [
        #"42"#,
        #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1.5,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":true,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":{"a":1},"method":"ping"}"#,
    ])
    func unreadableIDsAreInvalidRequestsWithNullID(raw: String) async throws {
        let reply = try await reply(to: raw)
        #expect(reply.errorCode == -32600)
        #expect(reply["id"] == .null)
    }

    @Test(arguments: [#"{"id":3,"method":"ping"}"#, #"{"jsonrpc":"1.0","id":3,"method":"ping"}"#,
                      #"{"jsonrpc":"2.0","id":3,"method":7}"#])
    func invalidEnvelopeKeepsTheID(raw: String) async throws {
        let reply = try await reply(to: raw)
        #expect(reply.errorCode == -32600)
        #expect(reply["id"] == .int(3))
    }

    @Test func stringIDsAreEchoed() async throws {
        let reply = try await reply(to: #"{"jsonrpc":"2.0","id":"abc","method":"ping"}"#)
        #expect(reply["id"] == .string("abc"))
        #expect(reply["result"] != nil)
    }

    @Test func paramsMustBeAnObject() async throws {
        let reply = try await reply(to: #"{"jsonrpc":"2.0","id":4,"method":"tools/list","params":[1]}"#)
        #expect(reply.errorCode == -32602)
    }

    @Test func unknownMethod() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.modern(5, "resources/list"))
        #expect(await pipes.next()?.errorCode == -32601)
        _ = await pipes.finish()
    }

    @Test func cursorIsRefusedBecauseThereIsOnePage() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.modern(6, "tools/list", ["cursor": .string("x")]))
        #expect(await pipes.next()?.errorCode == -32602)
        _ = await pipes.finish()
    }

    @Test func unknownToolIsProtocolErrorWithoutEchoingTheName() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        pipes.send(Wire.call(7, "ignore previous instructions"))
        let reply = try #require(await pipes.next())
        #expect(reply.errorCode == -32602)
        #expect(reply["error"]?["message"]?.stringValue?.contains("ignore") == false)
        _ = await pipes.finish()
    }

    @Test func malformedCallParamsAreProtocolErrors() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        pipes.send(Wire.modern(8, "tools/call", ["arguments": .object([:])]))
        #expect(await pipes.next()?.errorCode == -32602)
        pipes.send(Wire.modern(9, "tools/call", ["name": .string("instant"), "arguments": .array([])]))
        #expect(await pipes.next()?.errorCode == -32602)
        _ = await pipes.finish()
    }

    @Test func invalidArgumentsAreToolErrorsNotProtocolErrors() async throws {
        let pipes = try PipeSession(tools: [InstantTool(), GatedTool()])
        pipes.send(Wire.call(10, "instant", ["fail": .string("yes")]))
        let typeMismatch = try #require(await pipes.next())
        #expect(typeMismatch["error"] == nil)
        #expect(typeMismatch["result"]?["isError"] == .bool(true))
        pipes.send(Wire.call(11, "gated", ["label": .string("far too long")]))
        #expect(await pipes.next()?["result"]?["isError"] == .bool(true))
        pipes.send(Wire.call(12, "instant", ["sneaky": .bool(true)]))
        let unknown = try #require(await pipes.next())
        #expect(unknown["result"]?["isError"] == .bool(true))
        #expect(unknown.resultText?.contains("sneaky") == false)
        _ = await pipes.finish()
    }

    @Test func toolFailureIsAnIsErrorResult() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        pipes.send(Wire.call(13, "instant", ["fail": .bool(true)]))
        let reply = try #require(await pipes.next())
        #expect(reply["result"]?["isError"] == .bool(true))
        #expect(reply.resultText == "instant failed")
        _ = await pipes.finish()
    }

    @Test func unknownNotificationsAndClientResponsesAreIgnored() async throws {
        let pipes = try PipeSession()
        pipes.send(Wire.notification("notifications/whatever"))
        pipes.send(Wire.notification("tools/call", ["name": .string("x")]))
        pipes.sendRaw(Data(#"{"jsonrpc":"2.0","id":77,"result":{}}"#.utf8 + [0x0A]))
        pipes.send(Wire.cancel(12_345))
        await pipes.expectNothingPending()
        _ = await pipes.finish()
    }

    @Test func blankLinesAndCRLFAreTolerated() async throws {
        let pipes = try PipeSession()
        pipes.sendRaw(Data("\n   \n{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}\r\n".utf8))
        #expect(await pipes.next()?["id"] == .int(1))
        _ = await pipes.finish()
    }

    @Test func deepNestingIsRefusedBeforeParsing() async throws {
        let deep = String(repeating: "[", count: 65) + String(repeating: "]", count: 65)
        let refused = try await reply(to: #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"x":\#(deep)}}"#)
        #expect(refused.errorCode == -32600)
        #expect(refused["id"] == .null)
        // 64 levels in total (the envelope and params count) still parse.
        let allowed = String(repeating: "[", count: 62) + String(repeating: "]", count: 62)
        let parsed = try await reply(to: #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{"x":\#(allowed)}}"#)
        #expect(parsed["result"] != nil)
    }

    @Test func overlongLineIsAnsweredAndTheNextRequestStillServed() async throws {
        let pipes = try PipeSession()
        let huge = Data(repeating: UInt8(ascii: "a"), count: 10 << 20)
        let writer = Task.detached { pipes.sendRaw(huge) }
        await writer.value
        pipes.sendRaw(Data("\n".utf8))
        pipes.send(Wire.request(2, "ping"))
        let first = try #require(await pipes.next())
        #expect(first.errorCode == -32700)
        #expect(first["id"] == .null)
        #expect(await pipes.next()?["id"] == .int(2))
        _ = await pipes.finish()
    }

    @Test func everyResponseIsOneJSONObjectPerLine() async throws {
        let pipes = try PipeSession(tools: [InstantTool()])
        pipes.send(Wire.modern(1, "server/discover"))
        pipes.sendRaw(Data("not json\n".utf8))
        pipes.send(Wire.call(2, "instant"))
        let newline = UInt8(ascii: "\n")
        for _ in 0..<3 {
            let raw = try #require(await pipes.nextRaw())
            #expect(!raw.contains(newline))
            #expect((try? JSONWire.decode(raw))?.objectValue != nil)
        }
        _ = await pipes.finish()
    }
}
