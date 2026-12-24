import Foundation

/// How much context an engine may receive: `contextWindow × keepRatio − answerTokens`, at least 256 tokens.
/// The same budget
/// ``HybridEscalator/preparePayload(for:systemPrompt:context:question:maxTokens:keepRatio:redactPII:image:)``
/// compresses to, so a context sized by it is sent unchanged.
public struct EngineBudget: Sendable, Hashable, Codable {
    public static let minimumContextTokens = 256
    /// What `preparePayload` assumes when a target's context length is unknown.
    public static let defaultContextWindow = 8192

    public let contextWindow: Int
    public let answerTokens: Int
    public let keepRatio: Double

    public init(contextWindow: Int, answerTokens: Int = 1024, keepRatio: Double = 0.5) {
        self.contextWindow = contextWindow
        self.answerTokens = answerTokens
        self.keepRatio = keepRatio
    }

    public init(target: RemoteTarget, answerTokens: Int = 1024, keepRatio: Double = 0.5) {
        self.init(
            contextWindow: target.contextLength ?? Self.defaultContextWindow,
            answerTokens: answerTokens, keepRatio: keepRatio)
    }

    /// Context tokens the engine may receive: about 4 characters each, fewer in Korean and Chinese.
    public var contextTokens: Int {
        max(Self.minimumContextTokens, Int(Double(contextWindow) * keepRatio) - answerTokens)
    }

    /// The ``TokenEstimate/plainCharacters(in:)`` that keep a text within ``contextTokens``.
    var contextCharacters: Int { contextTokens * 4 }
}
