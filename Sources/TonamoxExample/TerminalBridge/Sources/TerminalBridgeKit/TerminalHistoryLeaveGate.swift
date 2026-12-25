import Foundation

/// Decides whether the open conversation may be replaced. One that belongs in the history is saved first; when that
/// save is refused the user chooses, so unsaved turns are never dropped in silence. The app runs each ``Step`` and
/// reports back.
public struct ConversationLeaveGate<Destination> {
    public enum Step {
        /// Replace the conversation now, without another save.
        case switchTo(Destination)
        /// Save what is unsaved, then call ``saveEnded(_:outcome:hasNewTurns:)`` with this token.
        case save(token: Int)
        /// Nothing to run: the question is up, or the request is over.
        case none
    }

    public enum Choice: Hashable, Sendable {
        case retry
        case leaveWithoutSaving
        case stay
    }

    public struct UnsavedQuestion: Hashable, Sendable {
        /// New on every question, so the same reason after a retry is asked again.
        let token: Int
        public let reason: HistoryBlockReason
        public let isAfterRetry: Bool
    }

    struct Request {
        let token: Int
        let destination: Destination
        let isRetry: Bool
    }

    /// What to ask before leaving; nil while nothing is asked.
    public private(set) var openQuestion: UnsavedQuestion?
    private var pending: Request?
    private var lastToken = 0

    public init() {}

    /// The save asked for by ``Step/save(token:)`` has not ended. Another save must not take the unsaved turns now:
    /// its refusal would arrive after the conversation was replaced.
    public var isSaving: Bool { pending != nil && openQuestion == nil }

    /// Where a leave that is still saving or asking goes.
    public var pendingDestination: Destination? { pending?.destination }

    /// A newer request supersedes the one still pending. Temporary chats, and ones with no prompt but
    /// Test Mode questions, have nothing to save.
    public mutating func begin(_ destination: Destination, persistence: ChatPersistence, hasPrompt: Bool) -> Step {
        cancel()
        guard persistence.allowsSaving, hasPrompt else { return .switchTo(destination) }
        return save(for: destination, isRetry: false)
    }

    /// `outcome` is nil when everything was already saved. `hasNewTurns`: something changed while the save ran.
    public mutating func saveEnded(_ token: Int, outcome: HistorySaveOutcome?, hasNewTurns: Bool) -> Step {
        guard let pending, pending.token == token, openQuestion == nil else { return .none }
        switch outcome {
        case .blocked(let reason):
            openQuestion = UnsavedQuestion(token: token, reason: reason, isAfterRetry: pending.isRetry)
            return .none
        case .saved where hasNewTurns:
            return save(for: pending.destination, isRetry: pending.isRetry)
        case .saved, .skipped, nil:
            cancel()
            return .switchTo(pending.destination)
        }
    }

    /// An answer to a question that is no longer open does nothing.
    public mutating func answer(_ question: UnsavedQuestion, with choice: Choice) -> Step {
        guard let pending, openQuestion == question else { return .none }
        cancel()
        switch choice {
        case .retry: return save(for: pending.destination, isRetry: true)
        case .leaveWithoutSaving: return .switchTo(pending.destination)
        case .stay: return .none
        }
    }

    public mutating func cancel() {
        pending = nil
        openQuestion = nil
    }

    private mutating func save(for destination: Destination, isRetry: Bool) -> Step {
        lastToken += 1
        pending = Request(token: lastToken, destination: destination, isRetry: isRetry)
        return .save(token: lastToken)
    }
}

extension ConversationLeaveGate.Step: Equatable where Destination: Equatable {}
extension ConversationLeaveGate.Step: Sendable where Destination: Sendable {}
extension ConversationLeaveGate.Request: Sendable where Destination: Sendable {}
extension ConversationLeaveGate: Sendable where Destination: Sendable {}

/// Copy of the question asked before leaving a conversation that could not be saved.
public enum ConversationLeaveText {
    public static func title(isAfterRetry: Bool) -> String {
        if isAfterRetry {
            return AppLanguage.current.pick(es: "Todavía no se puede guardar", en: "It still cannot be saved",
                                            ko: "아직 저장할 수 없습니다", zh: "仍然无法保存")
        }
        return AppLanguage.current.pick(es: "¿Salir sin guardar esta conversación?",
                                        en: "Leave without saving this conversation?",
                                        ko: "이 대화를 저장하지 않고 나가겠습니까?", zh: "要离开而不保存此对话吗？")
    }

    public static var retry: String {
        AppLanguage.current.pick(es: "Reintentar", en: "Retry", ko: "재시도", zh: "重试")
    }
    public static var leaveWithoutSaving: String {
        AppLanguage.current.pick(es: "Salir sin guardar", en: "Leave Without Saving",
                                 ko: "저장하지 않고 나가기", zh: "不保存并离开")
    }
    public static var stay: String { TerminalHistoryText.cancel }

    /// Why it is not saved, what leaving loses and what to do about it.
    public static func message(_ reason: HistoryBlockReason) -> String {
        switch reason {
        case .conversationLimit(let limit): conversationLimit(limit)
        case .textLimit(let bytes): textLimit(megabytes: bytes / (1024 * 1024))
        case .unreadableFile(.newer): newerCopy
        case .unreadableFile(.damaged): damagedCopy
        case .writeFailed: writeFailed
        }
    }

    private static func conversationLimit(_ limit: Int) -> String {
        AppLanguage.current.pick(
            es: "Ya hay \(limit) conversaciones guardadas, el máximo. Si sales sin guardar, esta conversación se "
                + "pierde. Para guardarla, cancela y borra otra en el menú.",
            en: "There are already \(limit) saved conversations, the maximum. If you leave without saving, this "
                + "conversation is lost. To save it, cancel and delete another one in the menu.",
            ko: """
                저장된 대화가 이미 최대 개수인 \(limit)개입니다. 저장하지 않고 나가면 이 대화는 사라집니다. \
                저장하려면 취소한 다음 메뉴에서 다른 대화를 삭제하십시오.
                """,
            zh: "已有\(limit)个保存的对话，达到上限。如果不保存就离开，此对话会丢失。要保存此对话，请取消，然后在菜单中删除另一个对话。")
    }

    private static func textLimit(megabytes: Int) -> String {
        AppLanguage.current.pick(
            es: "Esta conversación pasa de \(megabytes) MB de texto, el máximo que se guarda. Si sales sin guardar, se "
                + "pierden los mensajes que aún no están guardados. Para conservarlos, cancela y cópialos.",
            en: "This conversation is over \(megabytes) MB of text, the most that is saved. If you leave without "
                + "saving, the messages not saved yet are lost. To keep them, cancel and copy them.",
            ko: """
                이 대화의 텍스트가 저장할 수 있는 최대 크기인 \(megabytes) MB를 초과했습니다. 저장하지 않고 나가면 아직 \
                저장되지 않은 메시지가 사라집니다. 보관하려면 취소한 다음 메시지를 복사하십시오.
                """,
            zh: "此对话的文本超过\(megabytes) MB，即可保存的上限。如果不保存就离开，尚未保存的消息会丢失。要保留这些消息，请取消，然后拷贝它们。")
    }

    private static var newerCopy: String {
        AppLanguage.current.pick(
            es: "La copia guardada de esta conversación es de otra versión de la app y no se sobrescribe. Si sales sin "
                + "guardar, se pierden los mensajes que no están en esa copia. Para conservarlos, cancela y cópialos.",
            en: "The saved copy of this conversation is from another version of the app and is not overwritten. If "
                + "you leave without saving, the messages missing from that copy are lost. To keep them, cancel and "
                + "copy them.",
            ko: """
                이 대화의 저장된 사본은 다른 버전의 앱에서 만든 것이므로 덮어쓰지 않습니다. 저장하지 않고 나가면 그 사본에 \
                없는 메시지가 사라집니다. 보관하려면 취소한 다음 메시지를 복사하십시오.
                """,
            zh: "此对话的已保存副本来自其他版本的App，不会被覆盖。如果不保存就离开，该副本中没有的消息会丢失。要保留这些消息，请取消，然后拷贝它们。")
    }

    /// The damaged copy cannot be opened again, so everything on screen goes.
    private static var damagedCopy: String {
        AppLanguage.current.pick(
            es: "La copia guardada de esta conversación está dañada y no se sobrescribe. Si sales sin guardar, esta "
                + "conversación se pierde. Para conservar sus mensajes, cancela y cópialos.",
            en: "The saved copy of this conversation is damaged and is not overwritten. If you leave without saving, "
                + "this conversation is lost. To keep its messages, cancel and copy them.",
            ko: """
                이 대화의 저장된 사본이 손상되었으며 덮어쓰지 않습니다. 저장하지 않고 나가면 이 대화는 사라집니다. \
                보관하려면 취소한 다음 메시지를 복사하십시오.
                """,
            zh: "此对话的已保存副本已损坏，不会被覆盖。如果不保存就离开，此对话会丢失。要保留其中的消息，请取消，然后拷贝它们。")
    }

    private static var writeFailed: String {
        AppLanguage.current.pick(
            es: "El iPhone no pudo guardar ahora; puede que no quede espacio. Si sales sin guardar, se pierden los "
                + "mensajes que aún no están guardados.",
            en: "This iPhone could not save now; it may be out of space. If you leave without saving, the messages "
                + "not saved yet are lost.",
            ko: "지금 iPhone에 저장할 수 없습니다. 저장 공간이 부족할 수 있습니다. 저장하지 않고 나가면 아직 저장되지 않은 메시지가 사라집니다.",
            zh: "iPhone暂时无法保存，可能是储存空间不足。如果不保存就离开，尚未保存的消息会丢失。")
    }
}
