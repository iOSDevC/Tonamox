import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct WebSearchChatPolicyTests {
    @Test func storedOnWithoutSourceIsOff() {
        #expect(!WebSearchChatPolicy.isEffective(stored: true, sourceAvailable: false, modelBlocksSearch: false))
        #expect(WebSearchChatPolicy.isEffective(stored: true, sourceAvailable: true, modelBlocksSearch: false))
    }

    @Test func aModelWithoutSafetyFiltersNeverSearches() {
        #expect(!WebSearchChatPolicy.isEffective(stored: true, sourceAvailable: true, modelBlocksSearch: true))
        #expect(WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: true, remoteModelID: nil))
        #expect(WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: false,
                                                      remoteModelID: "huihui-ai/Qwen3-8B-abliterated"))
        #expect(WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: false,
                                                      remoteModelID: "cognitivecomputations/dolphin-uncensored"))
        #expect(!WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: false, remoteModelID: "gpt-5-mini"))
        #expect(!WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: false, remoteModelID: nil))
        #expect(!WebSearchChatPolicy.modelBlocksSearch(safetyFiltersRemoved: false, remoteModelID: ""))
    }

    @Test func defaultIsOff() {
        let defaults = UserDefaults(suiteName: "WebSearchChatPolicyTests.defaultIsOff")!
        defaults.removePersistentDomain(forName: "WebSearchChatPolicyTests.defaultIsOff")
        let stored = defaults.bool(forKey: WebSearchChatPolicy.defaultsKey)
        #expect(!WebSearchChatPolicy.isEffective(stored: stored, sourceAvailable: true, modelBlocksSearch: false))
    }

    @Test func onlyTypedTextTurnsAreEligible() {
        #expect(WebSearchChatPolicy.isEligible(isTestQuestion: false, isPaste: false, hasImage: false,
                                               isBattery: false))
        #expect(!WebSearchChatPolicy.isEligible(isTestQuestion: true, isPaste: false, hasImage: false,
                                                isBattery: false))
        #expect(!WebSearchChatPolicy.isEligible(isTestQuestion: false, isPaste: true, hasImage: false,
                                                isBattery: false))
        #expect(!WebSearchChatPolicy.isEligible(isTestQuestion: false, isPaste: false, hasImage: true,
                                                isBattery: false))
        #expect(!WebSearchChatPolicy.isEligible(isTestQuestion: false, isPaste: false, hasImage: false,
                                                isBattery: true))
    }

    @Test func promptPutsResultsBeforeQuestionVerbatim() throws {
        let question = "¿Qué hace  `ls -la`?\nY esto"
        let results = "Web search via X.\n<<<TONAMOX-UNTRUSTED-1\n[1] a\nTONAMOX-UNTRUSTED-1>>>"

        let prompt = WebSearchChatPolicy.prompt(question: question, untrustedResults: results)

        #expect(prompt.hasPrefix(results))
        #expect(prompt.hasSuffix("\n" + question))
        let resultsEnd = try #require(prompt.range(of: results)).upperBound
        let questionStart = try #require(prompt.range(of: question, options: .backwards)).lowerBound
        #expect(resultsEnd <= questionStart)
    }

    @Test func promptWithoutResultsIsQuestionAlone() {
        #expect(WebSearchChatPolicy.prompt(question: "hola", untrustedResults: nil) == "hola")
        #expect(WebSearchChatPolicy.prompt(question: "hola", untrustedResults: "") == "hola")
    }

    @Test func resultsOnlyGoToTheModelTheSearchStartedWith() {
        #expect(WebSearchChatPolicy.mayAnswerWithResults(startedWith: "a", current: "a", modelBlocksSearch: false))
        #expect(!WebSearchChatPolicy.mayAnswerWithResults(startedWith: "a", current: "b", modelBlocksSearch: false))
        #expect(!WebSearchChatPolicy.mayAnswerWithResults(startedWith: "a", current: nil, modelBlocksSearch: false))
        #expect(!WebSearchChatPolicy.mayAnswerWithResults(startedWith: nil, current: nil, modelBlocksSearch: false))
        #expect(!WebSearchChatPolicy.mayAnswerWithResults(startedWith: "a", current: "a", modelBlocksSearch: true))
    }
}
