import Foundation
import Testing
@testable import TerminalBridgeKit

private func ask(_ text: String, web: WebTurnMark? = nil, continues: Bool = false) -> RememberedEntry {
    RememberedEntry(id: UUID(), role: .user, text: text, webOrigin: web, continuesReply: continues)
}

private func reply(_ text: String, web: WebTurnMark? = nil) -> RememberedEntry {
    RememberedEntry(id: UUID(), role: .assistant, text: text, webOrigin: web)
}

private func mark(_ host: String) -> WebTurnMark {
    WebTurnMark(results: [.init(number: 1, host: host, url: "https://\(host)/")], question: "q")
}

private extension ConversationMemoryRequest {
    /// The default budgets.
    func selection(window: Int? = 4096, answer: Int = 400, prompt: String = "p") -> MemorySelection {
        selection(window: window, answer: answer, resolved: ResolvedReasoning(budget: 512), engine: .gguf,
                  enforcesBudget: true, systemPrompt: TerminalSystemPrompt.neutral, prompt: prompt)
    }
}

/// A chat with answered turns and the next question, already in the list as a web turn leaves it.
private struct Chat {
    var state = ConversationMemoryState()
    var entries: [RememberedEntry]
    let next = ask("next")

    init(turns: Int = 2, answer: String = "answer") {
        entries = (0..<turns).flatMap { [ask("q\($0)"), reply(answer)] }
        entries.append(next)
    }

    var ids: [UUID] { entries.map(\.id) }

    mutating func begin(modelID: String = "a") throws -> ConversationMemoryRequest {
        let request = state.begin(next.id, modelID: modelID, entries: entries)
        return try #require(request)
    }

    func line(for model: String? = "a", firstShown: Int = 0) -> ConversationMemoryLine? {
        state.line(for: model, entryIDs: ids, firstShown: firstShown)
    }
}

@Suite struct ConversationMemoryStateTests {
    @Test func aMessageThatGoesAloneOrFirstCarriesNothing() {
        var chat = Chat()
        let alone = chat.state.begin(chat.next.id, modelID: "a", entries: nil)
        #expect(alone == nil)
        #expect(chat.line() == nil)
        var first = Chat(turns: 0)
        let nothing = first.state.begin(first.next.id, modelID: "a", entries: first.entries)
        #expect(nothing == nil)
        #expect(first.line() == nil)
    }

    @Test func theCandidatesAreTheTurnsBeforeTheMessage() throws {
        var chat = Chat()
        let request = try chat.begin()
        #expect(request.candidates.map(\.question) == ["q0", "q1"])
        #expect(request.previousStart == nil)
    }

    @Test func theLineGoesAboveTheFirstTurnThatWasSent() throws {
        var chat = Chat()
        let request = try chat.begin()
        #expect(chat.line() == nil)
        let isLatest = chat.state.record(request.selection(), for: chat.next.id)
        #expect(isLatest)
        #expect(chat.line() == ConversationMemoryLine(kind: .start, entryID: chat.ids[0]))
        let again = try chat.begin()
        #expect(again.previousStart == chat.ids[0])
        // Until the next pick, the line is still about the message before.
        #expect(chat.line()?.kind == .start)
    }

    @Test func aStartAmongTheCollapsedMessagesIsNamedAboveTheFirstShown() throws {
        var chat = Chat()
        let request = try chat.begin()
        chat.state.record(request.selection(), for: chat.next.id)
        #expect(chat.line(firstShown: 3) == ConversationMemoryLine(kind: .hiddenStart, entryID: chat.ids[3]))
        #expect(chat.line(firstShown: 5) == nil)
    }

    @Test func nothingFitGoesAboveTheMessageSentAlone() throws {
        var chat = Chat(answer: String(repeating: "x", count: 8000))
        let selection = try chat.begin().selection()
        #expect(selection.nothingFit)
        chat.state.record(selection, for: chat.next.id)
        #expect(chat.line() == ConversationMemoryLine(kind: .nothingFit, entryID: chat.next.id))
    }

    @Test(arguments: [(8000, false, ConversationMemoryLine.Advice.moreRoom), (8000, true, .moreRoomOrContext),
                      (9000, true, .noneHelps), (9000, false, .noneHelps)])
    func nothingFitOnlyAdvisesWhatCanHelp(bytes: Int, canEnlarge: Bool, advice: ConversationMemoryLine.Advice) throws {
        var chat = Chat(answer: String(repeating: "x", count: bytes))
        let request = try chat.begin()
        chat.state.record(request.selection(), for: chat.next.id)
        let line = try #require(chat.state.line(for: "a", entryIDs: chat.ids, firstShown: 0,
                                                canEnlargeContext: canEnlarge))
        #expect(line.kind == .nothingFit && line.roomAdvice == advice)
        #expect(line.text == ConversationMemoryText.nothingFit(advice))
    }

    @Test func itSaysWhetherThePromptHeldEarlierTurns() throws {
        var chat = Chat()
        #expect(!chat.state.carriesEarlierTurns)
        let request = try chat.begin()
        #expect(!chat.state.carriesEarlierTurns, "nothing picked yet")
        chat.state.record(request.selection(), for: chat.next.id)
        #expect(chat.state.carriesEarlierTurns)
        chat.state.keepNewest(0, for: chat.next.id)
        #expect(!chat.state.carriesEarlierTurns, "the engine dropped them all")
        chat.state.record(request.selection(), for: chat.next.id)
        _ = chat.state.begin(UUID(), modelID: "a", entries: chat.entries)
        #expect(!chat.state.carriesEarlierTurns, "that was the message before")
        _ = chat.state.begin(UUID(), modelID: "a", entries: nil)
        #expect(!chat.state.carriesEarlierTurns)
    }

    @Test func aTurnThatGoesAloneHidesTheLineAndKeepsTheStart() throws {
        var chat = Chat()
        let request = try chat.begin()
        chat.state.record(request.selection().keepingNewest(1), for: chat.next.id)
        _ = chat.state.begin(UUID(), modelID: "a", entries: nil)
        #expect(chat.line() == nil)
        let again = try chat.begin()
        #expect(again.previousStart == chat.ids[2])
    }

    @Test func anotherModelStartsAgain() throws {
        var chat = Chat()
        let request = try chat.begin()
        chat.state.record(request.selection(), for: chat.next.id)
        #expect(chat.line(for: "b") == nil)
        #expect(chat.line(for: nil) == nil)
        var switched = chat
        let onAnother = try switched.begin(modelID: "b")
        #expect(onAnother.previousStart == nil)
        chat.state.switchModel(to: "a")
        #expect(chat.line() != nil)
        chat.state.switchModel(to: "b")
        chat.state.switchModel(to: "a")
        #expect(chat.line() == nil)
        let again = try chat.begin()
        #expect(again.previousStart == nil)
    }

    @Test func aModelPickedWhileAnotherLoadsGetsNoStartFromIt() throws {
        var chat = Chat()
        let request = try chat.begin()
        chat.state.switchModel(to: "b")
        let isLatest = chat.state.record(request.selection(), for: chat.next.id)
        #expect(isLatest)
        #expect(chat.line(for: "b") == nil)
        let again = try chat.begin(modelID: "b")
        #expect(again.previousStart == nil)
    }

    @Test func turningItOffForgetsTheStartAndTheLine() throws {
        var chat = Chat()
        let request = try chat.begin()
        chat.state.record(request.selection(), for: chat.next.id)
        chat.state.reset()
        #expect(chat.line() == nil)
        let again = try chat.begin()
        #expect(again.previousStart == nil)
    }

    @Test func whatTheEngineDroppedMovesTheLineAndTheStart() throws {
        var chat = Chat(turns: 3)
        let request = try chat.begin()
        chat.state.record(request.selection(), for: chat.next.id)
        chat.state.keepNewest(1, for: chat.next.id)
        #expect(chat.line() == ConversationMemoryLine(kind: .start, entryID: chat.ids[4]))
        let again = try chat.begin()
        #expect(again.previousStart == chat.ids[4])
        chat.state.keepNewest(0, for: chat.next.id)
        #expect(chat.line()?.kind == .nothingFit)
    }

    @Test func aLateReportOfAnEarlierMessageIsIgnored() throws {
        var chat = Chat()
        let request = try chat.begin()
        let selection = request.selection()
        chat.state.record(selection, for: chat.next.id)
        let sent = chat.state
        let newer = UUID()
        _ = chat.state.begin(newer, modelID: "a", entries: chat.entries)
        let begun = chat.state
        chat.state.keepNewest(1, for: chat.next.id)
        let isLatest = chat.state.record(selection.keepingNewest(1), for: chat.next.id)
        #expect(!isLatest)
        #expect(chat.state == begun)
        #expect(chat.line() == sent.line(for: "a", entryIDs: chat.ids, firstShown: 0))
        // Another conversation has a state of its own.
        var other = ConversationMemoryState()
        let isKnown = other.record(selection, for: chat.next.id)
        #expect(!isKnown)
        other.keepNewest(1, for: chat.next.id)
        #expect(other == ConversationMemoryState())
    }

    @Test func aContinuationCarriesTheMemoryTheCutTurnHad() throws {
        var chat = Chat()
        let cut = try chat.begin().selection()
        chat.state.record(cut, for: chat.next.id)
        let line = ask(ChatContinuationText.userLine, continues: true)
        let entries = chat.entries + [reply("cut"), line]
        let begun = chat.state.begin(line.id, modelID: "a", entries: entries)
        let request = try #require(begun)
        #expect(request.previousStart == cut.startID)
        #expect(request.selection() == cut)
    }
}

@Suite struct ConversationMemoryRequestTests {
    @Test func theWindowAndTheBudgetsDecideWhatGoes() throws {
        var chat = Chat(turns: 6, answer: String(repeating: "x", count: 1200))
        let request = try chat.begin()
        #expect(request.selection(answer: 400).exchanges.count > request.selection(answer: 1600).exchanges.count)
        #expect(request.selection(window: 8192).exchanges.count == 6)
        #expect(request.selection(window: nil).nothingFit)
        #expect(request.selection(prompt: String(repeating: "p", count: 8000)).nothingFit)
    }

    @Test func theMarkCoversEveryCandidateUntilTheEnginePicks() throws {
        var chat = Chat()
        let web = [ask("w", web: mark("old.test")), reply(String(repeating: "x", count: 8000), web: mark("old.test"))]
        chat.entries = web + chat.entries
        let request = try chat.begin()
        let own = mark("own.test")
        #expect(request.webOrigin(own: own)?.results.map(\.host) == ["own.test", "old.test"])
        #expect(request.webOrigin(own: nil) == mark("old.test"))
        #expect(request.selection().exchanges.count == 2)
        #expect(request.selection().webOrigin(own: nil) == nil)
        #expect(request.selection().webOrigin(own: own) == own)
    }

    @Test func aModelThatMayNotSearchTheWebGetsNoTurnMadeFromIt() {
        let message = ask("now")
        let entries = [ask("typed"), reply("plain"), ask("searched", web: mark("old.test")), reply("from the web"),
                       ask("after"), reply("inherited", web: mark("old.test")), message]
        func answers(withoutWebTurns: Bool) -> [String]? {
            var memory = ConversationMemoryState()
            return memory.begin(message.id, modelID: "a", entries: entries, withoutWebTurns: withoutWebTurns)?
                .candidates.map(\.answer)
        }
        #expect(answers(withoutWebTurns: true) == ["plain"])
        #expect(answers(withoutWebTurns: false) == ["plain", "from the web", "inherited"])
    }

    @Test func aMarkThatOnlyTheReplyCarriesGoesOnToTheNextMessage() throws {
        var chat = Chat(turns: 0)
        chat.entries = [ask("typed"), reply("remembered a web turn", web: mark("old.test"))] + chat.entries
        let request = try chat.begin()
        #expect(request.webOrigin(own: nil) == mark("old.test"))
        #expect(request.selection().webOrigin(own: nil) == mark("old.test"))
        #expect(request.candidates.map(\.omitted) == [[]])
    }

    @Test func aWebMarkMeansResultsOnlyOnATypedQuestion() {
        func found(paste: Bool = false, image: Bool = false, web: Bool = false,
                   continues: Bool = false) -> Set<RememberedEntry.Attachment> {
            RememberedEntry.attachments(hasPaste: paste, hasImage: image, hasWebMark: web, continuesReply: continues)
        }
        #expect(found().isEmpty)
        #expect(found(web: true) == [.webResults])
        #expect(found(paste: true, web: true) == [.pastedOutput])
        #expect(found(web: true, continues: true).isEmpty)
        #expect(found(image: true) == [.image])
    }

    @Test func aTaskAndAMissingModelGoAlone() {
        func applies(_ support: ConversationMemorySupport?, isTask: Bool) -> Bool {
            ConversationMemory.applies(stored: true, support: support, hasImage: false, isTestQuestion: false,
                                       isTask: isTask)
        }
        #expect(applies(.reusesPrompt, isTask: false))
        #expect(!applies(.reusesPrompt, isTask: true))
        #expect(!applies(nil, isTask: false))
    }

    @Test func theSingleTurnNoteIsOnlyForARestoredChatThatDoesNotRemember() {
        #expect(ConversationMemory.showsSingleTurnNote(isRestored: true, nextMessageRemembers: false))
        #expect(!ConversationMemory.showsSingleTurnNote(isRestored: true, nextMessageRemembers: true))
        #expect(!ConversationMemory.showsSingleTurnNote(isRestored: false, nextMessageRemembers: false))
    }
}

@Suite struct ConversationMemoryFullWindowTests {
    private static let system = TerminalSystemPrompt.neutral
    /// Eight exchanges that nearly fill the room of the default budgets.
    private static let history = (0..<8).map { turn in
        RememberedExchange(id: UUID(), typedQuestion: "q\(turn)", answer: String(repeating: "x", count: 660))
    }

    private static func isFlagged(promptTokens: Int, decoded: Int, answered: Int) -> Bool {
        ReplyBudget.mayHaveFilledWindow(window: 4096, maximumPromptTokens: promptTokens, decoded: decoded,
                                        answered: answered, answerLimit: 400)
    }

    private static func tokens(_ history: [RememberedExchange]) -> Int {
        ReplyBudget.fullWindowPromptTokens(systemPrompt: system, prompt: "p", history: history)
    }

    @Test func withoutMemoryItIsTheMessageAtItsLargest() {
        #expect(Self.tokens([]) == ReplyBudget.maximumPromptTokens(systemPrompt: Self.system, prompt: "p"))
    }

    @Test func aShortReplyInAFullMemoryIsNotFlagged() {
        #expect(!Self.isFlagged(promptTokens: Self.tokens(Self.history), decoded: 200, answered: 100))
        let largest = ReplyBudget.maximumPromptTokens(systemPrompt: Self.system, prompt: "p", history: Self.history)
        #expect(Self.isFlagged(promptTokens: largest, decoded: 200, answered: 100))
    }

    @Test func aLongReplyIsFlaggedBecauseOfTheMemory() {
        #expect(Self.isFlagged(promptTokens: Self.tokens(Self.history), decoded: 900, answered: 390))
        #expect(!Self.isFlagged(promptTokens: Self.tokens([]), decoded: 900, answered: 390))
    }

    @Test func theNoteNamesTheRememberedMessagesWhenTheyWereSent() {
        #expect(ReplyBudget.windowFilledNote(window: 4096, earlierTurns: false)
            == ReplyBudget.windowFilledNote(window: 4096))
        let versions = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) {
                (note: ReplyBudget.windowFilledNote(window: 4096, earlierTurns: true),
                 setting: ConversationMemoryText.toggleTitle)
            }
        }
        #expect(Set(versions.map(\.note)).count == 4)
        #expect(versions.allSatisfy { $0.note.contains($0.setting) && $0.note.contains("4096") })
        #expect(versions.allSatisfy { !$0.note.contains("\n") })
        #expect(versions[0].note.contains("conversación nueva") && !versions[0].note.contains("acorta"))
    }
}

@Suite struct ConversationMemoryLineTests {
    private static func inEveryLanguage(_ text: () -> String) -> [String] {
        AppLanguage.allCases.map { AppLanguage.$override.withValue($0) { text() } }
    }

    @Test func everyLineHasItsTextInEachLanguageAndItsIdentifier() {
        let lines = ConversationMemoryLine.LineKind.allCases.map { ConversationMemoryLine(kind: $0, entryID: UUID()) }
        for line in lines {
            for versions in [Self.inEveryLanguage { line.text }, Self.inEveryLanguage { line.spokenText }] {
                #expect(Set(versions).count == 4)
                #expect(versions.allSatisfy { !$0.isEmpty && !$0.contains("\n") })
            }
        }
        #expect(Set(lines.map(\.text)).count == 3)
        #expect(lines.map(\.identifier)
            == ["terminal.memory.start", "terminal.memory.hiddenStart", "terminal.memory.nothingFit"])
        #expect(lines.map(\.spokenText) == [ConversationMemoryText.startLineSpoken, lines[1].text, lines[2].text])
    }
}
