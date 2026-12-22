import Testing
@testable import TerminalBridgeKit

struct LatestReplySlotTests {
    @Test func currentReplyPublishes() {
        var slot = LatestReplySlot<Int>()
        let reply = slot.begin()
        slot.publish(7, for: reply)
        #expect(slot.latest == 7)
    }

    @Test func cutOffReplyWritingLateDoesNotReachTheNextReply() {
        var slot = LatestReplySlot<Int>()
        let cutOff = slot.begin()
        let next = slot.begin()
        slot.publish(1, for: cutOff)
        #expect(slot.latest == nil)
        slot.publish(2, for: next)
        slot.publish(1, for: cutOff)
        #expect(slot.latest == 2)
    }

    @Test func beginClearsThePreviousValue() {
        var slot = LatestReplySlot<Int>()
        slot.publish(3, for: slot.begin())
        _ = slot.begin()
        #expect(slot.latest == nil)
    }
}
