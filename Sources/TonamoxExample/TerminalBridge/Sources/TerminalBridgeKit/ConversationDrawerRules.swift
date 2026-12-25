import Foundation

/// What a history row in the drawer may do right now.
public struct DrawerRowActions: Hashable, Sendable {
    public let isCurrent: Bool
    public let canOpen: Bool
    public let canDelete: Bool

    /// Spoken for a row that cannot open now; it stays an enabled button so its delete swipe keeps working.
    public var accessibilityHint: String? {
        canOpen || isCurrent ? nil : TerminalHistoryText.switchBlocked
    }
}

/// Size, gestures, row actions and the privacy cover of the conversation drawer, kept out of SwiftUI so they can be
/// tested. Points are plain `Double`s; the app converts.
public enum ConversationDrawerRules {
    public static let maxWidth = 320.0
    public static let widthFraction = 0.85
    /// Width of the leading strip where a swipe may open the drawer.
    public static let edgeZone = 20.0
    /// Horizontal travel that opens or closes the drawer.
    public static let swipeDistance = 60.0

    /// Sized from the container, never the screen, so Split View and iPhone Duo get a fitting panel.
    public static func width(containerWidth: Double) -> Double {
        max(0, min(maxWidth, containerWidth * widthFraction))
    }

    /// Only at the stack root: with a page pushed the leading edge is the system's back swipe.
    public static func edgeSwipeOpens(startX: Double, translationX: Double, translationY: Double,
                                      isAtRoot: Bool, isOpen: Bool) -> Bool {
        guard isAtRoot, !isOpen, startX <= edgeZone else { return false }
        return translationX >= swipeDistance && abs(translationX) > abs(translationY)
    }

    public static func swipeCloses(translationX: Double, translationY: Double) -> Bool {
        translationX <= -swipeDistance && abs(translationX) > abs(translationY)
    }

    /// The open conversation cannot be reopened, and leaving it waits for the reply and the battery; another row
    /// can be deleted at any time.
    public static func rowActions(rowID: UUID, currentID: UUID, canSwitch: Bool) -> DrawerRowActions {
        let isCurrent = rowID == currentID
        return DrawerRowActions(isCurrent: isCurrent, canOpen: !isCurrent && canSwitch,
                                canDelete: canSwitch || !isCurrent)
    }

    /// An open temporary chat is not in the history and stays open, so it does not wait for the reply.
    public static func canDeleteAll(listing: HistoryListing?, isTemporary: Bool, canSwitch: Bool) -> Bool {
        guard let listing, !(listing.rows.isEmpty && listing.unreadable.isEmpty) else { return false }
        return canSwitch || isTemporary
    }

    /// Whether «Historial: borrar todo» also ends an open chat that has no saved copy, which its count leaves out.
    public static func deletingAllLosesOpenChat(listing: HistoryListing?, openID: UUID, persistence: ChatPersistence,
                                                hasPrompt: Bool) -> Bool {
        persistence.allowsSaving && hasPrompt && listing?.rows.contains { $0.id == openID } != true
    }

    /// The app-switcher snapshot is taken while the scene is not active, so a temporary chat is covered then.
    public static func showsPrivacyCover(isTemporary: Bool, isSceneActive: Bool) -> Bool {
        isTemporary && !isSceneActive
    }
}
