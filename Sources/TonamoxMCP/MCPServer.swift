import Foundation

/// Dual-era MCP dispatcher. A request whose `_meta` carries a protocol version is served statelessly under the
/// 2026-07-28 rules; `initialize` selects legacy semantics for the rest of the process.
actor MCPServer {
    struct Limits: Sendable {
        var maxConcurrentCalls = 2
        var maxQueuedCalls = 4

        static let standard = Limits()
    }

    private enum LegacyState: Equatable {
        case none
        case awaitingInitialized
        case ready
    }

    private struct PendingCall: Sendable {
        let id: RequestID
        let tool: any MCPTool
        let arguments: [String: JSONValue]
        let era: ProtocolEra
        let cancellation: CallCancellation
    }

    private struct InFlightCall {
        let cancellation: CallCancellation
        var runner: Task<Void, Never>?
    }

    private let toolsByName: [String: any MCPTool]
    private let listedTools: JSONValue
    private let callLimits: Limits
    private let send: @Sendable (OutboundLine) -> Void
    private var legacy = LegacyState.none
    /// Queued and running calls; their ids may not be reused.
    private var inFlight: [RequestID: InFlightCall] = [:]
    /// Finished calls whose result sits in the writer queue, so a late cancel can still drop it.
    private var awaitingWrite: [RequestID: CallCancellation] = [:]
    private var queued: [PendingCall] = []
    /// Includes cancelled calls until their task actually returns.
    private var runningCount = 0

    init(tools: [any MCPTool], limits: Limits = .standard, send: @escaping @Sendable (OutboundLine) -> Void) {
        self.toolsByName = Dictionary(tools.map { ($0.descriptor.name, $0) }, uniquingKeysWith: { first, _ in first })
        self.listedTools = .array(tools.map(\.descriptor.json))
        self.callLimits = limits
        self.send = send
    }

    // MARK: - Input

    func receive(_ event: LineFramer.Event) {
        switch event {
        case .overlong:
            respondError(id: nil, JSONRPCError(code: JSONRPCErrorCode.parseError,
                                               message: "Line longer than \(LineFramer.defaultMaxLineBytes) bytes"))
        case .line(let bytes):
            switch JSONRPCParser.parse(bytes) {
            case .failure(let failed):
                respondError(id: failed.id, failed.error)
            case .success(.ignorable):
                break
            case .success(.notification(let method, let params)):
                handleNotification(method, params: params?.objectValue ?? [:])
            case .success(.request(let id, let method, let params)):
                handleRequest(id: id, method: method, params: params)
            }
        }
    }

    /// Stdin EOF or SIGTERM: cancel everything; nothing more is sent for those calls.
    func shutdown() {
        queued.removeAll()
        for call in inFlight.values {
            call.cancellation.cancel()
            call.runner?.cancel()
        }
        awaitingWrite.values.forEach { $0.cancel() }
    }

    private func handleNotification(_ method: String, params: [String: JSONValue]) {
        switch method {
        case "notifications/cancelled":
            if let id = params["requestId"].flatMap(RequestID.init) { cancel(id) }
        case "notifications/initialized":
            if legacy == .awaitingInitialized { legacy = .ready }
        default:
            break
        }
    }

    private func handleRequest(id: RequestID, method: String, params: JSONValue?) {
        guard inFlight[id] == nil else {
            respondError(id: id, JSONRPCError(code: JSONRPCErrorCode.invalidRequest,
                                              message: "Request id already in flight"))
            return
        }
        if let params, params.objectValue == nil {
            respondError(id: id, invalidParams("params must be an object"))
            return
        }
        let members = params?.objectValue ?? [:]
        let meta = members["_meta"]?.objectValue ?? [:]
        let isModern = meta[MCPProtocol.protocolVersionKey] != nil || meta[MCPProtocol.clientCapabilitiesKey] != nil
        if method == "ping" {
            respond(id: id, era: isModern ? .modern : .legacy, [:])
        } else if isModern {
            handleModern(id: id, method: method, params: members, meta: meta)
        } else {
            handleLegacy(id: id, method: method, params: members)
        }
    }

    private func handleModern(id: RequestID, method: String, params: [String: JSONValue],
                              meta: [String: JSONValue]) {
        guard let version = meta[MCPProtocol.protocolVersionKey]?.stringValue,
              meta[MCPProtocol.clientCapabilitiesKey]?.objectValue != nil else {
            respondError(id: id, invalidParams(
                "_meta needs \(MCPProtocol.protocolVersionKey) and \(MCPProtocol.clientCapabilitiesKey)"))
            return
        }
        guard MCPProtocol.modernVersions.contains(version) else {
            respondError(id: id, JSONRPCError(
                code: JSONRPCErrorCode.unsupportedProtocolVersion, message: "Unsupported protocol version",
                data: .object(["supported": MCPProtocol.modernVersionsJSON,
                               "requested": .string(String(version.prefix(64)))])))
            return
        }
        dispatch(id: id, method: method, params: params, era: .modern)
    }

    private func handleLegacy(id: RequestID, method: String, params: [String: JSONValue]) {
        switch (legacy, method) {
        case (.none, "initialize"):
            initialize(id: id, params: params)
        case (.none, _):
            respondError(id: id, JSONRPCError(
                code: JSONRPCErrorCode.invalidParams,
                message: "No protocol version: send \(MCPProtocol.protocolVersionKey) in _meta, or initialize first",
                data: .object(["supported": MCPProtocol.supportedVersionsJSON])))
        case (_, "initialize"):
            respondError(id: id, JSONRPCError(code: JSONRPCErrorCode.invalidRequest, message: "Already initialized"))
        case (.awaitingInitialized, _):
            respondError(id: id, JSONRPCError(code: JSONRPCErrorCode.invalidRequest,
                                              message: "Waiting for notifications/initialized"))
        case (.ready, _):
            dispatch(id: id, method: method, params: params, era: .legacy)
        }
    }

    private func dispatch(id: RequestID, method: String, params: [String: JSONValue], era: ProtocolEra) {
        switch (method, era) {
        case ("server/discover", .modern):
            respond(id: id, era: era, [
                "supportedVersions": MCPProtocol.modernVersionsJSON,
                "capabilities": .object(["tools": .object([:])]),
                "ttlMs": .int(MCPProtocol.listTTLMilliseconds),
                "cacheScope": .string(MCPProtocol.listCacheScope),
            ])
        case ("tools/list", _):
            listTools(id: id, params: params, era: era)
        case ("tools/call", _):
            callTool(id: id, params: params, era: era)
        default:
            respondError(id: id, JSONRPCError(code: JSONRPCErrorCode.methodNotFound, message: "Method not found"))
        }
    }

    private func initialize(id: RequestID, params: [String: JSONValue]) {
        guard let requested = params["protocolVersion"]?.stringValue else {
            respondError(id: id, invalidParams("protocolVersion is required"))
            return
        }
        let chosen = MCPProtocol.legacyVersions.contains(requested) ? requested : MCPProtocol.fallbackLegacyVersion
        legacy = .awaitingInitialized
        respond(id: id, era: .legacy, [
            "protocolVersion": .string(chosen),
            "capabilities": .object(["tools": .object([:])]),
            "serverInfo": MCPProtocol.serverInfo,
        ])
    }

    private func listTools(id: RequestID, params: [String: JSONValue], era: ProtocolEra) {
        guard params["cursor"] == nil else {
            respondError(id: id, invalidParams("Invalid cursor"))
            return
        }
        var result: [String: JSONValue] = ["tools": listedTools]
        if era == .modern {
            result["ttlMs"] = .int(MCPProtocol.listTTLMilliseconds)
            result["cacheScope"] = .string(MCPProtocol.listCacheScope)
        }
        respond(id: id, era: era, result)
    }

    // MARK: - Tool calls

    private func callTool(id: RequestID, params: [String: JSONValue], era: ProtocolEra) {
        guard let name = params["name"]?.stringValue else {
            respondError(id: id, invalidParams("name is required"))
            return
        }
        guard let arguments = (params["arguments"] ?? .object([:])).objectValue else {
            respondError(id: id, invalidParams("arguments must be an object"))
            return
        }
        guard let tool = toolsByName[name] else {
            respondError(id: id, invalidParams("Unknown tool"))
            return
        }
        if let problem = ArgumentValidator.validate(arguments, against: tool.descriptor.inputSchema) {
            respondToolResult(id: id, era: era, .failure("Invalid arguments: \(problem)."), cancellation: nil)
            return
        }
        let call = PendingCall(id: id, tool: tool, arguments: arguments, era: era, cancellation: CallCancellation())
        if runningCount < callLimits.maxConcurrentCalls {
            start(call)
        } else if queued.count < callLimits.maxQueuedCalls {
            queued.append(call)
            inFlight[id] = InFlightCall(cancellation: call.cancellation, runner: nil)
        } else {
            respondToolResult(id: id, era: era, .failure("Server busy: retry later."), cancellation: nil)
        }
    }

    private func start(_ call: PendingCall) {
        runningCount += 1
        let task = Task { [tool = call.tool, arguments = call.arguments] in
            let result = await tool.call(arguments: arguments)
            self.finish(call, result: result)
        }
        inFlight[call.id] = InFlightCall(cancellation: call.cancellation, runner: task)
    }

    private func finish(_ call: PendingCall, result: ToolCallResult) {
        runningCount -= 1
        inFlight[call.id] = nil
        if !call.cancellation.isCancelled {
            awaitingWrite[call.id] = call.cancellation
            respondToolResult(id: call.id, era: call.era, result, cancellation: call.cancellation)
        }
        startQueuedCalls()
    }

    private func startQueuedCalls() {
        while runningCount < callLimits.maxConcurrentCalls, !queued.isEmpty {
            start(queued.removeFirst())
        }
    }

    private func cancel(_ id: RequestID) {
        if let index = queued.firstIndex(where: { $0.id == id }) {
            queued.remove(at: index)
            inFlight[id] = nil
            return
        }
        if let call = inFlight[id] {
            call.cancellation.cancel()
            call.runner?.cancel()
        }
        awaitingWrite[id]?.cancel()
    }

    private func written(_ id: RequestID, cancellation: CallCancellation) {
        if awaitingWrite[id] === cancellation { awaitingWrite[id] = nil }
    }

    // MARK: - Output

    private func respondToolResult(id: RequestID, era: ProtocolEra, _ result: ToolCallResult,
                                   cancellation: CallCancellation?) {
        let body: [String: JSONValue] = [
            "content": .array([.object(["type": .string("text"), "text": .string(result.text)])]),
            "isError": .bool(result.isError),
        ]
        guard let cancellation else {
            respond(id: id, era: era, body)
            return
        }
        emit(JSONRPCResponse.result(id: id, withEnvelope(body, era: era)), cancellation: cancellation) {
            Task { await self.written(id, cancellation: cancellation) }
        }
    }

    private func respond(id: RequestID, era: ProtocolEra, _ members: [String: JSONValue]) {
        emit(JSONRPCResponse.result(id: id, withEnvelope(members, era: era)))
    }

    private func respondError(id: RequestID?, _ error: JSONRPCError) {
        emit(JSONRPCResponse.error(id: id, error))
    }

    private func withEnvelope(_ members: [String: JSONValue], era: ProtocolEra) -> JSONValue {
        guard era == .modern else { return .object(members) }
        var enveloped = members
        enveloped["resultType"] = .string("complete")
        enveloped["_meta"] = .object([MCPProtocol.serverInfoKey: MCPProtocol.serverInfo])
        return .object(enveloped)
    }

    private func emit(_ message: JSONValue, cancellation: CallCancellation? = nil,
                      completion: (@Sendable () -> Void)? = nil) {
        guard var bytes = try? JSONWire.encode(message) else {
            MCPLog.write("dropped a message that could not be encoded")
            return
        }
        bytes.append(UInt8(ascii: "\n"))
        send(OutboundLine(bytes: bytes, cancellation: cancellation, completion: completion))
    }

    private func invalidParams(_ message: String) -> JSONRPCError {
        JSONRPCError(code: JSONRPCErrorCode.invalidParams, message: message)
    }
}
