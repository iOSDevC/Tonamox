import Foundation

/// Whether a chat session is written to the device, and what it may do because of that.
public enum ChatPersistence: Hashable, Sendable {
    case persistent
    /// Never written: no file, no index row, no image temp file, no export.
    case temporary
    /// Only Test Mode turns: graded practice, never history.
    case testMode

    /// A temporary chat stays temporary whatever its turns are.
    public init(isTemporary: Bool, hasOnlyTestTurns: Bool) {
        if isTemporary {
            self = .temporary
        } else {
            self = hasOnlyTestTurns ? .testMode : .persistent
        }
    }

    public var allowsSaving: Bool { self == .persistent }
    /// A temporary chat takes no image yet; the engines keep it in memory.
    public var allowsImageAttach: Bool { self != .temporary }
    /// An export is a file under the temporary directory.
    public var allowsExport: Bool { self != .temporary }
}

/// What the history takes of a chat: everything except its Test Mode turns, so one test question neither stops the
/// other turns from being saved nor lets them be left without asking.
public struct SavableTranscript<Entry> {
    public let entries: [Entry]
    /// Whether anything but Test Mode questions was asked.
    public let hasPrompt: Bool
    public let persistence: ChatPersistence

    /// A test turn is its question and all that follows up to the next prompt: the reply, notices and generated lines.
    public init(_ transcript: [Entry], isTemporary: Bool, isPrompt: (Entry) -> Bool, isTestQuestion: (Entry) -> Bool) {
        var isInTestTurn = false
        entries = transcript.filter { entry in
            if isPrompt(entry) { isInTestTurn = isTestQuestion(entry) }
            return !isInTestTurn
        }
        hasPrompt = entries.contains(where: isPrompt)
        persistence = ChatPersistence(isTemporary: isTemporary,
                                      hasOnlyTestTurns: !hasPrompt && transcript.contains(where: isTestQuestion))
    }
}
