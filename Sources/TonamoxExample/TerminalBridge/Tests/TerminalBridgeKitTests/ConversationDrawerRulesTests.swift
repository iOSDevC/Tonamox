import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ConversationDrawerRulesTests {
    @Test func widthIsEightyFivePercentCappedAt320() {
        #expect(ConversationDrawerRules.width(containerWidth: 402) == 320)
        #expect(ConversationDrawerRules.width(containerWidth: 1024) == 320)
        #expect(abs(ConversationDrawerRules.width(containerWidth: 320) - 272) < 0.001)
        #expect(ConversationDrawerRules.width(containerWidth: 0) == 0)
    }

    @Test func edgeSwipeOpensOnlyFromTheLeadingStripAtTheRoot() {
        let opens = { (startX: Double, dx: Double, dy: Double, root: Bool, open: Bool) in
            ConversationDrawerRules.edgeSwipeOpens(startX: startX, translationX: dx, translationY: dy,
                                                   isAtRoot: root, isOpen: open)
        }
        #expect(opens(8, 80, 5, true, false))
        #expect(opens(20, 60, 0, true, false))
        #expect(!opens(21, 80, 5, true, false))
        #expect(!opens(8, 80, 5, false, false))
        #expect(!opens(8, 80, 5, true, true))
        #expect(!opens(8, 59, 0, true, false))
        // A mostly vertical drag is a scroll.
        #expect(!opens(8, 80, 120, true, false))
    }

    @Test func swipeClosesOnlyLeftwardAndMostlyHorizontal() {
        #expect(ConversationDrawerRules.swipeCloses(translationX: -80, translationY: 10))
        #expect(!ConversationDrawerRules.swipeCloses(translationX: -40, translationY: 0))
        #expect(!ConversationDrawerRules.swipeCloses(translationX: 80, translationY: 0))
        #expect(!ConversationDrawerRules.swipeCloses(translationX: -80, translationY: 200))
    }

    @Test func openRowCannotBeReopenedAndWaitsForTheReplyToBeDeleted() {
        let current = UUID()
        let other = UUID()
        let idle = ConversationDrawerRules.rowActions(rowID: current, currentID: current, canSwitch: true)
        #expect(idle == DrawerRowActions(isCurrent: true, canOpen: false, canDelete: true))
        let busyCurrent = ConversationDrawerRules.rowActions(rowID: current, currentID: current, canSwitch: false)
        #expect(busyCurrent == DrawerRowActions(isCurrent: true, canOpen: false, canDelete: false))
        let busyOther = ConversationDrawerRules.rowActions(rowID: other, currentID: current, canSwitch: false)
        #expect(busyOther == DrawerRowActions(isCurrent: false, canOpen: false, canDelete: true))
        let idleOther = ConversationDrawerRules.rowActions(rowID: other, currentID: current, canSwitch: true)
        #expect(idleOther == DrawerRowActions(isCurrent: false, canOpen: true, canDelete: true))
    }

    @Test func blockedRowExplainsWhyItDoesNotOpen() {
        let current = UUID()
        let other = UUID()
        let hint = { (row: UUID, canSwitch: Bool) in
            ConversationDrawerRules.rowActions(rowID: row, currentID: current, canSwitch: canSwitch).accessibilityHint
        }
        #expect(hint(other, false) == TerminalHistoryText.switchBlocked)
        #expect(hint(other, true) == nil)
        #expect(hint(current, true) == nil)
        #expect(hint(current, false) == nil)
    }

    @Test func deleteAllNeedsSomethingToDeleteAndWaitsUnlessTemporary() {
        let row = HistoryRow(id: UUID(), title: "a", modelName: nil, updatedAt: .now)
        let rows = HistoryListing(rows: [row], unreadable: [])
        let onlyUnreadable = HistoryListing(rows: [], unreadable: [HistoryUnreadableFile(id: UUID(), reason: .damaged)])
        let empty = HistoryListing(rows: [], unreadable: [])
        #expect(ConversationDrawerRules.canDeleteAll(listing: rows, isTemporary: false, canSwitch: true))
        #expect(ConversationDrawerRules.canDeleteAll(listing: onlyUnreadable, isTemporary: false, canSwitch: true))
        #expect(!ConversationDrawerRules.canDeleteAll(listing: empty, isTemporary: false, canSwitch: true))
        #expect(!ConversationDrawerRules.canDeleteAll(listing: nil, isTemporary: false, canSwitch: true))
        #expect(!ConversationDrawerRules.canDeleteAll(listing: rows, isTemporary: false, canSwitch: false))
        #expect(ConversationDrawerRules.canDeleteAll(listing: rows, isTemporary: true, canSwitch: false))
    }

    @Test func privacyCoverOnlyForATemporaryChatOutsideTheActiveScene() {
        #expect(ConversationDrawerRules.showsPrivacyCover(isTemporary: true, isSceneActive: false))
        #expect(!ConversationDrawerRules.showsPrivacyCover(isTemporary: true, isSceneActive: true))
        #expect(!ConversationDrawerRules.showsPrivacyCover(isTemporary: false, isSceneActive: false))
    }

    @Test func coverAndCurrentRowCopyIsSpanish() {
        #expect(TerminalHistoryText.privacyCoverMessage.contains("temporal"))
        #expect(!TerminalHistoryText.privacyCoverMessage.contains("\n"))
        #expect(TerminalHistoryText.currentConversation == "Abierta")
    }
}
