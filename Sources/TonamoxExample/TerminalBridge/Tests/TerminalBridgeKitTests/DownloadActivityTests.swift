import Foundation
import Testing
@testable import TerminalBridgeKit

private func content(done: Int64, total: Int64 = 1_000, state: DownloadActivityContent.Stage = .downloading,
                     name: String = "Qwen3 1.7B") -> DownloadActivityContent {
    DownloadActivityContent(name: name, format: "GGUF", done: done, total: total, state: state)
}

@Suite struct DownloadActivityThrottleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func theFirstUpdatePasses() {
        var throttle = DownloadActivityThrottle()
        let admitted1 = throttle.admits(content(done: 0), now: start)
        #expect(admitted1)
    }

    @Test func progressWaitsTwoSecondsAndOnePercent() {
        var throttle = DownloadActivityThrottle()
        _ = throttle.admits(content(done: 0), now: start)
        let admitted2 = throttle.admits(content(done: 50), now: start.addingTimeInterval(1.9))
        #expect(!admitted2)
        let admitted3 = throttle.admits(content(done: 5), now: start.addingTimeInterval(3))
        #expect(!admitted3)
        let admitted4 = throttle.admits(content(done: 10), now: start.addingTimeInterval(3))
        #expect(admitted4)
        let admitted5 = throttle.admits(content(done: 40), now: start.addingTimeInterval(4))
        #expect(!admitted5)
    }

    @Test(arguments: [DownloadActivityContent.Stage.paused, .waitingForNetwork, .verifying, .finished, .failed,
                      .cancelled])
    func aStateChangeAlwaysPasses(_ state: DownloadActivityContent.Stage) {
        var throttle = DownloadActivityThrottle()
        _ = throttle.admits(content(done: 100), now: start)
        let admitted6 = throttle.admits(content(done: 100, state: state), now: start.addingTimeInterval(0.1))
        #expect(admitted6)
    }

    @Test func anotherDownloadOrAKnownSizePassesAtOnce() {
        var throttle = DownloadActivityThrottle()
        _ = throttle.admits(content(done: 0, total: 0), now: start)
        let admitted7 = throttle.admits(content(done: 1, total: 1_000), now: start.addingTimeInterval(0.1))
        #expect(admitted7)
        let admitted8 = throttle.admits(content(done: 1, name: "Gemma"), now: start.addingTimeInterval(0.2))
        #expect(admitted8)
    }

    @Test func resetLetsTheNextUpdateThrough() {
        var throttle = DownloadActivityThrottle()
        _ = throttle.admits(content(done: 0), now: start)
        throttle.reset()
        let admitted9 = throttle.admits(content(done: 1), now: start)
        #expect(admitted9)
    }
}

@Suite struct DownloadActivityTextTests {
    @Test func progressReadsInSpanishUnits() {
        let running = content(done: 1_234_000_000, total: 4_500_000_000)
        #expect(DownloadActivityText.progress(running) == "1,2 GB de 4,5 GB")
        #expect(DownloadActivityText.percent(running) == "27 %")
        #expect(DownloadActivityText.title(running) == "Qwen3 1.7B · GGUF")
    }

    @Test func anUnknownSizeShowsOnlyWhatArrived() {
        let unsized = content(done: 300_000_000, total: 0)
        #expect(DownloadActivityText.progress(unsized) == "300 MB")
        #expect(DownloadActivityText.percent(unsized) == "—")
    }

    @Test func aFinishedDownloadShowsItsSize() {
        #expect(DownloadActivityText.progress(content(done: 0, total: 2_000_000_000, state: .finished)) == "2,0 GB")
    }

    @Test func staleReadsInTheBackgroundUntilTheDownloadEnds() {
        #expect(DownloadActivityText.status(content(done: 1), isStale: true) == "En segundo plano")
        #expect(DownloadActivityText.status(content(done: 1), isStale: false) == "Descargando")
        #expect(DownloadActivityText.status(content(done: 1, state: .finished), isStale: true) == "Descargado")
        #expect(DownloadActivityText.status(content(done: 1, state: .waitingForNetwork), isStale: false)
                == "Esperando Wi-Fi")
    }

    @Test(arguments: [DownloadActivityContent.Stage.paused, .waitingForNetwork])
    func aStateWithoutUpdatesKeepsItsWordsWhenStale(_ state: DownloadActivityContent.Stage) {
        let words = DownloadActivityText.state(state)
        #expect(DownloadActivityText.status(content(done: 1, state: state), isStale: true) == words)
    }

    @Test func aFailureShowsItsReason() {
        var failed = content(done: 1, state: .failed)
        failed.message = "Sin espacio"
        #expect(DownloadActivityText.status(failed, isStale: false) == "Sin espacio")
    }
}

@Suite struct DownloadActivityPolicyTests {
    @Test func finishedStaysFiveMinutesFailedThirtyCancelledNone() {
        #expect(DownloadActivityPolicy.dismissalDelay(for: .finished) == 300)
        #expect(DownloadActivityPolicy.dismissalDelay(for: .failed) == 1_800)
        #expect(DownloadActivityPolicy.dismissalDelay(for: .cancelled) == nil)
    }

    @Test func onlyMovingStatesGetAStaleDate() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let dated = DownloadActivityContent.Stage.allCases.filter {
            DownloadActivityPolicy.staleDate(for: $0, now: now) != nil
        }
        #expect(dated == [.downloading, .verifying])
        #expect(DownloadActivityPolicy.staleDate(for: .downloading, now: now) == now.addingTimeInterval(60))
    }

    @Test func onlyTheEndingStatesAreFinal() {
        #expect(DownloadActivityContent.Stage.allCases.filter(\.isFinal) == [.finished, .failed, .cancelled])
    }
}

@Suite struct DownloadActivityReconcilerTests {
    @Test func orphansAndDuplicatesEndWhileLiveAndPausedDownloadsStay() {
        let decision = DownloadActivityReconciler.reconcile(
            activities: [(id: "a", fileKey: "gguf:o/r/a.gguf"), (id: "b", fileKey: "gguf:o/r/gone.gguf"),
                         (id: "c", fileKey: "gguf:o/r/a.gguf"), (id: "d", fileKey: "gguf:o/r/paused.gguf")],
            liveKeys: ["gguf:o/r/a.gguf", "gguf:o/r/paused.gguf"])
        #expect(decision.end == ["b", "c"])
        #expect(decision.keep == ["gguf:o/r/a.gguf": "a", "gguf:o/r/paused.gguf": "d"])
    }

    @Test func nothingLiveEndsEverything() {
        let decision = DownloadActivityReconciler.reconcile(activities: [(id: "a", fileKey: "k")], liveKeys: [])
        #expect(decision.end == ["a"])
        #expect(decision.keep.isEmpty)
    }
}
