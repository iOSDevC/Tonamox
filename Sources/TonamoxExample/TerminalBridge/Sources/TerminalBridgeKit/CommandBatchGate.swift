import Foundation

/// Marks and asks, on top of the write flows: which lines of a reply should wait for an earlier line's output, and
/// when sending a line again is unlikely to help. It never makes a line sendable that the flows block.
public enum CommandBatchGate {
    /// Output the user pasted for a command, as sanitised text.
    public struct PasteRecord: Hashable, Sendable {
        /// Nil when the user did not say which command printed it.
        public let command: String?
        public let output: String

        public init(command: String?, output: String) {
            self.command = command
            self.output = output
        }
    }

    public static var orderNote: String {
        AppLanguage.current.pick(es: "Envía antes la anterior y pega su salida.",
                                 en: "Send the previous one first and paste its output.",
                                 ko: "이전 명령어를 먼저 보내고 출력을 붙여넣으십시오.",
                                 zh: "请先发送上一条命令并粘贴其输出。")
    }

    /// For a line after one that has no send button.
    public static var manualOrderNote: String {
        AppLanguage.current.pick(es: "Ejecuta antes la anterior a mano y pega su salida.",
                                 en: "Run the previous one by hand first and paste its output.",
                                 ko: "이전 명령어를 먼저 직접 실행하고 출력을 붙여넣으십시오.",
                                 zh: "请先手动运行上一条命令并粘贴其输出。")
    }

    public static var noChangeTitle: String {
        AppLanguage.current.pick(es: "¿Enviar otra vez la misma orden?", en: "Send the Same Command Again?",
                                 ko: "같은 명령어를 다시 보내겠습니까?", zh: "要再次发送同一条命令吗？")
    }

    public static var noChangeMessage: String {
        AppLanguage.current.pick(
            es: "Las dos últimas salidas que pegaste de esta orden son iguales: repetirla puede no cambiar nada.",
            en: "The last two outputs you pasted for this command are the same: repeating it may change nothing.",
            ko: "이 명령어에 대해 마지막으로 붙여넣은 두 출력이 같습니다. 다시 실행해도 달라지지 않을 수 있습니다.",
            zh: "此命令最近两次粘贴的输出相同：重复执行可能不会有任何变化。")
    }

    /// Commands that only change shell state or create a folder.
    static let writeOnlyCommands: Set<String> = ["cd", "export", "mkdir"]

    /// False only when every simple command of the line is a bare ``writeOnlyCommands`` one; a wrapper such as
    /// `sudo`, a substitution or anything the parser cannot name counts as output to be seen.
    public static func needsOutputSeen(_ command: String) -> Bool {
        let commands = ShellCommandParser.commands(in: ShellLexer.tokenize(command))
        return commands.isEmpty || !commands.allSatisfy(isWriteOnly)
    }

    /// The lines after the first one whose output must be seen, for a whole reply in order. A line that cannot be
    /// typed still counts as an earlier line but is not marked itself: it has no button to hold back.
    public static func linesToHold(_ candidates: [CommandCandidate]) -> Set<UUID> {
        guard let first = candidates.firstIndex(where: { needsOutputSeen($0.text) }) else { return [] }
        return Set(candidates[(first + 1)...].filter(\.isTypeable).map(\.id))
    }

    /// The note for a line of a reply that ``linesToHold(_:)`` marks, by whether the nearest earlier line whose output
    /// must be seen can be sent from the app; nil for the other lines.
    public static func note(for id: UUID, in candidates: [CommandCandidate]) -> String? {
        guard linesToHold(candidates).contains(id),
              let awaited = candidates.prefix(while: { $0.id != id }).last(where: { needsOutputSeen($0.text) }) else {
            return nil
        }
        return awaited.isTypeable ? orderNote : manualOrderNote
    }

    /// True when the last two outputs pasted for this same command are equal. `pastes` is oldest first.
    public static func lastAttemptChangedNothing(_ command: String, pastes: [PasteRecord]) -> Bool {
        let wanted = trimmed(command)
        let outputs = pastes.filter { $0.command.map(trimmed) == wanted }.suffix(2).map(\.output)
        return outputs.count == 2 && outputs[0] == outputs[1]
    }

    /// Turns a direct write into a question after an attempt that changed nothing; every other step is kept.
    public static func step(_ step: CommandWriteStep, afterNoChange: Bool) -> CommandWriteStep {
        guard afterNoChange, case .write(let writeID, _) = step else { return step }
        return .confirm(writeID: writeID)
    }

    /// The dialog has nothing else to ask: no warning that asks, no caution and no earlier send of the line.
    public static func isOnlyReason(_ pending: CommandConfirmation) -> Bool {
        !pending.isRewrite && pending.asking.isEmpty && !pending.caution.requiresConfirmation
    }

    private static func isWriteOnly(_ command: ShellCommand) -> Bool {
        let resolved = ShellCommandParser.resolve(command.words[...])
        guard resolved.names.count == 1, let name = resolved.names.first, writeOnlyCommands.contains(name) else {
            return false
        }
        // `export` and `export -p` print the environment.
        return name != "export" || !RiskyCommandRules.operands(Array(resolved.arguments)).isEmpty
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
