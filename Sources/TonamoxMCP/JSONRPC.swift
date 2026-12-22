import Foundation

/// A JSON-RPC request id. MCP allows strings and integers only, never null.
public enum RequestID: Sendable, Hashable {
    case int(Int64)
    case string(String)

    init?(_ value: JSONValue) {
        switch value {
        case .int(let number): self = .int(number)
        case .string(let text): self = .string(text)
        default: return nil
        }
    }

    var json: JSONValue {
        switch self {
        case .int(let number): return .int(number)
        case .string(let text): return .string(text)
        }
    }
}

public enum JSONRPCErrorCode {
    public static let parseError: Int64 = -32700
    public static let invalidRequest: Int64 = -32600
    public static let methodNotFound: Int64 = -32601
    public static let invalidParams: Int64 = -32602
    public static let unsupportedProtocolVersion: Int64 = -32022
}

struct JSONRPCError: Error, Equatable {
    let code: Int64
    let message: String
    var data: JSONValue?
}

enum IncomingMessage: Equatable {
    case request(id: RequestID, method: String, params: JSONValue?)
    case notification(method: String, params: JSONValue?)
    /// A response or other message the server has no reason to answer.
    case ignorable
}

enum JSONRPCParser {
    static let maxNestingDepth = 64

    /// Classifies one line. A failure carries the id when it could be read, so the error can be addressed.
    static func parse(_ line: Data) -> Result<IncomingMessage, FailedMessage> {
        if JSONWire.nestingExceeds(line, limit: maxNestingDepth) {
            return .failure(FailedMessage(id: nil, error: JSONRPCError(
                code: JSONRPCErrorCode.invalidRequest, message: "Nesting deeper than \(maxNestingDepth)")))
        }
        let document: JSONValue
        do {
            document = try JSONWire.decode(line)
        } catch {
            return .failure(FailedMessage(id: nil, error: JSONRPCError(
                code: JSONRPCErrorCode.parseError, message: "Parse error")))
        }
        if case .array = document {
            return .failure(FailedMessage(id: nil, error: JSONRPCError(
                code: JSONRPCErrorCode.invalidRequest, message: "Batches are not supported")))
        }
        guard let members = document.objectValue else {
            return .failure(FailedMessage(id: nil, error: JSONRPCError(
                code: JSONRPCErrorCode.invalidRequest, message: "Invalid request")))
        }
        let rawID = members["id"]
        let id = rawID.flatMap(RequestID.init)
        if rawID != nil, id == nil {
            return .failure(FailedMessage(id: nil, error: JSONRPCError(
                code: JSONRPCErrorCode.invalidRequest, message: "Invalid request id")))
        }
        guard members["jsonrpc"] == .string("2.0") else {
            return .failure(FailedMessage(id: id, error: JSONRPCError(
                code: JSONRPCErrorCode.invalidRequest, message: "jsonrpc must be \"2.0\"")))
        }
        guard let methodValue = members["method"] else {
            return .success(.ignorable)
        }
        guard let method = methodValue.stringValue else {
            return .failure(FailedMessage(id: id, error: JSONRPCError(
                code: JSONRPCErrorCode.invalidRequest, message: "method must be a string")))
        }
        let params = members["params"]
        guard let id else { return .success(.notification(method: method, params: params)) }
        return .success(.request(id: id, method: method, params: params))
    }
}

struct FailedMessage: Error, Equatable {
    let id: RequestID?
    let error: JSONRPCError
}

enum JSONRPCResponse {
    static func result(id: RequestID, _ result: JSONValue) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "id": id.json, "result": result])
    }

    static func error(id: RequestID?, _ error: JSONRPCError) -> JSONValue {
        var body: [String: JSONValue] = ["code": .int(error.code), "message": .string(error.message)]
        if let data = error.data { body["data"] = data }
        return .object(["jsonrpc": .string("2.0"), "id": id?.json ?? .null, "error": .object(body)])
    }
}
