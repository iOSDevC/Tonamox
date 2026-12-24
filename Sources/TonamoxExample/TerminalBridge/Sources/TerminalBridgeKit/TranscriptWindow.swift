import Foundation

/// The messages the chat lays out while an accessibility client is attached, when it cannot use a lazy stack: one to
/// two pages from the end, plus the earlier pages the user asked for. The first one moves only when the user sends a
/// message, so the row being read or used does not go away when a reply arrives.
public struct TranscriptWindow: Hashable, Sendable {
    /// Every token of a reply lays these messages out again.
    static let pageSize = 10
    static let revealedPerTap = 20

    private struct WindowStart: Hashable {
        let index: Int
        let conversation: UUID
    }

    private var held: WindowStart?

    public init() {}

    public func firstShown(of count: Int, in conversation: UUID) -> Int {
        guard let held, held.conversation == conversation, held.index < max(1, count) else {
            return Self.lastPages(of: count)
        }
        return held.index
    }

    /// Also when a saved chat opens on its last message. Hides the earlier pages again, but not `firstInUse`, a message whose command is being confirmed or typed.
    public mutating func messageSent(count: Int, firstInUse: Int?, in conversation: UUID) {
        let start = Self.lastPages(of: count)
        held = WindowStart(index: min(start, firstInUse ?? start), conversation: conversation)
    }

    public mutating func revealEarlier(of count: Int, in conversation: UUID) {
        let start = max(0, firstShown(of: count, in: conversation) - Self.revealedPerTap)
        held = WindowStart(index: start, conversation: conversation)
    }

    /// Where VoiceOver goes after a reveal: a container of several elements cannot take the focus itself, so the
    /// nearest message that is one element, first before `index` and then after it.
    public static func focusTarget(near index: Int, isSingleElement: [Bool]) -> Int? {
        guard isSingleElement.indices.contains(index) else { return nil }
        return isSingleElement[...index].lastIndex(of: true) ?? isSingleElement[index...].firstIndex(of: true)
    }

    private static func lastPages(of count: Int) -> Int {
        max(0, count / pageSize - 1) * pageSize
    }
}

public enum TranscriptWindowText {
    public static let earlierIdentifier = "terminal.transcript.earlier"

    public static var earlier: String {
        AppLanguage.current.pick(es: "Mostrar mensajes anteriores", en: "Show Earlier Messages",
                                 ko: "이전 메시지 보기", zh: "显示更早的消息")
    }
}
