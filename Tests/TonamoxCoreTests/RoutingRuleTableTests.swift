import XCTest
@testable import TonamoxCore

/// The tainted rule in `EscalationRouter` (both paths), the first-match routing table and the plan as data.
final class RoutingRuleTableTests: XCTestCase {

    private let weakDraft = "I'm not sure."
    private let confidentDraft = String(repeating: "A thorough, confident and complete answer. ", count: 4)

    // MARK: - EscalationRouter: tainted

    private func lanInput(mode: EscalationPolicy.Mode, answer: String?, tainted: Bool, prompt: Int = 10)
        -> RoutingInput {
        RoutingInput(
            policy: EscalationPolicy(mode: mode), hasCandidateTarget: true, candidateIsCloud: false,
            promptTokens: prompt, localContextWindow: 1000, localAnswer: answer, projectedCostUSD: 0,
            isTainted: tainted)
    }

    func testDecideSendsAnUntaintedLANRequestButOffersATaintedOne() {
        XCTAssertEqual(EscalationRouter.decide(lanInput(mode: .autoWithConsentMemory, answer: weakDraft, tainted: false)),
                       .escalate(reason: .lowConfidence))
        XCTAssertEqual(EscalationRouter.decide(lanInput(mode: .autoWithConsentMemory, answer: weakDraft, tainted: true)),
                       .offer(reason: .lowConfidence))
        XCTAssertEqual(EscalationRouter.decide(lanInput(mode: .autoWithConsentMemory, answer: nil, tainted: true,
                                                        prompt: 5000)),
                       .offer(reason: .sizeOverflow))
    }

    func testTaintIsNotATrigger() {
        XCTAssertEqual(EscalationRouter.decide(lanInput(mode: .autoWithConsentMemory, answer: confidentDraft,
                                                        tainted: true)),
                       .stayLocal)
    }

    func testDecideUserRequestedAsksForATaintedLANSend() {
        XCTAssertEqual(EscalationRouter.decideUserRequested(lanInput(mode: .autoWithConsentMemory, answer: nil,
                                                                     tainted: false)),
                       .send)
        XCTAssertEqual(EscalationRouter.decideUserRequested(lanInput(mode: .autoWithConsentMemory, answer: nil,
                                                                     tainted: true)),
                       .ask(reason: .userRequested))
    }

    func testRoutingInputDefaultsToUntainted() {
        let input = RoutingInput(policy: EscalationPolicy(mode: .askEachTime), hasCandidateTarget: true,
                                 candidateIsCloud: false)
        XCTAssertFalse(input.isTainted)
    }

    // MARK: - RoutingRuleTable

    private func evaluate(
        engine: EngineChoice = .localWithHandoff, image: Bool = false, tainted: Bool = false, prompt: Int = 10,
        draft: String? = nil
    ) -> RoutingVerdict {
        RoutingRuleTable.standard.evaluate(StepRoutingInput(
            engine: engine, hasImage: image, isTainted: tainted, promptTokens: prompt, localContextWindow: 1000,
            localDraft: draft))
    }

    func testImageStaysLocalBeforeAnyOtherRow() {
        XCTAssertEqual(evaluate(image: true, tainted: true, prompt: 5000),
                       RoutingVerdict(ruleName: "imageLocalOnly", route: .local))
        XCTAssertEqual(evaluate(image: true, draft: weakDraft),
                       RoutingVerdict(ruleName: "imageLocalOnly", route: .local))
    }

    func testLocalOnlyStepNeverLeaves() {
        XCTAssertEqual(evaluate(engine: .local, prompt: 5000),
                       RoutingVerdict(ruleName: "localOnlyStep", route: .local))
        XCTAssertEqual(evaluate(engine: .local, draft: weakDraft),
                       RoutingVerdict(ruleName: "localOnlyStep", route: .local))
    }

    func testTaintedTriggerIsOfferedNeverHandedOff() {
        XCTAssertEqual(evaluate(tainted: true, draft: weakDraft),
                       RoutingVerdict(ruleName: "taintedNeverAuto", route: .offerRemote(.lowConfidence)))
        XCTAssertEqual(evaluate(tainted: true, prompt: 5000),
                       RoutingVerdict(ruleName: "taintedNeverAuto", route: .offerRemote(.sizeOverflow)))
        XCTAssertEqual(evaluate(tainted: true, draft: confidentDraft), RoutingVerdict(ruleName: nil, route: .local))
    }

    func testSizeOverflowIsOffered() {
        XCTAssertEqual(evaluate(prompt: 901), RoutingVerdict(ruleName: "sizeOverflow", route: .offerRemote(.sizeOverflow)))
        XCTAssertEqual(evaluate(prompt: 900), RoutingVerdict(ruleName: nil, route: .local))
    }

    func testLowConfidenceDraftHandsOff() {
        XCTAssertEqual(evaluate(draft: weakDraft),
                       RoutingVerdict(ruleName: "lowConfidenceHandoff", route: .handoff(.lowConfidence)))
        XCTAssertEqual(evaluate(draft: confidentDraft), RoutingVerdict(ruleName: nil, route: .local))
    }

    func testFirstMatchingRowWins() {
        let table = RoutingRuleTable(rules: [
            RoutingRule(name: "never") { _ in nil },
            RoutingRule(name: "first") { _ in .handoff(.userRequested) },
            RoutingRule(name: "second") { _ in .local },
        ])
        XCTAssertEqual(table.evaluate(StepRoutingInput(engine: .local)),
                       RoutingVerdict(ruleName: "first", route: .handoff(.userRequested)))
    }

    // MARK: - OrchestrationPlan

    private func source(_ origin: Provenance, labels: EntryLabels = .trustedShareable, id: Int) -> TaskEntry {
        TaskEntry(id: TaskEntryID(id), origin: origin, labels: labels.joined(with: origin.minimumLabels), text: "x",
                  estimatedTokens: 1, stepID: nil, derivedFrom: [], egress: [])
    }

    func testPlanRoundTripsThroughJSON() throws {
        let plan = OrchestrationPlan(steps: [
            PlanStep(id: "extract", role: .extract, inputs: [.sources], allowedTools: [.documents]),
            PlanStep(id: "answer", role: .answer, engine: .localWithHandoff,
                     inputs: [.userRequest, .output(of: "extract")], allowsEgress: true),
        ])
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(OrchestrationPlan.self, from: data), plan)
    }

    func testValidateRefusesMalformedPlans() {
        XCTAssertThrowsError(try OrchestrationPlan(steps: []).validate(sources: [])) {
            XCTAssertEqual($0 as? OrchestrationPlan.PlanError, .empty)
        }
        let duplicate = OrchestrationPlan(steps: [
            PlanStep(id: "a", role: .draft, inputs: [.userRequest]),
            PlanStep(id: "a", role: .answer, inputs: [.userRequest]),
        ])
        XCTAssertThrowsError(try duplicate.validate(sources: [])) {
            XCTAssertEqual($0 as? OrchestrationPlan.PlanError, .duplicateStep("a"))
        }
        let handoff = OrchestrationPlan(steps: [
            PlanStep(id: "a", role: .answer, engine: .localWithHandoff, inputs: [.userRequest]),
        ])
        XCTAssertThrowsError(try handoff.validate(sources: [])) {
            XCTAssertEqual($0 as? OrchestrationPlan.PlanError, .handoffWithoutEgress("a"))
        }
        let forward = OrchestrationPlan(steps: [
            PlanStep(id: "a", role: .draft, inputs: [.output(of: "b")]),
            PlanStep(id: "b", role: .answer, inputs: [.userRequest]),
        ])
        XCTAssertThrowsError(try forward.validate(sources: [])) {
            XCTAssertEqual($0 as? TrifectaGuard.Violation, .unresolvedInput(step: "a", input: "b"))
        }
    }

    func testValidateRefusesWebAndDocumentsFlowingIntoAHandoff() {
        let sources = [source(.user, id: 1), source(.web(source: "example.org"), id: 2),
                       source(.tool(name: "documents"), labels: EntryLabels(sensitivityLevel: .private), id: 3)]
        let plan = OrchestrationPlan(steps: [
            PlanStep(id: "gather", role: .extract, inputs: [.sources]),
            PlanStep(id: "answer", role: .answer, engine: .localWithHandoff, inputs: [.output(of: "gather")],
                     allowsEgress: true),
        ])
        XCTAssertThrowsError(try plan.validate(sources: sources)) {
            XCTAssertEqual($0 as? TrifectaGuard.Violation, .trifecta(step: "answer", channels: [.remoteEngine]))
        }
    }

    func testToolsCountAsInputsAtPlanTime() {
        let sources = [source(.user, id: 1)]
        let searchAndRead = OrchestrationPlan(steps: [
            PlanStep(id: "s", role: .extract, inputs: [.userRequest], allowedTools: [.webSearch, .documents]),
        ])
        XCTAssertThrowsError(try searchAndRead.validate(sources: sources)) {
            XCTAssertEqual($0 as? TrifectaGuard.Violation, .trifecta(step: "s", channels: [.webSearch]))
        }
        let readOnly = OrchestrationPlan(steps: [
            PlanStep(id: "s", role: .extract, inputs: [.userRequest], allowedTools: [.documents, .pastedOutput]),
        ])
        XCTAssertNoThrow(try readOnly.validate(sources: sources), "no egress channel, so no trifecta")
    }

    func testUserRequestSelectsOnlyWhatTheUserTyped() throws {
        let entries = [source(.user, id: 1), source(.tool(name: "documents"), id: 2)]
        XCTAssertEqual(try OrchestrationPlan.resolve(.userRequest, for: "s", in: entries).map(\.id), [TaskEntryID(1)])
        XCTAssertEqual(try OrchestrationPlan.resolve(.sources, for: "s", in: entries).map(\.id),
                       [TaskEntryID(1), TaskEntryID(2)])
        XCTAssertThrowsError(try OrchestrationPlan.resolve(.output(of: "earlier"), for: "s", in: entries)) {
            XCTAssertEqual($0 as? OrchestrationPlan.PlanError, .missingOutput(step: "s", of: "earlier"))
        }
    }
}
