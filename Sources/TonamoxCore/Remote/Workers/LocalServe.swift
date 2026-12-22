import Foundation
import Network
import Synchronization

/// One TCP listening socket as `lsof -F pcn` reports it.
public struct LocalServeListener: Sendable, Equatable {
    public let pid: Int32
    public let command: String
    /// `host:port` exactly as lsof prints it with `-nP`, for example `127.0.0.1:47830` or `*:8080`.
    public let address: String

    public init(pid: Int32, command: String, address: String) {
        self.pid = pid
        self.command = command
        self.address = address
    }
}

/// Why the Mac reference check stopped. Never carries the key.
public enum LocalServeError: Error, Sendable, Equatable {
    case lookupFailed
    case notRunning
    case several(pids: [Int32])
    case notLoopback(String)
    /// One `tonamox` process on more than one port: which one is the server is not guessed.
    case severalPorts([String])
    /// Another process listens on the same port: a request could reach it instead.
    case portShared(command: String)
    case keyFileMissing
    case keyFileNotRegular
    case keyFileOwner
    case keyFileMode(Int)
    case keyFileMalformed
    /// The header file's key is refused: it belongs to an earlier run of `tonamox serve`.
    case staleKey
    case connectFailed

    public var message: String {
        switch self {
        case .lookupFailed:
            "No se pudo consultar qué procesos escuchan en este Mac (lsof)."
        case .notRunning:
            "No hay ningún «tonamox serve» escuchando en este Mac. Arráncalo tú en Terminal y repite."
        case .several(let pids):
            "Hay varios «tonamox serve» a la vez (pid \(pids.map(String.init).joined(separator: ", "))): deja uno."
        case .severalPorts(let addresses):
            "«tonamox» escucha en varios puertos (\(addresses.joined(separator: ", "))): no se usa ninguno."
        case .notLoopback(let address):
            "«tonamox serve» escucha en \(address), no solo en 127.0.0.1: no se usa."
        case .portShared(let command):
            "Otro proceso («\(command)») escucha en el mismo puerto que «tonamox serve»: no se usa."
        case .keyFileMissing:
            "No existe el archivo de clave de «tonamox serve»."
        case .keyFileNotRegular:
            "El archivo de clave no es un archivo normal (¿enlace simbólico?): no se lee."
        case .keyFileOwner:
            "El archivo de clave no es de tu usuario: no se lee."
        case .keyFileMode(let mode):
            "El archivo de clave tiene permisos \(String(mode, radix: 8)); deben ser 600. No se lee."
        case .keyFileMalformed:
            "El archivo de clave no tiene la forma «Authorization: Bearer …»."
        case .staleKey:
            "La clave del archivo es de una ejecución anterior de «tonamox serve»: el archivo no corresponde al "
                + "servidor que escucha ahora."
        case .connectFailed:
            "No se pudo conectar con 127.0.0.1 en el puerto de «tonamox serve»."
        }
    }
}

/// Finds a `tonamox serve` the owner started by hand and reads its key header file. A listener is used only when it
/// is the only `tonamox` process listening, on 127.0.0.1 alone, on a port no other process holds; nothing connects
/// and the key file is not read before that.
public enum LocalServe {
    public static let command = "tonamox"
    /// Larger than any header line the CLI writes; a bigger file is not read.
    static let maxKeyFileBytes = 1024

    /// `lsof -F pcn` output: `p<pid>` starts a process, `c<command>` names it, each `n<address>` is one socket.
    public static func parseListeners(_ output: String) -> [LocalServeListener] {
        var reader = ListenerReader()
        for line in output.split(whereSeparator: \.isNewline) {
            reader.take(line)
        }
        return reader.found
    }

    /// The port of the one `tonamox serve` to use, or why none is used.
    public static func port(in listeners: [LocalServeListener]) -> Result<UInt16, LocalServeError> {
        let own = listeners.filter { $0.command == command }
        let pids = Set(own.map(\.pid)).sorted()
        guard !own.isEmpty else { return .failure(.notRunning) }
        guard pids.count == 1 else { return .failure(.several(pids: pids)) }
        let ports = Set(own.map { portNumber(of: $0.address) })
        guard ports.count == 1 else { return .failure(.severalPorts(own.map(\.address))) }
        guard let only = ports.first, let port = only else {
            return .failure(.notLoopback(own.map(\.address).joined(separator: ", ")))
        }
        if let open = own.first(where: { !$0.address.hasPrefix("127.0.0.1:") }) {
            return .failure(.notLoopback(open.address))
        }
        if let other = listeners.first(where: { $0.pid != pids[0] && portNumber(of: $0.address) == port }) {
            return .failure(.portShared(command: other.command))
        }
        return .success(port)
    }

    static func portNumber(of address: String) -> UInt16? {
        guard let colon = address.lastIndex(of: ":") else { return nil }
        return UInt16(address[address.index(after: colon)...])
    }

    /// The key in `Authorization: Bearer <key>`, one line; `nil` for anything else.
    public static func key(fromHeaderLine text: String) -> String? {
        var line = Substring(text)
        if line.hasSuffix("\n") { line = line.dropLast() }
        let prefix = "Authorization: Bearer "
        guard line.hasPrefix(prefix) else { return nil }
        let key = line.dropFirst(prefix.count)
        guard !key.isEmpty, key.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else { return nil }
        return String(key)
    }

    /// Where `tonamox serve` writes its key header file (`ServeKeyFile` in the CLI).
    public static var defaultKeyFile: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "tonamox/server-key.header", directoryHint: .notDirectory)
    }

    /// Opened without following a link, then checked on the open descriptor: a regular file of this user, mode 600.
    public static func readKey(at url: URL) throws(LocalServeError) -> String {
        let descriptor = open(url.path(percentEncoded: false), O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw errno == ELOOP ? .keyFileNotRegular : .keyFileMissing }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { throw .keyFileNotRegular }
        guard status.st_uid == getuid() else { throw .keyFileOwner }
        let mode = Int(status.st_mode & 0o777)
        guard mode & 0o077 == 0 else { throw .keyFileMode(mode) }
        var buffer = [UInt8](repeating: 0, count: maxKeyFileBytes + 1)
        let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
        guard count > 0, count <= maxKeyFileBytes,
              let key = key(fromHeaderLine: String(decoding: buffer[0..<count], as: UTF8.self)) else {
            throw .keyFileMalformed
        }
        return key
    }

    #if os(macOS)
    /// lsof bounds each blocked stat call itself (15 s by default); this bounds the whole run.
    static let lookupDeadline: Duration = .seconds(30)

    /// Every TCP listener lsof can see for this user, without a shell. `nil` when lsof could not run, was cancelled
    /// or ran past `lookupDeadline`; cancelling terminates lsof and returns at once.
    public static func listeners() async -> [LocalServeListener]? {
        let arguments = ["-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]
        guard let result = await CommandRunner.run(URL(filePath: "/usr/sbin/lsof"), arguments: arguments,
                                                   deadline: lookupDeadline) else { return nil }
        // lsof exits 1 when nothing matches; output then is empty.
        guard result.status == 0 || result.output.isEmpty else { return nil }
        return parseListeners(String(decoding: result.output, as: UTF8.self))
    }
    #endif

    private static let queue = DispatchQueue(label: "tonamox.local-serve")

    /// A ready TCP connection to `127.0.0.1:port`.
    public static func connect(port: UInt16, timeout: Duration = .seconds(5)) async throws -> NWConnection {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { throw LocalServeError.connectFailed }
        let connection = NWConnection(host: "127.0.0.1", port: endpointPort, using: .tcp)
        let timer = Task {
            try await Task.sleep(for: timeout)
            connection.cancel()
        }
        defer { timer.cancel() }
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let resumed = Mutex(false)
                connection.stateUpdateHandler = { state in
                    let outcome: Result<Void, any Error>? = switch state {
                    case .ready: .success(())
                    case .waiting, .failed, .cancelled: .failure(LocalServeError.connectFailed)
                    default: nil
                    }
                    guard let outcome, resumed.withLock({ done in defer { done = true }; return !done }) else { return }
                    if case .failure = outcome { connection.cancel() }
                    continuation.resume(with: outcome)
                }
                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
        }
        return connection
    }

    /// The gate, then the key, then the same checks as for an iPhone: 401 without the key, an `on_device` model.
    /// `listeners` is lsof in the app and a fixed list in tests.
    public static func checkedServer(keyFile: URL = defaultKeyFile, timeout: Duration = .seconds(30),
                                     listeners: @Sendable () async -> [LocalServeListener]?)
        async throws -> LocalServeTarget {
        guard let found = await listeners() else {
            try Task.checkCancellation()
            throw LocalServeError.lookupFailed
        }
        let port = try port(in: found).get()
        try Task.checkCancellation()
        let key = try readKey(at: keyFile)
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: port, timeout: timeout)) {
            try await connect(port: port)
        }
        do {
            let model = try await api.checkedModel(apiKey: key)
            return LocalServeTarget(port: port, model: model, api: api, key: key)
        } catch WorkerFailure.unauthorized {
            throw LocalServeError.staleKey
        }
    }
}

extension LocalServe {
    /// The assistant's text for a failed Mac check. `WorkerFailure` and `WorkerHTTPError` messages name the iPhone;
    /// every case here names the Mac's `tonamox serve` instead.
    public static func message(for error: any Error) -> String {
        switch error {
        case let error as LocalServeError: error.message
        case let error as WorkerFailure: message(for: error)
        case let error as WorkerHTTPError: message(for: error)
        default: error.localizedDescription
        }
    }

    static func message(for failure: WorkerFailure) -> String {
        switch failure {
        case .keyNotRequired: "«tonamox serve» respondió sin clave: no se usa."
        case .unauthorized: "«tonamox serve» rechazó la clave."
        case .rateLimited(let retryAfter):
            "Límite de peticiones por minuto alcanzado; espera \(retryAfter ?? 60) s y repite."
        case .serverBusy: "El modelo de «tonamox serve» está ocupado."
        case .appBackgrounded: "«tonamox serve» respondió app_backgrounded: repite la prueba."
        case .modelChanged: "El modelo de «tonamox serve» cambió durante la prueba: repítela."
        case .modelUnavailable: "El modelo de «tonamox serve» no está disponible."
        case .modelNotFound: "«tonamox serve» ya no sirve ese modelo."
        case .misdirected: "El puerto no coincide con el de «tonamox serve»."
        case .egressNotOnDevice(let kind):
            "El modelo de «tonamox serve» no declara ejecutarse en este Mac (\(kind ?? "sin dato"))."
        case .noModels: "«tonamox serve» no sirve ningún modelo."
        case .unexpectedStatus, .malformedBody: "«tonamox serve»: " + failure.message
        }
    }

    static func message(for error: WorkerHTTPError) -> String {
        switch error {
        case .closedBeforeResponse: "«tonamox serve» cerró la conexión sin responder."
        case .timedOut: "«tonamox serve» no respondió a tiempo."
        case .malformedHead, .headTooLarge, .missingContentLength, .bodyTooLarge, .truncatedBody, .transport,
             .invalidRequestField:
            "«tonamox serve»: " + error.message
        }
    }

    /// The smoke verdict in words about this Mac.
    public static func message(for verdict: WorkerSmokeVerdict) -> String {
        switch verdict {
        case .passed: verdict.message
        case .thinkingActive: "Pensamiento sigue activo en «tonamox serve»: la respuesta trae razonamiento y no sirve de referencia."
        case .emptyReply: "«tonamox serve» respondió sin texto."
        }
    }
}

/// State while reading `lsof -F` lines; a helper so the loop body allocates nothing itself.
private struct ListenerReader {
    private(set) var found: [LocalServeListener] = []
    private var pid: Int32?
    private var name = ""

    mutating func take(_ line: Substring) {
        guard let tag = line.first else { return }
        let value = line.dropFirst()
        switch tag {
        case "p":
            pid = Int32(value)
            name = ""
        case "c":
            name = String(value)
        case "n":
            if let pid { found.append(LocalServeListener(pid: pid, command: name, address: String(value))) }
        default:
            return
        }
    }
}

/// A checked `tonamox serve`: holds its key for the smoke call and never prints it.
public struct LocalServeTarget: Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    public let port: UInt16
    public let model: WorkerModel
    let api: WorkerAPI
    private let key: String

    init(port: UInt16, model: WorkerModel, api: WorkerAPI, key: String) {
        self.port = port
        self.model = model
        self.api = api
        self.key = key
    }

    /// The same non-streamed call the iPhone smoke makes, with a fresh connection.
    public func complete(prompt: String, maxTokens: Int) async throws -> WorkerCompletion {
        try await api.complete(model: model.id, prompt: prompt, maxTokens: maxTokens, apiKey: key)
    }

    /// A prepared chat body with this server's key, answered as is.
    public func chatCompletion(body: Data) async throws -> WorkerHTTPResponse {
        try await api.chatCompletion(body: body, apiKey: key)
    }

    public var description: String { "LocalServeTarget(port: \(port), model: \(model.id))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["port": port, "model": model.id]) }
}
