import Foundation
import Network

/// A model as the worker's `/v1/models` lists it. `egressKind` is self-reported: a sanity check, not a guarantee.
public struct WorkerModel: Sendable, Equatable {
    public let id: String
    public let contextLength: Int?
    public let egressKind: String?

    public init(id: String, contextLength: Int?, egressKind: String?) {
        self.id = id
        self.contextLength = contextLength
        self.egressKind = egressKind
    }

    public var isOnDevice: Bool {
        egressKind == "on_device"
    }
}

/// One non-streamed answer.
public struct WorkerCompletion: Sendable, Equatable {
    public let text: String
    /// `nil` when the reply carried no `reasoning_content`; set means thinking was still on.
    public let reasoning: String?
    public let finishReason: String?
    public let promptTokens: Int?
    public let completionTokens: Int?
    public let wallTime: Duration

    public init(text: String, reasoning: String?, finishReason: String?, promptTokens: Int?, completionTokens: Int?,
                wallTime: Duration) {
        self.text = text
        self.reasoning = reasoning
        self.finishReason = finishReason
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.wallTime = wallTime
    }
}

/// What the assistant shows when a worker answers but not as expected. Never carries the key.
public enum WorkerFailure: Error, Equatable, Sendable {
    /// `/v1/models` answered 200 without a key.
    case keyNotRequired
    case unauthorized(code: String?)
    case rateLimited(retryAfter: Int?)
    case serverBusy(retryAfter: Int?)
    case appBackgrounded
    case modelChanged
    case modelUnavailable
    case modelNotFound
    /// 421: the `Host` port differs from the port the phone's server is bound to.
    case misdirected
    /// The model does not claim `on_device`; `nil` when the field is missing.
    case egressNotOnDevice(String?)
    case noModels
    case unexpectedStatus(Int, code: String?)
    case malformedBody

    public var message: String {
        switch self {
        case .keyNotRequired: "El servidor respondió sin clave: se rechaza este iPhone."
        case .unauthorized: "La clave no es válida o fue revocada."
        case .rateLimited: "Límite de peticiones por minuto alcanzado."
        case .serverBusy: "El modelo del iPhone está ocupado."
        case .appBackgrounded: "Vuelve a abrir Tonamox Remote: la app pasó a segundo plano."
        case .modelChanged: "El modelo cambió en el iPhone."
        case .modelUnavailable: "El modelo del iPhone no está disponible."
        case .modelNotFound: "El iPhone ya no sirve ese modelo."
        case .misdirected: "El puerto no coincide con el del servidor del iPhone."
        case .egressNotOnDevice(let kind): "El modelo no declara ejecutarse en el iPhone (\(kind ?? "sin dato"))."
        case .noModels: "El iPhone no sirve ningún modelo."
        case .unexpectedStatus(let status, let code): "Respuesta \(status)\(code.map { " (\($0))" } ?? "")."
        case .malformedBody: "Respuesta JSON ilegible."
        }
    }

    /// Text the phone supplied, before it reaches the UI: printable ASCII only, capped.
    static func printable(_ text: String?) -> String? {
        text.map { String($0.unicodeScalars.filter { (0x20...0x7E).contains($0.value) }.prefix(40).map(Character.init)) }
    }

    /// The failure a non-2xx answer means.
    public static func from(_ response: WorkerHTTPResponse) -> WorkerFailure {
        let code = printable(response.errorCode)
        switch (response.status, code) {
        case (401, _): return .unauthorized(code: code)
        case (429, "rate_limited"): return .rateLimited(retryAfter: response.retryAfter)
        case (429, "server_busy"), (503, "server_busy"): return .serverBusy(retryAfter: response.retryAfter)
        case (503, "app_backgrounded"): return .appBackgrounded
        case (503, "model_changed"): return .modelChanged
        case (503, "model_unavailable"): return .modelUnavailable
        case (404, "model_not_found"): return .modelNotFound
        case (421, _): return .misdirected
        default: return .unexpectedStatus(response.status, code: code)
        }
    }
}

/// The calls the Mac assistant makes to one iPhone worker. `connect` opens a fresh ready connection per request
/// (a usbmux tunnel in the app, loopback in tests).
public struct WorkerAPI: Sendable {
    public let http: WorkerHTTPClient
    private let connect: @Sendable () async throws -> NWConnection

    public init(http: WorkerHTTPClient = WorkerHTTPClient(),
                connect: @escaping @Sendable () async throws -> NWConnection) {
        self.http = http
        self.connect = connect
    }

    /// `/v1/models` without a key must answer 401; a 200 is refused, as is anything else.
    public func checkKeyRequired() async throws {
        let response = try await send(WorkerHTTPRequest(method: "GET", path: "/v1/models"))
        switch response.status {
        case 401: return
        case 200..<300: throw WorkerFailure.keyNotRequired
        default: throw WorkerFailure.from(response)
        }
    }

    public func models(apiKey: String) async throws -> [WorkerModel] {
        let response = try await send(WorkerHTTPRequest(method: "GET", path: "/v1/models", apiKey: apiKey))
        guard response.status == 200 else { throw WorkerFailure.from(response) }
        return try Self.decodeModels(response.body)
    }

    /// The probe before a key is ever sent, then the authenticated list. Returns the model `id` names (the only
    /// one when `id` is nil), refused unless it claims `on_device`.
    public func checkedModel(id: String? = nil, apiKey: String) async throws -> WorkerModel {
        try await checkKeyRequired()
        let listed = try await models(apiKey: apiKey)
        let chosen = if let id { listed.first { $0.id == id } } else { listed.first }
        guard let model = chosen else { throw id == nil ? WorkerFailure.noModels : WorkerFailure.modelNotFound }
        guard model.isOnDevice else { throw WorkerFailure.egressNotOnDevice(WorkerFailure.printable(model.egressKind)) }
        return model
    }

    public func complete(model: String, prompt: String, maxTokens: Int, apiKey: String) async throws -> WorkerCompletion {
        let payload: [String: Any] = [
            "model": model, "stream": false, "max_tokens": maxTokens,
            "messages": [["role": "user", "content": prompt]],
        ]
        let body = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let started = ContinuousClock.now
        let response = try await send(WorkerHTTPRequest(method: "POST", path: "/v1/chat/completions", body: body,
                                                         apiKey: apiKey))
        let elapsed = ContinuousClock.now - started
        guard response.status == 200 else { throw WorkerFailure.from(response) }
        return try Self.decodeCompletion(response.body, wallTime: elapsed)
    }

    /// A prepared chat body, answered as is: the caller reads status, headers and body itself (the labelled
    /// classification runner needs `Retry-After` and the error body of a 429).
    public func chatCompletion(body: Data, apiKey: String) async throws -> WorkerHTTPResponse {
        try await send(WorkerHTTPRequest(method: "POST", path: "/v1/chat/completions", body: body, apiKey: apiKey))
    }

    private func send(_ request: WorkerHTTPRequest) async throws -> WorkerHTTPResponse {
        try await http.send(request, connect: connect)
    }

    static func decodeModels(_ body: Data) throws -> [WorkerModel] {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let entries = object["data"] as? [[String: Any]] else {
            throw WorkerFailure.malformedBody
        }
        return entries.compactMap { entry in
            guard let id = entry["id"] as? String else { return nil }
            let tonamox = entry["tonamox"] as? [String: Any]
            let egress = tonamox?["egress"] as? [String: Any]
            return WorkerModel(id: id, contextLength: tonamox?["context_length"] as? Int,
                               egressKind: egress?["kind"] as? String)
        }
    }

    static func decodeCompletion(_ body: Data, wallTime: Duration) throws -> WorkerCompletion {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let choice = (object["choices"] as? [[String: Any]])?.first,
              let message = choice["message"] as? [String: Any] else {
            throw WorkerFailure.malformedBody
        }
        let usage = object["usage"] as? [String: Any]
        return WorkerCompletion(text: message["content"] as? String ?? "",
                                reasoning: message["reasoning_content"] as? String,
                                finishReason: choice["finish_reason"] as? String,
                                promptTokens: usage?["prompt_tokens"] as? Int,
                                completionTokens: usage?["completion_tokens"] as? Int,
                                wallTime: wallTime)
    }
}
