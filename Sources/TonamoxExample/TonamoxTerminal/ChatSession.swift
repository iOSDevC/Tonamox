import Foundation
import TerminalBridgeKit

/// Everything that belongs to one conversation. The view model replaces it whole on new, open or temporary, so no
/// line-keyed state, pending image or paste carries over. Turn state (`isBusy`, the streaming text) is not here:
/// switching waits for the turn to end.
struct ChatSession {
    let id: UUID
    /// New on every open, unlike `id`: a late result from an earlier opening of the same conversation is dropped.
    let instance = UUID()
    let isTemporary: Bool
    let createdAt: Date
    var entries: [TerminalEntry] = []
    /// The per-conversation stores whose types live in the Kit.
    var stores = ChatSessionStores()
    var replyCount = 0
    var pendingImage: ChatAttachment?
    var isPreparingImage = false
    var pendingPasteSource: TerminalChatViewModel.PasteSource = .clipboard
    /// Read once per paste, so its preview and its task are sized for the same window.
    var pendingPasteWindow = TaskStepPrompt.defaultWindow
    var queuedPasteTurn: (prompt: String, entry: TerminalEntry)?
    /// Set with `queuedPasteTurn` when a task takes the paste instead of a normal turn.
    var queuedTaskPaste: TaskPaste?
    /// The steps of the tasks run here, by `TerminalEntry.taskID`; never saved.
    var taskReports: [UUID: TaskReport] = [:]
    /// Opened from the history: the composer says when the model does not see the earlier turns.
    var isRestored = false
    /// The first turn the model remembers and what the last message carried; never saved.
    var memory = ConversationMemoryState()
    /// Something changed since the last save attempt.
    var needsSave = false
    /// The last refusal shown for this conversation, so the same reason is not repeated on every turn.
    var lastSaveBlock: HistoryBlockReason?

    init(id: UUID = UUID(), isTemporary: Bool = false, createdAt: Date = .now) {
        self.id = id
        self.isTemporary = isTemporary
        self.createdAt = createdAt
    }

    /// What the history takes of this chat.
    var savable: SavableTranscript<TerminalEntry> {
        SavableTranscript(entries, isTemporary: isTemporary, isPrompt: { $0.role == .user },
                          isTestQuestion: { $0.testQuestionID != nil })
    }

    var persistenceKind: ChatPersistence { savable.persistence }
}
