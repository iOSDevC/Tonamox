import Foundation

// MARK: - ChatExchange

/// A question already asked and the answer it got, to send again with
/// ``Tonamox/generate(_:history:systemPrompt:maxTokens:reasoning:onPiece:)``.
public struct ChatExchange: Sendable, Equatable {
    public let question: String
    /// May start with the model's reasoning, which is not sent.
    public let answer: String

    public init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }

    /// The two turns a model receives. `nil` when either side has no text: chat templates need alternating roles, and
    /// a missing turn would join two questions into one.
    var turns: [[String: String]]? {
        let reply = ReasoningSplitter.withoutReasoning(answer)
        guard !LlamaChatNormalizer.isBlank(question), !LlamaChatNormalizer.isBlank(reply) else { return nil }
        return [["role": "user", "content": question], ["role": "assistant", "content": reply]]
    }
}

// MARK: - Generation with history

extension Tonamox {
    /// ``generate(_:systemPrompt:maxTokens:reasoning:onPiece:)`` with the exchanges before `prompt`, oldest first.
    ///
    /// Leading reasoning is removed from each answer, and an exchange whose question or remaining answer is blank is
    /// left out. With nothing to send, this is the single-turn call. A prompt over the context window loses its oldest
    /// exchanges, never the system prompt or `prompt`; ``lastHistoryKept`` says how many stayed.
    public func generate(
        _ prompt: String,
        history: [ChatExchange],
        systemPrompt: String? = nil,
        maxTokens: Int = 1024,
        reasoning: ReasoningOptions? = nil,
        onPiece: @escaping @MainActor (String) -> Void
    ) async throws {
        let earlier = history.compactMap(\.turns).flatMap { $0 }
        guard !earlier.isEmpty else {
            return try await generate(prompt, systemPrompt: systemPrompt, maxTokens: maxTokens, reasoning: reasoning,
                                      onPiece: onPiece)
        }
        let system = systemPrompt.map { [["role": "system", "content": $0]] } ?? []
        try await generateMessages(system + earlier + [["role": "user", "content": prompt]], maxTokens: maxTokens,
                                   reasoning: reasoning, onPiece: onPiece)
    }

    /// How many exchanges before the newest question the last prompt really had, counted from the newest: fewer than
    /// were sent when the oldest did not fit the context window. Set too when the reply was stopped or failed after
    /// the model read its prompt. `nil` after a turn without history, when the prompt was not read, and for models
    /// that do not report it (Apple Intelligence, remote).
    public var lastHistoryKept: Int? { engine.lastHistoryKept }
}

// MARK: - HistoryReporting

/// A backend that knows how many earlier exchanges its last prompt had after trimming to its window.
@MainActor
protocol HistoryReporting: AnyObject {
    /// Cleared by the caller before a turn, so one that never reaches the model leaves `nil`.
    var lastHistoryKept: Int? { get set }
}
