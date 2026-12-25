import Foundation
import Testing
@testable import TerminalBridgeKit

private func ask(_ text: String, attachments: Set<RememberedEntry.Attachment> = [], web: WebTurnMark? = nil,
                 isTest: Bool = false, continues: Bool = false) -> RememberedEntry {
    RememberedEntry(id: UUID(), role: .user, text: text, attachments: attachments, webOrigin: web,
                    isTestQuestion: isTest, continuesReply: continues)
}

private func reply(_ text: String, web: WebTurnMark? = nil, isTest: Bool = false, isTask: Bool = false,
                   isError: Bool = false) -> RememberedEntry {
    RememberedEntry(id: UUID(), role: .assistant, text: text, webOrigin: web, isTestQuestion: isTest,
                    isTask: isTask, isError: isError)
}

private func note(_ text: String) -> RememberedEntry {
    RememberedEntry(id: UUID(), role: .app, text: text, isError: true)
}

/// An exchange that costs exactly `tokens`.
private func exchange(costing tokens: Int) -> RememberedExchange {
    let bytes = (tokens - 2 * ReplyBudget.messageAllowance) * TextTokenEstimate.costPerToken
    return RememberedExchange(id: UUID(), typedQuestion: "", answer: String(repeating: "x", count: bytes))
}

private func mark(_ hosts: [String], question: String) -> WebTurnMark {
    let results = hosts.enumerated().map { index, host in
        WebTurnMark.Result(number: index + 1, host: host, url: "https://\(host)/guide/\(host.prefix(5))")
    }
    return WebTurnMark(results: results, question: question)
}

@Suite struct RememberedExchangeTests {
    private static func pairs(_ entries: [RememberedEntry], before id: UUID = UUID()) -> [[String]] {
        ConversationMemory.exchanges(in: entries, before: id).map { [$0.question, $0.answer] }
    }

    @Test func answeredTurnsBecomeExchangesNamedAfterTheirQuestion() {
        let entries = [ask("a"), reply("1"), ask("b"), reply("2")]
        #expect(Self.pairs(entries) == [["a", "1"], ["b", "2"]])
        #expect(ConversationMemory.exchanges(in: entries, before: UUID()).map(\.id) == [entries[0].id, entries[2].id])
    }

    @Test func noticesAndCapturedLinesAreNotPartOfTheAnswer() {
        #expect(Self.pairs([note("bienvenida"), ask("a"), note("buscado"), reply("1"), note("Detenido.")])
            == [["a", "1"]])
    }

    @Test func testModeTasksErrorsAndTurnsWithoutAnswerAreLeftOut() {
        let kept = [ask("a"), reply("1")]
        #expect(Self.pairs(kept + [ask("t", isTest: true), reply("391", isTest: true)]) == [["a", "1"]])
        #expect(Self.pairs(kept + [ask("tarea"), reply("hecha", isTask: true)]) == [["a", "1"]])
        #expect(Self.pairs(kept + [ask("e"), reply("fallo", isError: true)]) == [["a", "1"]])
        #expect(Self.pairs(kept + [ask("sin respuesta"), note("Error")]) == [["a", "1"]])
        #expect(Self.pairs(kept + [ask("solo razonó"), reply(" \n")]) == [["a", "1"]])
        #expect(Self.pairs([ask("sin respuesta"), ask("b"), reply("2")]) == [["b", "2"]])
        #expect(Self.pairs([ask(" "), reply("1")]).isEmpty)
        #expect(Self.pairs([reply("suelta")]).isEmpty)
        #expect(Self.pairs([]).isEmpty)
    }

    @Test func aCutReplyCountsWithWhatItWrote() {
        #expect(Self.pairs([ask("a"), reply("Usa `ls -l"), note("Interrumpido")]) == [["a", "Usa `ls -l"]])
    }

    @Test func theTurnBeingSentAndWhatFollowsItAreNotIncluded() {
        let sent = ask("c", attachments: [.webResults])
        let entries = [ask("a"), reply("1"), sent, note("Búsqueda enviada")]
        #expect(Self.pairs(entries, before: sent.id) == [["a", "1"]])
        #expect(Self.pairs([sent], before: sent.id).isEmpty)
        #expect(Self.pairs(entries + [reply("3")], before: entries[0].id).isEmpty)
    }

    @Test func aContinuationJoinsTheReplyItContinues() {
        let line = ask(ChatContinuationText.userLine, continues: true)
        let entries = [ask("a"), reply("uno dos"), note("Interrumpido"), line, reply("tres")]
        #expect(Self.pairs(entries) == [["a", "uno dos\ntres"]])
        #expect(ConversationMemory.exchanges(in: entries, before: UUID()).map(\.id) == [entries[0].id])
        let spaced = [ask("a"), reply("uno "), line, reply("dos"), ask("…", continues: true), reply(" tres")]
        #expect(Self.pairs(spaced) == [["a", "uno dos tres"]])
    }

    @Test func aContinuationOfAReplyCutInsideItsReasoningAnswersTheFirstQuestion() {
        #expect(Self.pairs([ask("a"), note("Interrumpido"), ask("Continuar", continues: true), reply("1")])
            == [["a", "1"]])
        #expect(Self.pairs([ask("Continuar", continues: true), reply("1")]).isEmpty)
    }

    @Test func theContinuationBeingSentLeavesOutTheTurnItsPromptCarries() {
        let line = ask("Continuar", continues: true)
        let again = ask("Continuar", continues: true)
        let entries = [ask("a"), reply("1"), ask("b"), reply("2 cort"), line]
        #expect(Self.pairs(entries, before: line.id) == [["a", "1"]])
        #expect(Self.pairs(entries + [reply("ada"), again], before: again.id) == [["a", "1"]])
        #expect(Self.pairs([entries[2], entries[3], line], before: line.id).isEmpty)
    }

    @Test func whatWasAttachedIsNamedInsteadOfSent() throws {
        let entries = [ask("explica", attachments: [.pastedOutput]), reply("1"),
                       ask("busca", attachments: [.webResults]), reply("2"),
                       ask("mira", attachments: [.image]), reply("3")]
        let exchanges = ConversationMemory.exchanges(in: entries, before: UUID())
        #expect(exchanges.map(\.question) == [
            "explica\n\n(La salida de terminal pegada en este mensaje no se incluye aquí.)",
            "busca\n\n(Los resultados web de este mensaje no se incluyen aquí.)",
            "mira\n\n(La imagen de este mensaje no se incluye aquí.)",
        ])
        #expect(exchanges.map(\.omitted) == [[.pastedOutput], [.webResults], [.image]])
        // An inherited mark is no attachment.
        let inherited = [ask("a", web: mark(["x.test"], question: "q")), reply("1")]
        #expect(Self.pairs(inherited) == [["a", "1"]])
    }

    @Test func anExchangeKeepsTheMarksOfItsWholeTurn() {
        let (first, second) = (mark(["a.test"], question: "q"), mark(["b.test"], question: "q"))
        let entries = [ask("a", web: first), reply("1", web: first), ask("…", continues: true), reply("2", web: second),
                       ask("b"), reply("3")]
        let marks = ConversationMemory.exchanges(in: entries, before: UUID()).map(\.webOrigin)
        #expect(marks.map { $0?.results.map(\.host) } == [["a.test", "b.test"], nil])
    }

    @Test func theContinuationLineIsKnownInEveryLanguage() {
        for language in AppLanguage.allCases {
            let line = AppLanguage.$override.withValue(language) { ChatContinuationText.userLine }
            #expect(ChatContinuationText.isUserLine(line))
        }
        #expect(!ChatContinuationText.isUserLine("Continuar"))
    }
}

@Suite struct ConversationMemoryRoomTests {
    private static func room(window: Int?, answer: Int = 400, reasoning: Int? = 512, enforces: Bool = true,
                             system: String = TerminalSystemPrompt.neutral, prompt: String = "") -> Int {
        ConversationMemory.room(window: window, answer: answer, resolved: ResolvedReasoning(budget: reasoning),
                                engine: .gguf, enforcesBudget: enforces, systemPrompt: system, prompt: prompt)
    }

    @Test func theRoomWithTheDefaultsAndWithLongReplies() {
        #expect((2850...2950).contains(Self.room(window: 4096)))
        #expect((2350...2450).contains(Self.room(window: 4096, system: TerminalSystemPrompt.text)))
        #expect((1150...1250).contains(Self.room(window: 4096, answer: 1600, reasoning: 1024)))
        #expect((650...750).contains(Self.room(window: 4096, answer: 1600, reasoning: 1024,
                                               system: TerminalSystemPrompt.text)))
    }

    @Test func aLargerWindowStopsAtTheMaximum() {
        #expect(Self.room(window: 8192) == ConversationMemory.maximumRoom)
        #expect(ConversationMemory.maximumRoom == 4096)
    }

    @Test func nothingIsLeftWhenTheReplyIsLimitedOrTheWindowIsUnknown() {
        #expect(Self.room(window: 1024) == 0)
        #expect(Self.room(window: 4096, prompt: String(repeating: "x", count: 8000)) == 0)
        #expect(Self.room(window: nil) == 0)
        #expect(Self.room(window: 0) == 0)
    }

    @Test func aBudgetTheBackendDoesNotEnforceTakesNothing() {
        #expect(Self.room(window: 4096, enforces: false) == Self.room(window: 4096) + 512)
        #expect(Self.room(window: 4096, reasoning: nil) == Self.room(window: 4096) + 512)
    }

    private static let resolved = ResolvedReasoning(budget: 512)

    /// Forty exchanges of about `length` characters a side.
    private static func manyExchanges(length: Int) -> [RememberedExchange] {
        (0..<40).map { turn in
            let text = String(repeating: "x", count: length + turn % 3)
            return RememberedExchange(id: UUID(), typedQuestion: text, answer: text + "x")
        }
    }

    /// As many of the newest as `room` admits.
    private static func tightest(_ exchanges: [RememberedExchange], room: Int) -> [RememberedExchange] {
        let count = (0...exchanges.count).last { count in
            exchanges.suffix(count).reduce(0) { $0 + ReplyBudget.estimatedTokens(of: $1) } <= room
        }
        return exchanges.suffix(count ?? 0)
    }

    private static func budget(window: Int, prompt: String, history: [RememberedExchange]) -> ReplyBudget {
        let tokens = ReplyBudget.estimatedPromptTokens(systemPrompt: "abc", prompt: prompt, history: history)
        return ReplyBudget.planned(answer: 400, resolved: resolved, engine: .gguf, enforcesBudget: true,
                                   window: window, promptTokens: tokens).budget
    }

    /// The reply keeps the budgets it has without memory, whatever the sizes.
    @Test(arguments: [1024, 2048, 4096, 8192], [1, 7, 90, 333, 1001])
    func memoryNeverShrinksTheReply(window: Int, length: Int) {
        let exchanges = Self.manyExchanges(length: length)
        let prompt = String(repeating: "y", count: length)
        let room = Self.room(window: window, system: "abc", prompt: prompt)
        let chosen = ConversationMemory.selection(from: exchanges, previousStart: nil, room: room).exchanges
        let alone = Self.budget(window: window, prompt: prompt, history: [])
        #expect(Self.budget(window: window, prompt: prompt, history: chosen) == alone)
        #expect(Self.budget(window: window, prompt: prompt, history: Self.tightest(exchanges, room: room)) == alone)
    }

    /// Each exchange here has an odd number of bytes.
    @Test func theCostOfEachExchangeIsNeverUnderWhatTheyAddTogether() {
        let exchanges = (1...9).map { exchange in
            RememberedExchange(id: UUID(), typedQuestion: "x", answer: String(repeating: "x", count: 2 * exchange))
        }
        let together = ReplyBudget.estimatedPromptTokens(systemPrompt: "", prompt: "", history: exchanges)
            - ReplyBudget.estimatedPromptTokens(systemPrompt: "", prompt: "")
        #expect(exchanges.reduce(0) { $0 + ReplyBudget.estimatedTokens(of: $1) } >= together)
    }

    @Test func theEstimatesCountTheHistory() {
        let history = [RememberedExchange(id: UUID(), typedQuestion: "abcd", answer: "ñandú"),
                       RememberedExchange(id: UUID(), typedQuestion: "ab", answer: "cd")]
        let (estimated, maximum) = (ReplyBudget.estimatedPromptTokens(systemPrompt: "s", prompt: "p"),
                                    ReplyBudget.maximumPromptTokens(systemPrompt: "s", prompt: "p"))
        #expect(estimated == 1 + ReplyBudget.templateAllowance)
        #expect(maximum == 2 + ReplyBudget.templateAllowance)
        // 4 + 7 + 2 + 2 bytes, and four messages.
        #expect(ReplyBudget.estimatedPromptTokens(systemPrompt: "s", prompt: "p", history: history)
            == 9 + ReplyBudget.templateAllowance + 4 * ReplyBudget.messageAllowance)
        #expect(ReplyBudget.maximumPromptTokens(systemPrompt: "s", prompt: "p", history: history)
            == maximum + 15 + 4 * ReplyBudget.messageAllowance)
        #expect(ReplyBudget.estimatedPromptTokens(systemPrompt: "s", prompt: "p", history: []) == estimated)
        #expect(ReplyBudget.maximumPromptTokens(systemPrompt: "s", prompt: "p", history: []) == maximum)
    }

    @Test(arguments: ["한", "网"])
    func koreanAndChineseCostOneTokenPerCharacter(_ unit: String) {
        let remembered = RememberedExchange(id: UUID(), typedQuestion: String(repeating: unit, count: 100),
                                            answer: String(repeating: unit, count: 300))
        #expect(ReplyBudget.estimatedTokens(of: remembered) == 400 + 2 * ReplyBudget.messageAllowance)
        #expect(ReplyBudget.maximumPromptTokens(systemPrompt: "", prompt: "", history: [remembered])
            == 1200 + ReplyBudget.templateAllowance + 2 * ReplyBudget.messageAllowance)
    }
}

@Suite struct MemorySelectionTests {
    private static func select(_ exchanges: [RememberedExchange], from start: UUID? = nil,
                               room: Int) -> MemorySelection {
        ConversationMemory.selection(from: exchanges, previousStart: start, room: room)
    }

    @Test func everythingGoesWhileItFits() {
        let exchanges = [100, 200, 300].map(exchange)
        let whole = Self.select(exchanges, room: 600)
        #expect(whole == MemorySelection(exchanges: exchanges, startID: exchanges[0].id, leftOutCount: 0))
        #expect(!whole.nothingFit)
    }

    @Test func onlyWholeExchangesAndAlwaysTheNewestInARow() {
        let exchanges = [100, 900, 100, 100].map(exchange)
        let chosen = Self.select(exchanges, room: 599)
        #expect(chosen.exchanges == Array(exchanges.suffix(2)))
        #expect(chosen.leftOutCount == 2)
    }

    @Test func movingTheStartUsesAboutHalfTheRoom() {
        let exchanges = Array(repeating: 100, count: 12).map(exchange)
        let moved = Self.select(exchanges, from: exchanges[1].id, room: 1000)
        #expect(moved.exchanges.count == 5)
        #expect(moved.startID == exchanges[7].id)
        // Two exchanges, 1,700 of 2,900, are nearer to half than one.
        #expect(Self.select([850, 850, 850, 850].map(exchange), room: 2900).exchanges.count == 2)
    }

    @Test func theStartStaysWhileTheRestFits() {
        let exchanges = Array(repeating: 100, count: 6).map(exchange)
        let kept = Self.select(exchanges, from: exchanges[2].id, room: 400)
        #expect(kept.startID == exchanges[2].id && kept.exchanges.count == 4)
        #expect(Self.select(exchanges, from: exchanges[2].id, room: 399).startID == exchanges[4].id)
    }

    @Test func theStartNeverMovesBack() {
        let exchanges = Array(repeating: 100, count: 6).map(exchange)
        let roomy = Self.select(exchanges, from: exchanges[4].id, room: 4000)
        #expect(roomy.startID == exchanges[4].id && roomy.leftOutCount == 4)
        // A message that leaves no room does not bring older turns back afterwards.
        let none = Self.select(exchanges, from: exchanges[4].id, room: 0)
        #expect(none.exchanges.isEmpty && none.startID == exchanges[4].id)
        #expect(Self.select(exchanges, from: none.startID, room: 4000).startID == exchanges[4].id)
    }

    @Test func theNewestStaysWheneverItFits() {
        let exchanges = [100, 900].map(exchange)
        #expect(Self.select(exchanges, room: 900).exchanges == [exchanges[1]])
        #expect(Self.select(exchanges, from: exchanges[0].id, room: 900).startID == exchanges[1].id)
        // The older one would fit, but a gap would hide what it answered.
        let none = Self.select(exchanges, room: 899)
        #expect(none.exchanges.isEmpty && none.nothingFit && none.leftOutCount == 2)
        #expect(!none.isNewestTooLong)
    }

    @Test func aNewestTurnOverTheMaximumFitsNoRoom() {
        let limit = ConversationMemory.maximumRoom
        #expect(Self.select([limit + 1].map(exchange), room: limit).isNewestTooLong)
        #expect(!Self.select([limit].map(exchange), room: limit - 1).isNewestTooLong)
        #expect(!Self.select([limit + 1, 100].map(exchange), room: 50).isNewestTooLong, "only the newest counts")
        #expect(!Self.select([], room: 0).isNewestTooLong)
    }

    @Test func noRoomAndNoEarlierTurnsAreDifferent() {
        let none = Self.select([exchange(costing: 40)], room: 0)
        #expect(none.nothingFit && none.startID == nil)
        let first = Self.select([], room: 0)
        #expect(!first.nothingFit && first.exchanges.isEmpty && first.startID == nil && first.leftOutCount == 0)
    }

    @Test func anotherModelOrConversationBeginsAgain() {
        let exchanges = Array(repeating: 100, count: 4).map(exchange)
        #expect(Self.select(exchanges, from: nil, room: 1000).startID == exchanges[0].id)
        #expect(Self.select(exchanges, from: UUID(), room: 1000).startID == exchanges[0].id)
        #expect(Self.select(exchanges, from: UUID(), room: 0).startID == nil)
    }

    private static func defaultRoom(promptLength: Int) -> Int {
        ConversationMemory.room(
            window: 4096, answer: 400, resolved: ResolvedReasoning(budget: 512), engine: .gguf, enforcesBudget: true,
            systemPrompt: TerminalSystemPrompt.neutral, prompt: String(repeating: "p", count: promptLength))
    }

    /// Thirty questions with short replies and the default budgets.
    @Test func theStartOfALongConversationMovesRarely() {
        var exchanges: [RememberedExchange] = []
        var (start, moves): (UUID?, Int) = (nil, 0)
        var (slidingStart, slidingMoves): (UUID?, Int) = (nil, 0)
        var position = 0
        for turn in 0..<30 {
            let room = Self.defaultRoom(promptLength: 40 + turn * 7 % 60)
            let chosen = Self.select(exchanges, from: start, room: room)
            let used = chosen.exchanges.reduce(0) { $0 + ReplyBudget.estimatedTokens(of: $1) }
            #expect(used <= room)
            #expect(chosen.exchanges.last == exchanges.last)
            if let first = chosen.startID, let index = exchanges.firstIndex(where: { $0.id == first }) {
                #expect(index >= position)
                position = index
            }
            if start != nil, chosen.startID != start { moves += 1 }
            start = chosen.startID
            let sliding = Self.slidingStart(of: exchanges, room: room)
            if slidingStart != nil, sliding != slidingStart { slidingMoves += 1 }
            slidingStart = sliding
            exchanges.append(exchange(costing: 300 + turn * 37 % 120))
        }
        #expect(moves == 5)
        #expect(slidingMoves == 18)
    }

    /// Dropping only what does not fit, on every message.
    private static func slidingStart(of exchanges: [RememberedExchange], room: Int) -> UUID? {
        exchanges.indices.first { index in
            exchanges[index...].reduce(0) { $0 + ReplyBudget.estimatedTokens(of: $1) } <= room
        }.map { exchanges[$0].id }
    }

    @Test func whatTheEngineDropsMovesTheStartToo() {
        let exchanges = Array(repeating: 100, count: 4).map(exchange)
        let sent = Self.select(exchanges, from: exchanges[1].id, room: 1000)
        let kept = sent.keepingNewest(2)
        #expect(kept == MemorySelection(exchanges: Array(exchanges.suffix(2)), startID: exchanges[2].id,
                                        leftOutCount: 2))
        #expect(sent.keepingNewest(3) == sent && sent.keepingNewest(9) == sent)
        #expect(sent.keepingNewest(0).nothingFit && sent.keepingNewest(0).startID == exchanges[1].id)
    }
}

@Suite struct RememberedWebMarkTests {
    private let older = mark(["docs.example.org", "shared.test"], question: "¿Qué hay en files.test?")
    private let newer = mark(["shared.test", "files.test"], question: "¿Y docs.example.org?")

    private static func remembered(_ web: WebTurnMark?) -> RememberedExchange {
        RememberedExchange(id: UUID(), typedQuestion: "q", answer: "a", webOrigin: web)
    }

    @Test func noMarkStaysUnmarkedAndOneMarkStaysAsItIs() {
        let plain = Self.remembered(nil)
        #expect(ConversationMemory.webOrigin(own: nil, remembering: [plain]) == nil)
        #expect(ConversationMemory.webOrigin(own: nil, remembering: []) == nil)
        #expect(ConversationMemory.webOrigin(own: newer, remembering: [plain]) == newer)
        #expect(ConversationMemory.webOrigin(own: nil, remembering: [Self.remembered(older), plain]) == older)
        let empty = WebTurnMark(results: [], question: "q")
        #expect(ConversationMemory.webOrigin(own: nil, remembering: [Self.remembered(empty)]) == empty)
        let selection = MemorySelection(exchanges: [Self.remembered(older)], startID: nil, leftOutCount: 0)
        #expect(selection.webOrigin(own: nil) == older)
    }

    @Test func theTurnsOwnResultsKeepTheirNumbersAndNoNumberRepeats() throws {
        let extra = mark(["third.test"], question: "otra")
        let merged = try #require(ConversationMemory.webOrigin(
            own: extra, remembering: [Self.remembered(older), Self.remembered(newer)]))
        #expect(merged.results.map(\.host) == ["third.test", "shared.test", "files.test", "docs.example.org"])
        #expect(merged.results.map(\.number) == [1, 2, 3, 4])
    }

    @Test func aWordOfOneQuestionDoesNotHideAMatchWithAnotherTurnsResults() throws {
        let merged = try #require(ConversationMemory.webOrigin(
            own: nil, remembering: [Self.remembered(older), Self.remembered(newer)]))
        for command in ["curl https://docs.example.org/x", "curl https://files.test/x", "curl https://shared.test/x"] {
            let separate = (older.matches(command: command) + newer.matches(command: command)).map(\.host)
            let together = merged.matches(command: command).map(\.host)
            #expect(!separate.isEmpty)
            #expect(separate.allSatisfy(together.contains), "\(command)")
        }
        #expect(merged.question.isEmpty)
    }

    @Test func aMergedMarkMergesAgainWithoutGrowing() throws {
        let once = try #require(WebTurnMark.merged([newer, older]))
        #expect(WebTurnMark.merged([once, newer, older]) == once)
        #expect(WebTurnMark.merged([older, older]) == older)
    }

    @Test func aMergedMarkSurvivesSavingAndAsksAboutEveryCommand() throws {
        let merged = try #require(WebTurnMark.merged([newer, older]))
        let saved = try JSONDecoder().decode(HistoryWebMark.self, from: JSONEncoder().encode(HistoryWebMark(merged)))
        #expect(saved.restoredMark == merged)
        #expect(LineCaution(original: "ls -la", webOrigin: merged).requiresConfirmation)
    }
}

@Suite struct CitedWebMarkTests {
    private let own = mark(["own.test"], question: "q")
    private let older = mark(["old.test"], question: "q")

    private static func dialog(_ mark: WebTurnMark, _ command: String) -> [String] {
        LineCautionText.lines(LineCaution(original: command, webOrigin: mark))
    }

    @Test func aReplyThatOnlyRemembersAWebTurnSaysSoAndStillAsks() throws {
        let merged = try #require(WebTurnMark.merged([older]))
        let cited = ConversationMemory.cited(merged, after: [ask("w", web: older), reply("1", web: older), ask("a")])
        #expect(cited.isRemembered)
        #expect(LineCautionText.banner(cited) == "Recuerda una respuesta con resultados web")
        #expect(LineCautionText.bannerAccessibility(cited) != LineCautionText.replyBannerAccessibility)
        let caution = LineCaution(original: "ssh old.test", webOrigin: cited)
        #expect(caution.requiresConfirmation && caution.remembersWebTurn)
        #expect(LineCautionText.title(caution) == "Orden de una respuesta que recuerda resultados web")
        #expect(LineCautionText.chip(caution) != LineCautionText.webChip)
        #expect(LineCautionText.chipAccessibility(caution) != LineCautionText.webChipAccessibility)
        let lines = LineCautionText.lines(caution)
        #expect(!lines.contains(LineCautionText.webLead))
        #expect(lines.contains("Coincide con un resultado web de un mensaje anterior (old.test)."))
    }

    @Test func aReplyWithItsOwnResultsNumbersOnlyThose() throws {
        let merged = try #require(WebTurnMark.merged([own, older]))
        let cited = ConversationMemory.cited(merged, after: [ask("w", web: older), reply("1"), ask("a", web: own)])
        #expect(!cited.isRemembered)
        #expect(LineCautionText.banner(cited) == LineCautionText.replyBanner)
        #expect(Self.dialog(cited, "ssh own.test").contains("Coincide con el resultado [1] (own.test)."))
        let remembered = Self.dialog(cited, "ssh old.test")
        #expect(remembered.first == LineCautionText.webLead)
        #expect(remembered.contains("Coincide con un resultado web de un mensaje anterior (old.test)."))
    }

    @Test func aReplyWithoutMemoryReadsAsBefore() {
        #expect(ConversationMemory.cited(own, after: [ask("a", web: own), note("Buscado")]) == own)
        #expect(ConversationMemory.cited(own, after: [RememberedEntry]()) == own, "no question to compare with")
    }

    /// Its line repeats the mark of the reply it continues, whatever that one came from.
    @Test func aContinuationIsComparedWithTheQuestionItAnswers() {
        let line = ask("Continuar", web: older, continues: true)
        #expect(ConversationMemory.cited(older, after: [ask("a"), reply("1", web: older), line]).isRemembered)
        #expect(ConversationMemory.cited(older, after: [ask("a", web: older), reply("1", web: older), line]) == older)
    }

    @Test func everyTextIsOneLineAndDifferentInEachLanguage() {
        let cited = older.cited(by: nil)
        let caution = LineCaution(original: "ssh old.test", webOrigin: cited)
        let texts: [() -> String] = [
            { LineCautionText.banner(cited) }, { LineCautionText.bannerAccessibility(cited) },
            { LineCautionText.chip(caution) }, { LineCautionText.chipAccessibility(caution) },
            { LineCautionText.title(caution) }, { LineCautionText.lines(caution)[0] },
            { LineCautionText.lines(caution)[1] },
        ]
        for text in texts {
            let versions = AppLanguage.allCases.map { AppLanguage.$override.withValue($0) { text() } }
            #expect(Set(versions).count == 4 && versions.allSatisfy { !$0.contains("\n") }, "\(versions[0])")
        }
    }
}

@Suite struct ConversationMemorySettingTests {
    private static func inEveryLanguage(_ text: () -> String) -> [String] {
        AppLanguage.allCases.map { AppLanguage.$override.withValue($0) { text() } }
    }

    private static func distinct(_ texts: [String]) -> Int { Set(texts).count }

    @Test func offByDefaultAndOnlyForModelsThatCanRemember() throws {
        #expect(ConversationMemory.defaultsKey == "terminal.conversationMemory")
        let suite = "memory-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!ConversationMemory.isStoredOn(in: defaults))
        defaults.set(true, forKey: ConversationMemory.defaultsKey)
        #expect(ConversationMemory.isStoredOn(in: defaults))
        defaults.set(false, forKey: ConversationMemory.defaultsKey)
        #expect(!ConversationMemory.isStoredOn(in: defaults))
        let allowed = ConversationMemorySupport.allCases.filter {
            ConversationMemory.applies(stored: true, support: $0, hasImage: false, isTestQuestion: false)
        }
        #expect(allowed == [.reusesPrompt, .rereadsPrompt])
        #expect(!ConversationMemory.applies(stored: false, support: .reusesPrompt, hasImage: false,
                                            isTestQuestion: false))
        #expect(!ConversationMemory.applies(stored: true, support: .reusesPrompt, hasImage: true,
                                            isTestQuestion: false))
        #expect(!ConversationMemory.applies(stored: true, support: .reusesPrompt, hasImage: false,
                                            isTestQuestion: true))
    }

    @Test func theTitleInEveryLanguage() {
        #expect(Self.inEveryLanguage { ConversationMemoryText.toggleTitle }
            == ["Recordar la conversación", "Remember the Conversation", "대화 기억하기", "记住对话"])
    }

    @Test func everyTextIsOneLineAndDifferentInEachLanguage() {
        let texts: [() -> String] = [
            { ConversationMemoryText.toggleTitle }, { ConversationMemoryText.toggleFooter },
            { ConversationMemoryText.startLine }, { ConversationMemoryText.startLineSpoken },
            { ConversationMemoryText.nothingFit(.moreRoom) }, { ConversationMemoryText.nothingFit(.moreRoomOrContext) },
            { ConversationMemoryText.nothingFit(.noneHelps) },
            { ConversationMemorySupport.rereadsPrompt.note ?? "" }, { ConversationMemorySupport.tooSlow.note ?? "" },
            { ConversationMemorySupport.remoteModel.note ?? "" },
            { ConversationMemorySupport.appleIntelligence.note ?? "" },
        ]
        for text in texts {
            let versions = Self.inEveryLanguage(text)
            #expect(Self.distinct(versions) == 4, "\(versions[0])")
            #expect(versions.allSatisfy { !$0.isEmpty && !$0.contains("\n") }, "\(versions[0])")
        }
        #expect(ConversationMemorySupport.reusesPrompt.note == nil)
    }

    @Test func theReasonsSayWhatIsWrong() {
        #expect(ConversationMemorySupport.tooSlow.note?.contains("almacenamiento") == true)
        #expect(ConversationMemorySupport.remoteModel.note?.contains("este dispositivo") == true)
        #expect(ConversationMemorySupport.appleIntelligence.note?.contains("Apple Intelligence") == true)
        #expect(ConversationMemoryText.nothingFit(.moreRoomOrContext)
            == "Los mensajes anteriores no caben y este se envió solo. Para que quepan, acorta el mensaje o elige una "
            + "respuesta más corta, menos razonamiento o un contexto mayor.")
        #expect(ConversationMemoryText.nothingFit(.moreRoom)
            == "Los mensajes anteriores no caben y este se envió solo. Para que quepan, acorta el mensaje o elige una "
            + "respuesta más corta o menos razonamiento.")
        #expect(!ConversationMemoryText.nothingFit(.noneHelps).contains("Para que quepan"))
    }

    @Test func theFooterSaysWhatIsNotSentAgain() {
        let left: [[String]] = [
            ["salida pegada", "resultados web", "imágenes", "tareas", "Modo Test", "fallaron"],
            ["Pasted output", "web results", "images", "tasks", "Test Mode", "failed"],
            ["붙여넣은 출력", "웹 검색 결과", "이미지", "작업", "테스트 모드", "실패한"],
            ["粘贴的输出", "网页搜索结果", "图片", "任务", "测试模式", "失败"],
        ]
        for (footer, words) in zip(Self.inEveryLanguage { ConversationMemoryText.toggleFooter }, left) {
            #expect(words.allSatisfy(footer.contains), "\(footer)")
        }
    }

    /// «从未» also reads as «never».
    @Test func theChineseHiddenStartDoesNotReadAsNever() {
        let line = Self.inEveryLanguage { ConversationMemoryText.hiddenStartLine }[3]
        #expect(!line.contains("从未") && line.contains("未显示"))
    }

    @Test func theLinesInsideThePromptFollowThePromptsLanguage() {
        for attachment in RememberedEntry.Attachment.allCases {
            let lines = Self.inEveryLanguage { ConversationMemoryText.omissionLine(attachment) }
            #expect(lines[0] == lines[1])
            #expect(Self.distinct(lines) == 3)
        }
        let korean = AppLanguage.$override.withValue(.ko) {
            RememberedExchange(id: UUID(), typedQuestion: "설명", answer: "a", omitted: [.image]).question
        }
        #expect(korean == "설명\n\n(이 메시지의 이미지는 여기에 포함되지 않습니다.)")
    }
}
