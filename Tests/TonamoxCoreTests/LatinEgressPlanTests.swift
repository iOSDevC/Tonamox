import CryptoKit
import Foundation
import XCTest
@testable import TonamoxCore

/// The digests come from the builder that counted plain characters, before Korean and Chinese had a cost.
/// XCTest, so this long work does not run beside the parallel Swift Testing tests that measure time.
final class LatinEgressPlanTests: XCTestCase {
    private static let pieces = [
        "La librería analiza JSON. ", "It parses quickly! ", "¿Qué pasó con la compilación? ", "error: línea 42\n",
        "naïve cafe\u{301} ", "👩‍👩‍👧 family 🇪🇸 ", "ops@example.com ", "\u{1B}[31mred\u{1B}[0m ", "a\u{200B}b ",
        "Подробности. ", "x\r\ny ", "word "
    ]
    private static let question = "Which library should the team adopt for parsing?"

    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    private struct Provider: RemoteLLMProvider {
        let id = "test.latin"
        let displayName = "Stub"
        let retentionNote = "test"

        func stream(_ request: RemoteRequest) -> AsyncThrowingStream<RemoteEvent, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }

    private static func text(using generator: inout SeededGenerator) -> String {
        let count = [2, 12, 80, 400].randomElement(using: &generator) ?? 2
        return (0..<count).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
    }

    private static func entries(using generator: inout SeededGenerator) -> [TaskEntry] {
        let origins: [Provenance] = [
            .user, .web(source: "Brave"), .local(engine: "GGUF"), .tool(name: "búsqueda"),
            .remote(provider: "Venice", model: "m1")
        ]
        return (1...Int.random(in: 1...6, using: &generator)).map { id in
            let origin = origins.randomElement(using: &generator) ?? .user
            let content = text(using: &generator)
            return TaskEntry(
                id: TaskEntryID(id), origin: origin, labels: origin.minimumLabels, text: content,
                estimatedTokens: ContextCompressor.estimateTokens(content), stepID: nil, derivedFrom: [], egress: [])
        }
    }

    private static func summary(of plan: EgressPlan) -> String {
        let manifest = plan.manifest.map {
            "\($0.disposition.rawValue) \($0.originalTokens) \($0.sentTokens) \($0.redactedCount)"
        }
        return ([plan.context, plan.payload.userMessage, String(plan.payload.estimatedInputTokens)] + manifest)
            .joined(separator: "\u{0}")
    }

    private static let digests = [
        512: "4b90af982a6d400dffd3b28d502a09e0bc9d7e9d791fea7ce8054d4f5927ccde",
        2_048: "920425c32083aa18ff6ab5fcaf920ff1ebb275336d446d3c6ca79d2833f20a9c",
        4_096: "ec4ce8e8a16e022fa3f61d662274e8645b0eadee9365ad624aef9381abe6e0af",
        8_192: "520c6d7623b286c8360a323f7f442eb7b6823988a253bebf0591253065e9b9dd"
    ]

    func testALatinPlanDoesNotChange() throws {
        for (contextLength, digest) in Self.digests {
            XCTAssertEqual(try digestOfPlans(contextLength: contextLength), digest, "\(contextLength)")
        }
    }

    private func digestOfPlans(contextLength: Int) throws -> String {
        var generator = SeededGenerator(state: UInt64(contextLength))
        let builder = EgressPlanBuilder(boundaries: { "TONAMOX-UNTRUSTED-" + String(repeating: "ab", count: 16) })
        let target = RemoteTarget(provider: Provider(), modelID: "stub", contextLength: contextLength, origin: .cloud)
        let policy = EscalationPolicy()
        var plans = ""
        for _ in 0..<60 {
            let plan = try builder.build(
                entries: Self.entries(using: &generator), question: Self.question, systemPrompt: "Sé breve.",
                target: target, policy: policy, maxTokens: 512)
            plans += Self.summary(of: plan)
        }
        return SHA256.hash(data: Data(plans.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
