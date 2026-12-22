import Foundation

/// When a chat turn searches the web, and how the results join the user's message.
public enum WebSearchChatPolicy {
    /// Off by default.
    public static let defaultsKey = "chat.webSearch"
    public static let questionHeading = "Pregunta del usuario:"

    /// A stored «on» without a source is off, so a build without a source never searches because of an old setting.
    /// A model with its safety filters removed never searches; the stored value is kept for the next model.
    public static func isEffective(stored: Bool, sourceAvailable: Bool, modelBlocksSearch: Bool) -> Bool {
        stored && sourceAvailable && !modelBlocksSearch
    }

    /// A choice flagged as uncensored (``ModifiedModelHeuristic``, catalogue flag) or a remote model id the
    /// heuristic flags.
    public static func modelBlocksSearch(safetyFiltersRemoved: Bool, remoteModelID: String?) -> Bool {
        if safetyFiltersRemoved { return true }
        guard let remoteModelID, !remoteModelID.isEmpty else { return false }
        return ModifiedModelHeuristic.applies(repoID: remoteModelID)
    }

    /// Only typed text turns search: test questions, paste turns, image turns and the battery keep fixed prompts.
    public static func isEligible(isTestQuestion: Bool, isPaste: Bool, hasImage: Bool, isBattery: Bool) -> Bool {
        !isTestQuestion && !isPaste && !hasImage && !isBattery
    }

    /// The results may only go to the model the search started with, and never to one that blocks search: the
    /// picker stays usable while the search runs.
    public static func mayAnswerWithResults(startedWith: String?, current: String?, modelBlocksSearch: Bool) -> Bool {
        startedWith != nil && startedWith == current && !modelBlocksSearch
    }

    /// The user message: the framed results first, then the question verbatim. Never part of the system prompt.
    public static func prompt(question: String, untrustedResults: String?) -> String {
        guard let untrustedResults, !untrustedResults.isEmpty else { return question }
        return untrustedResults + "\n\n" + questionHeading + "\n" + question
    }
}
