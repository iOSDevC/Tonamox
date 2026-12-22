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
    var queuedPasteTurn: (prompt: String, entry: TerminalEntry)?
    /// Opened from the history: the model never sees the earlier turns, so the composer says so.
    var isRestored = false
    /// Something changed since the last save attempt.
    var needsSave = false
    /// The last refusal shown for this conversation, so the same reason is not repeated on every turn.
    var lastSaveBlock: HistoryBlockReason?

    init(id: UUID = UUID(), isTemporary: Bool = false, createdAt: Date = .now) {
        self.id = id
        self.isTemporary = isTemporary
        self.createdAt = createdAt
    }

    var persistenceKind: ChatPersistence {
        ChatPersistence(isTemporary: isTemporary, isTestModeOn: entries.contains { $0.testQuestionID != nil })
    }
}
