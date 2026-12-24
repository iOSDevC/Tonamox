import XCTest
@testable import TonamoxCore

/// ``TaskOrchestrator/offerStep(_:question:settings:consent:)`` over fakes only.
@MainActor
final class TaskRemoteStepTests: XCTestCase {

    private let confidentDraft = String(repeating: "A thorough, confident and complete answer. ", count: 4)
    private let review = PlanStep(
        id: "review", role: .review, engine: .localWithHandoff, inputs: [.output(of: "draft")], allowsEgress: true)
    private var question = ""
    private var store = TaskContextStore()
    private var executor = ScriptedTaskExecutor(replies: "LOCAL")

    override func setUp() async throws {
        // ResponseCache is process-wide; a unique question keeps tests from answering each other.
        question = "What changed? \(UUID().uuidString)"
        store = TaskContextStore()
        executor = ScriptedTaskExecutor(replies: "LOCAL")
    }

    private func lan(_ provider: ScriptedTaskProvider) -> RemoteTarget {
        RemoteTarget(provider: provider, modelID: "fake", contextLength: 8192, origin: .localNetwork(.llamaServer))
    }

    private func cloud(_ provider: ScriptedTaskProvider) -> RemoteTarget {
        RemoteTarget(provider: provider, modelID: "fake", contextLength: 8192, origin: .cloud)
    }

    private func settings(
        _ target: RemoteTarget?, policy: EscalationPolicy = EscalationPolicy(mode: .askEachTime)
    ) -> TaskRunSettings {
        TaskRunSettings(policy: policy, handoffTarget: target, localBudget: EngineBudget(contextWindow: 8192),
                        maxTokens: 200)
    }

    private func orchestrator(
        breakers: CircuitBreakerRegistry? = nil, ledger: CostLedger? = nil
    ) -> TaskOrchestrator {
        TaskOrchestrator(store: store, executor: executor, escalator: HybridEscalator(ledger: ledger ?? CostLedger()),
                         breakers: breakers)
    }

    @discardableResult
    private func addDraft(_ text: String? = nil, floor: EntryLabels = .trustedShareable) async throws -> TaskEntry {
        try await store.addOutput(
            text ?? confidentDraft, from: .local(engine: "fake-local"), stepID: "draft", readFrom: [], floor: floor)
    }

    private func assertNoLocalRun(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) async {
        let runs = await executor.runs.count
        XCTAssertEqual(runs, 0, message, file: file, line: line)
    }

    // MARK: - Asking

    func testAConfidentDraftIsStillOfferedAndItsReviewStored() async throws {
        let provider = ScriptedTaskProvider(.answer("REVIEWED"))
        let draft = try await addDraft()
        let gate = RecordingTaskGate()
        let runner = orchestrator()
        let result = try await runner.offerStep(
            review, question: question, settings: settings(lan(provider)), consent: gate)

        guard case .sent(let output, false) = result.disposition else { return XCTFail("\(result.disposition)") }
        XCTAssertEqual(output.text, "REVIEWED")
        XCTAssertEqual(output.origin, .remote(provider: "test.scripted", model: "fake"))
        XCTAssertEqual(output.derivedFrom, [draft.id])
        XCTAssertEqual(result.consent, .approved)
        XCTAssertEqual(gate.requests.map(\.stepID), ["review"])
        XCTAssertEqual(gate.requests.first?.egress, result.egress)
        XCTAssertEqual(gate.requests.first?.offer.reason, .userRequested)
        XCTAssertEqual(provider.requests.first?.messages.last?["content"], result.egress?.payload.userMessage)
        XCTAssertEqual(runner.tally.calls.count, 1)
        XCTAssertEqual(result.costRecord?.id, runner.tally.calls.first?.ledgerRecord?.id)
        let egress = await store.entry(draft.id)?.egress.count
        XCTAssertEqual(egress, 1)
        await assertNoLocalRun()
    }

    func testAnAutomaticPolicyStillAsksForTheLAN() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        let gate = RecordingTaskGate(.declined)
        let result = try await orchestrator().offerStep(
            review, question: question,
            settings: settings(lan(provider), policy: EscalationPolicy(mode: .autoWithConsentMemory)), consent: gate)

        XCTAssertEqual(gate.requests.count, 1)
        XCTAssertEqual(result.disposition, .kept(.declined))
        XCTAssertEqual(provider.calls, 0)
    }

    func testDeclinedSendsNothingAndRunsNothingLocally() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        let runner = orchestrator()
        let result = try await runner.offerStep(
            review, question: question, settings: settings(lan(provider)), consent: RecordingTaskGate(.declined))

        XCTAssertEqual(result.disposition, .kept(.declined))
        XCTAssertEqual(result.consent, .declined)
        XCTAssertFalse(result.wasCalled)
        XCTAssertEqual(provider.calls, 0)
        XCTAssertTrue(runner.tally.calls.isEmpty)
        await assertNoLocalRun()
    }

    func testNotAskedIsNotADecline() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        let result = try await orchestrator().offerStep(
            review, question: question, settings: settings(lan(provider)), consent: RecordingTaskGate(.notAsked))
        XCTAssertEqual(result.disposition, .kept(.consentUnavailable))
        XCTAssertEqual(result.consent, .notAsked)
        XCTAssertEqual(provider.calls, 0)
    }

    func testNotRequiredSendsAnUntaintedStepOnly() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        let untainted = try await orchestrator().offerStep(
            review, question: question, settings: settings(lan(provider)), consent: RecordingTaskGate(.notRequired))
        XCTAssertEqual(untainted.consent, .notRequired)
        XCTAssertEqual(provider.calls, 1)

        try await addDraft(floor: EntryLabels(trustLevel: .untrusted))
        let gate = RecordingTaskGate(.notRequired)
        let tainted = try await orchestrator().offerStep(
            review, question: question, settings: settings(lan(provider)), consent: gate)
        XCTAssertEqual(gate.requests.map(\.isTainted), [true])
        XCTAssertEqual(tainted.disposition, .kept(.declined))
        XCTAssertEqual(tainted.consent, .declined)
        XCTAssertEqual(provider.calls, 1, "no gate can wave a tainted call through")
    }

    // MARK: - Exits before the question

    func testEachRefusalReachesNeitherTheGateNorTheProvider() async throws {
        let provider = ScriptedTaskProvider(id: "test.priced")
        try await addDraft()
        let ledger = CostLedger()
        ledger.setPrice(
            TokenPrice(inputUSDPerMillion: 1_000_000, outputUSDPerMillion: 1_000_000), provider: "test.priced")
        let cases: [(UserRequestRefusal, EscalationPolicy, Bool)] = [
            (.policyOff, EscalationPolicy(mode: .off, allowCloud: true), true),
            (.cloudNotAllowed, EscalationPolicy(mode: .askEachTime), true),
            (.offline, EscalationPolicy(mode: .askEachTime, allowCloud: true), false),
            (.overCostCap, EscalationPolicy(mode: .askEachTime, allowCloud: true), true),
        ]
        let gate = RecordingTaskGate()
        for (refusal, policy, online) in cases {
            let runner = orchestrator(ledger: ledger)
            runner.isOnline = { online }
            let result = try await runner.offerStep(
                review, question: question, settings: settings(cloud(provider), policy: policy), consent: gate)
            XCTAssertEqual(result.disposition, .kept(.refused(refusal)))
            XCTAssertEqual(result.consent, .notAsked)
            XCTAssertNotNil(result.egress)
        }
        XCTAssertTrue(gate.requests.isEmpty)
        XCTAssertEqual(provider.calls, 0)
    }

    func testNoTargetAsksNothing() async throws {
        try await addDraft()
        let gate = RecordingTaskGate()
        let result = try await orchestrator().offerStep(
            review, question: question, settings: settings(nil), consent: gate)
        XCTAssertEqual(result.disposition, .kept(.noTarget))
        XCTAssertNil(result.egress)
        XCTAssertTrue(gate.requests.isEmpty)
        await assertNoLocalRun()
    }

    func testAnOpenBreakerAsksNothing() async throws {
        let provider = ScriptedTaskProvider()
        let now = Date(timeIntervalSince1970: 1_000_000)
        let breakers = CircuitBreakerRegistry(clock: { now })
        try await open(breakers, CircuitBreakerKey(lan(provider)))
        try await addDraft()
        let gate = RecordingTaskGate()
        let result = try await orchestrator(breakers: breakers).offerStep(
            review, question: question, settings: settings(lan(provider)), consent: gate)
        XCTAssertEqual(result.disposition, .kept(.breakerOpen(until: now.addingTimeInterval(120))))
        XCTAssertTrue(gate.requests.isEmpty)
        XCTAssertEqual(provider.calls, 0)
    }

    func testAStepThatMayNotLeaveIsNeverSent() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        let gate = RecordingTaskGate()
        let local = PlanStep(id: "review", role: .review, inputs: [.output(of: "draft")], allowsEgress: true)
        let result = try await orchestrator().offerStep(
            local, question: question, settings: settings(lan(provider)), consent: gate)
        XCTAssertEqual(result.disposition, .kept(.egressNotAllowed))

        let noEgress = PlanStep(id: "review", role: .review, engine: .localWithHandoff, inputs: [.output(of: "draft")])
        do {
            _ = try await orchestrator().offerStep(
                noEgress, question: question, settings: settings(lan(provider)), consent: gate)
            XCTFail("a handoff step without egress must be refused")
        } catch let error as OrchestrationPlan.PlanError {
            XCTAssertEqual(error, .handoffWithoutEgress("review"))
        }
        XCTAssertTrue(gate.requests.isEmpty)
        XCTAssertEqual(provider.calls, 0)
    }

    func testTheTrifectaIsRefused() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft(floor: EntryLabels(trustLevel: .untrusted, sensitivityLevel: .private))
        do {
            _ = try await orchestrator().offerStep(
                review, question: question, settings: settings(lan(provider)), consent: RecordingTaskGate())
            XCTFail("untrusted + private + egress must be refused")
        } catch let violation as TrifectaGuard.Violation {
            XCTAssertEqual(violation, .trifecta(step: "review", channels: [.remoteEngine]))
        }
        XCTAssertEqual(provider.calls, 0)
    }

    // MARK: - Breaker slots and cancellation

    func testEveryExitWithoutAVerdictFreesTheProbe() async throws {
        try await addDraft(floor: EntryLabels(trustLevel: .untrusted))
        await assertProbeFreed("declined", gate: makeGate(.declined))
        await assertProbeFreed("not asked", gate: makeGate(.notAsked))
        await assertProbeFreed("tainted, not required", gate: makeGate(.notRequired))
        await assertProbeFreed("cancelled before asking", cancelsFirst: true)
        await assertProbeFreed("cancelled while asking", gate: makeGate(.approved, cancels: true))
        // An error that counts against the target when the task was not cancelled.
        await assertProbeFreed(
            "cancelled while sending", .cancelAfterOutput(URLError(.networkConnectionLost)))
    }

    /// Runs one probe on a fresh breaker and checks that its slot was given back unjudged.
    private func assertProbeFreed(
        _ exit: String, _ script: ScriptedTaskProvider.Script = .answer("REMOTE"), gate: RecordingTaskGate? = nil,
        cancelsFirst: Bool = false, line: UInt = #line
    ) async {
        let run = settings(lan(ScriptedTaskProvider(script)))
        let clock = SteppedClock()
        let breakers = CircuitBreakerRegistry(clock: clock.read)
        let key = CircuitBreakerKey(lan(ScriptedTaskProvider(script)))
        do {
            try await open(breakers, key)
            clock.advance(by: 120)
            _ = try await offerInItsOwnTask(
                orchestrator(breakers: breakers), run, gate: gate ?? makeGate(.approved), cancelsFirst: cancelsFirst)
        } catch {
            XCTFail("\(exit): \(error)", line: line)
        }
        let phase = await breakers.state(for: key).current
        XCTAssertEqual(phase, .open(until: SteppedClock.start.addingTimeInterval(120)), exit, line: line)
    }

    func testCancelDuringTheGateIsStoppedWhateverItAnswers() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        let runner = orchestrator()
        let run = settings(lan(provider))
        for answer in [EgressConsentResult.approved, .declined, .notAsked, .notRequired] {
            let result = try await offerInItsOwnTask(runner, run, gate: makeGate(answer, cancels: true))
            XCTAssertEqual(result.disposition, .stopped, "\(answer)")
            XCTAssertEqual(result.consent, .notAsked)
            XCTAssertNotNil(result.egress)
        }
        XCTAssertEqual(provider.calls, 0)
        XCTAssertTrue(runner.tally.calls.isEmpty)
        await assertNoLocalRun()
    }

    func testAnAlreadyCancelledTaskIsNotAsked() async throws {
        try await addDraft()
        let runner = orchestrator()
        let run = settings(lan(ScriptedTaskProvider()))
        let gate = RecordingTaskGate()
        let result = try await offerInItsOwnTask(runner, run, gate: gate, cancelsFirst: true)
        XCTAssertEqual(result.disposition, .stopped)
        XCTAssertTrue(gate.requests.isEmpty)
    }

    func testCancelDuringTheCallIsStoppedAndStillAccounted() async throws {
        let provider = ScriptedTaskProvider(.cancelAfterOutput(URLError(.cancelled)))
        let draft = try await addDraft()
        let runner = orchestrator()
        let run = settings(lan(provider))
        let result = try await offerInItsOwnTask(runner, run, gate: makeGate(.approved))

        XCTAssertEqual(result.disposition, .stopped)
        XCTAssertNil(result.failure)
        XCTAssertNotNil(result.egress)
        XCTAssertTrue(result.wasCalled)
        XCTAssertNotNil(result.costRecord)
        XCTAssertEqual(runner.tally.calls.first?.ledgerRecord?.id, result.costRecord?.id)
        let egress = await store.entry(draft.id)?.egress.count
        XCTAssertEqual(egress, 1, "the request may have left the device")
        await assertNoLocalRun()
    }

    func testACallWithNoOutputStillCountsWithAnUnknownCost() async throws {
        try await addDraft()
        let runner = orchestrator()
        let stopped = try await offerInItsOwnTask(
            runner, settings(lan(ScriptedTaskProvider(.cancelBeforeOutput(URLError(.cancelled))))),
            gate: makeGate(.approved))
        XCTAssertEqual(stopped.disposition, .stopped)
        XCTAssertNil(stopped.costRecord)
        XCTAssertEqual(runner.tally.calls.count, 1, "the request may have left the device")

        let refused = try await runner.offerStep(
            review, question: question,
            settings: settings(lan(ScriptedTaskProvider(.fail(TonamoxError.remoteFailed(401, ""))))),
            consent: RecordingTaskGate())
        XCTAssertEqual(refused.disposition, .kept(.remoteFailed))
        XCTAssertEqual(runner.tally.calls.count, 2)
        XCTAssertEqual(runner.tally.unknownCostCount, 2)
        XCTAssertEqual(runner.tally.cachedCount, 0)
    }

    func testRunStepStartsNoLocalWorkAfterACancelledGate() async throws {
        await store.add(String(repeating: "The figures rose in every region. ", count: 60), from: .user)
        let step = PlanStep(id: "answer", role: .answer, engine: .localWithHandoff, inputs: [.userRequest],
                            allowsEgress: true)
        let runner = orchestrator()
        var run = settings(lan(ScriptedTaskProvider()))
        run.localBudget = EngineBudget(contextWindow: 200)
        let final = run, asked = question
        let outcome = await Task { @MainActor in
            try await runner.runStep(step, question: asked, settings: final, consent: CancellingConsentGate())
        }.result
        XCTAssertThrowsError(try outcome.get()) { XCTAssertTrue($0 is CancellationError) }
        await assertNoLocalRun()
    }

    func testRunStepStartsNoLocalWorkInACancelledTask() async throws {
        let step = PlanStep(id: "draft", role: .draft, inputs: [])
        let runner = orchestrator()
        let run = settings(nil), asked = question
        let outcome = await Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await runner.runStep(step, question: asked, settings: run, consent: DenyingConsentGate())
        }.result
        XCTAssertThrowsError(try outcome.get()) { XCTAssertTrue($0 is CancellationError) }
        await assertNoLocalRun()
    }

    // MARK: - Answers and failures

    func testTheFailureIsExposedAndCountsAgainstTheBreaker() async throws {
        let provider = ScriptedTaskProvider(.failAfterOutput(TonamoxError.remoteFailed(503, "busy")))
        let breakers = CircuitBreakerRegistry()
        try await addDraft()
        let runner = orchestrator(breakers: breakers)
        let gate = RecordingTaskGate()
        for _ in 0..<3 {
            let result = try await runner.offerStep(
                review, question: question, settings: settings(lan(provider)), consent: gate)
            XCTAssertEqual(result.disposition, .kept(.remoteFailed))
            guard case .remoteFailed(503, _)? = result.failure as? TonamoxError else {
                return XCTFail("the provider's error is not exposed")
            }
            XCTAssertNotNil(result.costRecord, "output was streamed, so the call was billed")
        }
        XCTAssertEqual(runner.tally.calls.count, 3)
        guard case .open = await breakers.state(for: CircuitBreakerKey(lan(provider))).current else {
            return XCTFail("three failures open the breaker")
        }
    }

    func testBlankAndReasoningOnlyAnswersAreEmptyButAccounted() async throws {
        let draft = try await addDraft()
        let provider = ScriptedTaskProvider(
            .answer("  \n"), .answer("\u{2003}"), .answer("<think>only thoughts</think>\n"), .answer("<think>never closed"))
        var run = settings(lan(provider))
        run.usesResponseCache = false
        let runner = orchestrator()
        let gate = RecordingTaskGate()
        for count in 1...4 {
            let result = try await runner.offerStep(review, question: question, settings: run, consent: gate)
            XCTAssertEqual(result.disposition, .kept(.emptyAnswer), "answer \(count)")
            XCTAssertFalse(result.isFromCache)
            XCTAssertEqual(runner.tally.calls.count, count)
            XCTAssertNotNil(result.costRecord)
        }
        let egress = await store.entry(draft.id)?.egress.count
        XCTAssertEqual(egress, 4)
        let stored = await store.entries.count
        XCTAssertEqual(stored, 1)
    }

    func testAReasoningOnlyAnswerIsNotCached() async throws {
        for thoughts in ["<think>never closed", "<think>only thoughts</think>\n"] {
            store = TaskContextStore()
            try await addDraft()
            let provider = ScriptedTaskProvider(id: "test.\(UUID().uuidString)", .answer(thoughts), .answer("Final text."))
            let runner = orchestrator()
            let gate = RecordingTaskGate()
            let run = settings(lan(provider))
            let first = try await runner.offerStep(review, question: question, settings: run, consent: gate)
            XCTAssertEqual(first.disposition, .kept(.emptyAnswer))
            let second = try await runner.offerStep(review, question: question, settings: run, consent: gate)
            XCTAssertEqual(provider.calls, 2, thoughts)
            guard case .sent(let output, false) = second.disposition else { return XCTFail("\(second.disposition)") }
            XCTAssertEqual(output.text, "Final text.")
        }
    }

    func testReasoningNeverReachesTheStore() async throws {
        let provider = ScriptedTaskProvider(.answer("<think>SECRET-THOUGHT</think>\nFinal text."))
        try await addDraft()
        let result = try await orchestrator().offerStep(
            review, question: question, settings: settings(lan(provider)), consent: RecordingTaskGate())
        guard case .sent(let output, _) = result.disposition else { return XCTFail("\(result.disposition)") }
        XCTAssertEqual(output.text, "Final text.")
        let texts = await store.entries.map(\.text).joined()
        XCTAssertFalse(texts.contains("SECRET-THOUGHT"))
    }

    func testWithoutTheResponseCacheNothingIsReadOrStored() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        var uncached = settings(lan(provider))
        uncached.usesResponseCache = false
        let cached = settings(lan(provider))
        let runner = orchestrator()
        let gate = RecordingTaskGate()

        _ = try await runner.offerStep(review, question: question, settings: uncached, consent: gate)
        _ = try await runner.offerStep(review, question: question, settings: cached, consent: gate)
        XCTAssertEqual(provider.calls, 2, "the first call stored nothing")
        _ = try await runner.offerStep(review, question: question, settings: uncached, consent: gate)
        XCTAssertEqual(provider.calls, 3, "a stored answer is not read")
        let hit = try await runner.offerStep(review, question: question, settings: cached, consent: gate)
        XCTAssertEqual(provider.calls, 3)
        XCTAssertTrue(hit.isFromCache)
        XCTAssertNil(hit.costRecord)
    }

    func testReasoningReachesTheRequest() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft()
        var run = settings(lan(provider))
        run.reasoning = RemoteReasoning(thinking: true, effort: "low")
        _ = try await orchestrator().offerStep(review, question: question, settings: run, consent: RecordingTaskGate())
        XCTAssertEqual(provider.requests.first?.reasoning, RemoteReasoning(thinking: true, effort: "low"))
    }

    func testRunStepPassesReasoningAndTheCacheSwitch() async throws {
        let provider = ScriptedTaskProvider()
        await store.add(String(repeating: "The figures rose in every region. ", count: 60), from: .user)
        let step = PlanStep(id: "answer", role: .answer, engine: .localWithHandoff, inputs: [.userRequest],
                            allowsEgress: true)
        var run = settings(lan(provider))
        run.localBudget = EngineBudget(contextWindow: 200)
        run.reasoning = RemoteReasoning(effort: "low")
        run.usesResponseCache = false
        let approving = ApprovingConsentGate()
        for _ in 0..<2 {
            _ = try await orchestrator().runStep(step, question: question, settings: run, consent: approving)
        }
        XCTAssertEqual(provider.requests.map(\.reasoning), Array(repeating: RemoteReasoning(effort: "low"), count: 2))

        executor = ScriptedTaskExecutor(replies: "I'm not sure.")
        run.localBudget = EngineBudget(contextWindow: 8192)
        _ = try await orchestrator().runStep(
            step, question: question + " again", settings: run, consent: ApprovingConsentGate())
        XCTAssertEqual(provider.requests.last?.reasoning, RemoteReasoning(effort: "low"))
        XCTAssertEqual(provider.calls, 3)
    }

    func testALANTargetIsRedactedToo() async throws {
        let provider = ScriptedTaskProvider()
        try await addDraft("Write to someone@example.com about the release. " + confidentDraft)
        let result = try await orchestrator().offerStep(
            review, question: question, settings: settings(lan(provider)), consent: RecordingTaskGate())
        XCTAssertEqual(provider.calls, 1)
        XCTAssertFalse(provider.sentText.contains("someone@example.com"))
        XCTAssertEqual(result.egress?.payload.redactedPIICount, 1)
    }

    func testLocalUsageAndCutReachTheOutcome() async throws {
        let usage = TokenUsage(inputTokens: 11, outputTokens: 22)
        executor = ScriptedTaskExecutor([
            .reply(StepExecution(text: confidentDraft, engine: "fake-local", usage: usage, isCut: true)),
        ])
        let outcome = try await orchestrator().runStep(
            PlanStep(id: "draft", role: .draft, inputs: []), question: question, settings: settings(nil),
            consent: DenyingConsentGate())
        XCTAssertEqual(outcome.localUsage, usage)
        XCTAssertTrue(outcome.isCut)
    }

    private func makeGate(_ answer: EgressConsentResult, cancels: Bool = false) -> RecordingTaskGate {
        let gate = RecordingTaskGate(answer)
        if cancels { gate.whileAsking = { withUnsafeCurrentTask { $0?.cancel() } } }
        return gate
    }

    /// So that a cancel inside the step does not reach the test's own task.
    private func offerInItsOwnTask(
        _ runner: TaskOrchestrator, _ run: TaskRunSettings, gate: RecordingTaskGate, cancelsFirst: Bool = false
    ) async throws -> RemoteStepResult {
        let step = review, asked = question
        return try await Task { @MainActor in
            if cancelsFirst { withUnsafeCurrentTask { $0?.cancel() } }
            return try await runner.offerStep(step, question: asked, settings: run, consent: gate)
        }.value
    }

    private func open(_ breakers: CircuitBreakerRegistry, _ key: CircuitBreakerKey) async throws {
        for _ in 0..<3 {
            let admitted = await breakers.admit(key).ticket
            await breakers.record(.failure, ticket: try XCTUnwrap(admitted), for: key)
        }
    }
}

@MainActor
private struct ApprovingConsentGate: ConsentGate {
    func requestConsent(target: RemoteTarget, preview: CompressionResult, projectedCostUSD: Decimal?) async -> Bool {
        true
    }
}

/// What a consent sheet closed by a cancel does: it answers no.
@MainActor
private struct CancellingConsentGate: ConsentGate {
    func requestConsent(target: RemoteTarget, preview: CompressionResult, projectedCostUSD: Decimal?) async -> Bool {
        withUnsafeCurrentTask { $0?.cancel() }
        return false
    }
}

private final class SteppedClock: @unchecked Sendable {
    static let start = Date(timeIntervalSince1970: 1_000_000)
    private let lock = NSLock()
    private var now = start

    var read: @Sendable () -> Date { { [self] in lock.withLock { now } } }

    func advance(by seconds: TimeInterval) { lock.withLock { now += seconds } }
}
