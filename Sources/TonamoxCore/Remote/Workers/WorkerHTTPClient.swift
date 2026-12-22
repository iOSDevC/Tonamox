import Foundation
import Network
import Synchronization

/// One request to an iPhone worker. The key is never part of its description or mirror.
public struct WorkerHTTPRequest: Sendable, CustomStringConvertible, CustomReflectable {
    public let method: String
    public let path: String
    public let body: Data?
    let apiKey: String?

    public init(method: String, path: String, body: Data? = nil, apiKey: String? = nil) {
        self.method = method
        self.path = path
        self.body = body
        self.apiKey = apiKey
    }

    public var description: String {
        "\(method) \(path)" + (apiKey == nil ? "" : " (Authorization: <redacted>)")
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["method": method, "path": path, "hasKey": apiKey != nil])
    }
}

public struct WorkerHTTPResponse: Sendable, Equatable {
    public let status: Int
    /// Header names lowercased.
    public let headers: [String: String]
    public let body: Data

    public init(status: Int, headers: [String: String], body: Data) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public var retryAfter: Int? {
        headers["retry-after"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// `error.code` of an OpenAI-style error body.
    public var errorCode: String? {
        let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        return (object?["error"] as? [String: Any])?["code"] as? String
    }
}

public enum WorkerHTTPError: Error, Equatable, Sendable {
    /// Closed before a single response byte: the server refused the connection or is gone.
    case closedBeforeResponse
    case timedOut
    case malformedHead
    case headTooLarge
    /// Every answer of the server carries `Content-Length`; without one a short body could not be told apart.
    case missingContentLength
    case bodyTooLarge(Int)
    case truncatedBody(expected: Int, received: Int)
    case transport(String)
    /// Method, path or key holds a byte outside visible ASCII (CR or LF would inject headers). No value: the key
    /// must not travel inside the error.
    case invalidRequestField

    public var message: String {
        switch self {
        case .closedBeforeResponse: "El iPhone cerró la conexión sin responder."
        case .timedOut: "El iPhone no respondió a tiempo."
        case .malformedHead, .headTooLarge, .missingContentLength: "Respuesta HTTP ilegible."
        case .bodyTooLarge: "La respuesta es demasiado grande."
        case .truncatedBody(let expected, let received): "Respuesta cortada (\(received) de \(expected) bytes)."
        case .transport(let detail): "Error de conexión: \(detail)"
        case .invalidRequestField: "La petición contiene caracteres no permitidos."
        }
    }
}

/// The first of: the connect's outcome, the deadline, the caller's cancellation. A connection that arrives after
/// another outcome won is cancelled at once.
final class ConnectRace: Sendable {
    private struct Progress {
        var continuation: CheckedContinuation<NWConnection, any Error>?
        var outcome: Result<NWConnection, any Error>?
        var tasks: [Task<Void, Never>] = []
    }

    private let shared = Mutex(Progress())

    static func connection(within limit: Duration, _ connect: @escaping @Sendable () async throws -> NWConnection)
        async throws -> NWConnection {
        let race = ConnectRace()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                race.start(continuation, limit: limit, connect: connect)
            }
        } onCancel: {
            race.finish(.failure(CancellationError()))
        }
    }

    private func start(_ continuation: CheckedContinuation<NWConnection, any Error>, limit: Duration,
                       connect: @escaping @Sendable () async throws -> NWConnection) {
        let early = shared.withLock { current -> Result<NWConnection, any Error>? in
            if let outcome = current.outcome { return outcome }
            current.continuation = continuation
            return nil
        }
        if let early {
            continuation.resume(with: early)
            return
        }
        let attempt = Task {
            do {
                finish(.success(try await connect()))
            } catch {
                finish(.failure(error))
            }
        }
        let timer = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            finish(.failure(WorkerHTTPError.timedOut))
        }
        let finished = shared.withLock { current in
            current.tasks = [attempt, timer]
            return current.outcome != nil
        }
        if finished {
            attempt.cancel()
            timer.cancel()
        }
    }

    func finish(_ result: Result<NWConnection, any Error>) {
        let won = shared.withLock { current -> (CheckedContinuation<NWConnection, any Error>?, [Task<Void, Never>])? in
            guard current.outcome == nil else { return nil }
            current.outcome = result
            defer {
                current.continuation = nil
                current.tasks = []
            }
            return (current.continuation, current.tasks)
        }
        guard let won else {
            if case .success(let late) = result { late.cancel() }
            return
        }
        won.1.forEach { $0.cancel() }
        won.0?.resume(with: result)
    }
}

/// Non-streamed HTTP/1.1 over a connection that is already `.ready` (a usbmux tunnel or loopback). One connection
/// per request: it sends `Connection: close`, reads exactly `Content-Length` bytes and cancels the connection.
public struct WorkerHTTPClient: Sendable {
    public static let defaultTimeout: Duration = .seconds(60)
    public static let maxHeadBytes = 16 * 1024
    public static let maxBodyBytes = 8 << 20

    /// The phone's own port: its server answers only `Host: 127.0.0.1:<bound port>`, whatever the tunnel is.
    public let hostPort: UInt16
    public let timeout: Duration

    public init(hostPort: UInt16 = 47830, timeout: Duration = WorkerHTTPClient.defaultTimeout) {
        self.hostPort = hostPort
        self.timeout = timeout
    }

    public func send(_ request: WorkerHTTPRequest, over connection: NWConnection) async throws -> WorkerHTTPResponse {
        try await send(request, over: connection, timeout: timeout)
    }

    /// Opens the connection and sends, both inside one `timeout`. The connect runs apart from the caller, so one
    /// that ignores cancellation (a usbmux Connect usbmuxd never answers) still ends at the deadline or on cancel.
    public func send(_ request: WorkerHTTPRequest,
                     connect: @escaping @Sendable () async throws -> NWConnection) async throws -> WorkerHTTPResponse {
        let deadline = ContinuousClock.now + timeout
        let connection = try await ConnectRace.connection(within: timeout, connect)
        let remaining = deadline - ContinuousClock.now
        guard remaining > .zero else {
            connection.cancel()
            throw WorkerHTTPError.timedOut
        }
        return try await send(request, over: connection, timeout: remaining)
    }

    private func send(_ request: WorkerHTTPRequest, over connection: NWConnection,
                      timeout: Duration) async throws -> WorkerHTTPResponse {
        let expired = Mutex(false)
        defer { connection.cancel() }
        let bytes = try requestBytes(request)
        do {
            return try await withTaskCancellationHandler {
                try await withThrowingTaskGroup(of: WorkerHTTPResponse.self) { group in
                    group.addTask { try await exchange(bytes, over: connection) }
                    group.addTask { [timeout] in
                        try await Task.sleep(for: timeout)
                        expired.withLock { $0 = true }
                        // A pending receive ignores task cancellation; only cancelling the connection ends it.
                        connection.cancel()
                        throw WorkerHTTPError.timedOut
                    }
                    defer { group.cancelAll() }
                    guard let first = try await group.next() else { throw WorkerHTTPError.closedBeforeResponse }
                    return first
                }
            } onCancel: {
                connection.cancel()
            }
        } catch {
            throw Self.surfaced(error, expired: expired.withLock { $0 }, cancelled: Task.isCancelled)
        }
    }

    /// Cancelling the connection surfaces as a transport error, a closed stream or the timer's CancellationError,
    /// whichever wins; the caller sees one answer per cause.
    static func surfaced(_ error: any Error, expired: Bool, cancelled: Bool) -> any Error {
        if expired { return WorkerHTTPError.timedOut }
        if cancelled { return CancellationError() }
        return error
    }

    func requestBytes(_ request: WorkerHTTPRequest) throws -> Data {
        let fields = [request.method, request.path, request.apiKey ?? "-"]
        guard fields.allSatisfy(Self.isVisibleASCII) else { throw WorkerHTTPError.invalidRequestField }
        var lines = ["\(request.method) \(request.path) HTTP/1.1", "Host: 127.0.0.1:\(hostPort)",
                     "Accept: application/json", "Connection: close"]
        if let key = request.apiKey { lines.append("Authorization: Bearer \(key)") }
        if let body = request.body {
            lines.append("Content-Type: application/json")
            lines.append("Content-Length: \(body.count)")
        }
        var bytes = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if let body = request.body { bytes.append(body) }
        return bytes
    }

    static func isVisibleASCII(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (0x21...0x7E).contains($0) }
    }

    private func exchange(_ bytes: Data, over connection: NWConnection) async throws -> WorkerHTTPResponse {
        try await Self.write(bytes, to: connection)
        var buffer = Data()
        var headEnd: Range<Data.Index>?
        while headEnd == nil {
            let received: Data?
            do {
                received = try await Self.receive(from: connection, upTo: 65_536)
            } catch WorkerHTTPError.transport where buffer.isEmpty {
                throw WorkerHTTPError.closedBeforeResponse
            }
            guard let chunk = received else {
                throw buffer.isEmpty ? WorkerHTTPError.closedBeforeResponse : WorkerHTTPError.malformedHead
            }
            buffer.append(chunk)
            headEnd = try Self.headEnd(in: buffer)
        }
        guard let headEnd else { throw WorkerHTTPError.malformedHead }
        let (status, headers) = try Self.parseHead(buffer[buffer.startIndex..<headEnd.lowerBound])
        guard let lengthText = headers["content-length"], let length = Int(lengthText), length >= 0 else {
            throw WorkerHTTPError.missingContentLength
        }
        guard length <= Self.maxBodyBytes else { throw WorkerHTTPError.bodyTooLarge(length) }
        var body = Data(buffer[headEnd.upperBound...].prefix(length))
        while body.count < length {
            guard let chunk = try await Self.receive(from: connection, upTo: length - body.count) else {
                throw WorkerHTTPError.truncatedBody(expected: length, received: body.count)
            }
            body.append(chunk)
        }
        return WorkerHTTPResponse(status: status, headers: headers, body: body)
    }

    private static let headTerminator = Data("\r\n\r\n".utf8)

    /// Where the head ends, `nil` while it may still be incomplete; a head over `maxHeadBytes` is refused whether
    /// or not its terminator arrived in the same chunk.
    static func headEnd(in buffer: Data) throws -> Range<Data.Index>? {
        if let end = buffer.range(of: headTerminator) {
            guard end.lowerBound - buffer.startIndex <= maxHeadBytes else { throw WorkerHTTPError.headTooLarge }
            return end
        }
        // Up to three terminator bytes may already be in the buffer.
        guard buffer.count - (headTerminator.count - 1) <= maxHeadBytes else { throw WorkerHTTPError.headTooLarge }
        return nil
    }

    static func parseHead(_ head: Data) throws -> (Int, [String: String]) {
        guard let text = String(data: head, encoding: .utf8) else { throw WorkerHTTPError.malformedHead }
        var lines = text.components(separatedBy: "\r\n")
        let statusParts = lines.removeFirst().split(separator: " ", maxSplits: 2)
        guard statusParts.count >= 2, statusParts[0].hasPrefix("HTTP/1."), let status = Int(statusParts[1]),
              (100...599).contains(status) else {
            throw WorkerHTTPError.malformedHead
        }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { throw WorkerHTTPError.malformedHead }
            let name = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            // Two different lengths would let a body be read either way.
            if name == "content-length", let earlier = headers[name], earlier != value {
                throw WorkerHTTPError.malformedHead
            }
            headers[name] = value
        }
        return (status, headers)
    }

    private static func write(_ bytes: Data, to connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: bytes, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: WorkerHTTPError.transport(error.debugDescription))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    /// One chunk; `nil` once the peer closed.
    private static func receive(from connection: NWConnection, upTo count: Int) async throws -> Data? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data?, Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: count) { content, _, isComplete, error in
                if let content, !content.isEmpty {
                    continuation.resume(returning: content)
                } else if isComplete {
                    continuation.resume(returning: nil)
                } else if let error {
                    continuation.resume(throwing: WorkerHTTPError.transport(error.debugDescription))
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }
}
