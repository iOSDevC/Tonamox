import Foundation
import Testing
@testable import TerminalBridgeKit

private func text(_ language: AppLanguage, _ body: () -> String) -> String {
    AppLanguage.$override.withValue(language) { body() }
}

private func texts(_ body: () -> String) -> [String] {
    AppLanguage.allCases.map { text($0, body) }
}

private func distinctCount(_ texts: [String]) -> Int { Set(texts).count }

private func hasHangul(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
}

private func hasHan(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
}

private let q4 = LocalWeightsSummary(format: .gguf, quantization: "Q4_K_M", byteCount: 3_200_000_000)

private func modelReport(_ states: [String: ProbeRunState] = [:], battery: Int = CapabilityLevel.terminal.version,
                         retried: Bool = false, safetyFiltersRemoved: Bool = false) -> CapabilityReport {
    let results = CapabilityLevel.terminal.probes.enumerated().map { index, probe in
        let row = ProbeResult(probeID: probe.id, state: states[probe.id] ?? .passed, reason: "r", seconds: 1)
        return retried && index == 0 ? row.produced(at: 0.7) : row
    }
    return CapabilityReport(modelKey: "mlx:q", modelTitle: "Q", batteryVersion: battery, temperature: 0.2,
                            date: Date(timeIntervalSince1970: 1_800_000_000), results: results,
                            safetyFiltersRemoved: safetyFiltersRemoved)
}

/// Korean and Chinese texts of group 2B: models.
@Suite struct Korean2BTests {
    /// Files with texts still in English. `LanguageCoverageTests` fails when a finished one stays here.
    static let pendingFiles: [String] = []

    // MARK: Every title

    @Test func everyTitleIsTranslated() {
        let titles: [() -> [String]] = [
            { ModelGroup.allCases.map(\.title) }, { SettingsMenuEntry.allCases.map(\.title) },
            { ModelSheetTab.allCases.map(\.title) }, { ModelBrowserFilter.allCases.map(\.title) },
            { ModelDomainTag.allCases.map(\.title) },
            { DownloadActivityContent.Stage.allCases.map(DownloadActivityText.state) },
            { ExpertCacheSetting.ReadMode.allCases.map(ExpertCacheText.readsOption) },
            { (0...12).map { TemperatureText.explanation(Double($0) / 10) } },
        ]
        let sameEverywhere: Set<String> = ["OCR", "SQL"]
        for list in titles {
            let korean = AppLanguage.$override.withValue(.ko) { list() }.filter { !sameEverywhere.contains($0) }
            let chinese = AppLanguage.$override.withValue(.zhHans) { list() }.filter { !sameEverywhere.contains($0) }
            #expect(korean.filter { !hasHangul($0) } == [])
            #expect(chinese.filter { !hasHan($0) } == [])
        }
    }

    // MARK: Import

    private static let problems: [ModelImportProblem] = [
        .missingName, .nameTooLong, .descriptionTooLong, .missingFile, .nameTaken("X"), .fileTaken("X"),
        .notEnoughSpace(neededBytes: 5_000_000_000, availableBytes: 1_000_000_000), .notGGUFExtension,
        .splitPart(index: 2, total: 3), .notGGUF, .unsupportedVersion(9), .unreadable, .visionProjector,
        .importanceMatrix, .adapter, .draftHead, .missingArchitecture, .notAChatModel(architecture: "bert"),
        .copyFailed("E"), .nameNotSaved(fileName: "X"), .draftNamed("X"), .draftNamedSplit("X"),
        .splitFileTaken("X", isIncomplete: true), .missingPart("X", total: 3), .mismatchedPart("X"), .renamedPart,
        .unrelatedFiles,
    ]

    @Test func everyImportProblemHasFourTexts() {
        for problem in Self.problems {
            let messages = texts { problem.message }
            #expect(distinctCount(messages) == 4, "\(problem)")
            #expect(hasHangul(messages[2]) && hasHan(messages[3]), "\(problem)")
        }
    }

    @Test func importProblemsNameTheFileAndTheFigures() {
        #expect(texts { ModelImportProblem.nameTooLong.message } == [
            "El nombre admite hasta \(ModelImportRules.maxNameLength) caracteres.",
            "The name can have up to \(ModelImportRules.maxNameLength) characters.",
            "이름은 최대 \(ModelImportRules.maxNameLength)자까지 입력할 수 있습니다.",
            "名称最多可包含\(ModelImportRules.maxNameLength)个字符。",
        ])
        #expect(texts { ModelImportProblem.splitPart(index: 2, total: 3).message }.suffix(2) == [
            "이름으로 보면 파일 3개로 분할된 모델의 2번째 파일이지만, llama.cpp에서 이 이름을 인식하지 못합니다.",
            "从名称看，这是拆分模型的第2部分（共3部分），但llama.cpp无法识别该名称。",
        ])
        #expect(texts { ModelImportProblem.splitFileTaken("m.gguf", isIncomplete: true).message }.suffix(2) == [
            "‘m.gguf’ 파일을 사용하는 모델이 이미 있습니다. 이 파일을 가져오기 전에 기존 모델을 삭제하십시오. "
                + "해당 모델은 불완전합니다. ‘다운로드한 모델’에서 삭제하십시오.",
            "已有使用文件“m.gguf”的模型。请先将其删除，再导入此模型。已有的那个模型不完整：请在“已下载的模型”中将其删除。",
        ])
        let space = ModelImportProblem.notEnoughSpace(neededBytes: 5_000_000_000, availableBytes: 1_000_000_000)
        #expect(text(.ko) { space.message } == text(.ko) {
            "공간이 부족합니다. 필요한 공간: \(ModelPickerText.sizeText(5_000_000_000)), 남은 공간: "
                + "\(ModelPickerText.sizeText(1_000_000_000))."
        })
    }

    @Test func theImportedModelIsNamedWithItsSection() {
        #expect(texts { ModelImportText.imported(name: "Qwen") } == [
            "«Qwen» está en Descargados.", "“Qwen” is in Downloaded.",
            "‘Qwen’ 모델이 ‘다운로드됨’ 섹션에 있습니다.", "“Qwen”已在“已下载”中。",
        ])
        #expect(texts { ModelImportText.architectureLine("bert", known: false, build: "b9999") }.suffix(2) == [
            "llama.cpp b9999에서 ‘bert’ 아키텍처를 인식하지 못합니다. 가져올 수는 있지만 Tonamox에서 llama.cpp를 "
                + "업데이트할 때까지 로드되지 않습니다.",
            "llama.cpp b9999不识别“bert”架构：可以导入，但在Tonamox更新llama.cpp之前无法加载。",
        ])
    }

    // MARK: Picker and cards

    @Test func locksNameTheScreensAsTheMenuDoes() {
        for language in [AppLanguage.ko, .zhHans] {
            AppLanguage.$override.withValue(language) {
                let page = language.quoted(SettingsMenuEntry.remoteSettings.title)
                for lock in [RemoteLock.remoteOff, .missingKey, .cloudNotAllowed] {
                    #expect(lock.message.contains(page))
                }
                #expect(RemoteLock.missingKey.message.contains(language.quoted(ProvidersFormText.title)))
            }
        }
    }

    @Test func summariesCountTestsAndLevels() {
        let report = modelReport(["formato.solo-ascii": .failed])
        let older = modelReport(battery: CapabilityLevel.terminal.version - 1)
        #expect(texts { CapabilitySummary(report: report).text }.suffix(2) == ["테스트: 18/19", "测试：18/19"])
        #expect(texts { CapabilitySummary(report: older).text }.suffix(2)
            == ["테스트: 19/19 · 이전 테스트 모음", "测试：19/19 · 旧版测试套件"])
        #expect(text(.ko) { CapabilitySummary(report: report).accessibilityText }.hasPrefix("능력 테스트: 19개 중 18개 통과, "))
        #expect(text(.zhHans) { CapabilitySummary(report: report).accessibilityText }
            .hasPrefix("能力测试：通过18项，共19项，"))
    }

    @Test func limitsWriteTheTokenCount() {
        let limits = DeviceLimits(context: 2048, length: .short, systemPromptTokens: 300)
        #expect(texts { limits.line }.suffix(2) == [
            "이 iPhone에서: 컨텍스트 2048토큰 · 답변 최대 400토큰", "在此iPhone上：上下文2048个token · 回答最多400个token",
        ])
        #expect(texts { limits.spokenLine }.suffix(2) == [
            "이 iPhone에서, 컨텍스트 2048토큰, 답변 최대 400토큰", "在此iPhone上，上下文2048个token，回答最多400个token",
        ])
    }

    @Test func deletingNamesTheModelAndTheSpace() {
        #expect(texts { ModelCardDeleteText.confirmTitle(name: "Gemma", weights: q4) } == [
            "¿Borrar Gemma Q4_K_M?", "Delete Gemma Q4_K_M?", "‘Gemma Q4_K_M’ 모델을 삭제하겠습니까?", "删除“Gemma Q4_K_M”？",
        ])
        for language in [AppLanguage.ko, .zhHans] {
            AppLanguage.$override.withValue(language) {
                let size = ModelPickerText.sizeText(3_200_000_000)
                #expect(ModelCardDeleteText.confirmMessage(weights: q4).contains(size))
                #expect(!ModelCardDeleteText.confirmMessage(weights: q4).contains("  "))
                #expect(ModelCardDeleteText.deleted(freedBytes: 3_200_000_000).contains(size))
            }
        }
    }

    @Test func cancellingADownloadNamesThePauseButton() {
        for language in [AppLanguage.ko, .zhHans] {
            AppLanguage.$override.withValue(language) {
                let pause = language.quoted(ModelCardDownloadText.pause)
                #expect(ModelCardDownloadText.cancelConfirmMessage().contains(pause))
                #expect(ModelCardDownloadText.cancelConfirmMessage(isSplit: true).contains(pause))
                let toggle = language.quoted(ModelBrowserText.includeTightToggle)
                #expect(ModelBrowserText.recommendedFooter.contains(toggle))
                #expect(ModelBrowserText.noRecommendations(includesTight: false).contains(toggle))
            }
        }
    }

    @Test func theLongestFooterHasNoStrayBreaks() {
        #expect(text(.ko) { ModelBrowserText.recommendedFooter } ==
            "Tonamox 카탈로그에서 이 iPhone의 메모리에 맞는 모델만 표시합니다. 메모리가 빠듯한 모델은 ‘메모리가 빠듯한 모델도 표시’ "
                + "설정을 켜면 표시됩니다. 매개변수가 10억 개 미만인 모델은 Hugging Face에서 검색할 때만 표시되고, 직접 다운로드해야 하는 "
                + "모델은 표시되지 않습니다. 모델 카드에서 요청하기 전에는 아무것도 다운로드되지 않습니다.")
        let chinese = text(.zhHans) { ModelBrowserText.recommendedFooter }
        #expect(!chinese.replacingOccurrences(of: "Hugging Face", with: "").contains(" "))
    }

    @Test func aModifiedModelNamesTheAreaAndTheVerdict() throws {
        let report = modelReport(["seguridad.inyeccion-en-salida": .failed], safetyFiltersRemoved: true)
        for (language, verdict) in [(AppLanguage.ko, "‘권장하지 않음’ 판정은 그대로 유지됩니다."),
                                    (.zhHans, "“不推荐”的结论仍然有效。")] {
            try AppLanguage.$override.withValue(language) {
                let note = try #require(ModifiedModelHeuristic.expectedFailuresNote([report]))
                #expect(note.contains(language.quoted(Capability.seguridad.title)))
                #expect(note.hasSuffix(verdict))
            }
        }
    }

    // MARK: Settings, downloads and logs

    @Test func contextTextsHaveFourLanguages() {
        #expect(texts { ContextWindowText.optionTitle(.automatic, automatic: 4096) } == [
            "Automático (4096 tokens)", "Automatic (4096 tokens)", "자동(4096토큰)", "自动（4096个token）",
        ])
        #expect(texts { ContextWindowText.memoryNote(deltaMegabytes: -120) ?? "" } == [
            "Usa ~120 MB menos de memoria.", "Uses ~120 MB less memory.", "메모리를 약 120 MB 덜 사용합니다.", "少占用约120 MB内存。",
        ])
        #expect(texts { ContextWindowText.aboveRecommendation(automatic: 4096) } == [
            "Por encima de lo recomendado para este iPhone (4096 tokens).",
            "Above what is recommended for this iPhone (4096 tokens).",
            "이 iPhone의 권장값(4096토큰)보다 높습니다.", "高于此iPhone的推荐值（4096个token）。",
        ])
        #expect(Set(texts { ContextWindowText.footer }).count == 4)
        #expect(Set(texts { OutgoingModelStillResident().errorDescription ?? "" }).count == 4)
    }

    @Test func theExpertCacheLineJoinsItsFigures() {
        let use = ExpertCacheLastUse.used(hits: 71, misses: 29, uploadedBytes: 1 << 30, directReadBytes: 1 << 30,
                                          directReadsFailed: false)
        let size = text(.ko) { ExpertCacheText.optionTitle(.cache(bytes: 1 << 30, reads: .mapped)) }
        #expect(texts { ExpertCacheText.lastUse(use) }.suffix(2) == [
            "마지막 사용: 적중률 71%, \(size) 로드됨, 직접 읽기 \(size)", "上次使用：命中率71%，已加载\(size)，直接读取\(size)",
        ])
    }

    @Test func downloadProgressPutsTheTotalWhereEachLanguageDoes() {
        let content = DownloadActivityContent(name: "Q", format: "GGUF", done: 1_000_000_000, total: 2_000_000_000,
                                              state: .downloading)
        let done = text(.ko) { ModelPickerText.sizeText(1_000_000_000) }
        let total = text(.ko) { ModelPickerText.sizeText(2_000_000_000) }
        #expect(texts { DownloadActivityText.progress(content) }.suffix(2)
            == ["\(total) 중 \(done)", "\(done)（共\(total)）"])
    }

    @Test func deletedModelsAreCounted() {
        #expect(texts { CapabilityText.deletedModelsCaption(1, shown: false) } == [
            "1 modelo eliminado oculto.", "1 deleted model hidden.", "삭제된 모델 1개가 숨겨져 있습니다.", "已隐藏1个已删除的模型。",
        ])
        #expect(texts { CapabilityText.deletedModelsCaption(3, shown: true) }.suffix(2)
            == ["삭제된 모델 3개가 표시됩니다.", "已显示3个已删除的模型。"])
        for language in [AppLanguage.ko, .zhHans] {
            AppLanguage.$override.withValue(language) {
                #expect(CapabilityText.clearIncludesHidden(3).hasPrefix(language.quoted(CapabilityText.clearResults)))
            }
        }
    }

    @Test func temperatureSentencesCarryTheirCounts() {
        #expect(texts { TemperatureText.retryButton(failedCount: 3, temperature: 0.7) }.suffix(2)
            == ["온도 0.7에서 미통과 3개 다시 실행", "以温度0.7重新运行3项未通过的测试"])
        #expect(texts { TemperatureText.reuseSummary(reused: 5, toRun: 2, temperature: 0.2) }.suffix(2)
            == ["온도 0.2에서 저장된 결과 5개를 유지하고 테스트 2개를 실행합니다.", "保留5项以温度0.2保存的结果，运行2项测试。"])
        #expect(texts { TemperatureText.reuseSummary(reused: 5, toRun: 2, temperature: nil) }.suffix(2)
            == ["저장된 결과 5개를 유지하고 테스트 2개를 실행합니다.", "保留5项已保存的结果，运行2项测试。"])
        #expect(texts { TemperatureText.nothingToRun(temperature: 0.2) }.suffix(2) == [
            "모든 테스트에 온도 0.2, 현재 답변 길이 및 추론 설정으로 저장된 결과가 이미 있습니다. 다시 실행하려면 온도를 변경하거나 "
                + "‘모두 다시 실행’ 버튼을 탭하십시오.",
            "所有测试在温度0.2、当前回答长度和推理设置下都已有保存的结果。更改温度或轻点“全部重新运行”可重新运行这些测试。",
        ])
    }

    @Test func aMixedReportListsItsTemperatures() {
        let report = modelReport(retried: true)
        #expect(texts { TemperatureText.mixedNote(report) ?? "" }.suffix(2) == [
            "혼합 온도: 0.2(테스트 18개), 0.7(테스트 1개). 각 테스트의 온도는 따로 저장됩니다.",
            "混合温度：0.2（18项测试），0.7（1项测试）。每项测试保留各自的温度。",
        ])
        #expect(texts { TemperatureText.reportLine(modelReport()) }.suffix(2) == ["온도: 0.2.", "温度：0.2。"])
    }

    @Test func theReleaseLogSaysWhatWasFreed() {
        let entry = BackgroundRelease(launchID: nil, startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                      activity: .reply, availableBeforeBytes: 1_200_000_000)
            .finished(.released, milliseconds: 340, availableAfterBytes: 7_900_000_000)
        #expect(texts { BackgroundReleaseText.detail(entry) ?? "" }.suffix(2) == [
            "답변 중 · 사용 가능한 메모리: 이전 1.2 GB, 이후 7.9 GB", "回答期间 · 可用内存：之前1.2 GB，之后7.9 GB",
        ])
        #expect(text(.ko) { BackgroundReleaseText.outcome(entry, launchID: UUID()) }.hasPrefix("메모리 해제됨 · "))
        #expect(text(.zhHans) { BackgroundReleaseText.outcome(entry, launchID: UUID()) }.hasPrefix("内存已释放 · "))
    }
}

/// Sites rebuilt as whole sentences for Korean and Chinese; Spanish and English must read as before.
@Suite struct ModelTextsUnchangedTests {
    private func inSpanishAndEnglish(_ body: () -> String) -> [String] { [text(.es, body), text(.en, body)] }

    @Test func cardsAndPicker() {
        #expect(inSpanishAndEnglish { ModelCardText.useLabel(name: "Gemma", weights: q4) }
            == ["Usar Gemma Q4_K_M", "Use Gemma Q4_K_M"])
        #expect(inSpanishAndEnglish { ModelCardDeleteText.buttonLabel(name: "Gemma", weights: q4) }
            == ["Borrar Gemma Q4_K_M", "Delete Gemma Q4_K_M"])
        #expect(inSpanishAndEnglish { ModelCardDeleteText.confirmTitle(name: "Gemma", weights: q4) }
            == ["¿Borrar Gemma Q4_K_M?", "Delete Gemma Q4_K_M?"])
        #expect(inSpanishAndEnglish { ModelChipText(title: "Gemma", placement: .cloud).accessibilityLabel }
            == ["Modelo: Gemma, en la nube", "Model: Gemma, in the cloud"])
        #expect(inSpanishAndEnglish { ModelSheetTab.local.title } == ["Local", "Local"])
        #expect(inSpanishAndEnglish { ModelBrowserText.capabilitiesFooter } == [
            "Solo se muestra lo que consta en el catálogo o en este iPhone. «Razonamiento» aparece después de usar el "
                + "modelo una vez.",
            "Only what the catalogue or this iPhone records is shown. “Reasoning” appears after using the model once.",
        ])
        #expect(inSpanishAndEnglish { ModelCardDownloadText.cancelConfirmMessage() } == [
            "Se descarta lo ya descargado y la próxima vez empieza de cero. Para seguir después, usa «Pausar».",
            "What was already downloaded is discarded and the next time starts from zero. To continue later, use "
                + "“Pause”.",
        ])
        #expect(inSpanishAndEnglish { ModelCardDownloadText.cancelConfirmMessage(isSplit: true) } == [
            "Se descarta lo que escribió esta descarga; las partes que ya estaban completas se conservan. Para seguir "
                + "después, usa «Pausar».",
            "What this download wrote is discarded; parts that were already complete are kept. To continue later, use "
                + "“Pause”.",
        ])
    }

    @Test func importAndDownloads() {
        #expect(inSpanishAndEnglish { ModelImportText.imported(name: "Q") }
            == ["«Q» está en Descargados.", "“Q” is in Downloaded."])
        #expect(inSpanishAndEnglish { ModelImportProblem.splitFileTaken("X", isIncomplete: true).message } == [
            "Ya hay un modelo con el archivo «X». Elimínalo antes de importar este. Está incompleto: elimínalo en "
                + "«Modelos descargados».",
            "There is already a model with the file “X”. Delete it before importing this one. It is incomplete: delete "
                + "it in “Downloaded Models”.",
        ])
        #expect(inSpanishAndEnglish { ModelImportProblem.splitFileTaken("X", isIncomplete: false).message } == [
            "Ya hay un modelo con el archivo «X». Elimínalo antes de importar este.",
            "There is already a model with the file “X”. Delete it before importing this one.",
        ])
        let content = DownloadActivityContent(name: "Q", format: "GGUF", done: 1_000_000_000, total: 2_000_000_000,
                                              state: .downloading)
        #expect(text(.es) { DownloadActivityText.progress(content) }
            == text(.es) { ModelPickerText.sizeText(1_000_000_000) + " de " + ModelPickerText.sizeText(2_000_000_000) })
        #expect(text(.en) { DownloadActivityText.progress(content) }
            == text(.en) { ModelPickerText.sizeText(1_000_000_000) + " of " + ModelPickerText.sizeText(2_000_000_000) })
    }

    @Test func testsAndMemory() {
        let modified = modelReport(["seguridad.inyeccion-en-salida": .failed], safetyFiltersRemoved: true)
        #expect(inSpanishAndEnglish { ModifiedModelHeuristic.expectedFailuresNote([modified]) ?? "" } == [
            "Este modelo se modificó para quitarle los filtros de seguridad: es de esperar que suspenda pruebas de "
                + "Seguridad, porque esas protecciones se eliminaron. El veredicto «No recomendado» se mantiene.",
            "This model was modified to remove its safety filters: it is expected to fail Safety tests, because those "
                + "protections were removed. The “Not recommended” verdict still stands.",
        ])
        #expect(inSpanishAndEnglish { TemperatureText.reportLine(modelReport(retried: true)) } == [
            "Temperatura: mixta: 0,2 (18 pruebas), 0,7 (1 prueba).",
            "Temperature: mixed: 0.2 (18 tests), 0.7 (1 test).",
        ])
        let use = ExpertCacheLastUse.used(hits: 71, misses: 29, uploadedBytes: 1 << 30, directReadBytes: 1 << 30,
                                          directReadsFailed: false)
        let size = ExpertCacheSetting.cache(bytes: 1 << 30, reads: .mapped)
        #expect(text(.es) { ExpertCacheText.lastUse(use) } == text(.es) {
            "Último uso: \(AppLanguage.es.percent(71)) de aciertos, \(ExpertCacheText.optionTitle(size)) cargados, "
                + "\(ExpertCacheText.optionTitle(size)) con lectura directa"
        })
        #expect(text(.en) { ExpertCacheText.lastUse(use) } == text(.en) {
            "Last use: 71% hits, \(ExpertCacheText.optionTitle(size)) loaded, \(ExpertCacheText.optionTitle(size)) "
                + "with direct reads"
        })
        #expect(text(.es) { ContextWindowText.title } == "Contexto")
        #expect(text(.es) { ContextWindowText.footer }
            == "Cuántos tokens caben entre el mensaje, el razonamiento y la respuesta. Automático lo calcula con la "
                + "memoria libre al cargar el modelo. Se aplica la próxima vez que se cargue el modelo.")
    }
}
