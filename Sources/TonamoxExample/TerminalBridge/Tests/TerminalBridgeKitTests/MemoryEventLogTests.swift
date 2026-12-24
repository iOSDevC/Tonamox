import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct MemoryEventLogTests {
    private static let launch = UUID()

    static func entry(_ offset: TimeInterval = 0, origin: MemoryEventOrigin = .pressureSource,
                      level: MemoryEventLevel = .critical, reaction: MemoryEventReaction = .stopAndRelease,
                      activity: MemoryEventActivity = .reply) -> MemoryEventEntry {
        MemoryEventEntry(id: UUID(), launchID: launch, startedAt: Date(timeIntervalSince1970: 1_800_000_000 + offset),
                         origin: origin, level: level, reaction: reaction, reactionEnabled: true, activity: activity,
                         modelTitle: "Qwen4", expertCacheBytes: 2 << 30)
    }

    private static func sample(_ stage: MemorySample.Stage, _ milliseconds: Int, wired: Int?) -> MemorySample {
        MemorySample(countedFrom: stage, milliseconds: milliseconds, footprintBytes: 430_000_000,
                     availableBytes: 2_100_000_000, wiredBytes: wired, freeBytes: nil)
    }

    // MARK: Log

    @Test func entriesAreKeptNewestFirstWithTheirSamples() throws {
        try withDefaults { defaults in
            let (first, second) = (Self.entry(), Self.entry(60))
            var log = MemoryEventLog.stored(in: defaults)
            log.add(first)
            log.add(second)
            log.update(first.id) {
                $0.outcome = .released
                $0.samples.append(Self.sample(.release, 0, wired: 4_000_000_000))
            }
            log.update(UUID()) { $0.signalCount = 99 }
            log.store(in: defaults)
            let saved = MemoryEventLog.stored(in: defaults).entries
            #expect(saved.map(\.id) == [second.id, first.id])
            #expect(saved.map(\.outcome) == [nil, .released])
            #expect(saved.last?.samples.first?.wiredBytes == 4_000_000_000)
            #expect(saved.allSatisfy { $0.signalCount == 1 })
        }
    }

    @Test func aFullLogDropsTheOldestEntryThatWasOnlyLogged() {
        var log = MemoryEventLog()
        let released = Self.entry()
        let logged = (1...25).map { Self.entry(TimeInterval($0), level: .warning, reaction: .none) }
        ([released] + logged).forEach { log.add($0) }
        #expect(log.entries.count == MemoryEventLog.limit)
        #expect(log.entries.last?.id == released.id)
        #expect(log.entries.first?.id == logged.last?.id)

        var releases = MemoryEventLog(entries: (0..<20).map { Self.entry(TimeInterval(-$0)) })
        let newest = Self.entry(1, level: .warning, reaction: .none)
        releases.add(newest)
        #expect(releases.entries.count == 20 && releases.entries.first?.id == newest.id)
    }

    @Test func damagedDataReadsAsEmptyAndAnUnknownEntryIsLeftOut() throws {
        #expect(MemoryEventLog(data: Data("x".utf8)).entries.isEmpty)
        #expect(MemoryEventLog(data: nil).entries.isEmpty)
        let known = String(decoding: try JSONEncoder().encode(Self.entry()), as: UTF8.self)
        let unknown = known.replacingOccurrences(of: "\"critical\"", with: "\"urgent\"")
        #expect(MemoryEventLog(data: Data("[\(unknown),\(known)]".utf8)).entries.count == 1)
    }

    @Test func theWiredDropComparesTheReleaseWithItsOwnStart() {
        var entry = Self.entry()
        entry.samples = [Self.sample(.signal, 0, wired: 9_000_000_000), Self.sample(.release, 0, wired: 4_000_000_000),
                         Self.sample(.release, 30_012, wired: 3_900_000_000),
                         Self.sample(.release, 240_050, wired: 3_500_000_000)]
        #expect(entry.wiredDropBytes(after: .seconds(240)) == 500_000_000)
        #expect(entry.wiredDropBytes(after: .seconds(30)) == 100_000_000)
        #expect(entry.wiredDropBytes(after: .seconds(20)) == nil, "the sample of 30 s is not the one of 20 s")
        entry.samples[1] = Self.sample(.release, 0, wired: nil)
        #expect(entry.wiredDropBytes(after: .seconds(240)) == nil)
    }

    // MARK: Sampler

    @MainActor @Test func theSamplerReadsAtFixedTimesAndStartsAgainAtTheRelease() async throws {
        let clock = ManualClock()
        var taken: [MemorySample] = []
        let sampler = MemorySampler(clock: clock) { Self.sample($0, $1, wired: 1) }
        func advance(by seconds: Int) async {
            await settle { clock.sleeperCount == 1 }
            let count = taken.count
            clock.advance(by: .seconds(seconds))
            await settle { taken.count == count + 1 }
        }

        sampler.start(.signal) { taken.append($0) }
        #expect(taken.map(\.milliseconds) == [0], "before start returns")
        await advance(by: 1)
        await advance(by: 1)
        sampler.start(.release) { taken.append($0) }
        for step in [1, 1, 3, 5, 10, 10, 210] { await advance(by: step) }

        let signal = taken.filter { $0.countedFrom == .signal }.map(\.milliseconds)
        let release = taken.filter { $0.countedFrom == .release }.map(\.milliseconds)
        #expect(signal == [0, 1000, 2000], "the release drops the ones pending")
        #expect(release == [0, 1000, 2000, 5000, 10_000, 20_000, 30_000, 240_000])
        await settle { clock.sleeperCount == 0 && !sampler.isSampling }

        sampler.start(.signal) { taken.append($0) }
        await settle { clock.sleeperCount == 1 }
        let count = taken.count
        sampler.stop()
        clock.advance(by: .seconds(300))
        try await Task.sleep(for: .milliseconds(20))
        #expect(taken.count == count, "nothing after stop()")
    }

    @MainActor @Test func inTheBackgroundOnlyTheFirstReadingIsTaken() {
        let clock = ManualClock()
        var taken: [MemorySample] = []
        let sampler = MemorySampler(clock: clock) { Self.sample($0, $1, wired: 1) }
        sampler.start(.signal) { taken.append($0) }
        #expect(sampler.isSampling)
        sampler.start(.release, followsUp: false) { taken.append($0) }
        #expect(!sampler.isSampling && taken.map(\.countedFrom) == [.signal, .release])
    }

    @MainActor private func settle(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(condition())
    }

    // MARK: Preference and rules

    @Test func theReactionIsOnUntilTurnedOff() throws {
        try withDefaults { defaults in
            let preference = MemoryReactionPreference(defaults: defaults)
            #expect(preference.isOn)
            preference.isOn = false
            #expect(!MemoryReactionPreference(defaults: defaults).isOn)
        }
    }

    @Test func theBatteryStopsAtOnceOnlyForACriticalWhileItRuns() {
        func decision(_ level: MemoryEventLevel, cache: Bool, paused: Bool = false,
                      waiting: Bool = false) -> BatteryMemoryStop {
            BatteryMemoryStop.decision(level: level, cacheWasOn: cache, isPaused: paused, isWaiting: waiting)
        }
        #expect(decision(.warning, cache: true, waiting: true) == .stopNow, "it would run without the cache")
        #expect(decision(.warning, cache: false, waiting: true) == .goOn)
        #expect(decision(.critical, cache: false) == .stopNow)
        #expect(decision(.critical, cache: true) == .stopNow)
        #expect(decision(.critical, cache: false, paused: true) == .goOn)
        #expect(decision(.critical, cache: true, paused: true) == .stopAfterProbe)
        #expect(decision(.warning, cache: true) == .stopAfterProbe)
        #expect(decision(.warning, cache: false) == .goOn)
    }

    // MARK: Text

    private static let languages: [AppLanguage] = [.es, .en, .ko, .zhHans]

    private static func inAll(_ text: () -> String) -> [String] {
        languages.map { language in AppLanguage.$override.withValue(language) { text() } }
    }

    @Test func onlyRealWarningsNameIOS() {
        let texts: [(Bool) -> String] = [
            { MemoryPressureText.replyStopped(isManual: $0) },
            { MemoryPressureText.unloadedAfterWarning(isManual: $0) },
            { MemoryPressureText.serverUnloaded(isManual: $0) }, { MemoryPressureText.startInterrupted(isManual: $0) },
            { CapabilityText.stoppedForMemory(finished: 3, total: 9, isManual: $0) },
            { CapabilityText.nextLevelsNotRun(isManual: $0) },
        ]
        for text in texts {
            let (real, manual) = (Self.inAll { text(false) }, Self.inAll { text(true) })
            #expect(real.allSatisfy { $0.contains("iOS") }, "\(real)")
            #expect(manual.allSatisfy { !$0.contains("iOS") }, "\(manual)")
            #expect(Set(real + manual).count == 8, "\(real)")
        }
    }

    @Test func theNoticeSaysWhatHappenedToTheModelAndToTheCache() {
        func notice(_ level: MemoryEventLevel, _ outcome: BackgroundReleaseOutcome, cache: Bool) -> [String] {
            Self.inAll {
                MemoryPressureText.releaseNotice(level: level, outcome: outcome, cacheTurnedOff: cache, isManual: false)
            }
        }
        #expect(notice(.critical, .released, cache: false) == Self.inAll { MemoryPressureText.unloaded })
        #expect(notice(.critical, .released, cache: true).first
            == "El modelo se descargó de la memoria. Se cargará de nuevo con el próximo mensaje. "
            + "La caché de expertos queda desactivada para este modelo.")
        #expect(notice(.critical, .released, cache: true).last?.contains("。此模型的专家缓存已关闭。") == true)
        #expect(notice(.warning, .released, cache: true)
            == Self.inAll { MemoryPressureText.unloadedAfterWarning(isManual: false) })
        #expect(notice(.warning, .timedOut, cache: true).first?.hasPrefix("El modelo aún no ha liberado") == true)
    }

    @Test func theRowSaysTheResultOnlyOnceItIsKnown() {
        var entry = Self.entry(origin: .manual)
        func headline(launch: UUID = Self.launch) -> [String] {
            Self.inAll { MemoryPressureText.headline(entry, launchID: launch) }
        }
        #expect(headline().prefix(2) == ["Crítico (prueba manual) · descarga pendiente",
                                         "Critical (manual test) · unload pending"])
        #expect(headline(launch: UUID()).first == "Crítico (prueba manual) · la app terminó antes de descargar")
        entry.outcome = .released
        entry.milliseconds = 1200
        #expect(headline().first == "Crítico (prueba manual) · respuesta detenida y modelo descargado · 1,2 s")
        #expect(Set(headline()).count == 4)
        let logged = Self.entry(level: .warning, reaction: .none)
        #expect(MemoryPressureText.headline(logged, launchID: Self.launch).hasSuffix("solo anotado"))
        #expect(Set(Self.inAll { MemoryPressureText.detail(entry) }).count == 4)
    }

    @Test func aFigureIOSDoesNotGiveReadsAsNoData() {
        let text = Self.inAll { MemoryPressureText.figures(Self.sample(.release, 5000, wired: nil)) }
        #expect(text.first == "Descarga + 5,0 s: app 0,4 GB · disponible 2,1 GB · fija (todo el iPhone) sin datos · "
            + "libre (todo el iPhone) sin datos")
        #expect(text[1] == "Unload + 5.0 s: app 0.4 GB · available 2.1 GB · wired (whole iPhone) no data · "
            + "free (whole iPhone) no data")
    }
}

/// A suite of its own, removed afterwards.
func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let name = "tnx-memory-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    try body(defaults)
}
