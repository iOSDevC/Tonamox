import XCTest
@testable import TonamoxCore

@MainActor
final class TaskConsentTests: XCTestCase {

    private var sheet = RecordingTaskGate()

    override func setUp() async throws { sheet = RecordingTaskGate() }

    /// A call of `tokens` in all, over an empty context.
    private func request(
        tokens: Int = 100, cost: Decimal? = 1, isTainted: Bool = false, model: String = "fake"
    ) throws -> TaskConsentRequest {
        let target = RemoteTarget(
            provider: ScriptedTaskProvider(), modelID: model, contextLength: 8192, origin: .cloud)
        let egress = try EgressPlanBuilder().build(
            entries: [], question: String(repeating: "q", count: 40), target: target, policy: EscalationPolicy(),
            maxTokens: tokens - 10)
        XCTAssertEqual(egress.payload.estimatedInputTokens + egress.payload.maxTokens, tokens)
        return TaskConsentRequest(
            target: target, stepID: "review", egress: egress,
            offer: EscalationOffer(reason: .userRequested, projectedCostUSD: cost, sessionSpentUSD: 0,
                                   unpricedRecordCount: 0, costCapUSD: 100, payload: egress.payload),
            isTainted: isTainted)
    }

    func testOneQuestionCoversTheCallsThatFit() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 2)
        let call = try request()
        let first = await gate.requestConsent(call)
        let second = await gate.requestConsent(call)

        XCTAssertEqual([first, second], [.approved, .notRequired])
        XCTAssertEqual(sheet.requests.count, 1)
        let key = CircuitBreakerKey(call.target)
        XCTAssertEqual(sheet.requests.first?.allowance,
                       TaskAllowance(key: key, approvedTokens: 200, approvedCostUSD: 2))
        XCTAssertEqual(sheet.requests.first?.isLimitReached, false)
        XCTAssertEqual(gate.allowance, TaskAllowance(
            key: key, approvedTokens: 200, usedTokens: 200, approvedCostUSD: 2, usedCostUSD: 2))
    }

    func testOverTheTokensAsksAgainAndCoversThatCallOnly() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 1)
        let call = try request()
        for _ in 0..<3 { _ = await gate.requestConsent(call) }

        XCTAssertEqual(sheet.requests.map(\.isLimitReached), [false, true, true])
        XCTAssertEqual(sheet.requests.dropFirst().first?.allowance?.approvedTokens, 100, "the limit the call does not fit in")
        XCTAssertEqual(gate.allowance?.approvedTokens, 300)
        XCTAssertEqual(gate.allowance?.usedTokens, 300)
        XCTAssertEqual(gate.allowance?.approvedCostUSD, 3)
    }

    func testOverTheCostAsksAgain() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 2)
        _ = await gate.requestConsent(try request(cost: 1))
        _ = await gate.requestConsent(try request(cost: Decimal(string: "1.5")))
        XCTAssertEqual(sheet.requests.map(\.isLimitReached), [false, true])
    }

    func testACostThatBecomesUnknownAsksEveryTime() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 5)
        _ = await gate.requestConsent(try request(cost: 1))
        _ = await gate.requestConsent(try request(cost: nil))
        _ = await gate.requestConsent(try request(cost: nil))
        XCTAssertEqual(sheet.requests.count, 3)
        XCTAssertEqual(gate.allowance?.approvedCostUSD, 5)
    }

    func testAnUnknownCostAtApprovalLeavesTheTokenLimit() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 2)
        let call = try request(cost: nil)
        for _ in 0..<3 { _ = await gate.requestConsent(call) }
        XCTAssertEqual(sheet.requests.map(\.isLimitReached), [false, true])
        XCTAssertNil(sheet.requests.first?.allowance?.approvedCostUSD)
    }

    func testAnotherTargetAsksAndReplacesTheAllowance() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 3)
        _ = await gate.requestConsent(try request(model: "one"))
        _ = await gate.requestConsent(try request(model: "two"))
        XCTAssertEqual(sheet.requests.map(\.isLimitReached), [false, false])
        XCTAssertEqual(gate.allowance?.key.modelID, "two")
        _ = await gate.requestConsent(try request(model: "one"))
        XCTAssertEqual(sheet.requests.count, 3)
    }

    func testDecliningGrantsAndRaisesNothing() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 1)
        sheet.answer = .declined
        let declined = await gate.requestConsent(try request())
        XCTAssertEqual(declined, .declined)
        XCTAssertNil(gate.allowance)

        sheet.answer = .approved
        _ = await gate.requestConsent(try request())
        let approved = gate.allowance
        sheet.answer = .notAsked
        let unasked = await gate.requestConsent(try request())
        XCTAssertEqual(unasked, .notAsked)
        XCTAssertEqual(gate.allowance, approved)
    }

    func testTaintedAsksEveryTimeAndGrantsNothing() async throws {
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 3)
        _ = await gate.requestConsent(try request(isTainted: true))
        XCTAssertNil(gate.allowance)
        _ = await gate.requestConsent(try request())
        let granted = gate.allowance
        _ = await gate.requestConsent(try request(isTainted: true))

        XCTAssertEqual(sheet.requests.map(\.isTainted), [true, false, true])
        XCTAssertEqual(sheet.requests.map { $0.allowance == nil }, [true, false, true])
        XCTAssertEqual(gate.allowance, granted, "a tainted call does not spend the allowance either")
    }

    func testAFailedCallStillCounts() async throws {
        let provider = ScriptedTaskProvider(.fail(URLError(.timedOut)), .answer("REMOTE"))
        let gate = AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 1)
        let (runner, step, run) = try await reviewSetup(provider)
        let question = "Q \(UUID().uuidString)"
        let failed = try await runner.offerStep(step, question: question, settings: run, consent: gate)
        XCTAssertEqual(failed.disposition, .kept(.remoteFailed))
        _ = try await runner.offerStep(step, question: question, settings: run, consent: gate)
        XCTAssertEqual(sheet.requests.map(\.isLimitReached), [false, true])
    }

    func testTheGateSeesTheManifestBeforeTheProviderIsCalled() async throws {
        let provider = ScriptedTaskProvider()
        let (runner, step, run) = try await reviewSetup(provider)
        var callsWhileAsking: Int?
        sheet.whileAsking = { callsWhileAsking = provider.calls }
        let result = try await runner.offerStep(
            step, question: "Q \(UUID().uuidString)", settings: run,
            consent: AllowanceConsentGate(presenter: sheet, plannedRemoteCalls: 1))
        XCTAssertEqual(callsWhileAsking, 0)
        XCTAssertEqual(provider.calls, 1)
        XCTAssertEqual(sheet.requests.first?.egress.manifest.count, 1)
        XCTAssertEqual(sheet.requests.first?.egress, result.egress)
    }

    private func reviewSetup(
        _ provider: ScriptedTaskProvider
    ) async throws -> (TaskOrchestrator, PlanStep, TaskRunSettings) {
        let store = TaskContextStore()
        _ = try await store.addOutput("A draft.", from: .local(engine: "fake-local"), stepID: "draft", readFrom: [])
        let runner = TaskOrchestrator(store: store, executor: ScriptedTaskExecutor(replies: "LOCAL"),
                                      escalator: HybridEscalator(ledger: CostLedger()))
        let step = PlanStep(id: "review", role: .review, engine: .localWithHandoff, inputs: [.output(of: "draft")],
                            allowsEgress: true)
        let target = RemoteTarget(provider: provider, modelID: "fake", contextLength: 8192,
                                  origin: .localNetwork(.llamaServer))
        return (runner, step, TaskRunSettings(
            policy: EscalationPolicy(mode: .askEachTime), handoffTarget: target,
            localBudget: EngineBudget(contextWindow: 8192), maxTokens: 200))
    }
}
