import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ConversationLeaveGateTests {
    typealias Gate = ConversationLeaveGate<String>

    private static let refusals: [HistoryBlockReason] = [
        .conversationLimit(200), .textLimit(2 * 1024 * 1024), .unreadableFile(.newer(version: 2)),
        .unreadableFile(.damaged), .writeFailed,
    ]

    private static let savedOutcome = HistorySaveOutcome.saved(
        HistoryRow(id: UUID(), title: "t", modelName: nil, updatedAt: Date(timeIntervalSince1970: 0)))

    private static func token(_ step: Gate.Step) throws -> Int {
        guard case .save(let token) = step else {
            Issue.record("expected a save, got \(step)")
            throw CancellationError()
        }
        return token
    }

    /// A gate whose first save was refused, so its question is open.
    private static func asking(_ reason: HistoryBlockReason = .writeFailed) throws -> (Gate, Gate.UnsavedQuestion) {
        var gate = Gate()
        let token = try token(gate.begin("next", persistence: .persistent, hasPrompt: true))
        let step = gate.saveEnded(token, outcome: .blocked(reason), hasNewTurns: true)
        #expect(step == .none)
        return (gate, try #require(gate.openQuestion))
    }

    @Test(arguments: refusals)
    func aRefusedSaveAsksWithItsReasonAndDoesNotSwitch(reason: HistoryBlockReason) throws {
        let (gate, question) = try Self.asking(reason)
        #expect(question.reason == reason && !question.isAfterRetry)
        #expect(gate.pendingDestination == "next")
    }

    @Test func temporaryTestModeAndEmptyChatsLeaveAtOnce() {
        var gate = Gate()
        #expect(gate.begin("a", persistence: .temporary, hasPrompt: true) == .switchTo("a"))
        #expect(gate.begin("b", persistence: .testMode, hasPrompt: true) == .switchTo("b"))
        #expect(gate.begin("c", persistence: .persistent, hasPrompt: false) == .switchTo("c"))
        #expect(gate.openQuestion == nil && gate.pendingDestination == nil)
    }

    @Test(arguments: [nil, savedOutcome, .skipped(.noPrompt), .skipped(.notPersistent)])
    func aChatWithNothingLeftToSaveSwitchesWithoutAsking(outcome: HistorySaveOutcome?) throws {
        var gate = Gate()
        let token = try Self.token(gate.begin("next", persistence: .persistent, hasPrompt: true))
        let step = gate.saveEnded(token, outcome: outcome, hasNewTurns: false)
        #expect(step == .switchTo("next"))
        #expect(gate.openQuestion == nil && gate.pendingDestination == nil)
    }

    @Test func turnsAddedDuringTheSaveAreSavedBeforeSwitching() throws {
        var gate = Gate()
        let first = try Self.token(gate.begin("next", persistence: .persistent, hasPrompt: true))
        let second = try Self.token(gate.saveEnded(first, outcome: Self.savedOutcome, hasNewTurns: true))
        #expect(second != first)
        #expect(gate.saveEnded(second, outcome: Self.savedOutcome, hasNewTurns: false) == .switchTo("next"))
    }

    @Test func aRetryThatWorksCompletesTheSwitch() throws {
        var (gate, question) = try Self.asking()
        let token = try Self.token(gate.answer(question, with: .retry))
        #expect(gate.openQuestion == nil && gate.pendingDestination == "next")
        #expect(gate.saveEnded(token, outcome: Self.savedOutcome, hasNewTurns: false) == .switchTo("next"))
    }

    @Test func aRetryRefusedAgainAsksAgainWithTheNewReason() throws {
        var (gate, question) = try Self.asking(.writeFailed)
        let token = try Self.token(gate.answer(question, with: .retry))
        #expect(gate.saveEnded(token, outcome: .blocked(.conversationLimit(200)), hasNewTurns: true) == .none)
        let again = try #require(gate.openQuestion)
        #expect(again.reason == .conversationLimit(200) && again.isAfterRetry)
    }

    @Test func theSameReasonAfterARetryIsADifferentQuestion() throws {
        var (gate, question) = try Self.asking(.writeFailed)
        let first = try Self.token(gate.answer(question, with: .retry))
        _ = gate.saveEnded(first, outcome: .blocked(.writeFailed), hasNewTurns: true)
        let second = try #require(gate.openQuestion)
        let next = try Self.token(gate.answer(second, with: .retry))
        _ = gate.saveEnded(next, outcome: .blocked(.writeFailed), hasNewTurns: true)
        #expect(gate.openQuestion != nil && gate.openQuestion != second)
    }

    @Test func leavingWithoutSavingSwitchesWithoutAnotherSave() throws {
        var (gate, question) = try Self.asking()
        #expect(gate.answer(question, with: .leaveWithoutSaving) == .switchTo("next"))
        #expect(gate.openQuestion == nil && gate.pendingDestination == nil)
    }

    @Test func stayingEndsTheRequest() throws {
        var (gate, question) = try Self.asking()
        #expect(gate.answer(question, with: .stay) == .none)
        #expect(gate.openQuestion == nil && gate.pendingDestination == nil)
    }

    @Test func anAnswerToAnOldQuestionDoesNothing() throws {
        var (gate, old) = try Self.asking()
        let token = try Self.token(gate.answer(old, with: .retry))
        #expect(gate.answer(old, with: .leaveWithoutSaving) == .none)
        _ = gate.saveEnded(token, outcome: .blocked(.writeFailed), hasNewTurns: true)
        #expect(gate.answer(old, with: .leaveWithoutSaving) == .none)
        #expect(gate.openQuestion != nil)
    }

    @Test func aNewerRequestReplacesAnOpenQuestion() throws {
        var (gate, _) = try Self.asking()
        let token = try Self.token(gate.begin("later", persistence: .persistent, hasPrompt: true))
        #expect(gate.openQuestion == nil)
        #expect(gate.saveEnded(token, outcome: nil, hasNewTurns: false) == .switchTo("later"))
    }

    @Test func aSaveOfASupersededOrCancelledRequestDoesNotSwitch() throws {
        var gate = Gate()
        let first = try Self.token(gate.begin("first", persistence: .persistent, hasPrompt: true))
        let second = try Self.token(gate.begin("second", persistence: .persistent, hasPrompt: true))
        #expect(gate.saveEnded(first, outcome: nil, hasNewTurns: false) == .none)
        #expect(gate.pendingDestination == "second")
        gate.cancel()
        #expect(gate.saveEnded(second, outcome: .blocked(.writeFailed), hasNewTurns: true) == .none)
        #expect(gate.openQuestion == nil)
    }
}

extension ConversationLeaveGateTests {
    @Test func itIsSavingOnlyUntilTheSaveEnds() throws {
        var gate = Gate()
        #expect(!gate.isSaving)
        let first = try Self.token(gate.begin("next", persistence: .persistent, hasPrompt: true))
        #expect(gate.isSaving)
        _ = gate.saveEnded(first, outcome: .blocked(.writeFailed), hasNewTurns: true)
        #expect(!gate.isSaving)
        let question = try #require(gate.openQuestion)
        let second = try Self.token(gate.answer(question, with: .retry))
        #expect(gate.isSaving)
        _ = gate.saveEnded(second, outcome: nil, hasNewTurns: false)
        #expect(!gate.isSaving)
    }
}

/// What a chat that mixes ordinary and Test Mode turns saves, and what leaving it does.
@Suite struct SavableTranscriptTests {
    private struct Row: Equatable {
        let author: HistoryAuthor
        let text: String
        var isTest = false
    }

    private static let ordinary = [Row(author: .user, text: "p1"), Row(author: .assistant, text: "r1"),
                                   Row(author: .notice, text: "n1")]
    /// Only the question and its reply carry the mark in the app.
    private static let test = [Row(author: .user, text: "t", isTest: true),
                               Row(author: .assistant, text: "tr", isTest: true), Row(author: .notice, text: "tn")]
    private static let later = [Row(author: .user, text: "p2"), Row(author: .capture, text: "c2")]

    private static func savable(_ rows: [Row], isTemporary: Bool = false) -> SavableTranscript<Row> {
        SavableTranscript(rows, isTemporary: isTemporary, isPrompt: { $0.author == .user },
                          isTestQuestion: { $0.isTest })
    }

    @Test func aTestTurnIsLeftOutWithItsNoticesAndTheRestIsKept() {
        let kept = Self.savable(Self.ordinary + Self.test + Self.later)
        #expect(kept.entries == Self.ordinary + Self.later)
        #expect(kept.persistence == .persistent && kept.hasPrompt)
    }

    @Test func refusedTurnsAreAskedAboutAfterATestQuestion() throws {
        let kept = Self.savable(Self.ordinary + Self.test)
        var gate = ConversationLeaveGate<String>()
        let step = gate.begin("next", persistence: kept.persistence, hasPrompt: kept.hasPrompt)
        guard case .save(let token) = step else {
            Issue.record("the ordinary turns must be saved first")
            return
        }
        #expect(gate.saveEnded(token, outcome: .blocked(.conversationLimit(200)), hasNewTurns: true) == .none)
        #expect(gate.openQuestion?.reason == .conversationLimit(200))
    }

    @Test func aChatOfTestTurnsAloneHasNothingToSave() {
        let kept = Self.savable(Self.test)
        #expect(kept.entries.isEmpty && !kept.hasPrompt && kept.persistence == .testMode)
        #expect(Self.savable(Self.ordinary + Self.test, isTemporary: true).persistence == .temporary)
        #expect(Self.savable([]).persistence == .persistent)
    }
}

/// The gate against a real store: a refused save, then what a retry or leaving does to the files.
@Suite struct ConversationLeaveStoreTests {
    @Test func aRetryAfterFreeingAPlaceSavesTheChatAndSwitches() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "tnx leave \(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root, limits: HistoryLimits(maxConversations: 1,
                                                                                maxTextBytes: 1024))
        let older = HistoryFixtures.conversation()
        let current = HistoryFixtures.conversation()
        _ = await store.save(older, persistence: .persistent)

        var gate = ConversationLeaveGate<String>()
        guard case .save(let first) = gate.begin("next", persistence: .persistent, hasPrompt: current.hasPrompt) else {
            Issue.record("a chat with a prompt must be saved first")
            return
        }
        let refused = await store.save(current, persistence: .persistent)
        #expect(gate.saveEnded(first, outcome: refused, hasNewTurns: true) == .none)
        let question = try #require(gate.openQuestion)
        #expect(question.reason == .conversationLimit(1))

        try await store.delete(older.id)
        guard case .save(let second) = gate.answer(question, with: .retry) else {
            Issue.record("a retry must save again")
            return
        }
        let kept = await store.save(current, persistence: .persistent)
        #expect(gate.saveEnded(second, outcome: kept, hasNewTurns: false) == .switchTo("next"))
        #expect(await store.load(current.id) == .loaded(current))
    }
}

@Suite struct ConversationLeaveTextTests {
    private static let reasons: [HistoryBlockReason] = [
        .conversationLimit(200), .textLimit(2 * 1024 * 1024), .unreadableFile(.newer(version: 2)),
        .unreadableFile(.damaged), .writeFailed,
    ]

    private static func inEveryLanguage(_ body: () -> String) -> [String] {
        AppLanguage.allCases.map { language in AppLanguage.$override.withValue(language) { body() } }
    }

    private static func distinctCount(_ texts: [String]) -> Int { Set(texts).count }

    @Test func titleAndButtonsAreTheOwnersInSpanish() {
        #expect(ConversationLeaveText.title(isAfterRetry: false) == "¿Salir sin guardar esta conversación?")
        #expect(ConversationLeaveText.retry == "Reintentar")
        #expect(ConversationLeaveText.leaveWithoutSaving == "Salir sin guardar")
        #expect(ConversationLeaveText.stay == "Cancelar")
    }

    /// «要不» also means "how about", which would turn the question into an offer to save.
    @Test func theChineseTitleCannotBeReadAsAnOfferToSave() {
        let title = AppLanguage.$override.withValue(.zhHans) { ConversationLeaveText.title(isAfterRetry: false) }
        #expect(title == "要离开而不保存此对话吗？")
    }

    @Test func everyTextDiffersBetweenLanguagesAndIsOneLine() {
        let sites = [
            Self.inEveryLanguage { ConversationLeaveText.title(isAfterRetry: false) },
            Self.inEveryLanguage { ConversationLeaveText.title(isAfterRetry: true) },
            Self.inEveryLanguage { ConversationLeaveText.retry },
            Self.inEveryLanguage { ConversationLeaveText.leaveWithoutSaving },
        ] + Self.reasons.map { reason in Self.inEveryLanguage { ConversationLeaveText.message(reason) } }
        for texts in sites {
            #expect(Self.distinctCount(texts) == AppLanguage.allCases.count, "\(texts)")
            #expect(texts.allSatisfy { !$0.isEmpty && !$0.contains("\n") }, "\(texts)")
        }
    }

    @Test(arguments: reasons)
    func everyMessageSaysWhatIsLost(reason: HistoryBlockReason) {
        let loss: [AppLanguage: String] = [.es: "pierde", .en: "lost", .ko: "사라집니다", .zhHans: "丢失"]
        for language in AppLanguage.allCases {
            let message = AppLanguage.$override.withValue(language) { ConversationLeaveText.message(reason) }
            #expect(message.contains(loss[language] ?? "missing"), "\(message)")
        }
    }

    /// The composer's notes promise that the chat stays open or is retried later, which is false once it is left.
    @Test(arguments: reasons)
    func messagesDoNotReuseTheComposerPromises(reason: HistoryBlockReason) {
        let message = ConversationLeaveText.message(reason)
        #expect(!message.contains("sigue abierta") && !message.contains("Sigue abierta"))
        #expect(!message.contains("próximo mensaje"))
    }

    @Test func limitsAreNamed() {
        #expect(Self.inEveryLanguage { ConversationLeaveText.message(.conversationLimit(200)) }
            .allSatisfy { $0.contains("200") })
        #expect(Self.inEveryLanguage { ConversationLeaveText.message(.textLimit(2 * 1024 * 1024)) }
            .allSatisfy { $0.contains("2 MB") })
    }
}
