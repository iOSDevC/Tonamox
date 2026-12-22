import Foundation

/// The per-conversation state of the chat whose types live in this package. The app replaces it whole when the
/// conversation changes, so nothing a line or ticket keyed carries over to the next one. Test Mode progress is
/// model-scoped and app-wide, so it is not here.
public struct ChatSessionStores: Equatable, Sendable {
    public var commandStates: [UUID: CommandSendState] = [:]
    public var keyboardStates: [UUID: KeyboardSendState] = [:]
    public var clipboardStates: [UUID: ClipboardCopyState] = [:]
    public var captures: [UUID: CaptureLines] = [:]
    public var captureRefusals: [UUID: String] = [:]
    public var capturedHistory: [CaptureLines] = []
    public var pendingPaste: PastedOutput?
    public var pendingPasteNonce: String?
    public var networkLines: [UUID: NetworkOutputLine] = [:]
    public var networkRefusals: [UUID: String] = [:]
    public var networkPhases: [UUID: NetworkTicketPhase] = [:]
    public var networkPending: Set<UUID> = []
    public var refusedTickets: Set<UUID> = []
    public var helperRefusedLocally: Set<UUID> = []

    public init() {}

    public var isEmpty: Bool { self == ChatSessionStores() }

    /// Tickets to cancel when the conversation is left, so a late arrival is never pasted into another one.
    public var ticketIDs: Set<UUID> {
        Set(networkLines.values.map(\.ticketID))
    }

    public mutating func reset() {
        self = ChatSessionStores()
    }
}
