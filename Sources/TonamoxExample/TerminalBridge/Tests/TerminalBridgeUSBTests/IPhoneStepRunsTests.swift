#if os(macOS)
import Testing
import TerminalBridgeUSB

struct IPhoneStepRunsTests {
    private static let first = "00008150-001A2B3C4D5E6F7A"
    private static let second = "00008150-00FFEEDDCCBBAA99"

    @Test func aRunOutlivingAResetCannotWriteOrEndTheNextOne() {
        var runs = IPhoneStepRuns()
        let old = runs.begin(udid: Self.first)
        runs.invalidate()
        #expect(!runs.isBusy)
        let new = runs.begin(udid: Self.second)

        #expect(!runs.isCurrent(old))
        let oldEnded = runs.finish(old)
        #expect(!oldEnded)
        #expect(runs.isCurrent(new))
        #expect(runs.isBusy)
        let newEnded = runs.finish(new)
        #expect(newEnded)
        #expect(!runs.isBusy)
    }

    @Test func aNewStepMakesTheEarlierOneStale() {
        var runs = IPhoneStepRuns()
        let earlier = runs.begin(udid: Self.first)
        let later = runs.begin(udid: Self.first)
        #expect(earlier != later)
        #expect(!runs.isCurrent(earlier))
        #expect(runs.isCurrent(later))
    }

    @Test func aRunKeepsTheIPhoneItStartedFor() {
        var runs = IPhoneStepRuns()
        let run = runs.begin(udid: Self.first)
        runs.invalidate()
        _ = runs.begin(udid: Self.second)
        #expect(run.udid == Self.first)
    }
}
#endif
