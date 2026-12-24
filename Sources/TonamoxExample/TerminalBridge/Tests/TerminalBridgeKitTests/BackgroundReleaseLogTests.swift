import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct BackgroundReleaseLogTests {
    private static let launch = UUID()
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func entry(offset: TimeInterval = 0, launchID: UUID? = launch,
                              activity: BackgroundReleaseActivity? = .reply) -> BackgroundRelease {
        BackgroundRelease(launchID: launchID, startedAt: start.addingTimeInterval(offset), activity: activity,
                          availableBeforeBytes: 1_200_000_000)
    }

    private static func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "tnx-background-release-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private static func inBoth(_ text: () -> String?) -> [String?] {
        [AppLanguage.es, .en].map { language in AppLanguage.$override.withValue(language) { text() } }
    }

    @Test func twoReleasesKeepBothEntriesNewestFirst() throws {
        try Self.withDefaults { defaults in
            let (first, second) = (Self.entry(), Self.entry(offset: 60, activity: .load))
            var log = BackgroundReleaseLog.stored(in: defaults)
            log.begin(first)
            log.store(in: defaults)
            log = BackgroundReleaseLog.stored(in: defaults)
            log.begin(second)
            log.finish(first.id, outcome: .released, milliseconds: 340, availableAfterBytes: 7_900_000_000)
            log.store(in: defaults)
            let saved = BackgroundReleaseLog.stored(in: defaults).entries
            #expect(saved.map(\.id) == [second.id, first.id])
            #expect(saved.map(\.outcome) == [nil, .released])
            #expect(saved.map(\.milliseconds) == [nil, 340])
            #expect(saved.map(\.availableAfterBytes) == [nil, 7_900_000_000])
            #expect(saved.map(\.activity) == [.load, .reply])
        }
    }

    @Test func theLogStopsAtTenAndIgnoresAnEndForADroppedEntry() {
        var log = BackgroundReleaseLog()
        let entries = (0..<12).map { Self.entry(offset: TimeInterval($0)) }
        entries.forEach { log.begin($0) }
        #expect(log.entries.map(\.id) == entries.suffix(10).reversed().map(\.id))
        let before = log
        log.finish(entries[0].id, outcome: .released, milliseconds: 1, availableAfterBytes: nil)
        #expect(log == before)
    }

    @Test func anUnfinishedReleaseIsInProgressOnlyInItsOwnLaunch() {
        let entry = Self.entry()
        #expect(Self.inBoth { BackgroundReleaseText.outcome(entry, launchID: Self.launch) }
            == ["En curso", "In progress"])
        #expect(Self.inBoth { BackgroundReleaseText.outcome(entry, launchID: UUID()) }
            == ["La app terminó antes de acabar", "The app ended before it finished"])
    }

    @Test func textSaysHowItEndedAndWhatWasRunning() {
        let fast = Self.entry().finished(.released, milliseconds: 340, availableAfterBytes: 7_900_000_000)
        #expect(Self.inBoth { BackgroundReleaseText.outcome(fast, launchID: UUID()) }
            == ["Memoria liberada · 340 ms", "Memory freed · 340 ms"])
        #expect(Self.inBoth { BackgroundReleaseText.detail(fast) }
            == ["Durante una respuesta · memoria disponible: antes 1,2 GB, después 7,9 GB",
                "During a reply · available memory: before 1.2 GB, after 7.9 GB"])
        let slow = Self.entry(activity: .load).finished(.timedOut, milliseconds: 20_000, availableAfterBytes: nil)
        #expect(Self.inBoth { BackgroundReleaseText.outcome(slow, launchID: UUID()) }
            == ["Sin liberar del todo al agotarse la espera · 20,0 s",
                "Not fully freed when the wait ran out · 20.0 s"])
        #expect(Self.inBoth { BackgroundReleaseText.detail(slow) }
            == ["Durante la carga del modelo · memoria disponible: antes 1,2 GB",
                "During a model load · available memory: before 1.2 GB"])
        #expect(Self.inBoth { BackgroundReleaseText.title(fast) }.allSatisfy { $0?.contains("2027") == true })
    }

    @Test(arguments: [
        (BackgroundReleaseContext(hasLoadedModel: false, isLoading: false, isReplying: false), nil),
        // A remote reply with no model in memory: nothing to free.
        (BackgroundReleaseContext(hasLoadedModel: false, isLoading: false, isReplying: true), nil),
        (BackgroundReleaseContext(hasLoadedModel: true, isLoading: false, isReplying: false), .idle),
        (BackgroundReleaseContext(hasLoadedModel: true, isLoading: false, isReplying: true), .reply),
        (BackgroundReleaseContext(hasLoadedModel: false, isLoading: true, isReplying: true), .load),
        (BackgroundReleaseContext(hasLoadedModel: true, isLoading: true, isReplying: false), .load),
    ] as [(BackgroundReleaseContext, BackgroundReleaseActivity?)])
    func onlyAReleaseWithAModelIsLogged(_ context: BackgroundReleaseContext, _ expected: BackgroundReleaseActivity?) {
        #expect(context.loggedActivity == expected)
    }

    @Test func theSingleRecordOfEarlierBuildsIsImportedOnce() throws {
        try Self.withDefaults { defaults in
            defaults.set(["began": Self.start, "availableBefore": 1_200_000_000, "outcome": "released",
                          "milliseconds": 412, "availableAfter": 0] as [String: Any],
                         forKey: BackgroundReleaseLog.singleRecordKey)
            BackgroundReleaseLog.importSingleRecord(in: defaults)
            BackgroundReleaseLog.importSingleRecord(in: defaults)
            let saved = BackgroundReleaseLog.stored(in: defaults).entries
            let imported = try #require(saved.first)
            #expect(saved.count == 1)
            #expect(imported.startedAt == Self.start && imported.outcome == .released)
            #expect(imported.milliseconds == 412 && imported.availableBeforeBytes == 1_200_000_000)
            #expect(imported.availableAfterBytes == nil && imported.activity == nil && imported.launchID == nil)
            #expect(defaults.object(forKey: BackgroundReleaseLog.singleRecordKey) == nil)
        }
    }

    @Test func anImportedRecordWithoutAnOutcomeReadsAsAnEarlierLaunch() throws {
        try Self.withDefaults { defaults in
            defaults.set(["began": Self.start, "availableBefore": 0] as [String: Any],
                         forKey: BackgroundReleaseLog.singleRecordKey)
            BackgroundReleaseLog.importSingleRecord(in: defaults)
            let imported = try #require(BackgroundReleaseLog.stored(in: defaults).entries.first)
            #expect(Self.inBoth { BackgroundReleaseText.outcome(imported, launchID: Self.launch) }.first
                == "La app terminó antes de acabar")
            #expect(BackgroundReleaseText.detail(imported) == nil)
        }
    }

    @Test func damagedDataReadsAsEmptyAndAnUnknownEntryIsLeftOut() throws {
        #expect(BackgroundReleaseLog(data: Data("x".utf8)).entries.isEmpty)
        #expect(BackgroundReleaseLog(data: nil).entries.isEmpty)
        let known = String(decoding: try JSONEncoder().encode(Self.entry()), as: UTF8.self)
        let unknown = known.replacingOccurrences(of: "\"reply\"", with: "\"dream\"")
        #expect(BackgroundReleaseLog(data: Data("[\(unknown),\(known)]".utf8)).entries.count == 1)
    }
}
