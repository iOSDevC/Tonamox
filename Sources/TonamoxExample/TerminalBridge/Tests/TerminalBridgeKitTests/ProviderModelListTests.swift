import Foundation
import Testing
@testable import TerminalBridgeKit

/// `Fixtures/Venice/models-text.json`: eight entries of the public `GET /models?type=text`, fetched 2026-12-01.
@Suite struct ProviderModelListTests {
    private static let beforeRemovals = date("2026-11-20T00:00:00Z")
    private static let afterGLM51Removal = date("2026-12-02T00:00:00Z")

    private static func date(_ text: String) -> Date {
        guard let value = ISO8601DateFormatter().date(from: text) else { preconditionFailure(text) }
        return value
    }

    private func fixture() throws -> [ProviderModelEntry] {
        let url = try #require(Bundle.module.url(forResource: "models-text", withExtension: "json",
                                                 subdirectory: "Fixtures/Venice"))
        return try ProviderModelListDecoder.decode(Data(contentsOf: url), format: .venice)
    }

    private func entry(_ id: String) throws -> ProviderModelEntry {
        try #require(try fixture().first { $0.id == id })
    }

    @Test func veniceDeclaresAPublicTextListAndOthersNone() throws {
        let endpoint = try #require(ProviderPreset.venice.modelCatalog)
        #expect(endpoint.url.absoluteString == "https://api.venice.ai/api/v1/models?type=text")
        #expect(endpoint.listFormat == .venice)
        #expect(!endpoint.sendsKey)
        #expect(endpoint.host == "api.venice.ai")
        #expect(ProviderPreset.all.filter { $0.modelCatalog != nil }.map(\.id) == [.venice])
    }

    @Test func decodesEveryFixtureEntry() throws {
        let entries = try fixture()
        #expect(entries.count == 8)
        let glm = try entry("z-ai-glm-5-3")
        #expect(glm.privacy == .privateInference)
        #expect(glm.inputUSDPerMillion == 1.75 && glm.outputUSDPerMillion == 5.5)
        #expect(glm.contextTokens == 1_000_000)
        #expect(glm.supportsReasoning && glm.supportsTools && !glm.supportsVision)
        #expect(!glm.isUncensored && !glm.isDeprecated)
        let gemini = try entry("gemini-4-carbon")
        #expect(gemini.privacy == .anonymized && gemini.supportsVision)
    }

    @Test func uncensoredBetaAndEncryptedFlagsAreRead() throws {
        #expect(try entry("venice-uncensored-1-2").isUncensored)
        let qwen = try entry("qwen-3-8-27b")
        #expect(qwen.isUncensored && qwen.isBeta)
        #expect(try entry("e2ee-qwen-2-5-7b-p").offersEndToEndEncryption)
        #expect(try entry("deepseek-v4-1-flash-1017-uncensored").traits.contains("default"))
    }

    @Test func deprecationCarriesItsDateAndReplacement() throws {
        let retiring = try entry("zai-org-glm-5-1")
        #expect(retiring.removalDate == Self.date("2026-12-01T16:38:00Z"))
        #expect(retiring.replacementID == "z-ai-glm-5-3")
        #expect(ProviderModelListText.deprecation(retiring) == "Se retira el 1 dic 2026; lo sustituye z-ai-glm-5-3.")
    }

    @Test func removedModelsAreHiddenUnlessInUse() throws {
        let entries = try fixture()
        let before = ProviderModelListFilter.visible(entries, query: "", now: Self.beforeRemovals)
        #expect(before.count == 8)
        let after = ProviderModelListFilter.visible(entries, query: "", now: Self.afterGLM51Removal)
        #expect(!after.map(\.id).contains("zai-org-glm-5-1"))
        let kept = ProviderModelListFilter.visible(entries, query: "", now: Self.afterGLM51Removal,
                                                   keeping: "zai-org-glm-5-1")
        #expect(kept.map(\.id).contains("zai-org-glm-5-1"))
    }

    @Test func offlineModelsAreHidden() {
        let entries = [ProviderModelEntry(id: "on"), ProviderModelEntry(id: "off", isOffline: true)]
        #expect(ProviderModelListFilter.visible(entries, query: "", now: Self.beforeRemovals).map(\.id) == ["on"])
    }

    @Test func providerDefaultsComeFirstThenById() throws {
        let ids = ProviderModelListFilter.visible(try fixture(), query: "", now: Self.beforeRemovals).map(\.id)
        #expect(ids.first == "deepseek-v4-1-flash-1017-uncensored")
        #expect(Array(ids.dropFirst()) == Array(ids.dropFirst()).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        })
    }

    @Test func searchMatchesIdNameAndBadgesWithEveryWord() throws {
        let entries = try fixture()
        let uncensored = ProviderModelListFilter.visible(entries, query: "sin censura", now: Self.beforeRemovals)
        #expect(Set(uncensored.map(\.id)) == ["venice-uncensored-1-2", "qwen-3-8-27b",
                                              "deepseek-v4-1-flash-1017-uncensored"])
        let privateVision = ProviderModelListFilter.visible(entries, query: "privado VISIÓN", now: Self.beforeRemovals)
        #expect(privateVision.allSatisfy { $0.privacy == .privateInference && $0.supportsVision })
        #expect(ProviderModelListFilter.visible(entries, query: "Gemini 4", now: Self.beforeRemovals).map(\.id)
            == ["gemini-4-carbon"])
        #expect(ProviderModelListFilter.visible(entries, query: "zzz", now: Self.beforeRemovals).isEmpty)
    }

    @Test func searchIgnoresAccentsAndCase() throws {
        let entries = try fixture()
        let vision = ProviderModelListFilter.visible(entries, query: "vision", now: Self.beforeRemovals)
        #expect(vision.map(\.id).contains("qwen-3-8-27b"))
        #expect(vision.allSatisfy { $0.supportsVision })
        #expect(Set(ProviderModelListFilter.visible(entries, query: "RAZONAMIENTO", now: Self.beforeRemovals).map(\.id))
            == Set(ProviderModelListFilter.visible(entries, query: "razonamiento", now: Self.beforeRemovals).map(\.id)))
    }

    @Test func missingOptionalFieldsStillDecode() throws {
        let json = #"{"data":[{"id":"bare"},{"id":"spec-only","model_spec":{"privacy":"weird"}},"#
            + #"{"id":"img","type":"image"},{"no-id":true},{"id":"typed","context_length":"oops"}]}"#
        let entries = try ProviderModelListDecoder.decode(Data(json.utf8), format: .venice)
        #expect(entries.map(\.id) == ["bare", "spec-only"])
        let bare = try #require(entries.first)
        #expect(bare.privacy == .unknown && bare.inputUSDPerMillion == nil && bare.contextTokens == nil)
        #expect(ProviderModelListText.price(bare) == "Precio no indicado")
        #expect(ProviderModelListText.context(bare) == nil)
        #expect(ProviderModelListText.badges(bare).isEmpty)
    }

    @Test func unreadableAndEmptyBodiesFail() {
        #expect(throws: ProviderModelListError.unreadable) {
            try ProviderModelListDecoder.decode(Data("<html>".utf8), format: .venice)
        }
        #expect(throws: ProviderModelListError.empty) {
            try ProviderModelListDecoder.decode(Data(#"{"data":[]}"#.utf8), format: .venice)
        }
    }

    @Test func pricesAndContextReadInSpanish() throws {
        #expect(ProviderModelListText.price(try entry("z-ai-glm-5-3"))
            == "Entrada US$ 1,75 · Salida US$ 5,50 por millón de tokens")
        #expect(ProviderModelListText.usd(0.1875) == "0,1875")
        #expect(ProviderModelListText.usd(30) == "30,00")
        #expect(ProviderModelListText.context(try entry("z-ai-glm-5-3")) == "Contexto 1 M tokens")
        #expect(ProviderModelListText.context(ProviderModelEntry(id: "a", contextTokens: 1_048_576))
            == "Contexto 1,05 M tokens")
        #expect(ProviderModelListText.context(ProviderModelEntry(id: "b", contextTokens: 128_000))
            == "Contexto 128 K tokens")
        #expect(ProviderModelListText.context(ProviderModelEntry(id: "c", contextTokens: 512)) == "Contexto 512 tokens")
    }

    @Test func badgesPutUncensoredFirst() throws {
        #expect(ProviderModelListText.badges(try entry("qwen-3-8-27b"))
            == ["Sin censura", "Visión", "Razonamiento", "Herramientas", "Beta"])
    }

    @Test func footerSaysItIsANetworkRequestWithoutTheKey() throws {
        let footer = ProviderModelListText.footer(try #require(ProviderPreset.venice.modelCatalog))
        #expect(footer.contains("api.venice.ai") && footer.contains("petición de red") && footer.contains("sin tu clave"))
        #expect(ProviderModelListText.showAll(.venice) == "Ver todos los modelos de Venice AI")
        #expect(ProviderModelListText.loadFailed(.venice, reason: "código 500")
            == "No se pudo cargar la lista de Venice AI (código 500). Se muestran las sugerencias.")
    }

    @Test func accessibilityLabelIsOneSentence() throws {
        let label = ProviderModelListText.accessibilityLabel(try entry("venice-uncensored-1-2"))
        #expect(label.contains("Privado") && label.contains("Sin censura") && label.contains("Contexto 128 K tokens"))
        #expect(!label.contains(ProviderModelListText.endToEndNote))
    }

    @Test func accessibilityLabelReadsTheEndToEndNoteAndTheIdOnce() throws {
        #expect(ProviderModelListText.accessibilityLabel(try entry("e2ee-qwen-2-5-7b-p"))
            .hasSuffix(ProviderModelListText.endToEndNote))
        let unnamed = ProviderModelListText.accessibilityLabel(ProviderModelEntry(id: "kimi-k2-6"))
        #expect(unnamed.components(separatedBy: "kimi-k2-6").count == 2)
        #expect(unnamed.hasPrefix("kimi-k2-6, Privacidad no indicada"))
    }

    @Test func bodyCollectionStopsAtTheLimit() async throws {
        let small = try await ProviderModelListBody.collect(AsyncStream { continuation in
            Data("abc".utf8).forEach { continuation.yield($0) }
            continuation.finish()
        }, limit: 3)
        #expect(small == Data("abc".utf8))
        await #expect(throws: ProviderModelListError.tooLarge) {
            try await ProviderModelListBody.collect(Self.endless(), limit: 1024)
        }
        await #expect(throws: ProviderModelListError.tooLarge) {
            try await ProviderModelListBody.collect(AsyncStream<UInt8> { $0.finish() }, expectedLength: 1025,
                                                    limit: 1024)
        }
    }

    /// A body that never ends: the collector must stop on its own.
    private static func endless() -> AsyncStream<UInt8> {
        AsyncStream { 0x20 }
    }
}
