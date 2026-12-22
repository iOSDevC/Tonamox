#if os(macOS)
import Testing
import TerminalBridgeUSB

struct IPhoneLinkStateTests {
    private static let first = "00008150-001A2B3C4D5E6F7A"
    private static let second = "00008150-00FFEEDDCCBBAA99"
    private static let start = ContinuousClock.now

    private static func listening(_ udid: String = first) throws -> IPhoneLinkState {
        var state = IPhoneLinkState(selectedUDID: udid)
        state.update(route: .usb(deviceID: 5))
        let attemptStarted = state.beginReach()
        let attempt = try #require(attemptStarted)
        state.finishReach(attempt, listening: true, problem: "")
        return state
    }

    @Test func probeResultForThePreviousIPhoneIsDropped() throws {
        var state = try Self.listening()
        let oldStarted = state.beginProbe(now: Self.start)
        let old = try #require(oldStarted)
        state.select(Self.second)
        state.update(route: .usb(deviceID: 7))
        let reachStarted = state.beginReach()
        state.finishReach(try #require(reachStarted), listening: true, problem: "")
        let currentStarted = state.beginProbe(now: Self.start)
        let current = try #require(currentStarted)
        #expect(current.udid == Self.second)
        state.finishProbe(old, outcome: .passed, now: Self.start)
        #expect(state.probe == .running)
        state.finishProbe(current, outcome: .refused("200 sin clave"), now: Self.start)
        #expect(state.probe == .refused("200 sin clave"))
    }

    @Test func reachResultForThePreviousIPhoneIsDropped() throws {
        var state = IPhoneLinkState(selectedUDID: Self.first)
        state.update(route: .usb(deviceID: 5))
        let reachStarted = state.beginReach()
        let reach = try #require(reachStarted)
        state.select(Self.second)
        state.update(route: .usb(deviceID: 7))
        state.finishReach(reach, listening: true, problem: "")
        #expect(state.server == .idle)
        let blocked = state.beginProbe(now: Self.start)
        #expect(blocked == nil)
    }

    @Test func nothingStartsWhileARunIsMeasuring() throws {
        var state = try Self.listening()
        state.isMeasuring = true
        #expect(state.beginReach() == nil)
        #expect(state.beginProbe(now: Self.start) == nil)
        #expect(state.beginProbe(now: Self.start, force: true) == nil)
        state.isMeasuring = false
        #expect(state.beginReach() != nil)
        #expect(state.beginProbe(now: Self.start, force: true) != nil)
    }

    @Test func cancelledProbeIsNotARefusalAndRunsAgain() throws {
        var state = try Self.listening()
        let probeStarted = state.beginProbe(now: Self.start)
        let probe = try #require(probeStarted)
        state.finishProbe(probe, outcome: .cancelled, now: Self.start)
        #expect(state.probe == .notRun)
        #expect(state.needsProbe(now: Self.start))
        let again = state.beginProbe(now: Self.start)
        #expect(again != nil)
    }

    @Test func serverThatStopsAnsweringClearsTheProbeAndDropsAPendingOne() throws {
        var state = try Self.listening()
        let passedStarted = state.beginProbe(now: Self.start)
        let passed = try #require(passedStarted)
        state.finishProbe(passed, outcome: .passed, now: Self.start)
        #expect(state.probe == .passed)
        let rerunStarted = state.beginProbe(now: Self.start, force: true)
        let rerun = try #require(rerunStarted)
        let reachStarted = state.beginReach()
        let reach = try #require(reachStarted)
        state.finishReach(reach, listening: false, problem: "Result 3")
        #expect(state.server == .unreachable("Result 3"))
        #expect(state.probe == .notRun)
        state.finishProbe(rerun, outcome: .passed, now: Self.start)
        #expect(state.probe == .notRun)
    }

    @Test func finishedProbeIsRedoneAfterTheRefreshInterval() throws {
        var state = try Self.listening()
        let probeStarted = state.beginProbe(now: Self.start)
        let probe = try #require(probeStarted)
        state.finishProbe(probe, outcome: .refused("200 sin clave"), now: Self.start)
        let interval = IPhoneLinkState.probeRefreshInterval
        #expect(!state.needsProbe(now: Self.start + interval - .seconds(1)))
        let early = state.beginProbe(now: Self.start + interval - .seconds(1))
        #expect(early == nil)
        #expect(state.needsProbe(now: Self.start + interval))
    }

    @Test func networkOnlyIPhoneIsReportedAndNeverDialled() {
        var state = IPhoneLinkState(selectedUDID: Self.first)
        state.update(route: .networkOnly)
        #expect(state.route == .networkOnly)
        let refused = state.beginReach()
        #expect(refused == nil)
        #expect(state.server == .idle)
    }

    @Test func pulledCableEndsTheProbeInFlight() throws {
        var state = try Self.listening()
        let probeStarted = state.beginProbe(now: Self.start)
        let probe = try #require(probeStarted)
        state.update(route: .absent)
        state.finishProbe(probe, outcome: .passed, now: Self.start)
        #expect(state.probe == .notRun)
        #expect(state.server == .idle)
        let refused = state.beginReach()
        #expect(refused == nil)
    }

    @Test func pickerKeepsARowForTheRememberedIPhone() {
        let rows = IPhoneLinkState.pickerRows(selected: Self.first, attached: [Self.second])
        #expect(rows == [.init(tag: Self.second, isAttached: true), .init(tag: Self.first, isAttached: false)])
        let undashed = Self.first.filter { $0 != "-" }.lowercased()
        let matched = IPhoneLinkState.pickerRows(selected: undashed, attached: [Self.first])
        #expect(matched == [.init(tag: undashed, isAttached: true)])
        #expect(IPhoneLinkState.pickerRows(selected: nil, attached: [Self.first]).map(\.tag) == [Self.first])
    }
}
#endif
