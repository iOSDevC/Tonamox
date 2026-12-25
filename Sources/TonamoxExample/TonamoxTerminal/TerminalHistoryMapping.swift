import Foundation
import TerminalBridgeKit

// The field checklist is next to `TerminalEntry`; a field added there must be mapped here or listed as not saved.
extension TerminalEntry {
    var savedTurn: HistoryTurn {
        HistoryTurn(
            author: role.savedAuthor,
            text: text,
            createdAt: createdAt,
            reasoning: reasoning.map {
                HistoryReasoning(text: $0.text, duration: $0.duration, endedWithoutAnswer: $0.endedWithoutAnswer,
                                 wasInterrupted: $0.wasInterrupted, wasCut: $0.wasCut)
            },
            paste: pasteDetail.map {
                HistoryPaste(title: $0.title, byteCount: $0.byteCount, prompt: $0.prompt,
                             includesCommand: $0.includesCommand)
            },
            isError: isError,
            spokenText: spokenText,
            webOrigin: webOrigin.map(HistoryWebMark.init),
            remoteUsage: remoteUsage.map { HistoryUsage(line: $0.line, spoken: $0.spoken) },
            sentInClear: sentInClear,
            isPossiblyTruncated: !possiblyTruncated.isEmpty,
            captureLines: captureLines,
            hadImage: image != nil || hadUnsavedImage)
    }

    /// Rows are parsed again from the saved text and get fresh ids, with no send state: a restored command is inert
    /// until a channel is tapped again, like any new line.
    init(restoring turn: HistoryTurn, replyOrdinal ordinal: Int) {
        self.init(role: Author(turn.author), text: turn.text)
        createdAt = turn.createdAt
        reasoning = turn.reasoning.map {
            ReplyReasoning(id: UUID(), text: $0.text, duration: $0.elapsed, endedWithoutAnswer: $0.endedWithoutAnswer,
                           wasInterrupted: $0.wasInterrupted, wasCut: $0.wasCut)
        }
        pasteDetail = turn.paste.map {
            PastedTurn(title: $0.title, byteCount: $0.byteCount, prompt: $0.prompt, includesCommand: $0.includesCommand)
        }
        isError = turn.isError
        spokenText = turn.spokenText
        webOrigin = turn.webOrigin?.restoredMark
        remoteUsage = turn.remoteUsage.map { RemoteUsageCaption(line: $0.line, spoken: $0.spoken) }
        sentInClear = turn.sentInClear
        captureLines = turn.captureLines
        hadUnsavedImage = turn.hadImage
        let restored = turn.restoredSegments()
        segments = restored.segments
        possiblyTruncated = restored.truncated
        replyOrdinal = ordinal
        let candidates = segments.flatMap { TerminalChatViewModel.candidates(in: $0) }
        candidateIndex = Dictionary(uniqueKeysWithValues: candidates.enumerated().map { ($1.id, $0) })
    }

    /// Assistant replies and capture turns take an ordinal, in transcript order.
    var takesReplyOrdinal: Bool {
        role == .assistant || role == .capture
    }
}

extension TerminalEntry.Author {
    var savedAuthor: HistoryAuthor {
        switch self {
        case .user: .user
        case .assistant: .assistant
        case .notice: .notice
        case .capture: .capture
        }
    }

    init(_ author: HistoryAuthor) {
        switch author {
        case .user: self = .user
        case .assistant: self = .assistant
        case .notice: self = .notice
        case .capture: self = .capture
        }
    }
}

extension ChatSession {
    /// Restored turns get the ordinals the chat would have given them, so new replies keep counting after them.
    init(restoring saved: HistoryConversation) {
        self.init(id: saved.id, createdAt: saved.createdAt)
        var ordinal = 0
        entries = saved.entries.map { turn in
            let entry = TerminalEntry(restoring: turn, replyOrdinal: ordinal)
            if entry.takesReplyOrdinal { ordinal += 1 }
            return entry
        }
        replyCount = ordinal
        isRestored = true
    }

    /// The copy a save writes; nil when this conversation is never written, so a temporary transcript is never
    /// even mapped. Test Mode turns are left out.
    func snapshot(modelName: String?, now: Date) -> HistoryConversation? {
        let savable = savable
        guard savable.persistence.allowsSaving else { return nil }
        return HistoryConversation(id: id, createdAt: createdAt, updatedAt: now, modelName: modelName,
                                   entries: savable.entries.map(\.savedTurn))
    }
}
