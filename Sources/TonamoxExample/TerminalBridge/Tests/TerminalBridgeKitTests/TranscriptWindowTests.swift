import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct TranscriptWindowTests {
    private let chat = UUID()

    @Test func aShortChatIsShownWhole() {
        let window = TranscriptWindow()
        #expect(window.firstShown(of: 0, in: chat) == 0)
        #expect(window.firstShown(of: 19, in: chat) == 0)
    }

    /// The window as it is when the chat has `count` messages and the user sends one.
    private func window(sentAt count: Int, firstInUse: Int? = nil) -> TranscriptWindow {
        var window = TranscriptWindow()
        window.messageSent(count: count, firstInUse: firstInUse, in: chat)
        return window
    }

    @Test func aLongChatOpensOnItsLastOneOrTwoPages() {
        for count in 20...200 {
            let opened = TranscriptWindow()
            #expect((10..<20).contains(count - opened.firstShown(of: count, in: chat)))
            #expect(window(sentAt: count).firstShown(of: count, in: chat) == opened.firstShown(of: count, in: chat))
        }
    }

    @Test func theFirstMessageStaysWhileRepliesArrive() {
        let window = window(sentAt: 19)
        for count in 19...45 { #expect(window.firstShown(of: count, in: chat) == 0) }
    }

    @Test func theNextMessageMovesTheStart() {
        var window = window(sentAt: 19)
        window.messageSent(count: 22, firstInUse: nil, in: chat)
        #expect(window.firstShown(of: 22, in: chat) == 10)
    }

    @Test func aMessageInUseIsNeverRemoved() {
        #expect(window(sentAt: 40, firstInUse: 5).firstShown(of: 41, in: chat) == 5)
        #expect(window(sentAt: 40, firstInUse: 35).firstShown(of: 41, in: chat) == 30)
        var later = window(sentAt: 40, firstInUse: 5)
        later.messageSent(count: 42, firstInUse: nil, in: chat)
        #expect(later.firstShown(of: 43, in: chat) == 30)
    }

    @Test func revealingGoesBackTwentyMessagesAtATimeToTheStart() {
        var window = window(sentAt: 60)
        window.revealEarlier(of: 60, in: chat)
        #expect(window.firstShown(of: 60, in: chat) == 30)
        window.revealEarlier(of: 61, in: chat)
        #expect(window.firstShown(of: 61, in: chat) == 10)
        window.revealEarlier(of: 61, in: chat)
        #expect(window.firstShown(of: 61, in: chat) == 0)
    }

    @Test func revealedMessagesStayUntilTheNextMessageIsSent() {
        var window = window(sentAt: 60)
        window.revealEarlier(of: 60, in: chat)
        #expect(window.firstShown(of: 75, in: chat) == 30)
        window.messageSent(count: 76, firstInUse: nil, in: chat)
        #expect(window.firstShown(of: 76, in: chat) == 60)
    }

    @Test func anotherConversationStartsFromItsOwnEnd() {
        var window = window(sentAt: 60)
        window.revealEarlier(of: 60, in: chat)
        #expect(window.firstShown(of: 100, in: UUID()) == 90)
    }

    @Test func theFirstShownIsNeverPastTheEnd() {
        var window = window(sentAt: 100)
        window.revealEarlier(of: 100, in: chat)
        #expect(window.firstShown(of: 3, in: chat) == 0)
        #expect(self.window(sentAt: 100).firstShown(of: 3, in: chat) == 0)
    }

    @Test func focusGoesToTheNearestMessageThatIsOneElement() {
        #expect(TranscriptWindow.focusTarget(near: 10, isSingleElement: [true, false, true]) == nil)
        let replies = (0..<30).map { !$0.isMultiple(of: 2) }
        #expect(TranscriptWindow.focusTarget(near: 11, isSingleElement: replies) == 11)
        #expect(TranscriptWindow.focusTarget(near: 10, isSingleElement: replies) == 9)
        #expect(TranscriptWindow.focusTarget(near: 1, isSingleElement: [false, false, false, true]) == 3)
        #expect(TranscriptWindow.focusTarget(near: 1, isSingleElement: [false, false]) == nil)
    }
}
