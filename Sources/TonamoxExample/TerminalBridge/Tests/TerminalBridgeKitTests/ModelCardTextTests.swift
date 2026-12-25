import Foundation
import Testing
@testable import TerminalBridgeKit

private struct Row: Identifiable, Equatable {
    let id: String
    let title: String
    let format: LocalWeightsFormat
}

@Suite struct ModelFamilyGroupingTests {
    private let rows = [
        Row(id: "a4", title: "gemma-4-E2B-it-Q4_K_M.gguf", format: .gguf),
        Row(id: "q", title: "Qwen3-1.7B-Q8_0.gguf", format: .gguf),
        Row(id: "a8", title: "gemma-4-E2B-it-Q8_0.gguf", format: .gguf),
        Row(id: "mlx", title: "gemma 4 E2B it", format: .mlx)
    ]

    private func families() -> [ModelFamily<Row>] {
        ModelFamilyGrouping.families(rows, title: \.title, format: \.format)
    }

    @Test func twoQuantizationsOfOneModelAreOneFamily() {
        let gemma = families()[0]
        #expect(gemma.members.map(\.id) == ["a4", "a8"])
        #expect(gemma.name == "gemma-4-E2B-it")
        #expect(gemma.format == .gguf)
    }

    @Test func familiesKeepTheOrderOfTheirFirstMember() {
        #expect(families().map { $0.members.map(\.id) } == [["a4", "a8"], ["q"], ["mlx"]])
    }

    @Test func ggufAndMLXOfTheSameNameStaySeparate() {
        let keys = families().map(\.id)
        #expect(Set(keys).count == 3)
        #expect(ModelFamilyGrouping.key(title: "gemma-4-E2B-it-Q4_K_M.gguf", format: .gguf)
            != ModelFamilyGrouping.key(title: "gemma-4-E2B-it-Q4_K_M.gguf", format: .mlx))
    }

    @Test func keyIgnoresCaseSeparatorsAndAccents() {
        #expect(ModelFamilyGrouping.key(title: "Modelo-Pequeño-Q4_K_M.gguf", format: .gguf)
            == ModelFamilyGrouping.key(title: "modelo pequeno (Q8_0)", format: .gguf))
    }

    @Test func memberPrefersTheChosenVersionThenTheModelInUseThenTheFirst() {
        let gemma = families()[0]
        #expect(gemma.memberID(chosen: "a8", selectedID: "a4") == "a8")
        #expect(gemma.memberID(chosen: nil, selectedID: "a8") == "a8")
        #expect(gemma.memberID(chosen: "q", selectedID: "mlx") == "a4")
        #expect(gemma.member(chosen: nil, selectedID: nil).id == "a4")
    }

    @Test func noItemsGiveNoFamilies() {
        #expect(ModelFamilyGrouping.families([Row](), title: \.title, format: \.format).isEmpty)
    }
}

@Suite struct ModelSearchFilterTests {
    private let fields = ["Gemma 4 E2B", "GGUF", "Q4_K_M", "unsloth/gemma-4-E2B-it-GGUF"]

    @Test func everyWordMustMatchSomeField() {
        #expect(ModelSearchFilter.matches(query: "gemma gguf", fields: fields))
        #expect(!ModelSearchFilter.matches(query: "gemma mlx", fields: fields))
    }

    @Test func quantizationMatchesWithoutSeparators() {
        #expect(ModelSearchFilter.matches(query: "q4km", fields: fields))
        #expect(ModelSearchFilter.matches(query: "Q4_K", fields: fields))
        #expect(!ModelSearchFilter.matches(query: "q8", fields: fields))
    }

    @Test func caseAndDiacriticsAreIgnored() {
        #expect(ModelSearchFilter.matches(query: "MEDICINA", fields: ["Médicina"]))
        #expect(ModelSearchFilter.matches(query: "código", fields: ["Codigo"]))
    }

    @Test func anEmptyQueryMatchesEverything() {
        #expect(ModelSearchFilter.matches(query: "  ", fields: []))
        #expect(!ModelSearchFilter.matches(query: "x", fields: []))
    }
}

@Suite struct ModelCardTagTests {
    @Test func tagsComeInAFixedOrder() {
        let traits = ModelTraits(thinks: true, acceptsImages: true, runsTools: true, extractsDocuments: true,
                                 domainRaw: "code", hasExperts: true, bitsPerWeight: 2, byteCount: 1_000,
                                 budgetBytes: 4_000)
        #expect(ModelCardTag.tags(traits) == [.reasoning, .vision, .tools, .documents, .domain(.code),
                                               .mixtureOfExperts, .efficient, .light])
        #expect(ModelCardTag.tags(traits).map(\.title) == ["Razonamiento", "Visión", "Herramientas", "Documentos",
                                                           "Código", "Mezcla de expertos", "Eficiente", "Ligero"])
    }

    @Test func nothingRecordedGivesNoTags() {
        #expect(ModelCardTag.tags(ModelTraits()).isEmpty)
        #expect(ModelCardTag.tags(ModelTraits(thinks: false, domainRaw: "astrology")).isEmpty)
    }

    @Test func efficientIsTwoBitsOrFewer() {
        #expect(ModelCardTag.tags(ModelTraits(bitsPerWeight: 1)) == [.efficient])
        #expect(ModelCardTag.tags(ModelTraits(bitsPerWeight: 3)).isEmpty)
    }

    @Test func lightIsAQuarterOfTheBudgetOrLess() {
        #expect(ModelCardTag.isLight(byteCount: 1_600, budgetBytes: 6_400))
        #expect(!ModelCardTag.isLight(byteCount: 1_601, budgetBytes: 6_400))
        #expect(!ModelCardTag.isLight(byteCount: 1_000, budgetBytes: nil))
        #expect(!ModelCardTag.isLight(byteCount: nil, budgetBytes: 6_400))
    }

    @Test func onlyTheDomainHasNoSymbolOfItsOwn() {
        #expect(ModelCardTag.domain(.finance).symbol == nil)
        #expect(ModelCardTag.reasoning.symbol == "brain")
        #expect(ModelDomainTag.allCases.map(\.title) == ["Código", "Seguridad", "Finanzas", "Medicina", "Agentes", "OCR", "Redes", "SQL"])
    }
}

@Suite struct DeviceLimitsTests {
    @Test func theReplyKeepsItsLengthWhenItFits() {
        let limits = DeviceLimits(context: 2048, length: .short, systemPromptTokens: 300)
        #expect(limits.replyTokens == 400)
        #expect(limits.line == "En este iPhone: contexto de 2048 tokens · respuesta de hasta 400 tokens")
        #expect(limits.spokenLine == "en este iPhone, contexto de 2048 tokens, respuestas de hasta 400 tokens")
    }

    @Test func aSmallWindowShortensTheReply() {
        let limits = DeviceLimits(context: 1024, length: .long, systemPromptTokens: 300)
        #expect(limits.replyTokens == 1024 - 300 - ReplyBudget.closeAllowance)
    }

    @Test func aWindowWithoutRoomSaysSo() {
        let limits = DeviceLimits(context: 512, length: .short, systemPromptTokens: 500)
        #expect(limits.replyTokens == 0)
        #expect(limits.line.hasSuffix("sin sitio para la respuesta"))
    }

    @Test func anEstimateSaysUnos() {
        let limits = DeviceLimits(context: 4096, isApproximate: true, length: .medium, systemPromptTokens: 300)
        #expect(limits.line == "En este iPhone: contexto de unos 4096 tokens · respuesta de hasta 800 tokens")
    }
}

@Suite struct ModelCardTextTests {
    @Test func dynamicQuantMarksDoNotSplitAFamily() {
        #expect(ModelCardText.familyName("gemma-4-E2B-it-UD-Q4_K_XL.gguf") == ModelCardText.familyName("gemma-4-E2B-it-Q8_0.gguf"))
        #expect(ModelCardText.familyName("Inkling-2-Mini-AD-IQ1_S.gguf") == "Inkling-2-Mini")
    }

    @Test func museGlimmerQuantsShareOneMarkedFamilyOfThirtyBillion() {
        let file = "Muse-Glimmer-1.5-30B-Uncensored-IQ2_XXS.gguf"
        #expect(ModelCardText.familyName(file) == "Muse-Glimmer-1.5-30B-Uncensored")
        #expect(ModelFamilyGrouping.key(title: file, format: .gguf)
            == ModelFamilyGrouping.key(title: "Muse-Glimmer-1.5-30B-Uncensored-Q4_K_M.gguf", format: .gguf))
        #expect(ModelPickerText.quantization(in: file) == "IQ2_XXS")
        #expect(ModelParameterEstimate.billions(inName: file) == 30)
        #expect(ModifiedModelHeuristic.applies(repoID: "aimlapi/Muse-Glimmer-1.5-30B-Uncensored-GGUF", fileName: file))
    }

    @Test func familyNameDropsExtensionQuantizationAndParentheses() {
        #expect(ModelCardText.familyName("gemma-4-E2B-it-Q4_K_M.gguf") == "gemma-4-E2B-it")
        #expect(ModelCardText.familyName("Qwen3 1.7B (Q4_K_M)") == "Qwen3 1.7B")
        #expect(ModelCardText.familyName("A very long model name that the chip would truncate-Q8_0.gguf")
            == "A very long model name that the chip would truncate")
    }

    @Test func bitsFollowTheQuantizationName() {
        #expect(ModelCardText.bits(inQuantization: "Q4_K_M") == 4)
        #expect(ModelCardText.bits(inQuantization: "IQ2_XXS") == 2)
        #expect(ModelCardText.bits(inQuantization: "IQ1_S") == 1)
        #expect(ModelCardText.bits(inQuantization: "Q8_0") == 8)
        #expect(ModelCardText.bits(inQuantization: "BF16") == 16)
        #expect(ModelCardText.bits(inQuantization: "4 bits") == 4)
        #expect(ModelCardText.bits(inQuantization: "MXFP4") == nil)
    }

    @Test func originLineStatesFacts() {
        #expect(ModelCardText.originLine(.catalogue(repoID: "unsloth/x-GGUF", license: "apache-2.0"))
            == "unsloth/x-GGUF · licencia apache-2.0")
        #expect(ModelCardText.originLine(.catalogue(repoID: "a/b", license: nil)) == "a/b · licencia no indicada")
        #expect(ModelCardText.originLine(.sharedStorage(repoID: "a/b")) == "De a/b")
        #expect(ModelCardText.originLine(.sharedStorage(repoID: "")) == "En el almacenamiento compartido")
        #expect(ModelCardText.originLine(.documents) == "En Documentos de esta app")
    }

    @Test func huggingFaceURLOnlyForOwnerSlashName() {
        #expect(ModelCardText.huggingFaceURL(repoID: "unsloth/gemma-4-E2B-it-GGUF")?.absoluteString
            == "https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF")
        #expect(ModelCardText.huggingFaceURL(repoID: "") == nil)
        #expect(ModelCardText.huggingFaceURL(repoID: "local") == nil)
        #expect(ModelCardText.huggingFaceURL(repoID: "a/b/c") == nil)
        #expect(ModelCardText.huggingFaceURL(repoID: "a/b?x=1") == nil)
    }

    @Test func weightsSummaryTexts() {
        let weights = LocalWeightsSummary(format: .gguf, quantization: "Q4_K_M", byteCount: 3_200_000_000)
        #expect(weights.detail == "GGUF · Q4_K_M · 3,2 GB")
        #expect(weights.sizeText == "3,2 GB")
        #expect(ModelCardText.precisionLine(weights) == "Q4_K_M · unos 4 bits por peso")
        #expect(ModelCardText.useLabel(name: "Gemma 4 E2B", weights: weights) == "Usar Gemma 4 E2B Q4_K_M")
        let estimate = LocalWeightsSummary(format: .mlx, quantization: nil, byteCount: 0, sizeIsApproximate: true)
        #expect(estimate.sizeText == nil)
        #expect(estimate.versionText == ModelBrowserText.unnamedVersion)
        #expect(ModelCardText.useLabel(name: "X", weights: estimate) == "Usar X")
    }

    @Test func theVersionMenuNamesItsModelAndReadsTheVersionItsSizeAndItsFit() {
        let gguf = LocalWeightsSummary(format: .gguf, quantization: "Q4_K_M", byteCount: 3_200_000_000,
                                       sizeIsApproximate: true)
        let unnamed = LocalWeightsSummary(format: .mlx, quantization: nil, byteCount: 2_700_000_000)
        #expect(ModelCardText.versionMenuItem(gguf, fit: .good) == "GGUF · Q4_K_M · aprox. 3,2 GB · Cabe bien")
        #expect(ModelCardText.versionMenuItem(unnamed, fit: .marginal) == "MLX · 2,7 GB · Ajustado a la memoria")
        #expect(ModelCardText.versionMenuItem(unnamed, fit: nil) == "MLX · 2,7 GB")
        #expect(ModelCardText.versionMenuItem(unnamed, fit: .good, download: .paused(fraction: 0.4))
            == "MLX · 2,7 GB · Cabe bien · En pausa")
        let labels = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) { ModelCardText.versionMenuLabel(name: "Qwen3.5 4B") }
        }
        #expect(labels == ["Versión de Qwen3.5 4B", "Version of Qwen3.5 4B", "Qwen3.5 4B 버전", "Qwen3.5 4B的版本"])
        let hints = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) { ModelBrowserText.versionMenuHint }
        }
        #expect(Set(hints).count == AppLanguage.allCases.count)
        #expect(hints[0] != ModelBrowserText.catalogueVersionHint, "one changes the card, the other opens a page")
    }

    @Test func spokenLabelReadsTheCardInOrder() {
        let weights = LocalWeightsSummary(format: .gguf, quantization: "Q4_K_M", byteCount: 3_200_000_000)
        let limits = DeviceLimits(context: 2048, length: .short, systemPromptTokens: 300)
        let spoken = ModelCardText.spokenLabel(name: "Gemma 4 E2B", weights: weights, limits: limits,
                                               tags: [.reasoning, .tools], safetyFiltersRemoved: true)
        #expect(spoken == "Gemma 4 E2B, GGUF, Q4_K_M, 3,2 GB, en este iPhone, contexto de 2048 tokens, respuestas "
            + "de hasta 400 tokens, Razonamiento, Herramientas, " + ModifiedModelHeuristic.label)
    }

    @Test func searchLinkNamesTheQuery() {
        #expect(ModelBrowserText.searchHuggingFace(query: " ") == "Buscar en Hugging Face")
        #expect(ModelBrowserText.searchHuggingFace(query: "gemma ") == "Buscar «gemma» en Hugging Face")
    }

    @Test func recommendationsCopyPointsToTheTightToggleOnlyWhileItIsOff() {
        let toggle = "«Mostrar también los que van justos»"
        #expect(ModelBrowserText.includeTightToggle == "Mostrar también los que van justos")
        #expect(ModelBrowserText.recommendedFooter.contains(toggle))
        #expect(ModelBrowserText.recommendedFooter.contains("descarga manual no aparecen"))
        #expect(ModelBrowserText.noRecommendations(includesTight: false).contains(toggle))
        #expect(!ModelBrowserText.noRecommendations(includesTight: true).contains(toggle))
    }

    @Test func uncensoredSwitchAndFooterUseTheMarkInBothLanguages() {
        #expect(ModelBrowserText.includeUncensoredKey == "modelBrowser.includeUncensored")
        #expect(ModelBrowserText.includeUncensoredToggle == "Mostrar también los modelos sin filtros")
        #expect(ModelBrowserText.uncensoredFooter.hasPrefix("«Sin filtros»"))
        AppLanguage.$override.withValue(.en) {
            #expect(ModelBrowserText.includeUncensoredToggle == "Also Show Models with No Filters")
            #expect(ModelBrowserText.uncensoredFooter.hasPrefix("“No filters”"))
        }
    }
}

@Suite struct ModelSheetTabTests {
    @Test func theTabFollowsWhereTheEngineRuns() {
        #expect(ModelSheetTab.initial(for: nil) == .local)
        #expect(ModelSheetTab.initial(for: .device) == .local)
        #expect(ModelSheetTab.initial(for: .cloud) == .remote)
        #expect(ModelSheetTab.initial(for: .localNetwork) == .remote)
        #expect(ModelSheetTab.allCases.map(\.title) == ["Local", "Remoto"])
    }
}

@Suite struct MeasuredDecodeFieldsTests {
    @Test func oldEntriesWithoutTheNewFieldsStillDecode() throws {
        let old = Data(#"{"gguf:a":{"tokensPerSecond":42.5,"reasoningCounts":true}}"#.utf8)
        let entry = try #require(MeasuredDecodeArchive.decode(old)["gguf:a"])
        #expect(entry.tokensPerSecond == 42.5)
        #expect(entry.contextWindow == nil)
        #expect(entry.thinks == nil)
    }

    @Test func newFieldsRoundTrip() {
        let entries = ["file:x": MeasuredDecode(tokensPerSecond: 20, reasoningCounts: true, contextWindow: 2048,
                                                 thinks: true)]
        #expect(MeasuredDecodeArchive.decode(MeasuredDecodeArchive.encode(entries)) == entries)
    }
}

@Suite struct DraftHeadFileTests {
    @Test func draftHeadsAreNotModelFiles() {
        #expect(LocalGGUFFiles.isDraftHead(fileName: "dspark-Inkling-2-Mini-Q8_0.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "Model-DFlash-Q8_0.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "Qwen3.8-27B-DFlash2-Q8_0.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "qwen3-eagle3-F16.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "llama.speculator.eagle3-F16.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-FastMTP-32K.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "m-FastMTP2-Q8_0.gguf"))
        #expect(LocalGGUFFiles.isDraftHead(fileName: "m-fast-mtp-Q8_0.gguf"))
    }

    @Test(arguments: ["Qwen3.5-0.8B-Qwen3.8-27B-Draft-Q4_K_M.gguf", "qwen3.5-0.8b-qwen3.8-27b-draft-q4_k_m.gguf",
                      "Qwen2.5-Coder-0.5B-QwQ-draft.Q5_K_S.gguf", "MTP-Qwen3.8-Q8_0.gguf"])
    func nameDoesNotHideAnAmbiguousDraftName(fileName: String) {
        #expect(!LocalGGUFFiles.isDraftHead(fileName: fileName))
    }

    @Test func fullModelsWithDraftLikeSubstringsStayModels() {
        #expect(!LocalGGUFFiles.isDraftHead(fileName: "Qwen3.8-27B-MTP-Q4_K_M.gguf"))
        #expect(!LocalGGUFFiles.isDraftHead(fileName: "drafter-7B-Q4_K_M.gguf"))
        #expect(!LocalGGUFFiles.isDraftHead(fileName: "Inkling-2-Mini-AD-IQ1_S.gguf"))
        #expect(!LocalGGUFFiles.isDraftHead(fileName: "Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-MTP-Q4_K_P.gguf"))
        #expect(!LocalGGUFFiles.isDraftHead(fileName: "Breakfast-MTP-Q4_K_M.gguf"))
        #expect(!LocalGGUFFiles.isDraftHead(fileName: "m-fast-Q4_K_M.gguf"))
    }

    @Test func theFolderListingLeavesDraftHeadsOut() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "tonamox draft \(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(atPath: root.path(percentEncoded: false),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: root.path(percentEncoded: false)) }
        let contents = Data("gguf".utf8)
        for name in ["Inkling-2-Mini-AD-IQ1_S.gguf", "dspark-Inkling-2-Mini-Q8_0.gguf",
                     "Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-FastMTP-32K.gguf"] {
            FileManager.default.createFile(atPath: root.appending(path: name).path(percentEncoded: false),
                                           contents: contents)
        }
        #expect(LocalGGUFFiles.list(in: root).map(\.lastPathComponent) == ["Inkling-2-Mini-AD-IQ1_S.gguf"])
    }
}
