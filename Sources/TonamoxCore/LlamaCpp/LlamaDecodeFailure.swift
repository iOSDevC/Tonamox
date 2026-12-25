import LocalLLMClient

/// Recognises a failed `llama_decode` for modules that do not link LocalLLMClient.
package enum LlamaDecodeFailure {
    /// `true` when llama.cpp refused a decode for a reason other than a full window (``GGUFPromptFitter`` owns
    /// that case): the model could not run the turn, which the request did not cause.
    package static func matches(_ error: any Error) -> Bool {
        guard case .failedToDecode? = error as? LLMError else { return false }
        return GGUFPromptFitter.overflowedTokens(in: error, windowSize: 0) == nil
    }

    /// `true` when the turn's task was cancelled rather than anything failing.
    package static func isStop(_ error: any Error) -> Bool {
        if case .cancelled? = error as? LLMError { return true }
        return error is CancellationError
    }

    /// A stop as the `CancellationError` callers expect; any other error as it is.
    static func normalized(_ error: any Error) -> any Error {
        isStop(error) ? CancellationError() : error
    }

    /// Whether to load the model again and retry a prefill once: a context whose GPU work failed after the app left the
    /// screen refuses every later decode. Not for one loaded in the same call (`isNew`), nor for a cancelled task.
    static func callsForRebuild(_ error: any Error, isNew: Bool) -> Bool {
        matches(error) && !isNew && !Task.isCancelled
    }
}
