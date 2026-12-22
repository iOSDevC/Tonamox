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

    /// Context tokens (~4 characters each) the engine may receive.
    public var contextTokens: Int {
        max(Self.minimumContextTokens, Int(Double(contextWindow) * keepRatio) - answerTokens)
    }

    /// Characters that keep a text within ``contextTokens`` under the ~4 characters per token estimate.
    var contextCharacters: Int { contextTokens * 4 }
}
