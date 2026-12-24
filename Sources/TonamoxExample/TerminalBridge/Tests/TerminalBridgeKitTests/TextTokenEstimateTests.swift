import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct TextTokenEstimateTests {
    @Test func everySharedVectorHasItsPriceAndWindowCost() {
        for vector in TokenEstimateVectors.texts + TokenEstimateVectors.edges {
            #expect(TextTokenEstimate.tokens(in: vector.text) == vector.price, "\(vector.name)")
            #expect(TaskConsentSummary.estimatedTokens(vector.text) == vector.price, "\(vector.name)")
            #expect(TextTokenEstimate.windowCost(of: vector.text) == vector.windowCost, "\(vector.name)")
            #expect(ReplyBudget.estimatedPromptTokens(systemPrompt: "", prompt: vector.text)
                == (vector.windowCost + 1) / 2 + ReplyBudget.templateAllowance, "\(vector.name)")
        }
    }

    @Test(arguments: ["", "abc", "¿qué ha pasado?!", "cafe\u{301}\r\nx", "👩‍👩‍👧🇪🇸", "Подробности", "ABC 123\n"])
    func plainTextKeepsItsOldCounts(_ text: String) {
        let long = String(repeating: text, count: 9)
        #expect(TextTokenEstimate.tokens(in: long) == max(1, long.count / 4))
        #expect(TextTokenEstimate.windowCost(of: long) == long.utf8.count)
    }
}
