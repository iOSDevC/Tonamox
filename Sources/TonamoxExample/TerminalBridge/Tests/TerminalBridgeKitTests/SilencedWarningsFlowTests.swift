import Foundation
import Testing
@testable import TerminalBridgeKit

/// «No volver a preguntar» in the three ways to send a line, up to the check that receives the ids.
@Suite struct SilencedWarningsFlowTests {
    private static let line = "sudo rm -rf /tmp/x"
    private let firstID = UUID()
    private let secondID = UUID()
    private let warnings = ["sudo", "rmRecursiveForce"]
    private let marked = LineCaution(
        original: "ls", webOrigin: WebTurnMark(results: [.init(number: 1, host: "a.test", url: "https://a.test/")],
                                               question: "q"))
    private let sendsData = LineCaution(original: "brew install wget", webOrigin: nil)

    private var sent: CommandSendState {
        let ack = WriteAck(id: firstID, result: .typed, bytes: 2, textSHA256: "x", warnings: [], verified: true)
        return .sent(writeID: firstID, ack: ack, target: "t")
    }

    private func silencing(_ kinds: RiskyRule...) -> WarningPreferences {
        var preferences = WarningPreferences()
        preferences.silence(kinds)
        return preferences
    }

    private func acknowledged(_ step: CommandWriteStep) throws -> [String] {
        guard case .write(_, let ids) = step else {
            Issue.record("asked: \(step)")
            return []
        }
        return ids
    }

    private func outgoing(_ text: String) throws -> OutgoingLine {
        let candidate = CommandCandidate(text: text, sourceLine: text, lineIndex: 0, isPartOfMultilineCommand: false)
        return try OutgoingLine.make(candidate: candidate, isPossiblyTruncated: false, capture: nil,
                                     webOrigin: nil).get()
    }

    private func helperStep(
        _ local: [String], _ silenced: WarningPreferences, after state: CommandSendState = .idle,
        caution: LineCaution = .none
    ) -> CommandWriteStep {
        CommandWriteFlow.step(for: state, localWarnings: local, caution: caution, silenced: silenced,
                              newID: { secondID })
    }

    private func helperDialog(
        _ local: [String], _ silenced: WarningPreferences, after previous: CommandSendState = .idle,
        caution: LineCaution = .none
    ) throws -> CommandConfirmation {
        let open = CommandWriteFlow.beginConfirmation(previous, writeID: secondID)
        return try #require(CommandWriteFlow.confirmation(for: open, localWarnings: local, caution: caution,
                                                          silenced: silenced))
    }

    private func keyboardStep(
        _ silenced: WarningPreferences, after state: KeyboardSendState = .idle, helper: HelperLineActivity = .none,
        caution: LineCaution = .none, optionNotice: Bool = false
    ) -> CommandWriteStep {
        KeyboardWriteFlow.step(for: state, helper: helper, localWarnings: warnings, caution: caution,
                               needsOptionNotice: optionNotice, silenced: silenced, newID: { secondID })
    }

    private func keyboardDialog(
        _ silenced: WarningPreferences, after previous: KeyboardSendState = .idle, helper: HelperLineActivity = .none,
        caution: LineCaution = .none, optionNotice: Bool = false
    ) throws -> KeyboardConfirmation {
        let open = KeyboardWriteFlow.beginConfirmation(previous, jobID: secondID, layoutID: .macUS)
        return try #require(KeyboardWriteFlow.confirmation(
            for: open, helper: helper, localWarnings: warnings, caution: caution, needsOptionNotice: optionNotice,
            silenced: silenced))
    }

    private func copyStep(
        _ silenced: WarningPreferences, helper: LineChannelActivity = .none, caution: LineCaution = .none
    ) -> CommandWriteStep {
        ClipboardCopyFlow.step(for: .idle, helper: helper, keyboard: .none, localWarnings: warnings, caution: caution,
                               silenced: silenced, newID: { secondID })
    }

    private func copyDialog(
        _ silenced: WarningPreferences, helper: LineChannelActivity = .none, caution: LineCaution = .none
    ) throws -> ClipboardConfirmation {
        let open = ClipboardCopyFlow.beginConfirmation(.idle, copyID: secondID)
        return try #require(ClipboardCopyFlow.confirmation(
            for: open, helper: helper, keyboard: .none, localWarnings: warnings, caution: caution, silenced: silenced))
    }

    // MARK: None, some, all

    @Test func aLineAsksWhileOneOfItsKindsAsks() throws {
        for silenced in [WarningPreferences.nothingSilenced, silencing(.sudo), silencing(.rmRecursiveForce, .dd)] {
            #expect(helperStep(warnings, silenced) == .confirm(writeID: secondID))
            #expect(keyboardStep(silenced) == .confirm(writeID: secondID))
            #expect(copyStep(silenced) == .confirm(writeID: secondID))
        }
        let dialogs: [any WarningConfirmation] = [
            try helperDialog(warnings, silencing(.sudo)), try keyboardDialog(silencing(.sudo)),
            try copyDialog(silencing(.sudo)),
        ]
        for dialog in dialogs {
            #expect(dialog.acknowledged == warnings)
            #expect(dialog.asking == ["rmRecursiveForce"])
            #expect(dialog.kindsToSilence == [.rmRecursiveForce])
            #expect(!dialog.isPlain)
        }
        #expect(try helperDialog(warnings, silencing(.sudo)).mainReason(repeatsWithoutChange: true) == .warnings)
        #expect(try keyboardDialog(silencing(.sudo)).mainReason == .warnings)
        #expect(try copyDialog(silencing(.sudo)).mainReason == .warnings)
    }

    @Test func aSilencedLineIsSentAtOnceWithItsIDs() {
        let silenced = silencing(.sudo, .rmRecursiveForce)
        let write = CommandWriteStep.write(writeID: secondID, acknowledged: warnings)
        #expect(helperStep(warnings, silenced) == write)
        #expect(keyboardStep(silenced) == write)
        #expect(copyStep(silenced) == write)
    }

    // MARK: The checks that receive the ids

    @Test func theTypingPlanTakesTheIDsOfASilencedLine() throws {
        let ids = try acknowledged(keyboardStep(silencing(.sudo, .rmRecursiveForce)))
        func plan(_ ids: [String]) -> Result<KeyboardTypingPlan, KeyboardTypingRefusal> {
            KeyboardTypingPlan.make(text: Self.line, layout: .layout(.macUS), acknowledged: ids, caution: .none,
                                    confirmedCaution: nil)
        }
        #expect(try plan(ids).get().text == Self.line)
        #expect(plan([]) == .failure(.unacknowledgedWarnings([.sudo, .rmRecursiveForce])))
    }

    @Test func theCopyPlanTakesTheIDsOfASilencedLine() throws {
        let ids = try acknowledged(copyStep(silencing(.sudo, .rmRecursiveForce)))
        let line = try outgoing(Self.line)
        #expect(line.localWarnings == warnings)
        func plan(_ ids: [String]) -> Result<ClipboardCopyPlan, ClipboardCopyRefusal> {
            ClipboardCopyPlan.make(line: line, acknowledged: ids, confirmedCaution: nil, helper: .none, keyboard: .none,
                                   now: .distantPast)
        }
        #expect(try plan(ids).get().text == Self.line)
        #expect(plan([]) == .failure(.unacknowledgedWarnings([.sudo, .rmRecursiveForce])))
    }

    @Test func theMacHelperTakesTheIDsOfASilencedLine() async throws {
        let injector = FakeInjector()
        let clock = ManualClock()
        let session = HelperBridgeSession(
            secret: TestSecrets.primary, helperID: UUID(), helperName: "test", injector: injector,
            recentWrites: RecentWriteIDs(), recorder: nil, clock: clock)
        let refused = await session.process(WriteRequest(id: UUID(), text: Self.line))
        guard case .error(let report) = refused else {
            Issue.record("typed without its ids")
            return
        }
        #expect(report.code == .unacknowledgedWarnings)
        clock.advance(by: .seconds(1))
        let ids = try acknowledged(helperStep(warnings, silencing(.sudo, .rmRecursiveForce)))
        let accepted = await session.process(WriteRequest(id: UUID(), text: Self.line, acknowledgedWarnings: ids))
        guard case .ack(let ack) = accepted else {
            Issue.record("refused with its ids")
            return
        }
        #expect(ack.result == .typed)
    }

    // MARK: Ids from the helper

    @Test func aKindOnlyTheHelperKnowsAlwaysAsks() throws {
        let failed = CommandSendState.failed(writeID: firstID, reason: "r", helperWarnings: ["laterKind"])
        var silenced = try #require(WarningPreferences(rawValue: #"["laterKind"]"#))
        silenced.silenceEveryKind()
        #expect(helperStep(["sudo"], silenced, after: failed) == .confirm(writeID: firstID))
        let dialog = try helperDialog(["sudo"], silenced, after: failed)
        #expect(dialog.acknowledged == ["sudo", "laterKind"])
        #expect(dialog.asking == ["laterKind"])
        #expect(dialog.mainReason(repeatsWithoutChange: false) == .warnings)
        #expect(dialog.kindsToSilence.isEmpty)
        #expect(dialog.silencingNote == nil)
        #expect(!dialog.isPlain)
        #expect(dialog.warningLines.first == "• laterKind")
    }

    @Test func aSilencedKindTheHelperAsksForIsAcknowledgedWithoutAsking() {
        let failed = CommandSendState.failed(writeID: firstID, reason: "r", helperWarnings: ["dd", "sudo"])
        #expect(helperStep(["sudo"], silencing(.sudo, .dd), after: failed)
            == .write(writeID: firstID, acknowledged: ["sudo", "dd"]))
        #expect(helperStep(["sudo"], silencing(.sudo), after: failed) == .confirm(writeID: firstID))
    }

    // MARK: Another cause

    @Test func aCautionStillAsksWithEveryKindSilenced() throws {
        var silenced = WarningPreferences()
        silenced.silenceEveryKind()
        let asked = try helperDialog(warnings, .nothingSilenced)
        for caution in [marked, sendsData] {
            #expect(helperStep(warnings, silenced, caution: caution) == .confirm(writeID: secondID))
            #expect(keyboardStep(silenced, caution: caution) == .confirm(writeID: secondID))
            #expect(copyStep(silenced, caution: caution) == .confirm(writeID: secondID))
            let helper = try helperDialog(warnings, silenced, caution: caution)
            let keyboard = try keyboardDialog(silenced, caution: caution)
            let copy = try copyDialog(silenced, caution: caution)
            #expect(helper.mainReason(repeatsWithoutChange: true) == .caution)
            #expect(keyboard.mainReason == .caution)
            #expect(copy.mainReason == .caution)
            #expect(!keyboard.causes.contains(.warnings) && !copy.causes.contains(.warnings))
            for dialog in [helper, keyboard, copy] as [any WarningConfirmation] {
                #expect(dialog.acknowledged == warnings)
                #expect(dialog.caution == caution)
                #expect(dialog.kindsToSilence.isEmpty)
                #expect(!dialog.isPlain)
                #expect(dialog.warningLines == ["Avisos que no preguntan:"] + asked.warningLines)
            }
        }
    }

    @Test func writingAgainAsksAsAPlainQuestion() throws {
        let silenced = silencing(.sudo, .rmRecursiveForce)
        #expect(helperStep(warnings, silenced, after: sent) == .confirm(writeID: secondID))
        let dialog = try helperDialog(warnings, silenced, after: sent)
        #expect(dialog.mainReason(repeatsWithoutChange: true) == .rewrite)
        #expect(dialog.isPlain)
        #expect(dialog.acknowledged == warnings)
        #expect(dialog.warningLines.count == 3)
        let asking = try helperDialog(warnings, .nothingSilenced, after: sent)
        #expect(!asking.isPlain)
        #expect(asking.mainReason(repeatsWithoutChange: true) == .rewrite)
        #expect(asking.mainReason(repeatsWithoutChange: false) == .rewrite)
    }

    @Test func aDialogWhoseKindsAreSilencedElsewhereStaysAboutWarnings() throws {
        let silenced = silencing(.sudo, .rmRecursiveForce)
        #expect(try helperDialog(warnings, silenced).mainReason(repeatsWithoutChange: false) == .warnings)
        let keyboard = try keyboardDialog(silenced)
        #expect(keyboard.causes.isEmpty)
        #expect(keyboard.mainReason == .warnings)
        #expect(try copyDialog(silenced).mainReason == .copy)
    }

    // MARK: Chips

    @Test func theChipsNameTheKindsOnlyTheHelperFound() {
        let failed = CommandSendState.failed(writeID: firstID, reason: "r", helperWarnings: ["dd", "sudo"])
        let asked = CommandWriteFlow.beginConfirmation(failed, writeID: firstID)
        let ack = WriteAck(id: firstID, result: .typed, bytes: 2, textSHA256: "x", warnings: ["dd"], verified: true)
        let typed = CommandSendState.sent(writeID: firstID, ack: ack, target: "t")
        #expect(CommandWriteFlow.visibleWarnings(for: failed, local: ["sudo"]) == ["sudo", "dd"])
        #expect(CommandWriteFlow.visibleWarnings(for: asked, local: ["sudo"]) == ["sudo", "dd"])
        #expect(CommandWriteFlow.visibleWarnings(for: typed, local: []) == ["dd"])
        #expect(CommandWriteFlow.visibleWarnings(for: .idle, local: ["sudo"]) == ["sudo"])
    }

    @Test func noChangeAsksWithItsOwnTitleAndKeepsTheIDs() throws {
        let silenced = silencing(.sudo, .rmRecursiveForce)
        let step = CommandBatchGate.step(helperStep(warnings, silenced), afterNoChange: true)
        #expect(step == .confirm(writeID: secondID))
        let dialog = try helperDialog(warnings, silenced)
        #expect(CommandBatchGate.isOnlyReason(dialog))
        #expect(dialog.mainReason(repeatsWithoutChange: true) == .noChange)
        #expect(dialog.acknowledged == warnings)
        #expect(!CommandBatchGate.isOnlyReason(try helperDialog(warnings, silencing(.sudo))))
    }

    @Test func theKeyboardKeepsItsOtherQuestions() throws {
        let silenced = silencing(.sudo, .rmRecursiveForce)
        let typed = KeyboardSendState.typed(jobID: firstID, layoutID: .macUS, keystrokes: 4, unverified: "")
        let partial = KeyboardSendState.failed(jobID: firstID, reason: "r", sentReports: 7)
        #expect(keyboardStep(silenced, after: typed) == .confirm(writeID: secondID))
        #expect(try keyboardDialog(silenced, after: typed).mainReason == .retype)
        #expect(try keyboardDialog(silenced, after: partial).mainReason == .afterPartialTyping)
        #expect(try keyboardDialog(silenced, helper: .typed).mainReason == .retype)
        #expect(try keyboardDialog(silenced, helper: .mayHaveTyped).mainReason == .retype)
        #expect(keyboardStep(silenced, optionNotice: true) == .confirm(writeID: secondID))
        let option = try keyboardDialog(silenced, optionNotice: true)
        #expect(option.mainReason == .optionChords)
        #expect(option.isPlain)
        #expect(option.acknowledged == warnings)
    }

    @Test func aCopyOfALineTypedBeforeStillAsks() throws {
        let silenced = silencing(.sudo, .rmRecursiveForce)
        #expect(copyStep(silenced, helper: .typed) == .confirm(writeID: secondID))
        let dialog = try copyDialog(silenced, helper: .typed)
        #expect(dialog.causes == [.helperTyped])
        #expect(dialog.mainReason == .copy)
        #expect(dialog.isPlain)
    }

    // MARK: The «no volver a preguntar» button

    @Test func theDialogListsWhatAsksAndThenWhatDoesNot() throws {
        let lines = try helperDialog(warnings, silencing(.sudo)).warningLines
        #expect(lines == [
            "• rm -r/-f: Borra de forma recursiva o sin pedir confirmación.", "Avisos que no preguntan:",
            "• sudo: Se ejecuta como administrador.",
        ])
        let note = try #require(try helperDialog(warnings, silencing(.sudo)).silencingNote)
        #expect(note.contains("rm -r/-f") && !note.contains("sudo"))
        #expect(try helperDialog(["sudo"], .nothingSilenced).warningLines == ["• sudo: Se ejecuta como administrador."])
    }

    @Test func aRefusedSendKeepsTheChoiceAndTheRetryGoesStraight() throws {
        var preferences = WarningPreferences.nothingSilenced
        let dialog = try helperDialog(warnings, preferences)
        preferences.silence(dialog.kindsToSilence)
        let refusedByHelper = CommandSendState.failed(writeID: secondID, reason: "r", helperWarnings: [])
        #expect(helperStep(warnings, preferences, after: refusedByHelper)
            == .write(writeID: secondID, acknowledged: warnings))
        let refusedByKeyboard = KeyboardSendState.failed(jobID: firstID, reason: "r", sentReports: 0)
        #expect(keyboardStep(preferences, after: refusedByKeyboard)
            == .write(writeID: secondID, acknowledged: warnings))
        #expect(preferences.silencedKinds == [.sudo, .rmRecursiveForce])
    }

    @Test func theButtonSilencesOnlyTheKindsThatAskedAndThisAppKnows() throws {
        let failed = CommandSendState.failed(writeID: firstID, reason: "r", helperWarnings: ["laterKind", "dd"])
        let dialog = try helperDialog(warnings, silencing(.sudo), after: failed)
        #expect(dialog.asking == ["rmRecursiveForce", "laterKind", "dd"])
        #expect(dialog.kindsToSilence == [.rmRecursiveForce, .dd])
    }
}
