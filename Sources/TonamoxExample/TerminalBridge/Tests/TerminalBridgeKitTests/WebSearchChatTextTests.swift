import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct WebSearchChatTextTests {
    private func summary(name: String = "Fuente", simulated: Bool = false, fetched: Int = 2, requested: Int = 2,
                         singlePage: Bool = false, results: Int = 6,
                         total: Int? = nil, hosts: [String] = ["example.test", "example.test"],
                         used: Bool = true) -> WebSearchSentSummary {
        WebSearchSentSummary(query: "swift actors [REDACTED_EMAIL]", sourceName: name, isSimulated: simulated,
                             pagesFetched: fetched, pagesRequested: requested, singlePageSource: singlePage,
                             resultCount: results, totalResults: total, hosts: hosts, wasUsed: used)
    }

    @Test func sentLabelNamesSourceQueryPagesAndHosts() {
        let label = WebSearchChatText.sentLabel(summary())
        #expect(label == "Búsqueda web · Fuente · enviado: «swift actors [REDACTED_EMAIL]» · 2 de 2 páginas · "
            + "6 resultados de example.test")
    }

    @Test func sentLabelMarksSimulatedSource() {
        #expect(WebSearchChatText.sentLabel(summary(simulated: true)).contains("Fuente · Simulada"))
        let named = WebSearchChatText.sentLabel(summary(name: "Simulada (DEBUG)", simulated: true))
        #expect(named.components(separatedBy: "Simulada").count == 2)
    }

    @Test func sentLabelCapsHosts() {
        let hosts = ["a.test", "b.test", "a.test", "c.test", "d.test", "e.test", "f.test"]
        let label = WebSearchChatText.sentLabel(summary(hosts: hosts))
        #expect(label.hasSuffix("de a.test, b.test, c.test, d.test y 2 más"))
    }

    @Test func singlePageNoteInLabel() {
        let label = WebSearchChatText.sentLabel(summary(fetched: 1, singlePage: true, results: 1, hosts: ["x.test"]))
        #expect(label.contains("1 de 2 páginas (la fuente solo tenía una)"))
        #expect(label.hasSuffix("1 resultado de x.test"))
    }

    @Test func labelCountsOnlyResultsGivenToTheModel() {
        let label = WebSearchChatText.sentLabel(summary(results: 6, total: 20, hosts: ["a.test", "b.test"]))
        #expect(label.hasSuffix("6 de 20 resultados de a.test, b.test"))
        let spoken = WebSearchChatText.sentAccessibilityLabel(summary(results: 6, total: 20, hosts: ["a.test"]))
        #expect(spoken.hasSuffix("Se usaron 2 de 2 páginas y 6 de 20 resultados de a.test."))
    }

    @Test func stoppedTurnSaysWhatWasSentButNotUsed() {
        let stopped = summary(used: false)
        let label = WebSearchChatText.sentLabel(stopped)
        #expect(label == "Búsqueda web · Fuente · enviado: «swift actors [REDACTED_EMAIL]» · 2 de 2 páginas · "
            + "resultados no usados (detenido)")
        let spoken = WebSearchChatText.sentAccessibilityLabel(stopped)
        #expect(!spoken.contains("Se usaron"))
        #expect(spoken.hasSuffix("Se obtuvieron 2 de 2 páginas, pero se detuvo antes de usar los resultados."))
    }

    @Test func noResultsLabel() {
        #expect(WebSearchChatText.sentLabel(summary(results: 0, hosts: [])).hasSuffix("sin resultados"))
    }

    @Test func accessibilityLabelIsASentence() {
        let label = WebSearchChatText.sentAccessibilityLabel(summary(simulated: true))
        #expect(label == "Búsqueda web con Fuente · Simulada. Se envió la consulta «swift actors [REDACTED_EMAIL]». "
            + "Se usaron 2 de 2 páginas y 6 resultados de example.test.")
    }

    @Test func copyIsSingleLineSpanish() {
        let texts = [
            WebSearchChatText.toggleTitle, WebSearchChatText.toggleFooter, WebSearchChatText.sheetTitle,
            WebSearchChatText.queryFooter, WebSearchChatText.resultsFooter, WebSearchChatText.notApproved,
            WebSearchChatText.noQuery, WebSearchChatText.simulatedFooter, WebSearchChatText.pagesLine(2),
            WebSearchChatText.failed(reason: "x"),
        ]
        #expect(texts.allSatisfy { !$0.isEmpty && !$0.contains("\n") })
        #expect(WebSearchChatText.toggleTitle == "Búsqueda web")
        #expect(WebSearchChatText.toggleFooter.contains("nunca se busca"))
    }

    @Test func uncensoredModelCopyExplainsWhyAndWhatToDo() {
        let texts = [WebSearchChatText.uncensoredModelOff, WebSearchChatText.uncensoredModelAccessibility]
        #expect(texts.allSatisfy { !$0.isEmpty && !$0.contains("\n") && $0.contains("Elige otro modelo") })
        #expect(WebSearchChatText.uncensoredModelOff.contains("filtros de seguridad"))
    }
}
