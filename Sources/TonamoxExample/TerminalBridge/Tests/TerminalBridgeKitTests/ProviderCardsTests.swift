import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ProviderPresetCatalogueTests {
    private static let consoleHosts: Set<String> = [
        "platform.claude.com", "platform.openai.com", "aistudio.google.com", "openrouter.ai", "console.x.ai",
        "console.mistral.ai", "platform.deepseek.com", "platform.minimax.io", "www.orcarouter.ai",
        "venice.ai", "docs.aws.amazon.com", "platform.silkcompute.com", "z.ai", "console.trymorse.ai",
    ]
    private static let newPresets: [ProviderPreset] = [.xAI, .mistral, .deepSeek, .miniMax, .zAI, .morse, .venice,
                                                         .bedrock]

    @Test func accountsIDsAndDefaultsKeysAreUnique() {
        let all = ProviderPreset.all
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(Set(all.map(\.keychainAccount)).count == all.count)
        #expect(Set(all.map(\.modelDefaultsKey)).count == all.count)
        #expect(Set(all.map(\.choiceID)).count == all.count)
        for preset in all {
            #expect(preset.keychainAccount == "cloud." + preset.id.rawValue)
            #expect(preset.modelDefaultsKey == "remote." + preset.id.rawValue + ".model")
        }
    }

    @Test func existingAccountsSurviveTheNewInitializer() {
        #expect(ProviderPreset.gemini.keychainAccount == "cloud.gemini")
        #expect(ProviderPreset.openRouter.keychainAccount == "cloud.openrouter")
        #expect(ProviderPreset.openRouter.modelDefaultsKey == "remote.openrouter.model")
    }

    @Test func consoleURLsAreHTTPSWithoutQueryOnAnAllowedHost() throws {
        for preset in ProviderPreset.all {
            let parts = try #require(URLComponents(url: preset.keyConsoleURL, resolvingAgainstBaseURL: false))
            #expect(parts.scheme == "https", "\(preset.id)")
            #expect(parts.query == nil, "\(preset.id)")
            #expect(parts.fragment == nil, "\(preset.id)")
            #expect(Self.consoleHosts.contains(parts.host ?? ""), "\(preset.id)")
        }
    }

    @Test func newPresetsHaveADefaultModelAndStayUnpriced() {
        for preset in Self.newPresets {
            #expect(preset.defaultModel?.isEmpty == false, "\(preset.id)")
            #expect(!preset.isPriced, "\(preset.id)")
            #expect(preset.dialect == .openAICompatible, "\(preset.id)")
            #expect(ProvidersFormText.presetFooter(preset).contains(ProvidersFormText.unknownCost), "\(preset.id)")
            #expect(!preset.suggestions.contains(preset.defaultModel ?? ""), "\(preset.id)")
        }
        #expect(ProviderPreset.all.filter(\.isPriced).map(\.id) == [.anthropic, .openAI])
    }

    @Test func endpointsMatchTheOfficialDocumentation() {
        #expect(ProviderPreset.xAI.baseURL.appending(path: "chat/completions").absoluteString
            == "https://api.x.ai/v1/chat/completions")
        #expect(ProviderPreset.mistral.baseURL.appending(path: "chat/completions").absoluteString
            == "https://api.mistral.ai/v1/chat/completions")
        #expect(ProviderPreset.deepSeek.baseURL.appending(path: "chat/completions").absoluteString
            == "https://api.deepseek.com/chat/completions")
        #expect(ProviderPreset.miniMax.baseURL.appending(path: "chat/completions").absoluteString
            == "https://api.minimax.io/v1/chat/completions")
        #expect(ProviderPreset.xAI.defaultModel == "grok-4.20-0309-non-reasoning")
        #expect(ProviderPreset.mistral.defaultModel == "mistral-small-latest")
        #expect(ProviderPreset.deepSeek.defaultModel == "deepseek-flash")
        #expect(ProviderPreset.miniMax.defaultModel == "MiniMax-M3.1-Flash")
    }

    @Test func veniceMatchesItsDocumentation() {
        let venice = ProviderPreset.venice
        #expect(venice.baseURL.appending(path: "chat/completions").absoluteString
            == "https://api.venice.ai/api/v1/chat/completions")
        #expect(venice.keychainAccount == "cloud.venice")
        #expect(venice.modelDefaultsKey == "remote.venice.model")
        #expect(venice.choiceID == "remote:venice")
        #expect(venice.defaultModel == "z-ai-glm-5-3")
        #expect(venice.suggestions == ["zai-org-glm-5-2", "kimi-k2-6"])
        #expect(venice.keyConsoleURL.absoluteString == "https://venice.ai/settings/api")
        #expect(venice.streaming)
        #expect(venice.honoursTemperature)
        #expect(venice.extraBodyFields.isEmpty)
        #expect(venice.iconName == "ProviderVenice")
        #expect(!venice.suggestions.contains { $0.localizedCaseInsensitiveContains("uncensored") })
        #expect(ProviderPreset.all.firstIndex(of: venice) == ProviderPreset.all.count - 2)
    }

    @Test func providerQuirksAreDeclared() {
        #expect(!ProviderPreset.mistral.streaming)
        #expect(ProviderPreset.mistral.behaviourNote != nil)
        #expect(ProviderPreset.deepSeek.extraBodyFields.isEmpty)
        #expect(ProviderPreset.deepSeek.reasoningDialect == .reasoningEffortWithThinkingObject)
        #expect(ProviderPreset.deepSeek.sendsThinkingOffByDefault(model: "deepseek-flash"))
        #expect(!ProviderPreset.deepSeek.sendsThinkingOffByDefault(model: "deepseek-chat"))
        #expect(ProviderPreset.all.filter { !$0.honoursTemperature }.map(\.id) == [.gemini, .miniMax, .zAI])
        #expect(ProviderPreset.all.allSatisfy { $0.extraBodyFields.isEmpty })
        #expect(ProviderPreset.all.filter { $0.reasoningDialect != .omitted }.map(\.id)
            == [.deepSeek, .silkCompute, .zAI, .morse, .venice, .bedrock])
        #expect(ProviderPreset.all.filter { $0.sendsThinkingOffByDefault(model: $0.defaultModel ?? "") }.map(\.id)
            == [.deepSeek])
    }

    @Test func extraFieldsNeverCollideWithTheFieldsTheProviderSends() {
        let reserved: Set<String> = ["model", "messages", "max_tokens", "stream", "stream_options", "temperature"]
        for preset in ProviderPreset.all {
            #expect(reserved.isDisjoint(with: preset.extraBodyFields.keys), "\(preset.id)")
        }
    }

    @Test func fallbackSymbolIsGeneric() {
        #expect(Set(ProviderPreset.all.map(\.symbol)) == [ProviderPreset.cardSymbol])
        #expect(ProviderPreset.cardSymbol == "cloud")
    }

    @Test func shortNamesDropTheCompany() {
        #expect(ProviderPreset.anthropic.shortName == "Claude")
        #expect(ProviderPreset.xAI.shortName == "Grok")
        #expect(ProviderPreset.mistral.shortName == "Mistral")
        #expect(ProvidersFormText.keyField(.deepSeek) == "Clave API de DeepSeek")
        #expect(ProvidersFormText.getKeyHint(.miniMax).contains("consola de MiniMax"))
    }

    @Test func linkFooterNamesEveryPreset() {
        for preset in ProviderPreset.all {
            #expect(ProvidersFormText.linkFooter.contains(preset.shortName), "\(preset.id)")
        }
        #expect(ProvidersFormText.linkFooter.contains("«Remoto»"))
    }

    @Test func retentionNotesAreSpanishAndNamedForTheirProvider() {
        #expect(ProviderPreset.xAI.retentionNote.contains("30 días"))
        #expect(ProviderPreset.deepSeek.retentionNote.contains("República Popular China"))
        #expect(ProviderPreset.miniMax.retentionNote.contains("política de conservación"))
        #expect(ProviderPreset.venice.retentionNote.contains("no guarda ni registra el contenido"))
        #expect(ProviderPreset.venice.retentionNote.contains("metadatos"))
        #expect(ProviderPreset.venice.retentionNote.contains("anonimizado"))
        for preset in Self.newPresets {
            #expect(preset.retentionNote.hasPrefix("Se envía a "), "\(preset.id)")
        }
    }
}

@Suite struct ProviderCardStateTests {
    @Test func presetsDependOnlyOnTheKey() {
        #expect(ProviderCardState.evaluate(hasKey: true, isCustom: false, isConfigured: false, keyMatchesAddress: false)
            == .connected)
        #expect(ProviderCardState.evaluate(hasKey: false, isCustom: false, isConfigured: true, keyMatchesAddress: true)
            == .noKey)
    }

    @Test func customMatrix() {
        func state(_ key: Bool, _ configured: Bool, _ matches: Bool) -> ProviderCardState {
            .evaluate(hasKey: key, isCustom: true, isConfigured: configured, keyMatchesAddress: matches)
        }
        #expect(state(false, false, false) == .notConfigured)
        #expect(state(true, false, true) == .notConfigured)
        #expect(state(false, true, false) == .configured)
        #expect(state(true, true, true) == .connected)
        #expect(state(true, true, false) == .keyForOtherAddress)
    }

    @Test func titlesSymbolsAndSpokenLabels() {
        #expect(ProviderCardState.connected.title == "Conectado")
        #expect(ProviderCardState.noKey.title == "Sin clave")
        #expect(ProviderCardState.configured.title == "Configurado")
        #expect(!ProviderCardState.configured.spokenLabel(name: "Otro").contains("clave guardada"))
        #expect(ProvidersFormText.keyDeletedMessage("Mistral") == "Se borró la clave de Mistral.")
        #expect(ProviderCardState.notConfigured.title == "Sin configurar")
        #expect(ProviderCardState.noKey.spokenLabel(name: "Mistral") == "Mistral, Sin clave")
        #expect(ProviderCardState.connected.spokenLabel(name: "Grok (xAI)").contains("sin comprobar"))
        let all: [ProviderCardState] = [.connected, .configured, .noKey, .notConfigured, .keyForOtherAddress]
        #expect(Set(all.map(\.title)).count == all.count)
        #expect(all.allSatisfy { !$0.symbol.isEmpty })
    }
}

@Suite struct ProviderCardListTests {
    private let localEntry = CustomProvider(address: "http://192.168.1.20:8080/v1", modelID: "qwen3-8b")

    @Test func orderIsFixedRegardlessOfKeys() {
        let none = ProviderCardList.cards(keyed: [], modelIDs: [:], custom: CustomProviderStatus(entry: nil, hasKey: false))
        let some = ProviderCardList.cards(keyed: [.miniMax, .anthropic], modelIDs: [:],
                                          custom: CustomProviderStatus(entry: localEntry, hasKey: false))
        #expect(none.map(\.choice) == ProviderPreset.all.map { .preset($0.id) })
        #expect(some.map(\.choice) == ProviderPreset.all.map { .preset($0.id) } + [.other])
        #expect(Set(some.map(\.id)).count == some.count)
    }

    @Test func detailNamesTheModelOrWhatIsMissing() throws {
        let cards = ProviderCardList.cards(keyed: [.xAI, .openRouter], modelIDs: [.xAI: "grok-4.3"],
                                           custom: CustomProviderStatus(entry: nil, hasKey: false))
        let grok = try #require(cards.first { $0.choice == .preset(.xAI) })
        #expect(grok.state == .connected)
        #expect(grok.detail == "grok-4.3")
        let router = try #require(cards.first { $0.choice == .preset(.openRouter) })
        #expect(router.detail == ModelPickerText.noModelChosenDetail)
        let mistral = try #require(cards.first { $0.choice == .preset(.mistral) })
        #expect(mistral.state == .noKey)
        #expect(mistral.detail == ProviderCardList.noKeyDetail)
    }

    @Test func customCardAppearsWhenStoredOrRequested() throws {
        let hidden = ProviderCardList.cards(keyed: [], modelIDs: [:], custom: CustomProviderStatus(entry: nil, hasKey: false))
        #expect(!hidden.contains { $0.choice == .other })
        let requested = ProviderCardList.cards(
            keyed: [], modelIDs: [:], custom: CustomProviderStatus(entry: nil, hasKey: false, isRequested: true))
        #expect(requested.last?.state == .notConfigured)
        let keyOnly = ProviderCardList.cards(keyed: [], modelIDs: [:], custom: CustomProviderStatus(entry: nil, hasKey: true))
        #expect(keyOnly.last?.choice == .other)
        let configured = ProviderCardList.cards(keyed: [], modelIDs: [:],
                                                custom: CustomProviderStatus(entry: localEntry, hasKey: false))
        let card = try #require(configured.last)
        #expect(card.state == .configured)
        #expect(card.detail.hasPrefix("qwen3-8b · "))
        #expect(card.symbol == ProviderCardList.customSymbol)
    }

    @Test func legacyKeyWithoutOriginIsFlagged() throws {
        let cards = ProviderCardList.cards(keyed: [], modelIDs: [:],
                                           custom: CustomProviderStatus(entry: localEntry, hasKey: true))
        let card = try #require(cards.last)
        #expect(card.state == .keyForOtherAddress)
        #expect(card.detail == ProviderCardList.keyForOtherAddressDetail)
    }
}

@Suite struct RemoteTabContentTests {
    @Test func emptyWithoutKeysOrAConfiguredServer() {
        #expect(RemoteTabContent.isEmpty(keyed: [], custom: CustomProviderStatus(entry: nil, hasKey: false)))
        let unconfigured = CustomProvider(address: "", modelID: "m")
        #expect(RemoteTabContent.isEmpty(keyed: [], custom: CustomProviderStatus(entry: unconfigured, hasKey: false)))
        #expect(!RemoteTabContent.isEmpty(keyed: [.deepSeek], custom: CustomProviderStatus(entry: nil, hasKey: false)))
        #expect(!RemoteTabContent.isEmpty(keyed: [], custom: CustomProviderStatus(entry: nil, hasKey: true)))
        let configured = CustomProvider(address: "http://192.168.1.20:8080/v1", modelID: "m")
        #expect(!RemoteTabContent.isEmpty(keyed: [], custom: CustomProviderStatus(entry: configured, hasKey: false)))
    }

    @Test func claudeAndOpenAINoLongerShowWithoutAKey() {
        #expect(RemoteTabContent.visiblePresets(keyed: []).isEmpty)
        #expect(RemoteTabContent.visiblePresets(keyed: [.openRouter, .anthropic]).map(\.id) == [.anthropic, .openRouter])
    }

    @Test func emptyStateCopy() {
        #expect(RemoteTabContent.emptyTitle == "Sin proveedores conectados")
        #expect(RemoteTabContent.addProvider == "Añadir proveedor")
        #expect(RemoteTabContent.emptyDetail.contains("pedirá permiso"))
    }
}

@Suite struct ProviderIconTests {
    /// TonamoxTerminal's catalog, read from the source tree: a misspelt name would show the fallback silently.
    private static let catalog = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "TonamoxTerminal/ProviderIcons.xcassets")

    private static func imageSet(_ name: String) -> URL {
        catalog.appending(path: name + ".imageset")
    }

    @Test func everyPresetHasAnIconOrNil() {
        let names = ProviderPresetID.allCases.compactMap(\.iconName)
        #expect(Set(names).count == names.count)
        for id in ProviderPresetID.allCases {
            #expect(ProviderPreset.preset(id).iconName == id.iconName)
            if let name = id.iconName { #expect(!name.isEmpty, "\(id)") }
        }
    }

    @Test func everyIconNameHasAnImageSetWithContents() {
        for name in ProviderPresetID.allCases.compactMap(\.iconName) {
            let contents = Self.imageSet(name).appending(path: "Contents.json")
            #expect(FileManager.default.fileExists(atPath: contents.path(percentEncoded: false)), "\(name)")
        }
    }

    /// OrcaRouter's logo is the raster PNG the maintainer supplied; every other icon stays a vector SVG.
    static let rasterIcons: Set<String> = ["ProviderOrcaRouter"]

    /// Single-colour marks render as templates so they follow light and dark mode.
    static let templateIcons: Set<String> = ["ProviderMiniMax", "ProviderZAI", "ProviderMorse"]

    @Test func everyIconIsASingleVectorSVG() throws {
        for name in ProviderPresetID.allCases.compactMap(\.iconName) where !Self.rasterIcons.contains(name) {
            let contents = Self.imageSet(name).appending(path: "Contents.json")
            let data = try Data(contentsOf: contents)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any], "\(name)")
            let images = try #require(json["images"] as? [[String: Any]], "\(name)")
            #expect(images.count == 1, "\(name)")
            let file = try #require(images.first?["filename"] as? String, "\(name)")
            #expect(file.hasSuffix(".svg"), "\(name)")
            let svg = Self.imageSet(name).appending(path: file)
            #expect(FileManager.default.fileExists(atPath: svg.path(percentEncoded: false)), "\(name)")
            let properties = try #require(json["properties"] as? [String: Any], "\(name)")
            #expect(properties["preserves-vector-representation"] as? Bool == true, "\(name)")
            let intent = Self.templateIcons.contains(name) ? "template" : "original"
            #expect(properties["template-rendering-intent"] as? String == intent, "\(name)")
        }
    }

    @Test func rasterIconsAreASinglePNG() throws {
        for name in Self.rasterIcons {
            let data = try Data(contentsOf: Self.imageSet(name).appending(path: "Contents.json"))
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any], "\(name)")
            let images = try #require(json["images"] as? [[String: Any]], "\(name)")
            #expect(images.count == 1, "\(name)")
            let file = try #require(images.first?["filename"] as? String, "\(name)")
            #expect(file.hasSuffix(".png"), "\(name)")
            let png = Self.imageSet(name).appending(path: file)
            #expect(FileManager.default.fileExists(atPath: png.path(percentEncoded: false)), "\(name)")
        }
    }

    @Test func catalogHoldsOnlyIconsAPresetUses() throws {
        let entries = try FileManager.default.contentsOfDirectory(atPath: Self.catalog.path(percentEncoded: false))
        let sets = Set(entries.filter { $0.hasSuffix(".imageset") }.map { String($0.dropLast(".imageset".count)) })
        #expect(sets == Set(ProviderPresetID.allCases.compactMap(\.iconName)))
    }

    @Test func cardsCarryThePresetIconAndOtherKeepsTheGenericSymbol() throws {
        let cards = ProviderCardList.cards(keyed: [], modelIDs: [:],
                                           custom: CustomProviderStatus(entry: nil, hasKey: false, isRequested: true))
        for card in cards {
            switch card.choice {
            case .preset(let id): #expect(card.iconName == id.iconName)
            case .other: #expect(card.iconName == nil && card.symbol == ProviderCardList.customSymbol)
            }
        }
        #expect(cards.contains { $0.choice == .other })
    }
}
