import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct MeasurementTests {
    private typealias Script = ScriptedComparison

    // MARK: Start

    @Test func theFirstBlockerIsTheOneShown() {
        #expect(MeasurementState().blocker == nil)
        var present = Set(MeasurementBlocker.allCases)
        for expected in [MeasurementBlocker.chatBusy, .batteryRunning, .downloading, .webServer, .notActive,
                         .noLocalFile, .noExpertCache, .lowPower, .charging, .tooHot] {
            #expect(MeasurementState(present).blocker == expected)
            present.remove(expected)
        }
        #expect(present.isEmpty)
    }

    @Test func fiveTapsInThreeSecondsReveal() {
        let start = ContinuousClock.now
        func answers(every gap: Duration, count: Int) -> [Bool] {
            var taps = RevealTaps()
            return (0..<count).map { taps.tap(at: start + gap * $0) }
        }
        #expect(answers(every: .milliseconds(750), count: 5) == [false, false, false, false, true])
        #expect(answers(every: .seconds(1), count: 8).allSatisfy { !$0 })
        #expect(answers(every: .milliseconds(100), count: 10).filter { $0 }.count == 2)
    }

    @Test func aSlowReplyIsGivenUp() {
        let start = ContinuousClock.now
        var limits = ReplyTimeLimits(startedAt: start)
        #expect(!limits.isTooSlow(at: start + .seconds(600)) && limits.isTooSlow(at: start + .seconds(601)))
        limits.loaded(at: start + .seconds(500))
        limits.loaded(at: start + .seconds(700))
        #expect(!limits.isTooSlow(at: start + .seconds(800)) && limits.isTooSlow(at: start + .seconds(801)))
        limits.firstWord(at: start + .seconds(790))
        #expect(!limits.isTooSlow(at: start + .seconds(1_390)) && limits.isTooSlow(at: start + .seconds(1_391)))
    }

    @Test func aDropMayLeaveOneTwentieth() {
        #expect(PageDropRule.isDropped(residentBytes: 50, fileBytes: 1_000))
        #expect(!PageDropRule.isDropped(residentBytes: 51, fileBytes: 1_000))
        #expect(PageDropRule.isDropped(residentBytes: nil, fileBytes: 1_000))
    }

    // MARK: Trace and memory

    @Test func aTraceIsKnownByItsHeadAndNeverShrinks() {
        func state(_ sizes: [Int], head: String = "MCT1xx", wasStopped: Bool = false) -> ExpertTraceFacts.State {
            ExpertTraceFacts(date: Script.start, modelTitle: "Qwen4", setting: .cache(bytes: 2 << 30, reads: .mapped),
                             sizes: sizes, head: Data(head.utf8), wasStopped: wasStopped).state
        }
        #expect(state([10, 20, 20, 30]) == .complete)
        #expect(state([10, 20, 15, 30]) == .restarted)
        #expect(state([10, 20], wasStopped: true) == .overLimit)
        #expect(state([10, 20], head: "GGUF") == .notATrace)
        #expect(state([], head: "") == .notATrace)
    }

    private static func memoryEvent(wiredDrop: Int?) -> MemoryEventEntry {
        var entry = MemoryEventEntry(id: UUID(), launchID: Script.launch, startedAt: Script.start, origin: .manual,
                                     level: .critical, reaction: .stopAndRelease, reactionEnabled: true,
                                     activity: .idle, modelTitle: "Qwen4", expertCacheBytes: 2 << 30)
        let before = 4 << 30
        entry.samples = [(0, before), (240_000, wiredDrop.map { before - $0 })].map { time, wired in
            MemorySample(countedFrom: .release, milliseconds: time, footprintBytes: nil, availableBytes: nil,
                         wiredBytes: wired, freeBytes: nil)
        }
        return entry
    }

    @Test func theWiredDropIsComparedWithItsLimit() {
        #expect(MemoryDropRule.isReached(Self.memoryEvent(wiredDrop: MemoryDropRule.limitBytes)) == true)
        #expect(MemoryDropRule.isReached(Self.memoryEvent(wiredDrop: MemoryDropRule.limitBytes - 1)) == false)
        #expect(MemoryDropRule.isReached(Self.memoryEvent(wiredDrop: nil)) == nil)
        #expect(MeasurementText.wiredDrop(Self.memoryEvent(wiredDrop: 500_000_000))
                == "Memoria fija tras 4 min: bajó 0,5 GB, llega a 0,3 GiB")
        #expect(MeasurementText.wiredDrop(Self.memoryEvent(wiredDrop: -500_000_000))
                == "Memoria fija tras 4 min: subió 0,5 GB, no llega a 0,3 GiB")
        #expect(MeasurementText.wiredDrop(Self.memoryEvent(wiredDrop: nil))
                == "Memoria fija tras 4 min: sin comprobar")
    }

    // MARK: Results

    private static func results() throws -> MeasurementResults {
        var session = try Script.finished { load, isOn, prompt in
            Script.reply(prompt, speed: isOn ? 13 : 10, text: "Respuesta de la carga \(load)\n# no es un título")
        }
        var environment = InferenceEnvironment(engine: "llamaCpp")
        environment.fileName = "/var/mobile/Containers/Data/Qwen4.gguf"
        environment.osVersion = "27.3.0"
        session.environment = environment
        session.cacheMemoryEvent = memoryEvent(wiredDrop: 500_000_000)
        return MeasurementResults(
            storage: StorageTestTests.result([
                StoragePassResult(round: 0, kind: .fault4, bytes: 16_384_000, seconds: 0.012, cpuSeconds: 0.004,
                                  pageInsCounted: 1_000, residentBytesBefore: 0, failedPieces: 0, thermal: .nominal),
            ]),
            comparison: session, memory: memoryEvent(wiredDrop: nil),
            trace: ExpertTraceFacts(date: Script.start, modelTitle: "Qwen4",
                                    setting: .cache(bytes: 2 << 30, reads: .direct), sizes: [2_048],
                                    head: Data("MCT1".utf8), wasStopped: false))
    }

    @Test func theExportHoldsEveryFigureAndNoPath() throws {
        let results = try Self.results()
        for language in AppLanguage.allCases {
            try AppLanguage.$override.withValue(language) {
                let markdown = MeasurementExport.markdown(results, appVersion: "1.0 (42)", exportedAt: Script.start)
                #expect(!markdown.contains("/var/"))
                #expect(markdown.contains("Qwen4.gguf") && markdown.contains("27.3.0"))
                #expect(markdown.contains(FixedPrompt.setHash) && markdown.contains("seed 7"))
                #expect(markdown.components(separatedBy: "Respuesta de la carga").count == 17)
                #expect(!markdown.contains("\n\n\n"))
                let json = String(decoding: try MeasurementExport.json(results, appVersion: nil,
                                                                       exportedAt: Script.start), as: UTF8.self)
                #expect(!json.contains("/var/") && !json.contains("file:") && json.contains(FixedPrompt.setHash))
                #expect(json.contains(#""storagePagesCounted" : true"#) && json.contains(#""gain" : 1.3"#))
                #expect(json.contains(#""result" : "textDiffers""#))
            }
        }
        #expect(MeasurementExport.fileName(results, date: Script.start) == "tonamox-mediciones-qwen4-20270115-0800")
    }

    @Test func theExportShowsWhereTheRepliesDiffer() throws {
        let results = MeasurementResults(comparison: try Script.finished { load, _, prompt in
            Script.reply(prompt, text: load == 1 && prompt == .long ? "uno\n# tres" : "uno dos")
        })
        let markdown = MeasurementExport.markdown(results, appVersion: nil, exportedAt: Script.start)
        #expect(markdown.contains("- Largo · Carga 2 · con caché · Primera diferencia: carácter 4, « dos» / "
            + "«↵\\# tres»"))
        let json = String(decoding: try MeasurementExport.json(results, appVersion: nil, exportedAt: Script.start),
                          as: UTF8.self)
        #expect(json.contains(#""character" : 4"#) && json.contains(#""other" : "\n# tres""#))
    }

    @Test func pagesThatWereNotCheckedAreNamedInTheExport() throws {
        func exports(_ preparation: DropMethod, before: Int? = nil, after: Int? = nil) throws
            -> (markdown: String, json: String) {
            var session = Script.session(try Script.plan(preparation: preparation))
            session.begin(launchID: Script.launch, at: Script.start)
            session.updateOpenArm { ($0.residentBeforeDrop, $0.residentAfterDrop) = (before, after) }
            let results = MeasurementResults(comparison: session)
            return (MeasurementExport.markdown(results, appVersion: nil, exportedAt: Script.start),
                    String(decoding: try MeasurementExport.json(results, appVersion: nil, exportedAt: Script.start),
                           as: UTF8.self))
        }
        let unknown = try exports(.pageDrop)
        #expect(unknown.markdown.contains("- En memoria: antes sin comprobar, después sin comprobar"))
        #expect(unknown.json.contains(#""pagesChecked" : false"#))
        #expect(try exports(.pageDrop, before: 9_000, after: 0).json.contains(#""pagesChecked" : true"#))
        let restarted = try exports(.restart)
        #expect(!restarted.markdown.contains("En memoria") && !restarted.json.contains("pagesChecked"))
    }

    @Test func aVoidLoadIsNamedInTheExport() throws {
        var session = Script.session(try Script.plan())
        session.begin(launchID: Script.launch, at: Script.start)
        session.recover(launchID: UUID(), at: Script.start)
        let markdown = MeasurementExport.markdown(MeasurementResults(comparison: session), appVersion: nil,
                                                  exportedAt: Script.start)
        #expect(markdown.contains("No cuenta: la app se cerró"))
        #expect(markdown.contains("Aviso crítico con la caché: sin medir"))
    }

    @Test func eachKindIsKeptAloneAndOutOfTheBackup() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "measurement store " + UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MeasurementStore(directory: folder)
        #expect(store.load().isEmpty)
        let results = try Self.results()
        let session = try #require(results.comparison)
        #expect(store.save(session))
        #expect(store.save(try #require(results.storage)))
        #expect(store.save(try #require(results.trace)))
        #expect(store.load().comparison == session && store.load().memory == nil)
        #expect(store.load().storage == results.storage)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try Data("{".utf8).write(to: folder.appending(path: "storage.json"))
        #expect(store.load().storage == nil && store.load().comparison == session)
        store.deleteTrace()
        #expect(store.load().trace == nil && store.load().comparison != nil)
        store.deleteAll()
        #expect(store.load().isEmpty)
    }

    /// A locked phone refuses to open the file: it is still there, unlike one that is missing or damaged.
    @Test func aFileThatCannotBeOpenedIsNotAMissingResult() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "measurement store " + UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MeasurementStore(directory: folder)
        #expect(store.isReadable, "nothing saved yet")
        let session = Script.session(try Script.plan())
        #expect(store.save(session) && store.isReadable)
        try Data("{".utf8).write(to: folder.appending(path: "storage.json"))
        #expect(store.isReadable, "damaged, but it can be opened")

        let file = folder.appending(path: "comparison.json").path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        #expect(!store.isReadable && store.load().comparison == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        #expect(store.isReadable && store.load().comparison == session)
    }

    @Test func aFolderThatCannotBeWrittenSaysSo() throws {
        let store = MeasurementStore(directory: URL(filePath: "/dev/null/measurements"))
        #expect(!store.save(Script.session(try Script.plan())))
    }

    // MARK: Texts

    @Test func amountsAreCutAndNotRounded() {
        #expect(MeasurementText.decimal(1.249) == "1,24")
        #expect(MeasurementText.decimal(1.25) == "1,25")
        #expect(MeasurementText.decimal(0.05) == "0,05")
        #expect(MeasurementText.speed(nil) == "—")
    }

    @Test func theProgressNamesTheLoad() {
        #expect(MeasurementText.progress(position: 1, step: .resting(minutes: 6))
                == "Carga 2 de 4 · descanso, quedan 6 min")
        AppLanguage.$override.withValue(.zhHans) {
            #expect(MeasurementText.progress(position: 1, step: .resting(minutes: 6))
                    == "第2次加载（共4次） · 休息中，剩余6分钟")
        }
    }

    @Test func everyReasonHasItsOwnText() {
        for language in AppLanguage.allCases {
            AppLanguage.$override.withValue(language) {
                let texts = ArmVoid.allCases.map(MeasurementText.void)
                    + MeasurementBlocker.allCases.map(MeasurementText.blocker)
                #expect(Set(texts).count == texts.count && !texts.contains(""))
            }
        }
    }
}
