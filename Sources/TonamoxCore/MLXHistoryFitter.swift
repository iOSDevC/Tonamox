import Foundation

// MARK: - MLXHistoryFitter

/// Keeps a conversation inside MLX's rotating KV window, which would otherwise overwrite its oldest tokens, the system
/// prompt included, without an error. As ``GGUFPromptFitter``, but counting real tokens.
struct MLXHistoryFitter: Sendable {
    typealias Messages = [[String: any Sendable]]

    /// `nil` when nothing is dropped: the model's cache has no window.
    let windowSize: Int?
    let replyBudget: Int

    /// Room kept for the reply, as on GGUF: the budget, at most a quarter of the window.
    private func overflows(_ promptTokens: Int) -> Bool {
        guard let windowSize else { return false }
        return promptTokens + min(max(replyBudget, 0), windowSize / 4) > windowSize
    }

    /// Renders `messages`, dropping their oldest exchanges while the prompt and the reply's room exceed the window.
    /// System messages and the newest user turn always stay, so a conversation of one user turn is never changed.
    func fitted<Prompt>(
        _ messages: Messages,
        render: (Messages) async throws -> Prompt,
        tokenCount: (Prompt) -> Int
    ) async throws -> (prompt: Prompt, historyKept: Int) {
        var kept = messages
        var prompt = try await render(kept)
        while overflows(tokenCount(prompt)), let shorter = Self.droppingOldestExchange(kept) {
            kept = shorter
            prompt = try await render(kept)
        }
        return (prompt, max(0, Self.userTurns(in: kept).count - 1))
    }

    static func hasHistory(_ messages: Messages) -> Bool { userTurns(in: messages).count > 1 }

    /// `nil` when only the last user turn is left.
    static func droppingOldestExchange(_ messages: Messages) -> Messages? {
        let turns = userTurns(in: messages)
        guard turns.count > 1 else { return nil }
        return messages.indices.filter { index in
            !(turns[0]..<turns[1]).contains(index) || role(of: messages[index]) == "system"
        }.map { messages[$0] }
    }

    private static func userTurns(in messages: Messages) -> [Int] {
        messages.indices.filter { role(of: messages[$0]) == "user" }
    }

    private static func role(of message: [String: any Sendable]) -> String? { message["role"] as? String }
}
