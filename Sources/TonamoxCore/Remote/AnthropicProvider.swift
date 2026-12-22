import Foundation

/// A ``RemoteLLMProvider`` for Anthropic's Messages API (`/v1/messages`) with
/// streaming. Parses the named-event SSE dialect and reports exact token usage.
public struct AnthropicProvider: RemoteLLMProvider {
    public let id = "cloud.anthropic"
    public let displayName = "Anthropic (Claude)"
    public let retentionNote = "Sent to Anthropic's API. See their data-retention policy."

    private let apiKey: String
    private let baseURL: URL
    private let version: String
    /// Tests swap in a session with a stub `URLProtocol`.
    var makeSession: @Sendable () -> URLSession = { SSELineStream.makeSession() }

    public init(
        apiKey: String,
        baseURL: URL = URL(string: "https://api.anthropic.com")!,
        version: String = "2023-06-01"
    ) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.version = version
    }

    /// ``id`` plus `baseURL`'s scheme, host, port and path; the API key is never part of it.
    public var cacheIdentity: String { EndpointIdentity.cacheIdentity(id: id, baseURL: baseURL) }

    public func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try makeRequest(request)
                    let session = makeSession()
                    defer { session.invalidateAndCancel() }
                    let info = ResponseInfoBox()
                    var start: Event.Usage?
                    let decoder = JSONDecoder()
                    let lines = SSELineStream.lines(for: urlRequest, session: session, onResponse: { info.set($0) })
                    for try await line in lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard !payload.isEmpty, let data = payload.data(using: .utf8),
                              let event = try? decoder.decode(Event.self, from: data) else { continue }
                        switch event.type {
                        case "content_block_delta":
                            if let text = event.delta?.text, !text.isEmpty {
                                continuation.yield(.token(text))
                            }
                        case "message_start":
                            start = event.message?.usage
                        case "message_delta":
                            if let usage = Self.tokenUsage(event.usage, start: start) {
                                continuation.yield(.usage(usage.attaching(info.value)))
                            }
                        case "error":
                            // A mid-stream error (overloaded_error) must fail the turn, not end it as complete.
                            throw TonamoxError.remoteFailed(-1, String(payload.prefix(600)))
                        default:
                            break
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

    // MARK: - Request

    func makeRequest(_ req: RemoteRequest) throws -> URLRequest {
        // Anthropic keeps `system` at the top level; messages carry only user/assistant.
        let messages = req.messages.filter { $0["role"] != "system" }
        let wireMessages = req.bodyMessages(messages) { text, image in
            [["type": "image",
              "source": ["type": "base64", "media_type": image.mediaType, "data": image.data.base64EncodedString()]],
             ["type": "text", "text": text]]
        }
        var body: [String: Any] = [
            "model": req.model,
            "max_tokens": req.maxTokens,
            "messages": wireMessages,
            "stream": true,
        ]
        var sendsTemperature = Self.acceptsTemperature(req.model)
        if let reasoning = req.reasoning, let profile = Self.reasoningProfile(req.model) {
            if let thinking = Self.thinkingField(reasoning, profile: profile, maxTokens: req.maxTokens) {
                body["thinking"] = thinking.field
                // 4.5 / 4.6 reject `temperature` while thinking.
                if thinking.turnsOn { sendsTemperature = false }
            }
            if profile.takesEffort, let effort = reasoning.effort { body["output_config"] = ["effort": effort] }
        }
        if sendsTemperature { body["temperature"] = req.temperature }
        if let system = req.system { body["system"] = system }

        var r = URLRequest(url: baseURL.appending(path: "v1/messages"))
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        r.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        r.setValue(version, forHTTPHeaderField: "anthropic-version")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    /// The 5 family and Opus 4.7 / 4.8 reject sampling parameters with a 400, whatever the thinking state.
    static func acceptsTemperature(_ model: String) -> Bool {
        !["claude-opus-5", "claude-sonnet-5", "claude-haiku-5", "claude-fable-5", "claude-mythos-5",
          "claude-opus-4-7", "claude-opus-4-8"]
            .contains { model.hasPrefix($0) }
    }

    // MARK: - Reasoning

    /// How a model takes `thinking` and `output_config.effort`.
    struct ReasoningProfile: Equatable {
        enum ThinkingOn: Equatable {
            /// On is the model's default: no field is sent.
            case byDefault
            /// `{type: adaptive}`; omitting it runs without thinking.
            case adaptive
            /// `{type: enabled, budget_tokens}`.
            case budgeted
        }
        /// The `thinking.type` that turns it off; nil when the model rejects every off value.
        let offType: String?
        let whenOn: ThinkingOn
        /// Sonnet 4.5 and Haiku 4.5 reject `output_config.effort`.
        let takesEffort: Bool
    }

    /// What a request's reasoning adds to the ``ResponseCache`` key: nil for a model that gets no reasoning field.
    func cacheKeyReasoning(_ reasoning: RemoteReasoning?, model: String) -> RemoteReasoning? {
        Self.reasoningProfile(model) == nil ? nil : reasoning
    }

    /// The documented mapping for `model` (trimmed and lowercased: an exact id, one with a `-YYYYMMDD` snapshot
    /// suffix, or any `-` suffix on Fable and Mythos); nil for any other model, which then gets no reasoning field.
    /// TerminalBridgeKit's `RemoteReasoningTable` matches with the same rule.
    static func reasoningProfile(_ model: String) -> ReasoningProfile? {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return documentedProfiles.first { matches(id, base: $0.base, anyVersion: $0.anyVersion) }?.profile
    }

    private static let documentedProfiles: [(base: String, anyVersion: Bool, profile: ReasoningProfile)] = [
        ("claude-opus-5-5", false, ReasoningProfile(offType: nil, whenOn: .byDefault, takesEffort: true)),
        ("claude-fable-5", true, ReasoningProfile(offType: nil, whenOn: .byDefault, takesEffort: true)),
        ("claude-mythos-5", true, ReasoningProfile(offType: nil, whenOn: .byDefault, takesEffort: true)),
        ("claude-sonnet-5-5", false, ReasoningProfile(offType: "between_tools", whenOn: .byDefault, takesEffort: true)),
        ("claude-haiku-5-5", false, ReasoningProfile(offType: "disabled", whenOn: .byDefault, takesEffort: true)),
        ("claude-opus-5", false, ReasoningProfile(offType: "disabled", whenOn: .byDefault, takesEffort: true)),
        ("claude-sonnet-5", false, ReasoningProfile(offType: "disabled", whenOn: .byDefault, takesEffort: true)),
        ("claude-opus-4-8", false, ReasoningProfile(offType: "disabled", whenOn: .adaptive, takesEffort: true)),
        ("claude-opus-4-7", false, ReasoningProfile(offType: "disabled", whenOn: .adaptive, takesEffort: true)),
        ("claude-opus-4-6", false, ReasoningProfile(offType: "disabled", whenOn: .adaptive, takesEffort: true)),
        ("claude-sonnet-4-6", false, ReasoningProfile(offType: "disabled", whenOn: .adaptive, takesEffort: true)),
        ("claude-opus-4-5", false, ReasoningProfile(offType: "disabled", whenOn: .budgeted, takesEffort: true)),
        ("claude-sonnet-4-5", false, ReasoningProfile(offType: "disabled", whenOn: .budgeted, takesEffort: false)),
        ("claude-haiku-4-5", false, ReasoningProfile(offType: "disabled", whenOn: .budgeted, takesEffort: false)),
    ]

    /// `claude-opus-5` must not match `claude-opus-5-5`, so only an 8-digit snapshot suffix is accepted unless every
    /// version of the family behaves the same (`anyVersion`).
    private static func matches(_ model: String, base: String, anyVersion: Bool) -> Bool {
        guard model.hasPrefix(base) else { return false }
        let rest = model.dropFirst(base.count)
        if rest.isEmpty { return true }
        guard rest.first == "-" else { return false }
        let suffix = rest.dropFirst()
        if anyVersion { return !suffix.isEmpty }
        return suffix.count == 8 && suffix.allSatisfy(\.isASCII) && suffix.allSatisfy(\.isNumber)
    }

    /// The `thinking` object for `reasoning` and whether it turns thinking on; nil sends no field.
    /// A 4.5 budget is the effort's ``RemoteReasoning/outputAllowance``, kept under `maxTokens`; below the API's
    /// 1024 minimum thinking is not requested.
    static func thinkingField(
        _ reasoning: RemoteReasoning, profile: ReasoningProfile, maxTokens: Int
    ) -> (field: [String: Any], turnsOn: Bool)? {
        switch reasoning.thinking {
        case nil:
            return nil
        case false?:
            return profile.offType.map { (["type": $0], false) }
        case true?:
            switch profile.whenOn {
            case .byDefault:
                return nil
            case .adaptive:
                return (["type": "adaptive"], true)
            case .budgeted:
                let budget = min(reasoning.outputAllowance, maxTokens - 1)
                guard budget >= 1024 else { return nil }
                return (["type": "enabled", "budget_tokens": budget], true)
            }
        }
    }

    /// Both counts or nothing: a missing count is unknown, and pricing it as 0 would undercount the call.
    /// `message_delta` is cumulative and may repeat the input fields; otherwise they come from `message_start`.
    /// The input total is the three input fields; cache reads also go to ``TokenUsage/cachedInputTokens``.
    static func tokenUsage(_ usage: Event.Usage?, start: Event.Usage?) -> TokenUsage? {
        guard let input = usage?.input_tokens ?? start?.input_tokens, let output = usage?.output_tokens else {
            return nil
        }
        let cacheWrite = usage?.cache_creation_input_tokens ?? start?.cache_creation_input_tokens
        let cacheRead = usage?.cache_read_input_tokens ?? start?.cache_read_input_tokens
        return TokenUsage(
            inputTokens: input + (cacheWrite ?? 0) + (cacheRead ?? 0), outputTokens: output,
            cachedInputTokens: cacheRead, cacheWriteInputTokens: cacheWrite,
            reasoningTokens: usage?.output_tokens_details?.thinking_tokens)
    }

    // MARK: - SSE event (Anthropic dialect)

    struct Event: Decodable {
        struct Delta: Decodable { let text: String? }
        struct Usage: Decodable {
            struct OutputDetails: Decodable { let thinking_tokens: Int? }
            let input_tokens: Int?
            let output_tokens: Int?
            let cache_creation_input_tokens: Int?
            let cache_read_input_tokens: Int?
            let output_tokens_details: OutputDetails?
        }
        struct Message: Decodable { let usage: Usage? }
        let type: String
        let delta: Delta?
        let usage: Usage?
        let message: Message?
    }
}
