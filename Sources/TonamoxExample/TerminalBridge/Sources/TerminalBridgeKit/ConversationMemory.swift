import Foundation

/// One chat entry as «Recordar la conversación» reads it. A reply's reasoning has no field here, so it is never sent.
public struct RememberedEntry: Hashable, Sendable {
    public enum Speaker: Hashable, Sendable {
        case user
        case assistant
        /// Notices and lines the app generated: never part of an exchange.
        case app
    }

    /// What a turn's prompt held besides the typed question.
    public enum Attachment: Hashable, Sendable, CaseIterable {
        case pastedOutput
        case webResults
        case image
    }

    public let id: UUID
    public let role: Speaker
    /// The typed question or the answer without its reasoning.
    public let text: String
    /// On the user's entry. `webResults` only when that prompt held them: a paste or «Continuar» entry can carry a
    /// mark it inherited.
    public let attachments: Set<Attachment>
    public let webOrigin: WebTurnMark?
    /// Set on either entry of the turn; it leaves the whole turn out.
    public let isTestQuestion: Bool
    public let isTask: Bool
    /// The reply failed part-way. One the user or the app cut is no error.
    public let isError: Bool
    /// The user's entry of a «Continuar» turn.
    public let continuesReply: Bool

    public init(id: UUID, role: Speaker, text: String, attachments: Set<Attachment> = [],
                webOrigin: WebTurnMark? = nil, isTestQuestion: Bool = false, isTask: Bool = false,
                isError: Bool = false, continuesReply: Bool = false) {
        self.id = id
        self.role = role
        self.text = text
        self.attachments = attachments
        self.webOrigin = webOrigin
        self.isTestQuestion = isTestQuestion
        self.isTask = isTask
        self.isError = isError
        self.continuesReply = continuesReply
    }

    /// What the prompt of a user's entry held. Its web mark means results only on a typed question: a paste and a
    /// «Continuar» inherit theirs.
    public static func attachments(hasPaste: Bool, hasImage: Bool, hasWebMark: Bool,
                                   continuesReply: Bool) -> Set<Attachment> {
        var found: Set<Attachment> = []
        if hasPaste { found.insert(.pastedOutput) }
        if hasImage { found.insert(.image) }
        if hasWebMark, !hasPaste, !continuesReply { found.insert(.webResults) }
        return found
    }

    fileprivate var isLeftOut: Bool { isTestQuestion || isTask || isError }
}

/// A question and its answer, as they are sent again.
public struct RememberedExchange: Identifiable, Hashable, Sendable {
    /// The id of the user's entry.
    public let id: UUID
    /// The typed question, then one line per attachment in ``omitted``.
    public let question: String
    public let answer: String
    public let webOrigin: WebTurnMark?
    /// What the turn had and is not sent again.
    public let omitted: Set<RememberedEntry.Attachment>

    public init(id: UUID, typedQuestion: String, answer: String, webOrigin: WebTurnMark? = nil,
                omitted: Set<RememberedEntry.Attachment> = []) {
        let lines = RememberedEntry.Attachment.allCases.filter(omitted.contains)
            .map(ConversationMemoryText.omissionLine)
        self.id = id
        question = ([typedQuestion] + lines).joined(separator: "\n\n")
        self.answer = answer
        self.webOrigin = webOrigin
        self.omitted = omitted
    }
}

/// The exchanges one message carries, oldest first.
public struct MemorySelection: Hashable, Sendable {
    public let exchanges: [RememberedExchange]
    /// Pass it as `previousStart` with the next message of this conversation to the same model.
    public let startID: UUID?
    public let leftOutCount: Int
    /// Nothing fit and nothing would: the newest turn alone is over ``ConversationMemory/maximumRoom``.
    public let isNewestTooLong: Bool

    public init(exchanges: [RememberedExchange], startID: UUID?, leftOutCount: Int, isNewestTooLong: Bool = false) {
        self.exchanges = exchanges
        self.startID = startID
        self.leftOutCount = leftOutCount
        self.isNewestTooLong = isNewestTooLong
    }

    /// There were earlier turns, but the message goes alone.
    public var nothingFit: Bool { exchanges.isEmpty && leftOutCount > 0 }

    /// The mark of the reply made with these exchanges; `own` is the mark the turn has without them.
    public func webOrigin(own: WebTurnMark?) -> WebTurnMark? {
        ConversationMemory.webOrigin(own: own, remembering: exchanges)
    }

    /// After an engine dropped the oldest exchanges on its own and kept `count`. The start follows, except when none is
    /// left.
    public func keepingNewest(_ count: Int) -> MemorySelection {
        let kept = Array(exchanges.suffix(max(0, count)))
        return MemorySelection(exchanges: kept, startID: kept.first?.id ?? startID,
                               leftOutCount: leftOutCount + exchanges.count - kept.count,
                               isNewestTooLong: isNewestTooLong)
    }
}

/// Which earlier turns go with a message to a model on this device («Recordar la conversación»).
public enum ConversationMemory {
    /// Off when absent.
    public static let defaultsKey = "terminal.conversationMemory"
    /// The most tokens sent again, on models with a larger window too.
    public static let maximumRoom = 4096

    /// The stored setting: off until it is turned on.
    public static func isStoredOn(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }

    /// Whether a turn remembers. An image, Test Mode, a task and an engine without memory always go alone.
    public static func applies(stored: Bool, support: ConversationMemorySupport?, hasImage: Bool,
                               isTestQuestion: Bool, isTask: Bool = false) -> Bool {
        stored && support?.isAvailable == true && !hasImage && !isTestQuestion && !isTask
    }

    /// «Cada mensaje se envía solo», under a chat opened from the history.
    public static func showsSingleTurnNote(isRestored: Bool, nextMessageRemembers: Bool) -> Bool {
        isRestored && !nextMessageRemembers
    }

    // MARK: Exchanges

    /// The answered turns before the entry `currentID`, oldest first; every turn when it is not in the list. A
    /// «Continuar» turn joins the reply it continues, and when it is the current one that turn is not included: its
    /// prompt already carries it.
    public static func exchanges(in entries: [RememberedEntry], before currentID: UUID) -> [RememberedExchange] {
        let current = entries.firstIndex { $0.id == currentID }
        var earlier = turns(in: entries[..<(current ?? entries.endIndex)])
        if let current, entries[current].continuesReply { earlier = earlier.dropLast() }
        return earlier.compactMap(\.exchange)
    }

    private static func turns(in entries: ArraySlice<RememberedEntry>) -> [RememberedTurn] {
        entries.reduce(into: []) { turns, entry in
            if entry.role == .user, !entry.continuesReply {
                turns.append(RememberedTurn(opening: entry))
            } else if entry.role != .app, !turns.isEmpty {
                turns[turns.count - 1].add(entry)
            }
        }
    }

    // MARK: Room

    /// The tokens left for earlier turns once the message, the reasoning and the answer have theirs, so memory never
    /// shrinks a reply. 0 when the reply is already limited, and for an unknown `window`.
    public static func room(window: Int?, answer: Int, resolved: ResolvedReasoning, engine: ReasoningEngineKind,
                            enforcesBudget: Bool, systemPrompt: String, prompt: String) -> Int {
        let promptTokens = ReplyBudget.estimatedPromptTokens(systemPrompt: systemPrompt, prompt: prompt)
        let alone = ReplyBudget.planned(answer: answer, resolved: resolved, engine: engine,
                                        enforcesBudget: enforcesBudget, window: window, promptTokens: promptTokens)
        return room(window: window, budget: alone.budget, promptTokens: promptTokens)
    }

    /// `budget` is the one planned for a prompt of `promptTokens` without history.
    static func room(window: Int?, budget: ReplyBudget, promptTokens: Int) -> Int {
        guard let window, window > 0, budget.limit == nil else { return 0 }
        let free = window - promptTokens - ReplyBudget.closeAllowance - budget.totalTokens
        return min(maximumRoom, max(0, free))
    }

    // MARK: Selection

    /// Whole exchanges from a start that stays put, so the model can reuse what it already read. The start moves only
    /// when they stop fitting `room`, and then far enough to use about half of it. The newest exchange stays whenever
    /// it fits. An unknown or nil `previousStart` (another model, another conversation) begins again.
    public static func selection(from exchanges: [RememberedExchange], previousStart: UUID?,
                                 room: Int) -> MemorySelection {
        let start = previousStart.flatMap { id in exchanges.firstIndex { $0.id == id } }
        let candidates = exchanges[(start ?? 0)...]
        let costs = newestCosts(of: candidates, within: room)
        // Kept when nothing fits: the next message may fit again, and older turns must not come back.
        guard !costs.isEmpty else {
            return MemorySelection(exchanges: [], startID: start.map { exchanges[$0].id },
                                   leftOutCount: exchanges.count,
                                   isNewestTooLong: exchanges.last.map(isTooLong) ?? false)
        }
        let count = costs.count == candidates.count ? costs.count : countNearHalf(of: room, costs: costs)
        let chosen = Array(candidates.suffix(count))
        return MemorySelection(exchanges: chosen, startID: chosen.first?.id, leftOutCount: exchanges.count - count)
    }

    private static func isTooLong(_ exchange: RememberedExchange) -> Bool {
        ReplyBudget.estimatedTokens(of: exchange) > maximumRoom
    }

    /// The costs, newest first, of the newest exchanges that fit `room` together.
    private static func newestCosts(of exchanges: ArraySlice<RememberedExchange>, within room: Int) -> [Int] {
        var free = room
        var costs: [Int] = []
        for exchange in exchanges.reversed() {
            let cost = ReplyBudget.estimatedTokens(of: exchange)
            guard cost <= free else { break }
            free -= cost
            costs.append(cost)
        }
        return costs
    }

    /// At least the newest one.
    private static func countNearHalf(of room: Int, costs: [Int]) -> Int {
        let half = room / 2
        var total = costs[0]
        var count = 1
        while count < costs.count, abs(total + costs[count] - half) < abs(total - half) {
            total += costs[count]
            count += 1
        }
        return count
    }

    // MARK: Web mark

    /// A reply that read a turn with web results is marked like it, so its commands ask first. While the selection is
    /// unknown, pass every candidate.
    public static func webOrigin(own: WebTurnMark?, remembering exchanges: [RememberedExchange]) -> WebTurnMark? {
        WebTurnMark.merged([own].compactMap(\.self) + exchanges.reversed().compactMap(\.webOrigin))
    }

    /// `mark` of a reply for its copy, which must not say that a reply used results only an earlier turn had. `earlier`
    /// holds the entries before the reply; a «Continuar» entry repeats the mark of the reply it continues.
    public static func cited(_ mark: WebTurnMark,
                             after earlier: some BidirectionalCollection<RememberedEntry>) -> WebTurnMark {
        guard let question = earlier.last(where: { $0.role == .user && !$0.continuesReply }) else { return mark }
        return mark.cited(by: question.webOrigin)
    }
}

/// A user's entry and all that answers it, up to the next question.
private struct RememberedTurn {
    private let opening: RememberedEntry
    private var answer = ""
    private var marks: [WebTurnMark]
    private var isLeftOut: Bool

    init(opening: RememberedEntry) {
        self.opening = opening
        marks = [opening.webOrigin].compactMap(\.self)
        isLeftOut = opening.isLeftOut
    }

    mutating func add(_ entry: RememberedEntry) {
        marks += [entry.webOrigin].compactMap(\.self)
        isLeftOut = isLeftOut || entry.isLeftOut
        guard entry.role == .assistant, Self.hasText(entry.text) else { return }
        answer = Self.joined(answer, entry.text)
    }

    /// Nil for a turn that is left out or lacks a side: TonamoxCore would drop it, and the counts would not agree.
    var exchange: RememberedExchange? {
        guard !isLeftOut, Self.hasText(opening.text), Self.hasText(answer) else { return nil }
        return RememberedExchange(id: opening.id, typedQuestion: opening.text, answer: answer,
                                  webOrigin: WebTurnMark.merged(marks), omitted: opening.attachments)
    }

    private static func hasText(_ text: String) -> Bool {
        text.contains { !$0.isWhitespace }
    }

    /// Models start a continuation without the space the cut left pending, so two words would run together.
    private static func joined(_ cut: String, _ rest: String) -> String {
        guard let end = cut.last, let start = rest.first, !end.isWhitespace, !start.isWhitespace else {
            return cut + rest
        }
        return cut + "\n" + rest
    }
}
