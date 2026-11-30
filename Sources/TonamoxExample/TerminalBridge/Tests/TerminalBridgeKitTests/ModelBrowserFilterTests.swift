import Testing
@testable import TerminalBridgeKit

struct ModelBrowserFilterTests {
    @Test func chipsKeepTheOwnerOrderWithTodosFirst() {
        #expect(ModelBrowserFilter.allCases.map(\.title) == ["Todos", "Ligero", "Agentes", "Sistemas"])
    }

    @Test func todosKeepsEveryCardEvenWithoutTags() {
        #expect(ModelBrowserFilter.all.matches([]))
        #expect(ModelBrowserFilter.all.matches([.vision, .domain(.medicine)]))
    }

    @Test func singleTagChipsKeepOnlyCardsWithTheirTag() {
        for filter in ModelBrowserFilter.allCases {
            guard let tag = filter.tag else { continue }
            #expect(filter.matches([.reasoning, tag]), "\(filter)")
            #expect(!filter.matches([.reasoning, .vision, .domain(.medicine)]), "\(filter)")
            #expect(filter.title == tag.title, "\(filter)")
        }
    }

    @Test func sistemasKeepsEveryComputingDomainAndNothingElse() {
        for domain in [ModelDomainTag.code, .security, .networking, .sql] {
            #expect(ModelBrowserFilter.systems.matches([.domain(domain)]), "\(domain)")
        }
        for domain in [ModelDomainTag.agents, .medicine, .finance, .ocr] {
            #expect(!ModelBrowserFilter.systems.matches([.domain(domain)]), "\(domain)")
        }
        #expect(!ModelBrowserFilter.systems.matches([.light, .tools]))
    }

    @Test func onlyChipsWithoutASingleTagNeedTheirOwnSymbol() {
        #expect(ModelBrowserFilter.all.tag == nil && ModelBrowserFilter.systems.tag == nil)
        #expect(ModelBrowserFilter.systems.symbol != nil)
        #expect(ModelBrowserFilter.light.symbol == nil && ModelBrowserFilter.agents.symbol == nil)
    }
}
