import Testing
@testable import TerminalBridgeKit

@Suite struct BatteryPauseTests {
    static let probe = InterruptedProbe(probeID: "terminal.ls", rowIndex: 3, levelPosition: 1)

    @Test func onlyCriticalPauses() {
        let states: [ProbeThermalState?] = ProbeThermalState.allCases + [nil]
        #expect(states.filter(ThermalPausePolicy.requiresPause) == [.critical])
        for state in states where state != .critical {
            let outcome = Self.pauseOutcome(state)
            #expect(!outcome.paused)
            #expect(!outcome.isPaused)
        }
    }

    static func pauseOutcome(_ state: ProbeThermalState?) -> (paused: Bool, isPaused: Bool) {
        var gate = BatteryPauseGate()
        let paused = gate.pauseIfNeeded(thermal: state, at: probe)
        return (paused, gate.isPaused)
    }

    @Test func criticalPausesOnceAndKeepsTheInterruptedProbe() {
        var gate = BatteryPauseGate()
        let paused = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        #expect(paused)
        #expect(gate.isPaused)
        #expect(gate.reason == .thermalCritical)
        #expect(gate.interrupted == Self.probe)
        let later = InterruptedProbe(probeID: "terminal.cat", rowIndex: 4, levelPosition: 1)
        let pausedAgain = gate.pauseIfNeeded(thermal: .critical, at: later)
        #expect(!pausedAgain)
        #expect(gate.interrupted == Self.probe)
    }

    @Test func resumeIsRefusedWhileStillCritical() {
        var gate = BatteryPauseGate()
        _ = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        #expect(!gate.canResume(thermal: .critical))
        let resumed = gate.resume(thermal: .critical)
        #expect(resumed == nil)
        #expect(gate.isPaused)
        #expect(gate.interrupted == Self.probe)
    }

    @Test(arguments: [ProbeThermalState.serious, .fair, .nominal])
    func resumeAtSeriousOrCoolerReturnsTheInterruptedProbe(_ state: ProbeThermalState) {
        var gate = BatteryPauseGate()
        _ = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        #expect(gate.canResume(thermal: state))
        let resumed = gate.resume(thermal: state)
        #expect(resumed == Self.probe)
        #expect(!gate.isPaused)
        #expect(gate.interrupted == nil)
    }

    @Test func unknownStateAllowsResume() {
        var gate = BatteryPauseGate()
        _ = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        let resumed = gate.resume(thermal: nil)
        #expect(resumed == Self.probe)
    }

    @Test func notPausedHasNothingToResume() {
        var gate = BatteryPauseGate()
        #expect(!gate.canResume(thermal: .nominal))
        let resumed = gate.resume(thermal: .nominal)
        #expect(resumed == nil)
    }

    @Test func clearDropsThePauseWithoutResuming() {
        var gate = BatteryPauseGate()
        _ = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        gate.clear()
        #expect(gate == BatteryPauseGate())
        let pausedAgain = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        #expect(pausedAgain)
    }

    @Test func copyNeverSaysTemperatura() {
        let copy = [ThermalPauseText.title, ThermalPauseText.status, ThermalPauseText.waitNote,
                    ThermalPauseText.resume, ThermalPauseText.stop, ThermalPauseText.stopHint,
                    ThermalPauseText.resumeAvailable]
            + [true, false].flatMap { started in
                [ThermalPauseText.body(wasStarted: started),
                 ThermalPauseText.announcement(probeTitle: "ls", wasStarted: started),
                 ThermalPauseText.interruptedLine(number: 4, probeTitle: "ls", wasStarted: started)]
            }
        #expect(copy.allSatisfy { !$0.lowercased().contains("temperatura") })
        #expect(ThermalPauseText.title.contains("estado térmico"))
        #expect(ThermalPauseText.resume == "Reanudar")
        #expect(ThermalPauseText.stop == "Detener")
    }

    @Test func copyIsEnglishUnderEnglishAndNeverSaysTemperature() {
        AppLanguage.$override.withValue(.en) {
            let copy = [ThermalPauseText.title, ThermalPauseText.status, ThermalPauseText.waitNote,
                        ThermalPauseText.resume, ThermalPauseText.stop, ThermalPauseText.stopHint,
                        ThermalPauseText.resumeAvailable]
                + [true, false].flatMap { started in
                    [ThermalPauseText.body(wasStarted: started),
                     ThermalPauseText.announcement(probeTitle: "ls", wasStarted: started),
                     ThermalPauseText.interruptedLine(number: 4, probeTitle: "ls", wasStarted: started)]
                }
            #expect(copy.allSatisfy { !$0.lowercased().contains("temperature") })
            #expect(ThermalPauseText.title == "Device in critical thermal state")
            #expect(ThermalPauseText.resume == "Resume")
            #expect(ThermalPauseText.stop == "Stop")
            #expect(ThermalPauseText.interruptedLine(number: 4, probeTitle: "ls", wasStarted: true)
                    == "Interrupted: 4. ls")
            #expect(ThermalPauseText.interruptedLine(number: 4, probeTitle: "ls", wasStarted: false) == "Pending: 4. ls")
            #expect(ThermalPauseText.announcement(probeTitle: "ls", wasStarted: false)
                    == "Paused because of the device's thermal state. “ls” will run on resume.")
            #expect(ThermalPauseText.body(wasStarted: true)
                    == "The tests are paused so the device can cool down. "
                    + "On resume, the interrupted test starts over; it does not count as failed.")
            #expect(ThermalPauseText.body(wasStarted: false)
                    == "The tests are paused so the device can cool down. On resume, the pending test runs.")
            #expect(ThermalPauseText.announcement(probeTitle: "ls", wasStarted: true)
                    == "Paused because of the device's thermal state. "
                    + "“ls” was interrupted; it will run again on resume.")
            #expect(ThermalPauseText.waitNote
                    == "Resume becomes available when the thermal state drops below critical.")
            #expect(ThermalPauseText.stopHint == "Ends the run, as “Cancel” does: the results so far are kept.")
            #expect(ThermalPauseText.resumeAvailable == "The thermal state dropped below critical; you can resume now.")
        }
    }

    @Test func pauseBeforeTheAttemptSaysPendingNotInterrupted() {
        var gate = BatteryPauseGate()
        let pending = InterruptedProbe(probeID: "terminal.ls", rowIndex: 3, levelPosition: 1, wasStarted: false)
        _ = gate.pauseIfNeeded(thermal: .critical, at: pending)
        #expect(gate.interrupted?.wasStarted == false)
        #expect(ThermalPauseText.interruptedLine(number: 4, probeTitle: "ls", wasStarted: false) == "Pendiente: 4. ls")
        #expect(ThermalPauseText.announcement(probeTitle: "ls", wasStarted: false).contains("se ejecutará al reanudar"))
        #expect(!ThermalPauseText.body(wasStarted: false).contains("interrumpida"))
    }

    @Test func pauseDuringTheAttemptSaysInterrupted() {
        #expect(Self.probe.wasStarted)
        #expect(ThermalPauseText.interruptedLine(number: 4, probeTitle: "ls", wasStarted: true) == "Interrumpida: 4. ls")
        #expect(ThermalPauseText.announcement(probeTitle: "ls", wasStarted: true).contains("Se interrumpió «ls»"))
        #expect(ThermalPauseText.body(wasStarted: true).contains("interrumpida se repite desde el principio"))
    }
}
