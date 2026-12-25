import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// «Recordar la conversación» in «Configuración», with what the selected model makes of it.
struct ConversationMemoryControls: View {
    @ObservedObject var chat: TerminalChatViewModel

    var body: some View {
        let support = chat.memorySupport
        Toggle(ConversationMemoryText.toggleTitle, isOn: $chat.remembersConversation)
            .disabled(chat.isBusy || chat.isRunningCapabilityTests || support?.isAvailable == false)
            .accessibilityHint(Text(verbatim: support?.isAvailable == false
                ? support?.note ?? "" : ConversationMemoryText.toggleFooter))
            .accessibilityIdentifier("chat.conversationMemory")
        if let note = support?.note {
            Text(verbatim: note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("chat.conversationMemory.note")
        }
    }
}

/// Where the model's memory starts, or that nothing fit, above one entry of the transcript.
struct ConversationMemoryLineRow: View {
    let line: ConversationMemoryLine

    var body: some View {
        HStack(spacing: 8) {
            if line.kind != .nothingFit { rule }
            Text(verbatim: line.text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            if line.kind != .nothingFit { rule }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: line.spokenText))
        .accessibilityIdentifier(line.identifier)
    }

    private var rule: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(minWidth: 12, maxWidth: .infinity)
            .frame(height: 1)
    }
}

extension ConversationMemorySupport {
    init(_ support: HistorySupport) {
        switch support {
        case .reusesPrompt: self = .reusesPrompt
        case .rereadsPrompt: self = .rereadsPrompt
        case .tooSlow: self = .tooSlow
        }
    }
}

extension ModelChoice {
    /// May read a GGUF header the first time, so never from a view body.
    var memorySupport: ConversationMemorySupport {
        switch kind {
        case .onDisk(let weights):
            let sizing = LocalModelCatalog.sizingModel(for: weights, catalogueID: catalogueID)
            return ConversationMemorySupport(sizing.historySupport())
        case .appleIntelligence:
            return .appleIntelligence
        case .remote:
            return .remoteModel
        #if DEBUG
        case .echo:
            return .reusesPrompt
        #endif
        }
    }
}

extension TerminalEntry {
    var remembered: RememberedEntry {
        let continuesReply = role == .user && ChatContinuationText.isUserLine(text)
        let attachments = role != .user ? [] : RememberedEntry.attachments(
            hasPaste: pasteDetail != nil, hasImage: image != nil || hadUnsavedImage, hasWebMark: webOrigin != nil,
            continuesReply: continuesReply)
        return RememberedEntry(
            id: id, role: role.speaker, text: text, attachments: attachments, webOrigin: webOrigin,
            isTestQuestion: testQuestionID != nil, isTask: taskID != nil, isError: isError,
            continuesReply: continuesReply)
    }
}

private extension TerminalEntry.Author {
    var speaker: RememberedEntry.Speaker {
        switch self {
        case .user: .user
        case .assistant: .assistant
        case .notice, .capture: .app
        }
    }
}
