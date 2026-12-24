import Foundation
import Testing
@testable import TerminalBridgeKit

/// Scripted comparisons: nothing here loads a model.
enum ScriptedComparison {
    static let launch = UUID()
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let bytes = 2 << 30

    static func plan(_ reads: ExpertCacheSetting.ReadMode = .direct,
                     preparation: DropMethod = .pageDrop) throws -> ComparisonPlan {
        try #require(ComparisonPlan(modelID: "file:/var/mobile/Qwen4.gguf", modelTitle: "Qwen4",
                                    setting: .cache(bytes: bytes, reads: reads), preparation: preparation))
    }

    static func session(_ plan: ComparisonPlan) -> ComparisonSession {
        ComparisonSession(plan: plan, launchID: launch, createdAt: start)
    }

    static func reply(_ prompt: FixedPrompt, speed: Double = 10, firstWord: Double = 2, text: String = "igual",
                      tokens: Int = 128) -> ComparisonReply {
        ComparisonReply(prompt: prompt, text: text, perf: ProbePerf(
            source: .measured, backend: "llamaCpp", timeToFirstToken: firstWord, prefillTokensPerSecond: nil,
            decodeTokensPerSecond: speed, promptTokens: 40, generatedTokens: tokens))
    }

    static func proof(isOn: Bool, at date: Date, window: Int? = 2_048) -> ArmEngineState {
        guard isOn else {
            return ArmEngineState(requestedBytes: nil, reads: nil, allocatedBytes: nil, contextWindow: window,
                                  lastUse: nil)
        }
        return ArmEngineState(requestedBytes: bytes, reads: "direct", allocatedBytes: bytes, contextWindow: window,
                              lastUse: .init(recordedAt: date, wasUsed: true, hits: 90, misses: 10, directReadBytes: 5))
    }

    /// Four loads; `reply` gets the number of the load and whether it had the option.
    static func finished(_ reply: (Int, Bool, FixedPrompt) -> ComparisonReply) throws -> ComparisonSession {
        var session = session(try plan())
        for load in 0..<ComparisonSession.order.count {
            session.begin(launchID: launch, at: start)
            let isOn = try #require(session.arms.last).isOn
            for prompt in FixedPrompt.allCases { session.record(reply(load, isOn, prompt), at: start) }
            session.finishArm(proof(isOn: isOn, at: start), at: start)
        }
        return session
    }
}

@Suite struct ComparisonSessionTests {
    private typealias Script = ScriptedComparison

    private static func open(_ session: inout ComparisonSession) {
        session.begin(launchID: Script.launch, at: Script.start)
    }

    private static func complete(_ session: inout ComparisonSession, proof: ArmEngineState?) {
        for prompt in FixedPrompt.allCases { session.record(Script.reply(prompt), at: Script.start) }
        session.finishArm(proof, at: Script.start)
    }

    /// Runs the first load, without the option, so that the next one has it.
    private static func sessionBeforeOption(_ reads: ExpertCacheSetting.ReadMode = .direct) throws
        -> ComparisonSession {
        var session = Script.session(try Script.plan(reads))
        open(&session)
        complete(&session, proof: Script.proof(isOn: false, at: Script.start))
        #expect(session.next == .prepare(position: 1, isOn: true))
        return session
    }

    @Test func theOptionRunsInTheMiddle() throws {
        let session = try Script.finished { _, _, prompt in Script.reply(prompt) }
        #expect(session.arms.map(\.isOn) == [false, true, true, false])
        #expect(session.next == .over(.finished))
        #expect(ComparisonPlan(modelID: "a", modelTitle: "a", setting: .off, preparation: .pageDrop) == nil)
    }

    /// The figures of each of these loads look fine: only the engine's own state tells.
    @Test func aLoadWithoutTheExpectedStateIsVoid() throws {
        let now = Script.start
        func state(requested: Int? = Script.bytes, reads: String? = "direct", allocated: Int? = Script.bytes,
                   usedAt: Date = Script.start, wasUsed: Bool = true, direct: Int? = 5,
                   failed: Bool = false) -> ArmEngineState {
            ArmEngineState(requestedBytes: requested, reads: reads, allocatedBytes: allocated, contextWindow: 2_048,
                           lastUse: .init(recordedAt: usedAt, wasUsed: wasUsed, directReadBytes: direct,
                                          directReadsFailed: failed))
        }
        let cases: [(ExpertCacheSetting.ReadMode, ArmEngineState?, ArmVoid?)] = [
            (.direct, state(), nil),
            (.direct, nil, .noProof),
            (.direct, state(requested: nil), .noProof),
            (.direct, state(requested: 3 << 30), .wrongOption),
            (.direct, state(reads: "mapped"), .wrongOption),
            (.direct, state(allocated: 0), .noProof),
            (.direct, state(allocated: nil), .noProof),
            (.direct, state(usedAt: now - 1), .noProof),
            (.direct, state(wasUsed: false), .noProof),
            (.direct, state(direct: 0), .noProof),
            (.direct, state(failed: true), .noProof),
            (.mapped, state(reads: "mapped", direct: 0), nil),
            (.mapped, state(reads: "mapped"), .wrongOption),
            (.automatic, state(reads: "automatic", direct: nil), nil),
        ]
        for (index, (reads, proof, expected)) in cases.enumerated() {
            var session = try Self.sessionBeforeOption(reads)
            Self.open(&session)
            Self.complete(&session, proof: proof)
            #expect(session.arms.last?.void == expected, "case \(index)")
            #expect(session.countingArms.count == (expected == nil ? 2 : 1), "case \(index)")
        }
    }

    @Test func aLoadWithoutTheOptionMustNotHaveIt() throws {
        let cases: [(ArmEngineState?, ArmVoid)] = [
            (nil, .noProof),
            (Script.proof(isOn: true, at: Script.start), .wrongOption),
            (ArmEngineState(requestedBytes: nil, reads: nil, allocatedBytes: nil, contextWindow: 2_048,
                            lastUse: .init(recordedAt: Script.start, wasUsed: true)), .wrongOption),
        ]
        for (proof, expected) in cases {
            var session = Script.session(try Script.plan())
            Self.open(&session)
            Self.complete(&session, proof: proof)
            #expect(session.arms.last?.void == expected)
        }
        // A use kept from an earlier day says nothing about this load.
        var session = Script.session(try Script.plan())
        Self.open(&session)
        Self.complete(&session, proof: ArmEngineState(
            requestedBytes: nil, reads: nil, allocatedBytes: nil, contextWindow: 2_048,
            lastUse: .init(recordedAt: Script.start - 60, wasUsed: true)))
        #expect(session.countingArms.count == 1)
    }

    /// Without a common window the load with the cache would reserve fewer tokens, and its figures would look better.
    @Test(arguments: [(1_024, .otherWindow), (nil, .noProof), (2_048, nil)] as [(Int?, ArmVoid?)])
    func everyLoadHasTheSameWindow(window: Int?, expected: ArmVoid?) throws {
        var session = try Self.sessionBeforeOption()
        Self.open(&session)
        Self.complete(&session, proof: Script.proof(isOn: true, at: Script.start, window: window))
        #expect(session.arms.last?.void == expected)
        #expect(session.next == .prepare(position: expected == nil ? 2 : 1, isOn: true))
    }

    @Test func theFirstWindowIsKept() throws {
        var session = Script.session(try Script.plan())
        session.fixContextWindow(2_048)
        session.fixContextWindow(4_096)
        #expect(session.contextWindow == 2_048)
        let copy = try JSONDecoder().decode(ComparisonSession.self, from: JSONEncoder().encode(session))
        #expect(copy.contextWindow == 2_048)
    }

    // MARK: Memory events

    private static func event(_ reaction: MemoryEventReaction, origin: MemoryEventOrigin = .pressureSource,
                              signals: Int = 1, at date: Date = Script.start,
                              launch: UUID = Script.launch) -> MemoryEventEntry {
        MemoryEventEntry(id: UUID(), launchID: launch, startedAt: date, origin: origin, level: .critical,
                         reaction: reaction, reactionEnabled: true, signalCount: signals, activity: .load,
                         modelTitle: "Qwen4", expertCacheBytes: nil)
    }

    /// A load that a critical event cancels only reports a failed reply, and would be repeated.
    @Test func aLoadCutByAMemoryEventIsNotAFailedReply() throws {
        let cases: [(MemoryEventEntry, count: Int, ArmVoid)] = [
            (Self.event(.stopAndRelease), 1, .memoryReaction),
            (Self.event(.releaseAfterReplies), 1, .memoryReaction),
            (Self.event(.none), 1, .replyFailed),
            (Self.event(.stopAndRelease, origin: .manual), 0, .replyFailed),
            (Self.event(.stopAndRelease, origin: .manual, signals: 2), 1, .memoryReaction),
            (Self.event(.stopAndRelease, at: Script.start - 1), 0, .replyFailed),
            (Self.event(.stopAndRelease, launch: UUID()), 0, .replyFailed),
        ]
        for (index, (entry, count, expected)) in cases.enumerated() {
            let events = LoadMemoryEvents([entry], launchID: Script.launch, since: Script.start)
            #expect(events.entries.count == count, "case \(index)")
            #expect(events.reason(for: .replyFailed) == expected, "case \(index)")
        }
        var session = Script.session(try Script.plan())
        Self.open(&session)
        session.voidArm(LoadMemoryEvents([Self.event(.stopAndRelease)], launchID: Script.launch, since: Script.start)
            .reason(for: .replyFailed), at: Script.start)
        #expect(session.next == .over(.memory))
    }

    @Test func aVoidLoadIsRepeatedInItsPlaceOnce() throws {
        var session = try Self.sessionBeforeOption()
        Self.open(&session)
        session.voidArm(.hot, at: Script.start)
        #expect(session.next == .prepare(position: 1, isOn: true))
        Self.open(&session)
        #expect(session.arms.last?.attempt == 2)
        session.voidArm(.leftApp, at: Script.start)
        #expect(session.next == .over(.repeatedVoid))
        Self.open(&session)
        #expect(session.arms.count == 3)
    }

    @Test func aReplyMissingVoidsTheLoad() throws {
        var session = Script.session(try Script.plan())
        Self.open(&session)
        session.record(Script.reply(.short), at: Script.start)
        session.finishArm(Script.proof(isOn: false, at: Script.start), at: Script.start)
        #expect(session.arms.last?.void == .replyFailed)
    }

    @Test func aClosureWithTheOptionEndsTheComparison() throws {
        var session = try Self.sessionBeforeOption()
        Self.open(&session)
        session.recover(launchID: Script.launch, at: Script.start)
        #expect(session.ending == nil, "the same launch is still running")
        session.recover(launchID: UUID(), at: Script.start)
        #expect(session.next == .over(.closedWithOption))
    }

    @Test func aClosureWithoutTheOptionRepeatsTheLoad() throws {
        var session = Script.session(try Script.plan())
        Self.open(&session)
        session.recover(launchID: UUID(), at: Script.start)
        #expect(session.arms.last?.void == .appClosed)
        #expect(session.next == .prepare(position: 0, isOn: false))
    }

    @Test func aClosureDuringTheRestLosesNothing() throws {
        var session = try Self.sessionBeforeOption()
        let before = session
        session.recover(launchID: UUID(), at: Script.start)
        #expect(session == before)
    }

    @Test func someVoidsEndIt() throws {
        for (why, ending) in [(ArmVoid.memoryReaction, ComparisonEnding.memory), (.tooSlow, .tooSlow),
                              (.stopped, .stopped)] {
            var session = Script.session(try Script.plan())
            Self.open(&session)
            session.voidArm(why, at: Script.start)
            #expect(session.next == .over(ending))
        }
        var short = Script.session(try Script.plan())
        Self.open(&short)
        short.record(Script.reply(.short, tokens: 31), at: Script.start)
        #expect(short.next == .over(.tooShort))
        var hot = Script.session(try Script.plan())
        Self.open(&hot)
        hot.end(.tooHot, at: Script.start)
        #expect(hot.next == .over(.tooHot) && hot.arms.last?.void == .hot)
    }

    @Test func aRestartIsAskedBeforeEveryLoad() throws {
        var session = Script.session(try Script.plan(preparation: .restart))
        #expect(session.needsRestart(launchID: Script.launch))
        let second = UUID()
        #expect(!session.needsRestart(launchID: second))
        session.begin(launchID: second, at: Script.start)
        Self.complete(&session, proof: Script.proof(isOn: false, at: Script.start))
        #expect(session.needsRestart(launchID: second) && !session.needsRestart(launchID: UUID()))
        #expect(!Script.session(try Script.plan()).needsRestart(launchID: Script.launch))
    }

    @Test func theJournalSurvivesEveryStep() throws {
        func check(_ session: ComparisonSession) throws {
            let data = try JSONEncoder().encode(session)
            #expect(try JSONDecoder().decode(ComparisonSession.self, from: data) == session)
        }
        var session = try Self.sessionBeforeOption()
        try check(session)
        session.environment = InferenceEnvironment(engine: "llamaCpp")
        Self.open(&session)
        session.updateOpenArm { $0.load = ModelLoadFigures(seconds: 12.25) }
        try check(session)
        session.record(Script.reply(.short), at: Script.start)
        try check(session)
        session.voidArm(.hot, at: Script.start)
        try check(session)
        session.end(.stopped, at: Script.start)
        try check(session)
        #expect(session.arms[1].load?.seconds == 12.25)
        #expect(session.plan.setting == .cache(bytes: 2 << 30, reads: .direct))
    }

    // MARK: Fixed messages

    @Test func theLongMessageFitsTheSmallestContext() {
        let text = FixedPrompt.long.text
        #expect(text.count / 4 > 300)
        #expect(text.count / 2 < 1_900)
        #expect(text.contains("09:05:07 cola-2 aviso: 215 trabajos en espera, 4 reintentos, latencia 105 ms\n"))
        #expect(FixedPrompt.medium.text == FixedPrompt.mediumAgain.text)
    }

    /// Another text is another measurement: change the hash only when that is intended.
    @Test func theSetHasAFixedHash() {
        #expect(FixedPrompt.setHash == "c43210c210223cb6")
        for language in AppLanguage.allCases {
            AppLanguage.$override.withValue(language) {
                #expect(FixedPrompt.short.text.hasPrefix("Explica en un párrafo"))
            }
        }
    }
}
