import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ConversationOpenGateTests {
    @Test func openLandsOnceWhenNothingHappenedSinceTheTap() {
        var gate = ConversationOpenGate()
        let target = UUID()
        let token = gate.begin(target)
        #expect(gate.pendingID == target)
        let first = gate.claim(token)
        let again = gate.claim(token)
        #expect(first && !again)
        #expect(gate.pendingID == nil)
    }

    @Test func deletingThePendingConversationStopsItsOpen() {
        var gate = ConversationOpenGate()
        let target = UUID()
        let token = gate.begin(target)
        gate.cancel(ifOpening: target)
        let landed = gate.claim(token)
        #expect(!landed)
    }

    @Test func deletingAnotherRowKeepsThePendingOpen() {
        var gate = ConversationOpenGate()
        let token = gate.begin(UUID())
        gate.cancel(ifOpening: UUID())
        let landed = gate.claim(token)
        #expect(landed)
    }

    @Test func newTemporaryOrDeleteAllStopsThePendingOpen() {
        var gate = ConversationOpenGate()
        let token = gate.begin(UUID())
        gate.cancel()
        let landed = gate.claim(token)
        #expect(!landed)
    }

    @Test func laterOpenSupersedesTheEarlierOne() {
        var gate = ConversationOpenGate()
        let first = gate.begin(UUID())
        let second = gate.begin(UUID())
        let firstLanded = gate.claim(first)
        let secondLanded = gate.claim(second)
        #expect(!firstLanded && secondLanded)
    }

    @Test func reopeningTheSameConversationIssuesANewToken() {
        var gate = ConversationOpenGate()
        let target = UUID()
        let first = gate.begin(target)
        gate.cancel()
        let second = gate.begin(target)
        let firstLanded = gate.claim(first)
        let secondLanded = gate.claim(second)
        #expect(!firstLanded && secondLanded)
    }
}
