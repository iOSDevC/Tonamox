import Testing
@testable import TerminalBridgeKit

@Suite struct ProbeActiveClockTests {
    static let start = ContinuousClock.now

    static func at(_ seconds: Int) -> ContinuousClock.Instant {
        start + .seconds(seconds)
    }

    @Test func withoutPausesElapsedIsWallTime() {
        let clock = ProbeActiveClock(start: Self.start)
        #expect(clock.elapsed(at: Self.at(42)) == .seconds(42))
    }

    @Test func pausedSpanDoesNotCountInSeconds() {
        var clock = ProbeActiveClock(start: Self.start)
        clock.pause(at: Self.at(10))
        clock.resume(at: Self.at(610))
        #expect(clock.elapsed(at: Self.at(615)) == .seconds(15))
    }

    @Test func openPauseFreezesElapsed() {
        var clock = ProbeActiveClock(start: Self.start)
        clock.pause(at: Self.at(5))
        #expect(clock.isPaused)
        #expect(clock.elapsed(at: Self.at(900)) == .seconds(5))
    }

    @Test func inactiveThenBackgroundIsOneSpan() {
        var clock = ProbeActiveClock(start: Self.start)
        clock.pause(at: Self.at(10))
        clock.pause(at: Self.at(20))
        clock.resume(at: Self.at(30))
        clock.resume(at: Self.at(40))
        #expect(clock.elapsed(at: Self.at(50)) == .seconds(30))
    }

    @Test func attemptStartedWhileInactiveCountsFromTheResume() {
        var clock = ProbeActiveClock(start: Self.start, paused: true)
        clock.resume(at: Self.at(100))
        #expect(clock.elapsed(at: Self.at(103)) == .seconds(3))
    }

    @Test func anyPauseDropsThePerfSample() {
        var resumed = ProbeActiveClock(start: Self.start)
        #expect(resumed.measuresPerf)
        resumed.pause(at: Self.at(1))
        resumed.resume(at: Self.at(2))
        #expect(!resumed.measuresPerf)
        #expect(!ProbeActiveClock(start: Self.start, paused: true).measuresPerf)
    }

    @Test func pauseDoesNotTripTheFirstDeltaLimit() {
        var clock = ProbeActiveClock(start: Self.start)
        clock.pause(at: Self.at(60))
        clock.resume(at: Self.at(1_000))
        let elapsed = clock.elapsed(at: Self.at(1_001))
        #expect(!ProbeTimeLimit.isPast(elapsed: elapsed, firstDeltaAt: nil, replyLimit: .seconds(90),
                                       firstDeltaLimit: .seconds(300)))
        // The wall clock alone would have cut it off.
        #expect(ProbeTimeLimit.isPast(elapsed: Self.at(1_001) - Self.start, firstDeltaAt: nil,
                                      replyLimit: .seconds(90), firstDeltaLimit: .seconds(300)))
    }

    @Test func pauseAfterTheFirstDeltaDoesNotTripTheReplyLimit() {
        var clock = ProbeActiveClock(start: Self.start)
        let firstDelta = clock.elapsed(at: Self.at(20))
        clock.pause(at: Self.at(30))
        clock.resume(at: Self.at(400))
        let elapsed = clock.elapsed(at: Self.at(410))
        #expect(!ProbeTimeLimit.isPast(elapsed: elapsed, firstDeltaAt: firstDelta, replyLimit: .seconds(90),
                                       firstDeltaLimit: .seconds(300)))
        #expect(ProbeTimeLimit.isPast(elapsed: clock.elapsed(at: Self.at(500)), firstDeltaAt: firstDelta,
                                      replyLimit: .seconds(90), firstDeltaLimit: .seconds(300)))
    }
}

@Suite struct BackgroundPauseGateTests {
    static let probe = InterruptedProbe(probeID: "terminal.ls", rowIndex: 3, levelPosition: 0)
    static let other = InterruptedProbe(probeID: "terminal.cat", rowIndex: 4, levelPosition: 0)

    @Test func backgroundPauseHoldsTheProbeAndOffersNoReanudar() {
        var gate = BatteryPauseGate()
        let result1 = gate.pauseForBackground(at: Self.probe)
        #expect(result1)
        #expect(gate.isPaused)
        #expect(gate.reason == .appBackgrounded)
        #expect(!gate.isThermalPause)
        #expect(gate.interrupted == Self.probe)
        #expect(!gate.canResume(thermal: .nominal))
        let result2 = gate.resume(thermal: .nominal)
        #expect(result2 == nil)
        #expect(gate.isPaused)
    }

    @Test func returnToForegroundResumesTheHeldProbe() {
        var gate = BatteryPauseGate()
        _ = gate.pauseForBackground(at: Self.probe)
        let result3 = gate.resumeFromBackground(thermal: .serious)
        #expect(result3 == Self.probe)
        #expect(!gate.isPaused)
        #expect(gate.interrupted == nil)
    }

    @Test func thermalPauseIsNotOverwrittenByTheBackground() {
        var gate = BatteryPauseGate()
        _ = gate.pauseIfNeeded(thermal: .critical, at: Self.probe)
        let result4 = gate.pauseForBackground(at: Self.other)
        #expect(!result4)
        #expect(gate.isThermalPause)
        #expect(gate.interrupted == Self.probe)
        let result5 = gate.resumeFromBackground(thermal: .nominal)
        #expect(result5 == nil)
        #expect(gate.isThermalPause)
    }

    @Test func criticalOnReturnTurnsTheBackgroundPauseIntoAThermalOne() {
        var gate = BatteryPauseGate()
        _ = gate.pauseForBackground(at: Self.probe)
        let result6 = gate.resumeFromBackground(thermal: .critical)
        #expect(result6 == nil)
        #expect(gate.isThermalPause)
        #expect(gate.interrupted == Self.probe)
        let result7 = gate.resume(thermal: .fair)
        #expect(result7 == Self.probe)
    }

    @Test func criticalWhileBackgroundPausedBecomesThermalAndKeepsTheProbe() {
        var gate = BatteryPauseGate()
        _ = gate.pauseForBackground(at: Self.probe)
        let result8 = gate.pauseIfNeeded(thermal: .critical, at: Self.other)
        #expect(result8)
        #expect(gate.isThermalPause)
        #expect(gate.interrupted == Self.probe)
    }

    @Test func secondBackgroundPauseKeepsTheFirstProbe() {
        var gate = BatteryPauseGate()
        _ = gate.pauseForBackground(at: Self.probe)
        let result9 = gate.pauseForBackground(at: Self.other)
        #expect(!result9)
        #expect(gate.interrupted == Self.probe)
    }

    @Test func resumeFromBackgroundWithoutAPauseDoesNothing() {
        var gate = BatteryPauseGate()
        let result10 = gate.resumeFromBackground(thermal: .nominal)
        #expect(result10 == nil)
        #expect(!gate.isPaused)
    }
}

@Suite struct BackgroundRetryPolicyTests {
    @Test func firstThreeCutsRetryTheFourthStops() {
        let decisions = (1...4).map { BackgroundRetryPolicy.decision(cuts: $0) }
        #expect(decisions == [.retry, .retry, .retry, .stop])
        #expect(BackgroundRetryPolicy.maxRetries == 3)
    }

    @Test func zeroLimitStopsAtOnce() {
        #expect(BackgroundRetryPolicy.decision(cuts: 1, limit: 0) == .stop)
    }

    @Test func copyNamesTheProbe() {
        #expect(BackgroundRetryText.retryLine(number: 4, probeTitle: "ls") ==
                "La app pasó a segundo plano; la prueba se repetirá. 4. ls")
        #expect(BackgroundRetryText.announcement(probeTitle: "ls") == "La app pasó a segundo plano; «ls» se repetirá.")
    }
}

@Suite struct ChatContinuationTests {
    @Test func offeredOnlyForALocalBackgroundCut() {
        #expect(ChatContinuation.isOffered(cutByBackground: true, isLocalEngine: true, isTestQuestion: false,
                                           hasImage: false, isPaste: false))
        #expect(!ChatContinuation.isOffered(cutByBackground: false, isLocalEngine: true, isTestQuestion: false,
                                            hasImage: false, isPaste: false))
        #expect(!ChatContinuation.isOffered(cutByBackground: true, isLocalEngine: false, isTestQuestion: false,
                                            hasImage: false, isPaste: false))
        #expect(!ChatContinuation.isOffered(cutByBackground: true, isLocalEngine: true, isTestQuestion: true,
                                            hasImage: false, isPaste: false))
        #expect(!ChatContinuation.isOffered(cutByBackground: true, isLocalEngine: true, isTestQuestion: false,
                                            hasImage: true, isPaste: false))
        #expect(!ChatContinuation.isOffered(cutByBackground: true, isLocalEngine: true, isTestQuestion: false,
                                            hasImage: false, isPaste: true))
    }

    @Test func availableOnlyOnTheLatestReplyWhileIdle() {
        #expect(ChatContinuation.isAvailable(isLatestReply: true, isBusy: false, sameModel: true))
        #expect(!ChatContinuation.isAvailable(isLatestReply: false, isBusy: false, sameModel: true))
        #expect(!ChatContinuation.isAvailable(isLatestReply: true, isBusy: true, sameModel: true))
    }

    @Test func continuationNotAvailableAfterSwitchingModel() {
        #expect(!ChatContinuation.isAvailable(isLatestReply: true, isBusy: false, sameModel: false))
    }

    @Test func promptCarriesQuestionAndPartialAnswer() {
        let prompt = ChatContinuation.prompt(question: "¿Cómo listo archivos?", partialAnswer: "Usa `ls -la` para")
        #expect(prompt.hasPrefix("¿Cómo listo archivos?\n\n"))
        #expect(prompt.contains("<<<\nUsa `ls -la` para\n>>>"))
        #expect(prompt.hasSuffix("sin repetir lo ya escrito."))
    }

    @Test func emptyPartialAnswerSendsTheQuestionAgain() {
        #expect(ChatContinuation.prompt(question: "¿Qué hace pwd?", partialAnswer: " \n") == "¿Qué hace pwd?")
    }
}
