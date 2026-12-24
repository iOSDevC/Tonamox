import Foundation
import Testing
@testable import TonamoxCore

@Suite struct TokenEstimateTests {
    @Test func everySharedVectorHasItsPrice() {
        for vector in TokenEstimateVectors.texts + TokenEstimateVectors.edges {
            #expect(TokenEstimate.tokens(in: vector.text) == vector.price, "\(vector.name)")
            #expect(ContextCompressor.estimateTokens(vector.text) == vector.price, "\(vector.name)")
        }
    }

    @Test(arguments: ["", "abc", "¿qué ha pasado?!", "cafe\u{301}\r\nx", "👩‍👩‍👧🇪🇸", "Подробности", "ABC 123\n"])
    func plainTextKeepsFourCharactersPerToken(_ text: String) {
        let long = String(repeating: text, count: 9)
        #expect(TokenEstimate.tokens(in: long) == max(1, long.count / 4))
        #expect(TokenEstimate.plainCharacters(in: long) == long.count)
    }

    @Test func aTextWithinTheCharactersOfABudgetIsWithinItsTokens() {
        let pieces = ["가", "한글", "网", "，", "a", " ", "é", "\u{1112}\u{1161}\u{11AB}", "🙂", "word"]
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<2_000 {
            let text = (0..<Int.random(in: 1...40, using: &generator)).map { _ in
                pieces.randomElement(using: &generator) ?? ""
            }.joined()
            let characters = TokenEstimate.plainCharacters(in: text)
            #expect(TokenEstimate.tokens(in: text) <= max(1, characters / 4), "\(text)")
        }
    }

    @Test func turnsAndPayloadsUseIt() {
        let text = String(repeating: "网络连接正常。", count: 30)
        #expect(Turn(conversationID: UUID(), role: .user, content: text).tokenEstimate == 140)
        #expect(Turn(conversationID: UUID(), role: .user, content: text, tokenEstimate: 7).tokenEstimate == 7)
        let payload = EscalationPayload(
            systemPrompt: nil, userMessage: text, maxTokens: 8, redactionEnabled: false, redactedPIICount: 0,
            compression: CompressionResult(originalTokens: 1, compressedTokens: 1, keptText: ""))
        #expect(payload.estimatedInputTokens == 140)
    }
}
