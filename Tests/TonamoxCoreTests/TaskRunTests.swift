import XCTest
@testable import TonamoxCore

@MainActor
final class TaskRunTests: XCTestCase {

    private let canary = "CANARY-7f3a91"
    private var question = ""
    private var store = TaskContextStore()
    private var gate = RecordingTaskGate()
    private var events: [String] = []

    override func setUp() async throws {
        question = "What changed? \(UUID().uuidString)"
        store = TaskContextStore()
        gate = RecordingTaskGate()
        events = []
    }

    private func target(_ provider: ScriptedTaskProvider, isCloud: Bool = false) -> RemoteTarget {
        RemoteTarget(provider: provider, modelID: "fake", contextLength: 8192,
                     origin: isCloud ? .cloud : .localNetwork(.llamaServer))
    }

    private func settings(_ target: RemoteTarget?, allowCloud: Bool = false) -> TaskRunSettings {
        TaskRunSettings(policy: EscalationPolicy(mode: .askEachTime, allowCloud: allowCloud), handoffTarget: target,
                        localBudget: EngineBudget(contextWindow: 2048), maxTokens: 200)
    }

    private func makeRun(
        _ template: TaskTemplate, _ executor: ScriptedTaskExecutor, instructions: [TaskStepID: String] = [:],
        settings: @escaping @MainActor () -> TaskRunSettings
    ) -> TaskRun {
        let runner = TaskOrchestrator(
            store: store, executor: executor, escalator: HybridEscalator(ledger: CostLedger()))
        runner.isOnline = { true }
        return TaskRun(template: template, orchestrator: runner, instructions: instructions, settings: settings,
                       gate: gate)
    }

    private func note(_ event: TaskRunEvent) {
        switch event {
        case .started(let stepID, let isRemote): events.append("start \(stepID) \(isRemote ? "remote" : "local")")
        case .finished(let step): events.append("end \(step.stepID)")
        }
    }

    private func addPaste() async {
        await store.add("error: no such file \(canary)", from: .tool(.pastedOutput))
    }

    private func assertStopped(_ result: TaskRunResult, file: StaticString = #filePath, line: UInt = #line) {
        guard case .stopped = result.ending else { return XCTFail("\(result.ending)", file: file, line: line) }
    }

    private func assertFinished(_ result: TaskRunResult, file: StaticString = #filePath, line: UInt = #line) {
        guard case .finished = result.ending else { return XCTFail("\(result.ending)", file: file, line: line) }
    }

    // MARK: - Templates

    func testBothTemplatesAreValidOverAPaste() async throws {
        await addPaste()
        let sources = await store.entries
        for template in [TaskTemplate.draftAndReview, .diagnoseOutput] {
            XCTAssertNoThrow(try template.plan.validate(sources: sources))
            XCTAssertEqual(template.plan.steps.filter(\.allowsEgress).count, 1)
        }
        XCTAssertEqual(TaskTemplate.draftAndReview.fallback(for: "revision"), .keepPrevious("borrador"))
        XCTAssertEqual(TaskTemplate.diagnoseOutput.fallback(for: "respuesta"), .runOnDevice)
    }

    func testDraftAndReviewRunsInOrderAndTracesEveryStep() async throws {
        let provider = ScriptedTaskProvider(.answer("REVIEWED"))
        let usage = TokenUsage(inputTokens: 3, outputTokens: 4)
        let executor = ScriptedTaskExecutor([
            .reply(StepExecution(text: "DRAFT", engine: "fake-local", usage: usage, isCut: true)),
        ])
        let result = await makeRun(
            .draftAndReview, executor, instructions: ["borrador": "Write.", "revision": "Correct."],
            settings: { self.settings(self.target(provider)) }).run(question: question, onEvent: note)

        assertFinished(result)
        XCTAssertEqual(result.answer?.text, "REVIEWED")
        XCTAssertTrue(result.isReviewed)
        XCTAssertEqual(events, ["start borrador local", "end borrador", "start revision remote", "end revision"])
        XCTAssertEqual(provider.requests.first?.system, "Correct.")
        let runs = await executor.runs
        XCTAssertEqual(runs, [.init(stepID: "borrador", inputs: [], question: question)],
                       "the request is the question, never an input too")
        XCTAssertEqual(result.steps.map(\.text), ["DRAFT", "REVIEWED"])
        XCTAssertEqual(result.steps.map(\.usage), [usage, TokenUsage(inputTokens: 5, outputTokens: 7)])
        XCTAssertEqual(result.steps.map(\.costState), [.onDevice, .known(0)])
        XCTAssertEqual(result.steps.map(\.isCut), [true, false])
        XCTAssertEqual(result.steps.last?.manifest.count, 1)
        XCTAssertEqual(result.tally.calls.count, 1)
        XCTAssertEqual(result.trace.taskID, store.taskID)
        XCTAssertEqual(result.trace.lines.map(\.kind), [.task, .llm, .step, .llm, .step, .egress])
        let prompts = result.trace.lines.compactMap { line -> String? in
            guard case .llm(let call) = line.event else { return nil }
            return call.systemPrompt
        }
        XCTAssertEqual(prompts, ["Write.", "Correct."])
    }

    func testTheRawPasteNeverLeavesAndTheExtractStaysUntrusted() async throws {
        await addPaste()
        let provider = ScriptedTaskProvider(.answer("Create the file."))
        let executor = ScriptedTaskExecutor(replies: "A file is missing.")
        let result = await makeRun(
            .diagnoseOutput, executor, settings: { self.settings(self.target(provider)) }).run(question: question)

        assertFinished(result)
        let read = await executor.runs.first?.inputs.first
        XCTAssertEqual(read?.contains(canary), true, "the local step did read it")
        XCTAssertTrue(provider.sentText.contains("A file is missing."))
        XCTAssertFalse(provider.sentText.contains(canary))
        XCTAssertEqual(gate.requests.map(\.isTainted), [true])
        XCTAssertEqual(result.steps.map { $0.labels?.isUntrusted }, [true, true])
        XCTAssertEqual(result.trace.lines.map(\.kind), [.task, .step, .llm, .step, .llm, .step, .egress])
        XCTAssertFalse(result.isReviewed)
    }

    // MARK: - Fallbacks

    func testADeclinedReviewKeepsTheDraft() async throws {
        gate.answer = .declined
        let provider = ScriptedTaskProvider()
        let executor = ScriptedTaskExecutor(replies: "DRAFT")
        let result = await makeRun(
            .draftAndReview, executor, settings: { self.settings(self.target(provider)) })
            .run(question: question, onEvent: note)

        assertFinished(result)
        XCTAssertEqual(result.answer?.text, "DRAFT")
        XCTAssertFalse(result.isReviewed)
        XCTAssertEqual(result.steps.last?.keptReason, .declined)
        XCTAssertNil(result.steps.last?.output)
        XCTAssertNil(result.steps.last?.costState)
        let runs = await executor.runs.count
        XCTAssertEqual(runs, 1)
        XCTAssertEqual(events, ["start borrador local", "end borrador", "start revision remote", "end revision"])
        XCTAssertEqual(result.trace.lines.map(\.kind), [.task, .llm, .step, .egress])
    }

    func testAFailedDiagnosisRunsOnTheDeviceFromTheExtract() async throws {
        await addPaste()
        let provider = ScriptedTaskProvider(.failAfterOutput(URLError(.timedOut)))
        let executor = ScriptedTaskExecutor(replies: "EXTRACT", "LOCAL ANSWER")
        let result = await makeRun(
            .diagnoseOutput, executor, settings: { self.settings(self.target(provider)) })
            .run(question: question, onEvent: note)

        assertFinished(result)
        XCTAssertEqual(result.answer?.text, "LOCAL ANSWER")
        let runs = await executor.runs
        XCTAssertEqual(runs.last, .init(stepID: "respuesta", inputs: ["EXTRACT"], question: question))
        XCTAssertEqual(events, ["start extracto local", "end extracto", "start respuesta remote",
                                "start respuesta local", "end respuesta"])
        let last = try XCTUnwrap(result.steps.last)
        XCTAssertEqual(last.keptReason, .remoteFailed)
        XCTAssertEqual((last.failure as? URLError)?.code, .timedOut)
        XCTAssertEqual(last.origin, .local(engine: "fake-local"))
        XCTAssertEqual(last.costState, .known(0), "the billed call shows under the local answer")
        XCTAssertNil(last.usage, "the remote call's tokens are not the local answer's")
        XCTAssertEqual(result.trace.lines.map(\.kind), [.task, .step, .llm, .step, .llm, .egress, .llm, .step])
    }

    func testAFallbackOnTheDeviceCannotHandOffAfterADecline() async throws {
        gate.answer = .declined
        let provider = ScriptedTaskProvider()
        let template = TaskTemplate(plan: OrchestrationPlan(steps: [
            PlanStep(id: "answer", role: .answer, engine: .localWithHandoff, inputs: [], allowsEgress: true),
        ]))
        var run = settings(target(provider))
        run.policy.mode = .autoWithConsentMemory
        let current = run
        let result = await makeRun(template, ScriptedTaskExecutor(replies: "I'm not sure."), settings: { current })
            .run(question: question)
        assertFinished(result)
        XCTAssertEqual(result.answer?.text, "I'm not sure.")
        XCTAssertEqual(gate.requests.count, 1)
        XCTAssertEqual(provider.calls, 0, "a weak local answer must not reach the LAN on its own")
    }

    func testWithoutATargetTheDiagnosisRunsLocallyAndIsNeverShownAsRemote() async throws {
        await addPaste()
        let result = await makeRun(
            .diagnoseOutput, ScriptedTaskExecutor(replies: "EXTRACT", "LOCAL ANSWER"), settings: { self.settings(nil) })
            .run(question: question, onEvent: note)
        assertFinished(result)
        XCTAssertEqual(result.answer?.text, "LOCAL ANSWER")
        XCTAssertEqual(result.steps.last?.keptReason, .noTarget)
        XCTAssertEqual(result.steps.last?.costState, .onDevice)
        XCTAssertEqual(events, ["start extracto local", "end extracto", "start respuesta local", "end respuesta"])
        XCTAssertTrue(gate.requests.isEmpty)
    }

    func testCloudTurnedOffDuringStepOneRefusesStepTwo() async throws {
        let provider = ScriptedTaskProvider()
        var allowCloud = true
        let result = await makeRun(
            .draftAndReview, ScriptedTaskExecutor(replies: "DRAFT"),
            settings: { self.settings(self.target(provider, isCloud: true), allowCloud: allowCloud) })
            .run(question: question) { event in
                if case .finished(let step) = event, step.stepID == "borrador" { allowCloud = false }
            }
        assertFinished(result)
        XCTAssertEqual(result.steps.last?.keptReason, .refused(.cloudNotAllowed))
        XCTAssertTrue(gate.requests.isEmpty)
        XCTAssertEqual(provider.calls, 0)
    }

    // MARK: - Stops and failures

    func testStopAfterStepOneKeepsTheDraftUnreviewed() async throws {
        let provider = ScriptedTaskProvider()
        let run = makeRun(.draftAndReview, ScriptedTaskExecutor(replies: "DRAFT"),
                          settings: { self.settings(self.target(provider)) })
        let asked = question
        let result = await Task { @MainActor in
            await run.run(question: asked) { event in
                if case .finished = event { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }.value
        assertStopped(result)
        XCTAssertEqual(result.answer?.text, "DRAFT")
        XCTAssertFalse(result.isReviewed)
        XCTAssertEqual(result.steps.map(\.stepID), ["borrador"])
        XCTAssertTrue(gate.requests.isEmpty)
    }

    func testStopWhileAskingStartsNoFallback() async throws {
        await addPaste()
        gate.answer = .declined
        gate.whileAsking = { withUnsafeCurrentTask { $0?.cancel() } }
        let executor = ScriptedTaskExecutor(replies: "EXTRACT")
        let run = makeRun(.diagnoseOutput, executor, settings: { self.settings(self.target(ScriptedTaskProvider())) })
        let asked = question
        let result = await Task { @MainActor in await run.run(question: asked) }.value
        assertStopped(result)
        XCTAssertEqual(result.answer?.text, "EXTRACT")
        XCTAssertNil(result.steps.last?.keptReason, "never reported as declined")
        XCTAssertEqual(result.steps.last?.isStopped, true)
        let runs = await executor.runs.count
        XCTAssertEqual(runs, 1)
    }

    func testACancelledSendIsTracedWithItsRecord() async throws {
        let provider = ScriptedTaskProvider(.cancelAfterOutput(URLError(.cancelled)))
        let run = makeRun(.draftAndReview, ScriptedTaskExecutor(replies: "DRAFT"),
                          settings: { self.settings(self.target(provider)) })
        let asked = question
        let result = await Task { @MainActor in await run.run(question: asked) }.value
        assertStopped(result)
        XCTAssertEqual(result.answer?.text, "DRAFT")
        XCTAssertEqual(result.trace.lines.map(\.kind), [.task, .llm, .step, .llm, .egress])
        let record = try XCTUnwrap(result.steps.last?.remoteAttempt?.costRecord)
        guard case .llm(let call)? = result.trace.lines.last(where: { $0.kind == .llm })?.event else {
            return XCTFail("no llm line")
        }
        XCTAssertEqual(call.ledgerRecordID, record.id)
        XCTAssertEqual(result.tally.calls.count, 1)
    }

    func testACallWithNoRecordHasAnUnknownCostAlsoUnderALocalAnswer() async throws {
        await addPaste()
        let provider = ScriptedTaskProvider(.fail(TonamoxError.remoteFailed(401, "")))
        let result = await makeRun(
            .diagnoseOutput, ScriptedTaskExecutor(replies: "EXTRACT", "ANSWER"),
            settings: { self.settings(self.target(provider)) }).run(question: question)
        assertFinished(result)
        XCTAssertEqual(result.answer?.text, "ANSWER")
        XCTAssertEqual(result.steps.map(\.costState), [.onDevice, .unknown])
        XCTAssertEqual(result.tally.calls.count, 1)
    }

    func testAnInterruptionStopsTheRunAlsoInAFallback() async throws {
        let interruption = GenerationInterrupted(reason: .appBackgrounded, partialText: "half a dra")
        let first = await makeRun(.draftAndReview, ScriptedTaskExecutor([.fail(interruption)]),
                                  settings: { self.settings(nil) }).run(question: question)
        assertStopped(first)
        XCTAssertNil(first.answer, "partial text is not an output")
        XCTAssertEqual(first.steps.map(\.isStopped), [true])

        await addPaste()
        let second = await makeRun(
            .diagnoseOutput,
            ScriptedTaskExecutor([.reply(StepExecution(text: "EXTRACT", engine: "fake-local")), .fail(interruption)]),
            settings: { self.settings(nil) }).run(question: question)
        assertStopped(second)
        XCTAssertEqual(second.answer?.text, "EXTRACT")
    }

    func testALocalErrorFailsTheRunWithNoRemoteCall() async throws {
        let provider = ScriptedTaskProvider()
        let result = await makeRun(
            .draftAndReview, ScriptedTaskExecutor([.fail(URLError(.cannotOpenFile))]),
            settings: { self.settings(self.target(provider)) }).run(question: question)
        guard case .failed(let error) = result.ending else { return XCTFail("\(result.ending)") }
        XCTAssertEqual((error as? URLError)?.code, .cannotOpenFile)
        XCTAssertEqual(result.steps.map(\.isStopped), [false])
        XCTAssertNil(result.answer)
        XCTAssertEqual(provider.calls, 0)
    }

    func testALocalErrorInTheFallbackKeepsTheExtractAndTheRemoteAttempt() async throws {
        await addPaste()
        gate.answer = .declined
        let executor = ScriptedTaskExecutor([
            .reply(StepExecution(text: "EXTRACT", engine: "fake-local")), .fail(URLError(.cannotOpenFile)),
        ])
        let result = await makeRun(
            .diagnoseOutput, executor, settings: { self.settings(self.target(ScriptedTaskProvider())) })
            .run(question: question)
        guard case .failed = result.ending else { return XCTFail("\(result.ending)") }
        XCTAssertEqual(result.answer?.text, "EXTRACT")
        XCTAssertEqual((result.steps.last?.failure as? URLError)?.code, .cannotOpenFile)
        XCTAssertEqual(result.steps.last?.keptReason, .declined)
    }

    // MARK: - Remote window

    func testCappedForTaskLimitsTheContextOfAnyWindow() {
        let provider = ScriptedTaskProvider()
        func check(window: Int?, answer: Int) {
            let original = RemoteTarget(provider: provider, modelID: "fake", contextLength: window, origin: .cloud)
            let capped = original.cappedForTask(answerTokens: answer, keepRatio: 0.5)
            XCTAssertLessThanOrEqual(EngineBudget(target: capped, answerTokens: answer).contextTokens, 2000)
            XCTAssertEqual(CircuitBreakerKey(capped), CircuitBreakerKey(original))
        }
        for window in [200_000, nil, 4096] {
            check(window: window, answer: 800)
            check(window: window, answer: 8992)
        }
        let unknown = RemoteTarget(provider: provider, modelID: "fake", origin: .cloud)
        let capped = unknown.cappedForTask(answerTokens: 8992, keepRatio: 0.5)
        XCTAssertEqual(EngineBudget(target: capped, answerTokens: 8992).contextTokens, 2000)
        let small = RemoteTarget(provider: provider, modelID: "fake", contextLength: 4096, origin: .cloud)
        XCTAssertEqual(small.cappedForTask(answerTokens: 800, keepRatio: 0.5).contextLength, 4096)
        XCTAssertNil(unknown.cappedForTask(answerTokens: 800, keepRatio: 0).contextLength)
    }
}
