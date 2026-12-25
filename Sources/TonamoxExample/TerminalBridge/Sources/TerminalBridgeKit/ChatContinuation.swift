import Foundation

/// «Continuar» on a chat reply that the app cut off, on going to the background or on a critical memory event. Nothing
/// is resent by itself: the owner taps it, and the continuation prompt carries the question and the partial answer,
/// which ``ConversationMemory`` then leaves out.
public enum ChatContinuation {
    /// Offered on a local reply cut by the app. Test Mode is graded per question, an image would not be sent
    /// again and a paste turn's budget counts its pasted output apart, so none of them offers it.
    public static func isOffered(cutByApp: Bool, isLocalEngine: Bool, isTestQuestion: Bool, hasImage: Bool,
                                 isPaste: Bool) -> Bool {
        cutByApp && isLocalEngine && !isTestQuestion && !hasImage && !isPaste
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
        let (intro, request) = framing
        return """
        \(question)

        \(intro)
        <<<
        \(partialAnswer)
        >>>
        \(request)
        """
    }

    /// Part of the prompt: English keeps the Spanish sentences.
    private static var framing: (intro: String, request: String) {
        let spanish = (intro: "Tu respuesta anterior se interrumpió. Esto es lo que alcanzaste a escribir:",
                       request: "Continúa exactamente donde se cortó, sin repetir lo ya escrito.")
        return AppLanguage.current.select(
            es: spanish, en: spanish,
            ko: (intro: "이전 답변이 중단되었습니다. 중단되기 전까지 작성한 내용은 다음과 같습니다:",
                 request: "이미 작성한 내용을 반복하지 말고, 끊긴 부분부터 정확히 이어서 쓰십시오."),
            zh: (intro: "你之前的回答被中断了。以下是中断前已写的内容：",
                 request: "请从中断处继续写，不要重复已写的内容。"))
    }
}

public enum ChatContinuationText {
    public static var action: String { AppLanguage.current.pick(es: "Continuar", en: "Continue", ko: "계속", zh: "继续") }
    public static var hint: String {
        AppLanguage.current.pick(es: "Pide al modelo que siga la respuesta interrumpida desde donde se cortó.",
                                 en: "Asks the model to carry on with the interrupted reply from where it stopped.",
                                 ko: "중단된 답변을 끊긴 부분부터 이어서 쓰도록 모델에 요청합니다.",
                                 zh: "让模型从中断处继续未完成的回答。")
    }
    /// The user bubble of the continuation turn; persisted with the conversation, so English keeps the Spanish text.
    public static var userLine: String {
        userLine(in: .current)
    }

    /// Whether a saved bubble is that line, in any language: a restored turn has no other sign of being a continuation.
    public static func isUserLine(_ text: String) -> Bool {
        AppLanguage.allCases.contains { userLine(in: $0) == text }
    }

    private static func userLine(in language: AppLanguage) -> String {
        let spanish = "Continuar la respuesta interrumpida"
        return language.pick(es: spanish, en: spanish, ko: "중단된 답변 이어서 작성", zh: "继续中断的回答")
    }

    public static func identifier(replyOrdinal: Int) -> String {
        "terminal.reply.continue.\(replyOrdinal)"
    }
}
