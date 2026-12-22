import XCTest
@testable import TonamoxCore

final class TrifectaGuardTests: XCTestCase {

    private let web = EntryLabels(trustLevel: .untrusted)
    private let documents = EntryLabels(sensitivityLevel: .private)
    private let request = EntryLabels.trustedShareable

    func testRunTimeRefusesUntrustedPlusPrivateForEveryChannel() {
        for channel in EgressChannel.allCases {
            XCTAssertThrowsError(
                try TrifectaGuard.check(step: "s", inputs: [web, documents, request], channels: [channel])
            ) { error in
                XCTAssertEqual(error as? TrifectaGuard.Violation, .trifecta(step: "s", channels: [channel]))
            }
        }
    }

    func testAnyTwoOfThreePass() throws {
        try TrifectaGuard.check(step: "s", inputs: [web, documents], channels: [])
        try TrifectaGuard.check(step: "s", inputs: [web, request], channels: Set(EgressChannel.allCases))
        try TrifectaGuard.check(step: "s", inputs: [documents, request], channels: Set(EgressChannel.allCases))
    }

    func testOneEntryCarryingBothLabelsIsRefused() {
        let both = EntryLabels(trustLevel: .untrusted, sensitivityLevel: .private)
        XCTAssertThrowsError(try TrifectaGuard.check(step: "s", inputs: [both], channels: [.webSearch]))
    }

    func testPlanWithWebDocumentsAndRemoteStepIsRefused() {
        let plan = [
            TrifectaGuard.PlannedStep(
                id: "answer", inputs: [.source(web), .source(documents)], channels: [.remoteEngine])
        ]
        XCTAssertThrowsError(try TrifectaGuard.check(plan: plan)) { error in
            XCTAssertEqual(error as? TrifectaGuard.Violation, .trifecta(step: "answer", channels: [.remoteEngine]))
        }
    }

    func testPlanTimeTaintFlowsThroughALocalSummary() throws {
        let plan = [
            TrifectaGuard.PlannedStep(id: "search", inputs: [.source(request)], channels: [.webSearch]),
            TrifectaGuard.PlannedStep(id: "readWeb", inputs: [.output(of: "search"), .source(web)], channels: []),
            TrifectaGuard.PlannedStep(id: "summary", inputs: [.output(of: "readWeb")], channels: []),
            TrifectaGuard.PlannedStep(
                id: "handoff", inputs: [.output(of: "summary"), .source(documents)], channels: [.remoteEngine]),
        ]
        XCTAssertThrowsError(try TrifectaGuard.check(plan: plan)) { error in
            XCTAssertEqual(error as? TrifectaGuard.Violation, .trifecta(step: "handoff", channels: [.remoteEngine]))
        }
        let local = Array(plan.dropLast()) + [
            TrifectaGuard.PlannedStep(id: "handoff", inputs: [.output(of: "summary"), .source(documents)], channels: [])
        ]
        let outputs = try TrifectaGuard.check(plan: local)
        XCTAssertEqual(outputs["summary"], web)
        XCTAssertEqual(outputs["handoff"], EntryLabels(trustLevel: .untrusted, sensitivityLevel: .private))
    }

    func testForwardOrUnknownReferenceIsRefused() {
        let plan = [
            TrifectaGuard.PlannedStep(id: "first", inputs: [.output(of: "second")], channels: [.remoteEngine]),
            TrifectaGuard.PlannedStep(id: "second", inputs: [.source(web)], channels: []),
        ]
        XCTAssertThrowsError(try TrifectaGuard.check(plan: plan)) { error in
            XCTAssertEqual(error as? TrifectaGuard.Violation, .unresolvedInput(step: "first", input: "second"))
        }
    }

    func testNoOverrideEveryEntryPointRefuses() {
        let entries = [
            TaskEntry(id: TaskEntryID(1), origin: .web(source: "x"), labels: web, text: "w", estimatedTokens: 1,
                      stepID: nil, derivedFrom: [], egress: []),
            TaskEntry(id: TaskEntryID(2), origin: .tool(name: "documents"), labels: documents, text: "d",
                      estimatedTokens: 1, stepID: nil, derivedFrom: [], egress: []),
        ]
        XCTAssertThrowsError(
            try TrifectaGuard.check(step: "s", inputs: entries.map(\.labels), channels: [.remoteEngine]))
        XCTAssertThrowsError(try TrifectaGuard.check(step: "s", entries: entries, channels: [.remoteEngine]))
        XCTAssertThrowsError(try TrifectaGuard.check(plan: [
            .init(id: "s", inputs: entries.map { .source($0.labels) }, channels: [.remoteEngine])
        ]))
    }
}
