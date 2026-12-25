import Foundation

/// The earlier turns a message may carry. The engine picks among them after the load, when it knows its window.
public struct ConversationMemoryRequest: Hashable, Sendable {
    /// Oldest first, never empty.
    public let candidates: [RememberedExchange]
    public let previousStart: UUID?

    /// Pass the figures the reply's budget is planned with.
    public func selection(window: Int?, answer: Int, resolved: ResolvedReasoning, engine: ReasoningEngineKind,
                          enforcesBudget: Bool, systemPrompt: String, prompt: String) -> MemorySelection {
        let room = ConversationMemory.room(window: window, answer: answer, resolved: resolved, engine: engine,
                                           enforcesBudget: enforcesBudget, systemPrompt: systemPrompt, prompt: prompt)
        return ConversationMemory.selection(from: candidates, previousStart: previousStart, room: room)
    }

    /// The reply's mark until the engine has picked: any candidate may go.
    public func webOrigin(own: WebTurnMark?) -> WebTurnMark? {
        ConversationMemory.webOrigin(own: own, remembering: candidates)
    }
}

/// What the open conversation remembers between messages: the stable start and what the last message carried. Kept in
/// memory only.
public struct ConversationMemoryState: Hashable, Sendable {
    private struct Message: Hashable {
        /// The user's entry.
        let id: UUID
        let modelID: String
    }

    /// The last message begun; reports about any other one are late.
    private var current: Message?
    /// The model ``start`` and ``sent`` belong to.
    private var modelID: String?
    private var start: UUID?
    /// What the last remembering message carried, and its id.
    private var sent: MemorySelection?
    private var sentMessage: UUID?

    public init() {}

    /// Begins a message. `entries` is nil when it goes alone (the setting is off, or an image, Test Mode, a task or an
    /// engine without memory); the start stays for the next one. Nil when there is nothing to remember.
    /// `withoutWebTurns` for a model that may not search the web: it does not get replies made from its results either.
    public mutating func begin(_ messageID: UUID, modelID: String, entries: [RememberedEntry]?,
                               withoutWebTurns: Bool = false) -> ConversationMemoryRequest? {
        current = Message(id: messageID, modelID: modelID)
        let candidates = (entries.map { ConversationMemory.exchanges(in: $0, before: messageID) } ?? [])
            .filter { !withoutWebTurns || $0.webOrigin == nil }
        guard !candidates.isEmpty else {
            clearLine()
            return nil
        }
        switchModel(to: modelID)
        return ConversationMemoryRequest(candidates: candidates, previousStart: start)
    }

    /// The engine picked, before decoding. False for a message that is not the last one begun.
    @discardableResult
    public mutating func record(_ selection: MemorySelection, for messageID: UUID) -> Bool {
        guard let current, current.id == messageID else { return false }
        modelID = current.modelID
        start = selection.startID
        sent = selection
        sentMessage = messageID
        return true
    }

    /// The model's prompt really held only the newest `count` exchanges of the selection recorded for `messageID`. It
    /// can arrive after the reply was stopped.
    public mutating func keepNewest(_ count: Int, for messageID: UUID) {
        guard sentMessage == messageID, let sent else { return }
        record(sent.keepingNewest(count), for: messageID)
    }

    /// The model's prompt held earlier turns with the last message begun.
    public var carriesEarlierTurns: Bool {
        sentMessage != nil && sentMessage == current?.id && sent?.exchanges.isEmpty == false
    }

    /// Another model starts again.
    public mutating func switchModel(to id: String?) {
        if id != modelID { reset() }
    }

    /// The setting was turned off.
    public mutating func reset() {
        modelID = nil
        start = nil
        clearLine()
    }

    private mutating func clearLine() {
        sent = nil
        sentMessage = nil
    }

    /// The line about the last message, for the selected model. `entryIDs` is the whole transcript and `firstShown`
    /// the first one on screen (``TranscriptWindow``). `canEnlargeContext`: that model has a larger context to choose.
    public func line(for selectedModel: String?, entryIDs: [UUID], firstShown: Int,
                     canEnlargeContext: Bool = false) -> ConversationMemoryLine? {
        guard let sent, modelID == selectedModel, entryIDs.indices.contains(firstShown) else { return nil }
        let target = sent.nothingFit ? sentMessage : sent.exchanges.first?.id
        guard let index = entryIDs.firstIndex(where: { $0 == target }) else { return nil }
        if sent.nothingFit {
            let advice: ConversationMemoryLine.Advice = sent.isNewestTooLong ? .noneHelps
                : canEnlargeContext ? .moreRoomOrContext : .moreRoom
            return ConversationMemoryLine(kind: .nothingFit, entryID: entryIDs[index], advice: advice)
        }
        guard index < firstShown else { return ConversationMemoryLine(kind: .start, entryID: entryIDs[index]) }
        return ConversationMemoryLine(kind: .hiddenStart, entryID: entryIDs[firstShown])
    }
}

/// The line the chat shows above one entry.
public struct ConversationMemoryLine: Hashable, Sendable {
    public enum LineKind: String, Hashable, Sendable, CaseIterable {
        case start
        /// The first remembered turn is in the earlier messages that are not shown.
        case hiddenStart
        case nothingFit
    }

    /// What makes room for the earlier turns.
    public enum Advice: Hashable, Sendable, CaseIterable {
        case moreRoom
        case moreRoomOrContext
        /// The last turn is too long for any setting.
        case noneHelps
    }

    public let kind: LineKind
    public let entryID: UUID
    /// Read only for ``LineKind/nothingFit``.
    public let roomAdvice: Advice

    init(kind: LineKind, entryID: UUID, advice: Advice = .moreRoom) {
        self.kind = kind
        self.entryID = entryID
        roomAdvice = advice
    }

    public var text: String {
        switch kind {
        case .start: ConversationMemoryText.startLine
        case .hiddenStart: ConversationMemoryText.hiddenStartLine
        case .nothingFit: ConversationMemoryText.nothingFit(roomAdvice)
        }
    }

    public var spokenText: String {
        kind == .start ? ConversationMemoryText.startLineSpoken : text
    }

    public var identifier: String { "terminal.memory.\(kind.rawValue)" }
}
