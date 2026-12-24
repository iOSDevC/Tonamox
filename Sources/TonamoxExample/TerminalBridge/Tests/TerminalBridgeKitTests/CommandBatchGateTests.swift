import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CommandBatchGateOrderTests {
    private func held(_ lines: String...) -> [String] {
        let candidates = CodeBlockParser.candidates(fromShellLines: lines)
        let ids = CommandBatchGate.linesToHold(candidates)
        return candidates.filter { ids.contains($0.id) }.map(\.text)
    }

    @Test func aLineAfterACommandWithOutputIsHeld() {
        #expect(held("ls", "rm -rf x") == ["rm -rf x"])
    }

    @Test func aLineAfterAWriteOnlyCommandIsNotHeld() {
        #expect(held("cd d", "ls") == [])
        #expect(held("mkdir -p a/b", "export A=1", "cd a", "ls") == [])
    }

    @Test func everyLineAfterTheFirstOutputIsHeld() {
        #expect(held("cd d", "ls", "cd e", "pwd") == ["cd e", "pwd"])
    }

    @Test func aSingleOrEmptyReplyHoldsNothing() {
        #expect(held("ls") == [])
        #expect(held() == [])
    }

    @Test(arguments: ["cd d", "cd \"my folder\"", "/bin/mkdir a", "mkdir a && cd a", "export A=1; export B=2"])
    func writeOnlyLines(_ line: String) {
        #expect(!CommandBatchGate.needsOutputSeen(line))
    }

    @Test(arguments: ["ls", "cd d && ls", "sudo mkdir x", "export A=$(whoami)", "cd `pwd`", "cd d | cat", "export",
                      "export -p", "A=1", "> file", "", "mkdirs x"])
    func linesWhoseOutputMustBeSeen(_ line: String) {
        #expect(CommandBatchGate.needsOutputSeen(line))
    }

    @Test func aMultilineCommandHoldsLaterLinesButIsNotMarked() {
        let loop = CodeBlockParser.candidates(fromShellLines: ["for i in 1 2; do", "echo $i", "done"])
        let next = CodeBlockParser.candidates(fromShellLines: ["rm x"])
        #expect(loop.allSatisfy { !$0.isTypeable })
        #expect(CommandBatchGate.linesToHold(loop + next) == Set(next.map(\.id)))
    }

    @Test func theNoteDependsOnWhetherTheAwaitedLineHasAButton() {
        let loop = CodeBlockParser.candidates(fromShellLines: ["for i in 1 2; do", "echo $i", "done"])
        let next = CodeBlockParser.candidates(fromShellLines: ["cd d", "ls", "rm x"])
        let reply = loop + next
        AppLanguage.$override.withValue(.es) {
            #expect(reply.map { CommandBatchGate.note(for: $0.id, in: reply) } == [
                nil, nil, nil, CommandBatchGate.manualOrderNote, CommandBatchGate.manualOrderNote,
                CommandBatchGate.orderNote,
            ])
            #expect(next.map { CommandBatchGate.note(for: $0.id, in: next) } == [nil, nil, CommandBatchGate.orderNote])
        }
    }

    @Test func manualNoteReadsInBothLanguages() {
        #expect(AppLanguage.$override.withValue(.es) { CommandBatchGate.manualOrderNote }
            == "Ejecuta antes la anterior a mano y pega su salida.")
        #expect(AppLanguage.$override.withValue(.en) { CommandBatchGate.manualOrderNote }
            == "Run the previous one by hand first and paste its output.")
    }

    @Test func noteReadsInBothLanguages() {
        #expect(AppLanguage.$override.withValue(.es) { CommandBatchGate.orderNote }
            == "Envía antes la anterior y pega su salida.")
        #expect(AppLanguage.$override.withValue(.en) { CommandBatchGate.orderNote }
            == "Send the previous one first and paste its output.")
    }
}

@Suite struct CommandBatchGateNoChangeTests {
    private typealias Paste = CommandBatchGate.PasteRecord
    private let writeID = UUID()

    @Test func equalOutputsOfTheSameCommandAsk() {
        let pastes = [Paste(command: "make", output: "error 1"), Paste(command: "ls", output: "a"),
                      Paste(command: " make\n", output: "error 1")]
        let unchanged = CommandBatchGate.lastAttemptChangedNothing("make", pastes: pastes)
        #expect(unchanged)
        #expect(CommandBatchGate.step(.write(writeID: writeID, acknowledged: []), afterNoChange: unchanged)
            == .confirm(writeID: writeID))
    }

    @Test func onlyTheLastTwoOutputsCount() {
        let changed = ["x", "x", "y"].map { Paste(command: "make", output: $0) }
        #expect(!CommandBatchGate.lastAttemptChangedNothing("make", pastes: changed))
        let settled = ["y", "x", "x"].map { Paste(command: "make", output: $0) }
        #expect(CommandBatchGate.lastAttemptChangedNothing("make", pastes: settled))
    }

    @Test func oneAttemptAnotherCommandOrNoCommandDoNotAsk() {
        #expect(!CommandBatchGate.lastAttemptChangedNothing("make", pastes: [Paste(command: "make", output: "x")]))
        #expect(!CommandBatchGate.lastAttemptChangedNothing(
            "make", pastes: [Paste(command: "make", output: "x"), Paste(command: "make -j4", output: "x")]))
        #expect(!CommandBatchGate.lastAttemptChangedNothing(
            "make", pastes: [Paste(command: nil, output: "x"), Paste(command: nil, output: "x")]))
    }

    @Test func theNoChangeTextIsOnlyForADialogWithNothingElseToAsk() {
        func pending(isRewrite: Bool = false, acknowledged: [String] = [], line: String = "ls") -> CommandConfirmation {
            CommandConfirmation(writeID: UUID(), isRewrite: isRewrite, acknowledged: acknowledged,
                                caution: LineCaution(original: line, webOrigin: nil))
        }
        #expect(CommandBatchGate.isOnlyReason(pending()))
        #expect(!CommandBatchGate.isOnlyReason(pending(isRewrite: true)))
        #expect(!CommandBatchGate.isOnlyReason(pending(acknowledged: ["sudo"])))
        #expect(!CommandBatchGate.isOnlyReason(pending(line: "brew install wget")))
    }

    @Test func theGateOnlyTurnsAWriteIntoAQuestion() {
        let write = CommandWriteStep.write(writeID: writeID, acknowledged: [])
        #expect(CommandBatchGate.step(write, afterNoChange: false) == write)
        for afterNoChange in [true, false] {
            #expect(CommandBatchGate.step(.nothing, afterNoChange: afterNoChange) == .nothing)
            #expect(CommandBatchGate.step(.confirm(writeID: writeID), afterNoChange: afterNoChange)
                == .confirm(writeID: writeID))
        }
    }

    @Test func dialogReadsInBothLanguages() {
        AppLanguage.$override.withValue(.es) {
            #expect(CommandBatchGate.noChangeTitle == "¿Enviar otra vez la misma orden?")
            #expect(CommandBatchGate.noChangeMessage
                == "Las dos últimas salidas que pegaste de esta orden son iguales: repetirla puede no cambiar nada.")
        }
        AppLanguage.$override.withValue(.en) {
            #expect(CommandBatchGate.noChangeTitle == "Send the Same Command Again?")
            #expect(CommandBatchGate.noChangeMessage
                == "The last two outputs you pasted for this command are the same: repeating it may change nothing.")
        }
    }
}

/// No flow may write a warned line straight away, from any state.
@Suite struct WarnedLineLockTests {
    private let writeID = UUID()

    private func isDirectWrite(_ step: CommandWriteStep) -> Bool {
        if case .write = step { return true }
        return false
    }

    @Test(arguments: RiskyRule.allCases)
    func helperFlowAsks(_ rule: RiskyRule) {
        let ack = WriteAck(id: writeID, result: .typed, bytes: 2, textSHA256: "x", warnings: [], verified: true)
        let failed = CommandSendState.failed(writeID: writeID, reason: "r", helperWarnings: [])
        let states: [CommandSendState] = [
            .idle, failed, .sent(writeID: writeID, ack: ack, target: "t"), .sending(writeID: writeID),
            .confirming(writeID: writeID, returningTo: .idle),
        ]
        for state in states {
            #expect(!isDirectWrite(CommandWriteFlow.step(for: state, localWarnings: [rule.id], caution: .none,
                                                         newID: { writeID })))
        }
        let askedByHelper = CommandSendState.failed(writeID: writeID, reason: "r", helperWarnings: [rule.id])
        #expect(CommandWriteFlow.step(for: askedByHelper, localWarnings: [], caution: .none, newID: { writeID })
            == .confirm(writeID: writeID))
    }

    @Test(arguments: RiskyRule.allCases)
    func keyboardFlowAsks(_ rule: RiskyRule) {
        let states: [KeyboardSendState] = [
            .idle, .typing(jobID: writeID, sentReports: 1, totalReports: 2),
            .typed(jobID: writeID, layoutID: .macUS, keystrokes: 2, unverified: ""),
            .failed(jobID: writeID, reason: "r", sentReports: 0), .failed(jobID: writeID, reason: "r", sentReports: 3),
            .confirming(jobID: writeID, layoutID: .macUS, returningTo: .idle),
        ]
        for state in states {
            for helper in [HelperLineActivity.none, .inProgress, .typed, .mayHaveTyped] {
                #expect(!isDirectWrite(KeyboardWriteFlow.step(
                    for: state, helper: helper, localWarnings: [rule.id], caution: .none, needsOptionNotice: false,
                    newID: { writeID })))
            }
        }
    }

    @Test(arguments: RiskyRule.allCases)
    func clipboardFlowAsks(_ rule: RiskyRule) {
        let states: [ClipboardCopyState] = [
            .idle, .copied(copyID: writeID, text: "x", expiresAt: .distantFuture),
            .failed(copyID: writeID, reason: "r"), .confirming(copyID: writeID, returningTo: .idle),
        ]
        for state in states {
            #expect(!isDirectWrite(ClipboardCopyFlow.step(
                for: state, helper: .none, keyboard: .none, localWarnings: [rule.id], caution: .none,
                newID: { writeID })))
        }
    }
}
