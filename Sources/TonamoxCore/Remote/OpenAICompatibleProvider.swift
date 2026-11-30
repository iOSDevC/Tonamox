import Foundation

/// A ``RemoteLLMProvider`` speaking the OpenAI `/chat/completions` dialect.
///
/// One conformer covers hosted OpenAI, the user's own `llama-server`
/// (`http://127.0.0.1:8080/v1`), Ollama's `/v1` compat endpoint, and any other
/// OpenAI-compatible server. `baseURL` is the segment the `chat/completions`
/// path is appended to; the API key is optional (local servers ignore it).
/// `streaming` picks SSE deltas (default) or a single non-streamed JSON
/// response — the robust path for endpoints whose SSE/usage support is
/// unverified. The GitHub Models preset is unavailable: GitHub retired that
/// service on 2026-07-30.
public struct OpenAICompatibleProvider: RemoteLLMProvider {
    public let id: String
    public let displayName: String
    public let retentionNote: String
    private let baseURL: URL
    private let apiKey: String?
    private let streaming: Bool
    /// The session of both paths (refusing redirects per task); tests swap in one with a stub `URLProtocol`.
    var makeSession: @Sendable () -> URLSession = { SSELineStream.makeSession() }
    /// `false` leaves `temperature` out of the body, for servers that deprecated or ignore it (Gemini, MiniMax).
    public internal(set) var sendsTemperature: Bool
    /// Extra top-level string fields of the body, such as `reasoning_effort: "none"`. A key in
    /// ``reservedBodyFields`` is dropped: these fields never override what the provider itself sends.
    public let extraBodyFields: [String: String]

    /// The body fields this provider sets itself.
    public static let reservedBodyFields: Set<String> = [
        "model", "messages", "max_tokens", "stream", "stream_options", "temperature",
    ]

    public init(
        id: String,
        displayName: String,
        baseURL: URL,
        apiKey: String? = nil,
        streaming: Bool = true,
        sendsTemperature: Bool = true,
        extraBodyFields: [String: String] = [:],
        retentionNote: String = "Sent to an OpenAI-compatible endpoint."
    ) {
        self.id = id
        self.displayName = displayName
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.streaming = streaming
        self.sendsTemperature = sendsTemperature
        self.extraBodyFields = extraBodyFields.filter { !Self.reservedBodyFields.contains($0.key) }
        self.retentionNote = retentionNote
    }

    /// Build a provider from a discovered local llama-server / Ollama / Magnitude endpoint.
    public static func from(_ status: LocalProviderStatus) -> OpenAICompatibleProvider {
        // Ollama's status URL is its native API root; the OpenAI dialect lives under /v1.
        OpenAICompatibleProvider(
            id: "local.\(status.kind.rawValue)",
            displayName: "\(status.kind.displayName) (local)",
            baseURL: status.kind == .ollama ? status.baseURL.appending(path: "v1") : status.baseURL,
            apiKey: nil,
            retentionNote: "Runs on your own machine — nothing leaves your device.")
    }

    /// Retired: GitHub shut down GitHub Models on 2026-07-30, and its endpoint no
    /// longer serves completions.
    @available(*, unavailable, message: "GitHub retired GitHub Models on 2026-07-30. Use a local llama-server/Ollama (OpenAICompatibleProvider.from(_:)), OpenAI, Anthropic, or OpenAICompatibleProvider(id:displayName:baseURL:apiKey:).")
    public static func gitHubModels(apiKey: String) -> OpenAICompatibleProvider {
        fatalError("GitHub retired GitHub Models on 2026-07-30. Use a local llama-server/Ollama (OpenAICompatibleProvider.from(_:)), OpenAI, Anthropic, or OpenAICompatibleProvider(id:displayName:baseURL:apiKey:).")
    }

    /// ``id`` plus `baseURL`'s scheme, host, port and path, plus any ``extraBodyFields`` (they change the answer);
    /// the API key is never part of it.
    public var cacheIdentity: String {
        let base = EndpointIdentity.cacheIdentity(id: id, baseURL: baseURL)
        guard !extraBodyFields.isEmpty else { return base }
        let fields = extraBodyFields.sorted { $0.key < $1.key }
            .map { Self.escapedIdentityPart($0.key) + "=" + Self.escapedIdentityPart($0.value) }
        return base + "+" + fields.joined(separator: "&")
    }

    /// Escapes `&` and `=` so two different field sets cannot share an identity.
    private static func escapedIdentityPart(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: identitySafe) ?? text
    }

    private static let identitySafe: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    public func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        streaming ? streamSSE(request) : sendOnce(request)
    }

    /// SSE path: stream `data:` deltas via the shared line reader.
    private func streamSSE(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try makeRequest(request)
                    let session = makeSession()
                    defer { session.invalidateAndCancel() }
                    for try await line in SSELineStream.lines(for: urlRequest, session: session) {
                        if Task.isCancelled { break }
                        guard let chunk = Self.chunk(from: line) else { continue }
                        // An error event after a 200 (Gemini's quota, rate-limit or safety stop) must fail the
                        // stream, or the partial answer is cached and recorded as a completed call.
                        if let failure = chunk.error {
                            let message = String((failure.message ?? "").prefix(600))
                            throw TonamoxError.remoteFailed(failure.code ?? -1, message)
                        }
                        for event in Self.events(from: chunk) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Non-streaming path: one POST, decode the full completion, yield the whole
    /// message plus exact usage. Robust for endpoints whose SSE/usage support is
    /// unverified.
    private func sendOnce(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try makeRequest(request)
                    let session = makeSession()
                    defer { session.invalidateAndCancel() }
                    let (data, response) = try await session.data(for: urlRequest, delegate: NoRedirectDelegate.shared)
                    guard let http = response as? HTTPURLResponse else {
                        throw TonamoxError.remoteFailed(-1, "No HTTP response")
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        let body = String(data: data, encoding: .utf8) ?? ""
                        throw TonamoxError.remoteFailed(http.statusCode, String(body.prefix(600)))
                    }
                    let completion = try JSONDecoder().decode(Completion.self, from: data)
                    let message = completion.choices?.first?.message
                    if let reasoning = message?.reasoning_content ?? message?.reasoning, !reasoning.isEmpty {
                        continuation.yield(.reasoning(reasoning))
                    }
                    if let content = message?.content, !content.isEmpty {
                        continuation.yield(.token(content))
                    }
                    if let usage = Self.tokenUsage(completion.usage) {
                        continuation.yield(.usage(usage))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Request

    func makeRequest(_ req: RemoteRequest) throws -> URLRequest {
        var messages = req.messages
        if let system = req.system {
            messages.insert(["role": "system", "content": system], at: 0)
        }
        let wireMessages = req.bodyMessages(messages) { text, image in
            [["type": "text", "text": text], ["type": "image_url", "image_url": ["url": image.dataURL]]]
        }
        var body: [String: Any] = [
            "model": req.model,
            "messages": wireMessages,
            "max_tokens": req.maxTokens,
            "stream": streaming,
        ]
        if sendsTemperature {
            body["temperature"] = req.temperature
        }
        if streaming {
            body["stream_options"] = ["include_usage": true]
        }
        for (key, value) in extraBodyFields where body[key] == nil {
            body[key] = value
        }
        var r = URLRequest(url: baseURL.appending(path: "chat/completions"))
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(streaming ? "text/event-stream" : "application/json", forHTTPHeaderField: "Accept")
        if let apiKey, !apiKey.isEmpty {
            r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    // MARK: - SSE parsing (OpenAI dialect)

    static func parse(line: String) -> [RemoteEvent] {
        chunk(from: line).map(events(from:)) ?? []
    }

    private static func chunk(from line: String) -> Chunk? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]", let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Chunk.self, from: data)
    }

    private static func events(from chunk: Chunk) -> [RemoteEvent] {
        var events: [RemoteEvent] = []
        let delta = chunk.choices?.first?.delta
        if let reasoning = delta?.reasoning_content ?? delta?.reasoning, !reasoning.isEmpty {
            events.append(.reasoning(reasoning))
        }
        if let content = delta?.content, !content.isEmpty {
            events.append(.token(content))
        }
        if let usage = tokenUsage(chunk.usage) {
            events.append(.usage(usage))
        }
        return events
    }

    /// Both counts or nothing: a missing count is unknown, and pricing it as 0 would undercount the call.
    private static func tokenUsage(_ usage: Chunk.Usage?) -> TokenUsage? {
        guard let input = usage?.prompt_tokens, let output = usage?.completion_tokens else { return nil }
        return TokenUsage(inputTokens: input, outputTokens: output)
    }

    private struct Chunk: Decodable {
        struct Choice: Decodable {
            /// Reasoning arrives as `reasoning_content` (llama-server, Magnitude) or, on some servers, `reasoning`.
            struct Delta: Decodable {
                let content: String?
                let reasoning_content: String?
                let reasoning: String?
            }
            /// Optional: a finishing chunk may carry only `finish_reason` and usage, which must not be dropped.
            let delta: Delta?
        }
        struct Usage: Decodable {
            let prompt_tokens: Int?
            let completion_tokens: Int?
        }
        /// `{"error":{"code","message"}}`; some servers send the message as a bare string.
        struct StreamError: Decodable {
            let code: Int?
            let message: String?

            private enum CodingKeys: String, CodingKey { case code, message }

            init(from decoder: any Decoder) throws {
                if let text = try? decoder.singleValueContainer().decode(String.self) {
                    code = nil
                    message = text
                    return
                }
                let container = try decoder.container(keyedBy: CodingKeys.self)
                // OpenAI's `code` is a string such as "rate_limit_exceeded"; only Gemini's numeric one is kept.
                code = try? container.decodeIfPresent(Int.self, forKey: .code)
                message = try? container.decodeIfPresent(String.self, forKey: .message)
            }
        }
        let choices: [Choice]?
        let usage: Usage?
        let error: StreamError?
    }

    // MARK: - Non-streaming response (OpenAI dialect)

    private struct Completion: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
                let reasoning_content: String?
                let reasoning: String?
            }
            let message: Message
        }
        let choices: [Choice]?
        let usage: Chunk.Usage?
    }
}
