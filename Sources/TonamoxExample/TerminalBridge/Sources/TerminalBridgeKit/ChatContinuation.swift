import Foundation

/// «Continuar» on a chat reply that the app going to the background cut off. Nothing is resent by itself: the owner
/// taps it, and the chat is single-turn, so the continuation prompt carries the question and the partial answer.
public enum ChatContinuation {
    /// Offered on a local reply cut by the background. Test Mode is graded per question, an image would not be sent
    /// again and a paste turn's budget counts its pasted output apart, so none of them offers it.
    public static func isOffered(cutByBackground: Bool, isLocalEngine: Bool, isTestQuestion: Bool, hasImage: Bool,
                                 isPaste: Bool) -> Bool {
        cutByBackground && isLocalEngine && !isTestQuestion && !hasImage && !isPaste
    }

    /// Only on the newest reply, while no turn runs and the picker still holds the model that was cut: another model
    /// would not continue its text, and a remote one would take the local prompt off the device.
    public static func isAvailable(isLatestReply: Bool, isBusy: Bool, sameModel: Bool) -> Bool {
        isLatestReply && !isBusy && sameModel
    }

    /// The question again when nothing of the answer arrived (a cut inside the reasoning).
    public static func prompt(question: String, partialAnswer: String) -> String {
        let partial = partialAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !partial.isEmpty else { return question }
        return """
        \(question)

        Tu respuesta anterior se interrumpió. Esto es lo que alcanzaste a escribir:
        <<<
        \(partialAnswer)
        >>>
        Continúa exactamente donde se cortó, sin repetir lo ya escrito.
        """
    }
}

public enum ChatContinuationText {
    public static var action: String { AppLanguage.current.pick(es: "Continuar", en: "Continue") }
    public static var hint: String {
        AppLanguage.current.pick(es: "Pide al modelo que siga la respuesta interrumpida desde donde se cortó.",
                                 en: "Asks the model to carry on with the interrupted reply from where it stopped.")
    }
    /// The user bubble of the continuation turn; persisted with the conversation, so it stays Spanish (feat-078).
    public static let userLine = "Continuar la respuesta interrumpida"

    public static func identifier(replyOrdinal: Int) -> String {
        "terminal.reply.continue.\(replyOrdinal)"
    }
}
