import Foundation
import Synchronization
import Testing
@testable import TonamoxMCP

/// FIFO hand-off between a producer thread and an async test, with a timeout on each take.
final class Mailbox<Item: Sendable>: Sendable {
    private struct State {
        var items: [Item] = []
        var waiter: (token: Int, continuation: CheckedContinuation<Item?, Never>)?
        var ended = false
        var nextToken = 0
    }

    private let locked = Mutex(State())

    func put(_ item: Item) {
        let waiter = locked.withLock { state -> CheckedContinuation<Item?, Never>? in
            if let waiter = state.waiter {
                state.waiter = nil
                return waiter.continuation
            }
            state.items.append(item)
            return nil
        }
        waiter?.resume(returning: item)
    }

    func end() {
        let waiter = locked.withLock { state -> CheckedContinuation<Item?, Never>? in
            state.ended = true
            defer { state.waiter = nil }
            return state.waiter?.continuation
        }
        waiter?.resume(returning: nil)
    }

    /// The next item, or nil on end or timeout.
    func take(timeout: Duration = .seconds(10)) async -> Item? {
        await withCheckedContinuation { continuation in
            let outcome = locked.withLock { state -> (ready: Bool, item: Item?, token: Int) in
                if !state.items.isEmpty { return (true, state.items.removeFirst(), 0) }
                if state.ended { return (true, nil, 0) }
                state.nextToken += 1
                state.waiter = (state.nextToken, continuation)
                return (false, nil, state.nextToken)
            }
            if outcome.ready {
                continuation.resume(returning: outcome.item)
                return
            }
            Task { [self] in
                try? await Task.sleep(for: timeout)
                expire(outcome.token)
            }
        }
    }

    private func expire(_ token: Int) {
        let waiter = locked.withLock { state -> CheckedContinuation<Item?, Never>? in
            guard let waiter = state.waiter, waiter.token == token else { return nil }
            state.waiter = nil
            return waiter.continuation
        }
        waiter?.resume(returning: nil)
    }
}

/// Lets tool calls through one at a time, in arrival order.
final class Gate: Sendable {
    private struct State {
        var permits = 0
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let locked = Mutex(State())

    func wait() async {
        await withCheckedContinuation { continuation in
            let admitted = locked.withLock { state -> Bool in
                if state.permits > 0 {
                    state.permits -= 1
                    return true
                }
                state.waiters.append(continuation)
                return false
            }
            if admitted { continuation.resume() }
        }
    }

    func open(_ count: Int = 1) {
        let released = locked.withLock { state -> [CheckedContinuation<Void, Never>] in
            let taken = Array(state.waiters.prefix(count))
            state.waiters.removeFirst(taken.count)
            state.permits += count - taken.count
            return taken
        }
        released.forEach { $0.resume() }
    }
}

/// Blocks in `call` until the test opens the gate; ignores cancellation so "still running" is observable.
struct GatedTool: MCPTool {
    let turnstile = Gate()
    let starts = Mailbox<String>()
    let cancelledOnReturn = Mailbox<Bool>()

    var descriptor: ToolDescriptor {
        ToolDescriptor(name: "gated", title: "Gated", summary: "Test tool that waits for the test.",
                       inputSchema: .object([
                           "type": .string("object"),
                           "properties": .object(["label": .object(["type": .string("string"),
                                                                    "maxLength": .int(8)])]),
                           "additionalProperties": .bool(false),
                       ]))
    }

    func call(arguments: [String: JSONValue]) async -> ToolCallResult {
        let label = arguments["label"]?.stringValue ?? ""
        starts.put(label)
        await turnstile.wait()
        cancelledOnReturn.put(Task.isCancelled)
        return ToolCallResult(text: "done \(label)")
    }
}

struct InstantTool: MCPTool {
    var descriptor: ToolDescriptor {
        ToolDescriptor(name: "instant", title: "Instant", summary: "Test tool that answers at once.",
                       inputSchema: .object([
                           "type": .string("object"),
                           "properties": .object(["fail": .object(["type": .string("boolean")])]),
                           "additionalProperties": .bool(false),
                       ]))
    }

    func call(arguments: [String: JSONValue]) async -> ToolCallResult {
        arguments["fail"] == .bool(true) ? .failure("instant failed") : ToolCallResult(text: "instant ok")
    }
}

enum Wire {
    static let modernMeta: JSONValue = .object([
        MCPProtocol.protocolVersionKey: .string("2026-07-28"),
        MCPProtocol.clientCapabilitiesKey: .object([:]),
        "io.modelcontextprotocol/clientInfo": .object(["name": .string("test"), "version": .string("0")]),
    ])

    static func request(_ id: Int64, _ method: String, _ params: [String: JSONValue]? = nil) -> JSONValue {
        var message: [String: JSONValue] = ["jsonrpc": .string("2.0"), "id": .int(id), "method": .string(method)]
        if let params { message["params"] = .object(params) }
        return .object(message)
    }

    static func modern(_ id: Int64, _ method: String, _ params: [String: JSONValue] = [:]) -> JSONValue {
        var withMeta = params
        withMeta["_meta"] = modernMeta
        return request(id, method, withMeta)
    }

    static func notification(_ method: String, _ params: [String: JSONValue] = [:]) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "method": .string(method), "params": .object(params)])
    }

    static func cancel(_ id: Int64) -> JSONValue {
        notification("notifications/cancelled", ["requestId": .int(id), "reason": .string("test")])
    }

    static func call(_ id: Int64, _ tool: String, _ arguments: [String: JSONValue] = [:]) -> JSONValue {
        modern(id, "tools/call", ["name": .string(tool), "arguments": .object(arguments)])
    }

    static func line(_ message: JSONValue) -> Data {
        var bytes = (try? JSONWire.encode(message)) ?? Data()
        bytes.append(UInt8(ascii: "\n"))
        return bytes
    }
}

extension JSONValue {
    var errorCode: Int64? {
        if case .int(let code)? = self["error"]?["code"] { return code }
        return nil
    }

    var resultText: String? {
        guard case .array(let content)? = self["result"]?["content"] else { return nil }
        return content.first?["text"]?.stringValue
    }
}

enum TestFD {
    static func makePipe() throws -> (read: Int32, write: Int32) {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw POSIXError(.EMFILE) }
        return (fds[0], fds[1])
    }

    static func writeAll(_ bytes: Data, to fd: Int32) {
        bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                guard written > 0 else { return }
                offset += written
            }
        }
    }
}

/// A real stdio session over two pipes: the test plays the client.
final class PipeSession: Sendable {
    let session: MCPStdioSession
    private let clientWrite: Int32
    private let serverRead: Int32
    private let serverWrite: Int32
    private let clientRead: Int32
    private let responses = Mailbox<Data>()
    private let runTask: Task<MCPStdioSession.ExitReason, Never>

    init(tools: [any MCPTool] = [], limits: MCPServer.Limits = .standard) throws {
        let input = try TestFD.makePipe()
        let output = try TestFD.makePipe()
        (serverRead, clientWrite) = input
        (clientRead, serverWrite) = output
        let session = MCPStdioSession(inputFD: input.read, outputFD: output.write, tools: tools, limits: limits)
        self.session = session
        runTask = Task { await session.run() }
        let responses = responses
        LineReader.start(fd: output.read, maxLineBytes: 1 << 26,
                         onEvent: { if case .line(let bytes) = $0 { responses.put(bytes) } },
                         onEnd: { responses.end() })
    }

    func send(_ message: JSONValue) {
        TestFD.writeAll(Wire.line(message), to: clientWrite)
    }

    func sendRaw(_ bytes: Data) {
        TestFD.writeAll(bytes, to: clientWrite)
    }

    func next(timeout: Duration = .seconds(10)) async -> JSONValue? {
        guard let bytes = await responses.take(timeout: timeout) else { return nil }
        return try? JSONWire.decode(bytes)
    }

    func nextRaw() async -> Data? {
        await responses.take()
    }

    /// Closes stdin and waits for the session to stop; the response reader then sees EOF.
    func finish() async -> MCPStdioSession.ExitReason {
        close(clientWrite)
        let reason = await runTask.value
        // serverRead stays open: the session's reader thread may still be inside read(), and a reused fd number
        // would feed it another test's bytes.
        close(serverWrite)
        return reason
    }

    /// Asserts nothing is pending: a ping sent now must be the very next response.
    func expectNothingPending(sourceLocation: SourceLocation = #_sourceLocation) async {
        send(Wire.request(9_999, "ping"))
        let reply = await next()
        #expect(reply?["id"] == .int(9_999), "unexpected response: \(String(describing: reply))",
                sourceLocation: sourceLocation)
    }

    deinit {
        close(clientRead)
    }
}
