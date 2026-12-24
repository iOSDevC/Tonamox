import Foundation
import Testing
@testable import TerminalBridgeKit

/// Reports and models with run environments for the environment export and comparison tests.
enum EnvironmentExportFixtures {
    typealias Fixtures = EnvironmentFixtures

    /// Two runs: rows 1-3 from `a` (b12655), the rest from `b` (b13000, an hour later).
    static func mixedReport() -> CapabilityReport {
        Fixtures.report(runs: [Fixtures.run("a"), Fixtures.run("b", Fixtures.gguf(engineVersion: "b13000"),
                                                                offset: 3600)], split: 3)
    }

    static func report(key: String, _ environments: [InferenceEnvironment]) -> CapabilityReport {
        let runs = environments.enumerated().map { item in
            Fixtures.run(item.offset == 0 ? "a" : "b", item.element, offset: TimeInterval(item.offset) * 60)
        }
        let base = Fixtures.report(runs: runs, split: environments.count > 1 ? 3 : nil)
        return CapabilityReport(modelKey: key, modelTitle: key, level: base.level, temperature: base.temperature,
                                reasoning: base.reasoning, answerLength: base.answerLength, date: base.date,
                                results: base.results, runs: base.runs)
    }

    /// One model per list of environments, lettered A, B, … in order.
    static func models(_ environments: [[InferenceEnvironment]]) -> [ComparedModel] {
        CapabilityPDFContent.comparedModels(environments.enumerated().map { item in
            [report(key: "gguf:m\(item.offset)", item.element)]
        })
    }

    static func mlx() -> InferenceEnvironment {
        var environment = InferenceEnvironment(engine: "mlx")
        environment.engineVersion = "3.31.3"
        environment.wrapperVersion = "0.31.3"
        environment.versionSource = .pinned
        environment.appBuild = "42"
        environment.osName = "iOS"
        environment.osBuild = "24A100"
        environment.deviceModel = "iPhone18,2"
        environment.repoID = "mlx-community/Qwen3-4B-4bit"
        return environment
    }

    /// Splits one CSV record, honouring quotes ("iPhone18,2" is quoted).
    static func csvCells(_ line: String) -> [String] {
        var cells = [""]
        var quoted = false
        for character in line {
            if character == "\"" {
                quoted.toggle()
            } else if character == ",", !quoted {
                cells.append("")
            } else {
                cells[cells.count - 1].append(character)
            }
        }
        return cells
    }

    static func jsonObject(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

private func english<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.en, operation: body)
}

private func spanish<T>(_ body: () throws -> T) rethrows -> T {
    try AppLanguage.$override.withValue(.es, operation: body)
}

extension CapabilityExportTests {
    private typealias Exports = EnvironmentExportFixtures

    @Test func jsonCarriesRunsEnvironmentsOnceAndTheAppBuild() throws {
        let report = Exports.mixedReport()
        let data = try CapabilityExport.json([report], options: .init(appVersion: "1.0", appBuild: "42"),
                                             exportedAt: Self.exportDate)
        let object = try Exports.jsonObject(data)
        #expect(object["appBuild"] as? String == "42")
        let environments = try #require(object["environments"] as? [[String: Any]])
        #expect(environments.map { $0["id"] as? String } == ["e1", "e2"])
        #expect(environments.map { $0["engineVersion"] as? String } == ["b12655", "b13000"])
        #expect(environments[0]["deviceModel"] as? String == "iPhone18,2")
        #expect(environments[0]["probeBankHash"] == nil)
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        #expect(level["mixedEnvironments"] as? Bool == true)
        let runs = try #require(level["runs"] as? [[String: Any]])
        #expect(runs.map { $0["id"] as? String } == ["a", "b"])
        #expect(runs.map { $0["environmentID"] as? String } == ["e1", "e2"])
        #expect(runs[0]["probeBankHash"] as? String == report.level.probeBankHash)
        #expect(runs[0]["ending"] as? String == "finished")
        #expect(runs[0]["durationSeconds"] as? Double == 60)
        #expect((runs[0]["interruptions"] as? [String: Any])?["busyRetries"] as? Int == 1)
        let rows = try #require(level["results"] as? [[String: Any]])
        #expect(rows.prefix(3).allSatisfy { $0["runID"] as? String == "a" })
        #expect(rows.dropFirst(3).allSatisfy { $0["runID"] as? String == "b" })
        #expect(rows.allSatisfy { $0["attempts"] == nil })
    }

    private static func reportWithLoads(_ loads: [BatteryModelLoad?]) -> CapabilityReport {
        let runs = zip(["a", "b", "c"], loads).enumerated().map { item in
            var run = EnvironmentFixtures.run(item.element.0, offset: TimeInterval(item.offset) * 60)
            run.recordLoad(item.element.1)
            return run
        }
        return EnvironmentFixtures.report(runs: runs, split: 3)
    }

    private static let measuredLoad = BatteryModelLoad.measured(
        ModelLoadFigures(seconds: 12.34, availableBeforeBytes: 8_100_000_000, availableAfterBytes: 3_200_000_000))

    @Test func runsThatDifferOnlyInTheLoadShareOneEnvironment() throws {
        let report = Self.reportWithLoads([Self.measuredLoad, .alreadyLoaded])
        let object = try Exports.jsonObject(CapabilityExport.json([report], options: .init(),
                                                                  exportedAt: Self.exportDate))
        #expect((object["environments"] as? [Any])?.count == 1)
        #expect(!report.hasMixedEnvironments)
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        let runs = try #require(level["runs"] as? [[String: Any]])
        #expect(runs.map { $0["environmentID"] as? String } == ["e1", "e1"])
        #expect(runs.map { $0["modelAlreadyLoaded"] as? Bool } == [false, true])
        #expect(runs[0]["loadSeconds"] as? Double == 12.34)
        #expect(runs[0]["availableBeforeLoadBytes"] as? Int == 8_100_000_000)
        #expect(runs[0]["availableAfterLoadBytes"] as? Int == 3_200_000_000)
        #expect(runs[1]["loadSeconds"] is NSNull)
    }

    @Test func jsonOfARunWithoutALoadWritesNulls() throws {
        let object = try Exports.jsonObject(CapabilityExport.json([Self.reportWithLoads([nil])], options: .init(),
                                                                  exportedAt: Self.exportDate))
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        let run = try #require((level["runs"] as? [[String: Any]])?.first)
        #expect(["modelAlreadyLoaded", "loadSeconds", "availableBeforeLoadBytes", "availableAfterLoadBytes"]
            .allSatisfy { run[$0] is NSNull })
    }

    @Test func aCutLoadIsExportedWithoutATimeAndNotAsAlreadyLoaded() throws {
        let report = Self.reportWithLoads([.unfinished])
        let object = try Exports.jsonObject(CapabilityExport.json([report], options: .init(),
                                                                  exportedAt: Self.exportDate))
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        let run = try #require((level["runs"] as? [[String: Any]])?.first)
        #expect(run["modelAlreadyLoaded"] is NSNull && run["loadSeconds"] is NSNull)
        let markdown = { CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate) }
        #expect(spanish(markdown).contains(" · carga del modelo sin terminar: sin tiempo de carga · "))
        #expect(english(markdown).contains(" · model load not finished: no load time · "))
    }

    @Test func runLinesSayTheLoadTimeOrThatTheModelWasLoaded() {
        let report = Self.reportWithLoads([Self.measuredLoad, .alreadyLoaded])
        let markdown = { CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate) }
        #expect(spanish(markdown).contains(" · carga del modelo 12,3 s (solo la carga: los pesos mapeados se leen "
            + "después), memoria disponible antes 8,1 GB, después 3,2 GB · "))
        #expect(spanish(markdown).contains(" · modelo ya cargado: sin tiempo de carga · "))
        #expect(english(markdown).contains(" · model load 12.3 s (the load only: mapped weights are read later), "
            + "available memory before 8.1 GB, after 3.2 GB · "))
        #expect(english(markdown).contains(" · model already loaded: no load time · "))
        let pdf = spanish { CapabilityPDFContent.environmentLines(report) }
        #expect(pdf.contains { $0.contains("carga del modelo 12,3 s") })
        let unrecorded = spanish { InferenceEnvironmentText.lines(Self.reportWithLoads([nil])) }
        #expect(!unrecorded.contains { $0.contains("carga") })
    }

    @Test func theLoadDoesNotReachTheCSV() {
        let csv = { (report: CapabilityReport) in
            CapabilityComparisonCSV.make([[report]], exportedAt: Self.exportDate)
        }
        #expect(csv(Self.reportWithLoads([Self.measuredLoad])) == csv(Self.reportWithLoads([nil])))
    }

    @Test func jsonOfAReportWithoutRunsSaysSoAndRowsKeepAttempts() throws {
        let row = ProbeResult(probeID: Self.injected, state: .failed, reason: "r", seconds: 1)
            .attempted(ProbeAttempts(busyRetries: 2, thermalPauses: 1))
        let report = CapabilityReport(modelKey: "mlx:qwen", modelTitle: "Qwen", temperature: 0.2,
                                      date: Self.runDate, results: [row])
        let object = try Exports.jsonObject(CapabilityExport.json([report], options: .init(),
                                                                  exportedAt: Self.exportDate))
        #expect(object.keys.contains("appBuild") && object["appBuild"] is NSNull)
        #expect((object["environments"] as? [Any])?.isEmpty == true)
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        #expect((level["runs"] as? [Any])?.isEmpty == true)
        #expect(level["mixedEnvironments"] as? Bool == false)
        let saved = try #require((level["results"] as? [[String: Any]])?.first)
        #expect(saved["runID"] is NSNull)
        let attempts = try #require(saved["attempts"] as? [String: Any])
        #expect(attempts["busyRetries"] as? Int == 2 && attempts["thermalPauses"] as? Int == 1)
    }

    @Test func csvEnvironmentCellsComeFromTheLatestRunAndSumTheInterruptions() throws {
        let csv = CapabilityComparisonCSV.make([[Exports.mixedReport()], [Self.report(key: "mlx:old")]],
                                               exportedAt: Self.exportDate)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        let header = Exports.csvCells(lines[0])
        let rows = lines.dropFirst().map(Exports.csvCells)
        #expect(rows.allSatisfy { $0.count == header.count })
        let recorded = try #require(rows.first { $0[1].hasPrefix("gguf:") })
        let cell = { (row: [String], column: String) in
            header.firstIndex(of: column).flatMap { row.indices.contains($0) ? row[$0] : nil }
        }
        #expect(cell(recorded, "engine") == "llamaCpp")
        #expect(cell(recorded, "engine_version") == "b13000")
        #expect(cell(recorded, "device_model") == "iPhone18,2")
        #expect(cell(recorded, "top_p") == "0.95")
        #expect(cell(recorded, "probe_bank_hash") == Exports.Fixtures.level.probeBankHash)
        #expect(cell(recorded, "busy_retries") == "2")
        #expect(cell(recorded, "mixed_environment") == "true")
        #expect(csv.contains(",\"iPhone18,2\","))
        let old = try #require(rows.first { $0[1] == "mlx:old" })
        let oldEnvironment = Array(old.suffix(CapabilityComparisonCSV.environmentColumns.count))
        #expect(oldEnvironment == Array(repeating: "", count: CapabilityComparisonCSV.environmentColumns.count))
    }

    @Test func markdownAndPDFLinesCarryTheEngineVersion() throws {
        let report = Exports.mixedReport()
        let markdown = spanish { CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate) }
        #expect(markdown.contains("### Entorno de inferencia"))
        #expect(markdown.contains("- Motor: llama.cpp b13000 (969d733) · LocalLLMClient 0.5.0 edc39ef + tonamox fork"))
        #expect(markdown.contains("- Dispositivo: iPhone18,2 · iOS 27.2.0 (24A100)"))
        #expect(markdown.contains("- Ejecución a: llama.cpp b12655 (969d733) · iPhone18,2"))
        #expect(markdown.contains(" · pruebas 1, 2, 3\n"))
        #expect(markdown.contains("- Ejecuciones en entornos distintos: versión del motor."))
        let lines = spanish { CapabilityPDFContent.environmentLines(report) }
        #expect(lines.first == "Motor: llama.cpp b13000 (969d733) · LocalLLMClient 0.5.0 edc39ef + tonamox fork · "
            + "UUID 793A700F-0000-0000-0000-000000000000 · versión fijada")
        #expect(!lines.contains { $0.hasPrefix("Dispositivo") })
        #expect(lines.contains("Muestreo: top-p 0,95 · top-k 40 · min-p 0,05 · semilla random (no reproducible)"))
        let device = spanish { CapabilityPDFContent.deviceLines([report, report]) }
        #expect(device == ["Dispositivo: iPhone18,2 · iOS 27.2.0 (24A100) · RAM 12,9 GB · app 1.0 (42)"])
    }

    @Test func settingsLineSaysWhatExpertCacheWasAskedForAndAllocated() throws {
        let environment = Exports.Fixtures.gguf().requestingExpertCache(bytes: 2 << 30, reads: "direct")
        let line = { (value: InferenceEnvironment) in InferenceEnvironmentText.settingsLine(value) ?? "" }
        let allocated = environment.loggingExpertCache(allocatedBytes: 2 << 30, inDecodeGraph: true)
        #expect(spanish { line(allocated) }
            .contains(" · expertos en CPU: no · caché de expertos 2 GiB, lectura directa (reservada) · "))
        #expect(english { line(allocated) }.contains(" · expert cache 2 GiB, direct reads (allocated) · "))
        #expect(spanish { line(environment) }.contains("lectura directa (sin confirmar)"))
        #expect(english { line(environment) }.contains("direct reads (unconfirmed)"))
        let ignored = environment.loggingExpertCache(allocatedBytes: 0, inDecodeGraph: false)
        #expect(spanish { line(ignored) }.contains("lectura directa (no reservada)"))
        #expect(english { line(ignored) }.contains("direct reads (not allocated)"))
        #expect(spanish { line(environment.requestingExpertCache(bytes: 3 << 30, reads: "mapped")) }
            .contains("caché de expertos 3 GiB, lectura mapeada ("))
        #expect(english { line(environment.requestingExpertCache(bytes: 3 << 30, reads: "automatic")) }
            .contains("expert cache 3 GiB, automatic reads ("))
    }

    @Test func withoutAnExpertCacheTheExportsDoNotMentionIt() throws {
        let report = Exports.mixedReport()
        let markdown = spanish { CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate) }
        #expect(!markdown.contains("caché de expertos"))
        let json = try CapabilityExport.json([report], options: .init(), exportedAt: Self.exportDate)
        #expect(!String(decoding: json, as: UTF8.self).contains("expertCache"))
    }

    @Test func jsonExportCarriesTheExpertCache() throws {
        let cached = Exports.Fixtures.gguf().requestingExpertCache(bytes: 2 << 30, reads: "direct")
            .loggingExpertCache(allocatedBytes: 2 << 30, inDecodeGraph: true)
        let data = try CapabilityExport.json([Exports.report(key: "gguf:a", [Exports.Fixtures.gguf(), cached])],
                                             options: .init(), exportedAt: Self.exportDate)
        let environments = try #require(try Exports.jsonObject(data)["environments"] as? [[String: Any]])
        #expect(environments.map { $0["expertCacheBytes"] as? Int } == [nil, 2 << 30])
        #expect(environments.last?["expertCacheReads"] as? String == "direct")
        #expect(environments.last?["expertCacheAllocatedBytes"] as? Int == 2 << 30)
        #expect(environments.last?["expertCacheInDecodeGraph"] as? Bool == true)
    }

    @Test func aReportWithoutRunsSaysTheEnvironmentWasNotRecorded() {
        let report = Self.report()
        let markdown = spanish { CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate) }
        #expect(markdown.contains("### Entorno de inferencia\n\n- Entorno no registrado\n"))
        #expect(spanish { CapabilityPDFContent.environmentLines(report) } == ["Entorno no registrado"])
        #expect(CapabilityPDFContent.deviceLines([report]).isEmpty)
        #expect(spanish { InferenceEnvironmentText.engineCell(report) } == "Entorno no registrado")
        #expect(InferenceEnvironmentText.engineCell(nil) == "—")
    }
}

extension CapabilityComparisonTests {
    private typealias Exports = EnvironmentExportFixtures
    private typealias Fixtures = EnvironmentFixtures

    @Test(arguments: [
        (Fixtures.gguf(deviceModel: "iPhone17,1"), "modelo de dispositivo"),
        (Fixtures.gguf(osBuild: "24B50"), "compilación del sistema"),
        (Fixtures.gguf(appBuild: "43"), "compilación de la app"),
        (Fixtures.gguf(engineVersion: "b13000"), "versión del motor"),
    ])
    func differentIdentityFieldsWarn(other: InferenceEnvironment, field: String) throws {
        let models = Exports.models([[Fixtures.gguf()], [other]])
        let level = Fixtures.level
        let note = try #require(spanish { CapabilityComparison.environmentNote(models, level: level) })
        #expect(note == "Se ejecutaron en entornos distintos: " + field + ".")
        #expect(!note.contains(spanish { CapabilityComparison.notFairClause }))
        #expect(CapabilityComparison.differingSettings(models, level: level).isEmpty)
        #expect(spanish { CapabilityComparison.notes(models) }.contains(level.label + ": " + note))
        #expect(spanish { CapabilityPDFContent.comparisonNotes(models) }.contains(level.label + ": " + note))
        let markdown = spanish {
            CapabilityComparisonMarkdown.make(models.map(\.reports), exportedAt: CapabilityExportTests.exportDate)
        }
        #expect(markdown.contains("> **" + ExportText.markdownInline(note) + "**"))
    }

    @Test func comparingAnExpertCacheRunWithOneWithoutItWarns() {
        let cached = Fixtures.gguf().requestingExpertCache(bytes: 2 << 30, reads: "direct")
        let models = Exports.models([[Fixtures.gguf()], [cached]])
        #expect(spanish { CapabilityComparison.environmentNote(models, level: Fixtures.level) }
            == "Se ejecutaron en entornos distintos: caché de expertos.")
        #expect(english { CapabilityComparison.environmentNote(models, level: Fixtures.level) }
            == "Ran in different environments: expert cache.")
    }

    @Test func differentEngineKindsAndVolatileFieldsDoNotWarn() {
        var volatile = Fixtures.gguf()
        volatile.appMemoryLimitBytes = 2_000_000_000
        volatile.contextRequested = 2048
        volatile.lowPowerModeAtStart = true
        volatile.fileName = "gemma-3n.gguf"
        #expect(CapabilityComparison.environmentNote(Exports.models([[Fixtures.gguf()], [Exports.mlx()]]),
                                                     level: Fixtures.level) == nil)
        #expect(CapabilityComparison.environmentNote(Exports.models([[Fixtures.gguf()], [volatile]]),
                                                     level: Fixtures.level) == nil)
    }

    @Test func reportsWithoutRunsNeverWarnAndSayNotRecorded() {
        let plain = CapabilityPDFContent.comparedModels([[CapabilityExportTests.report(.basico, key: "mlx:a")],
                                                        [CapabilityExportTests.report(.basico, key: "mlx:b")]])
        #expect(CapabilityComparison.environmentNote(plain, level: .basico) == nil)
        let oneRecorded = CapabilityPDFContent.comparedModels([
            [Exports.report(key: "gguf:a", [Fixtures.gguf()])],
            [CapabilityExportTests.report(.basico, key: "mlx:b")],
        ])
        #expect(CapabilityComparison.environmentNote(oneRecorded, level: .basico) == nil)
        let cells = spanish { CapabilityPDFContent.settingsCells(oneRecorded[1], report: oneRecorded[1].reports[0]) }
        #expect(cells.last == "Entorno no registrado")
        #expect(cells.count == spanish { CapabilityPDFContent.settingsColumns }.count)
    }

    @Test func aMixedReportWarnsAndTheEngineIsShownInEveryComparison() throws {
        let models = Exports.models([[Fixtures.gguf(), Fixtures.gguf(engineVersion: "b13000")], [Fixtures.gguf()]])
        let level = Fixtures.level
        let note = try #require(spanish { CapabilityComparison.environmentNote(models, level: level) })
        #expect(note == "Se ejecutaron en entornos distintos: versión del motor; entornos mezclados en A.")
        let cells = spanish { CapabilityPDFContent.settingsCells(models[0], report: models[0].reports[0]) }
        #expect(cells.last == "llama.cpp b13000 (969d733) · entornos mezclados")
        #expect(spanish { CapabilityPDFContent.settingsColumns }.last == "Motor")
        #expect(spanish { CapabilityComparison.spokenVerdict(models[1], level: level) }
            .hasSuffix(". Motor: llama.cpp b12655 (969d733)"))
        let markdown = spanish {
            CapabilityComparisonMarkdown.make(models.map(\.reports), exportedAt: CapabilityExportTests.exportDate)
        }
        #expect(markdown.contains("| Modelo | Ajustes | Motor | Veredicto | Áreas |"))
        #expect(markdown.contains(" | llama.cpp b12655 (969d733) | "))
    }
}

extension EnglishReportTests {
    private typealias Exports = EnvironmentExportFixtures

    @Test func environmentLabelsReadInEnglish() throws {
        let report = Exports.mixedReport()
        let markdown = english {
            CapabilityExport.markdown([report], options: .init(), exportedAt: CapabilityExportTests.exportDate)
        }
        #expect(markdown.contains("### Inference environment"))
        #expect(markdown.contains("- Engine: llama.cpp b13000 (969d733)"))
        #expect(markdown.contains("pinned version"))
        #expect(markdown.contains("- Device: iPhone18,2"))
        #expect(markdown.contains("- Sampling: top-p 0.95 · top-k 40 · min-p 0.05 · seed random (not reproducible)"))
        #expect(markdown.contains("- Run a: llama.cpp b12655"))
        #expect(markdown.contains("- Runs in different environments: engine version."))
        #expect(english { InferenceEnvironmentText.engineCell(CapabilityExportTests.report()) }
            == "Environment not recorded")
        let models = EnvironmentExportFixtures.models([[EnvironmentFixtures.gguf()],
                                                       [EnvironmentFixtures.gguf(appBuild: "43")]])
        #expect(english { CapabilityComparison.environmentNote(models, level: EnvironmentFixtures.level) }
            == "Ran in different environments: app build.")
        #expect(english { CapabilityPDFContent.settingsColumns }.last == "Engine")
    }

    @Test func csvAndJSONWithAnEnvironmentAreByteIdenticalInBothLanguages() throws {
        let models = [[Exports.mixedReport()], [CapabilityExportTests.report(key: "mlx:old")]]
        let date = CapabilityExportTests.exportDate
        let csv = { CapabilityComparisonCSV.make(models, exportedAt: date, includesLetters: true) }
        #expect(Data(spanish(csv).utf8) == Data(english(csv).utf8))
        // `diagnosis` is prose; the fixture's rows have none, so the whole document must match.
        let json = { try CapabilityExport.json(models[0], options: .init(appBuild: "42"), exportedAt: date) }
        #expect(try spanish(json) == english(json))
    }
}

extension InferenceEnvironmentPrivacyTests {
    @Test func exportsCarryNoPathUUIDOrDeviceName() throws {
        let container = "/var/mobile/Containers/Data/Application/0F3A9C2E-7B1D-4E5F-9A8B-1C2D3E4F5A6B/Documents/m.gguf"
        var environment = EnvironmentFixtures.gguf()
        environment.fileName = container
        environment.repoID = "/Users/someone/Library/Containers/io.example/Data/m.gguf"
        environment.deviceModel = "iPhone de Ejemplo"
        #expect(environment.deviceModel == nil)
        environment.deviceModel = "Example's-iPhone"
        #expect(environment.deviceModel == nil)
        let report = EnvironmentFixtures.report(runs: [EnvironmentFixtures.run("a", environment)])
        let models = CapabilityPDFContent.comparedModels([[report]])
        let exports = [
            CapabilityExport.markdown([report], options: .init(), exportedAt: CapabilityExportTests.exportDate),
            String(decoding: try CapabilityExport.json([report], options: .init(),
                                                       exportedAt: CapabilityExportTests.exportDate), as: UTF8.self),
            CapabilityComparisonCSV.make([[report]], exportedAt: CapabilityExportTests.exportDate),
            CapabilityComparisonMarkdown.make([[report]], exportedAt: CapabilityExportTests.exportDate),
            (CapabilityPDFContent.environmentLines(report) + CapabilityPDFContent.deviceLines([report])
                + CapabilityPDFContent.settingsCells(models[0], report: report)).joined(separator: "\n"),
        ]
        #expect(exports[0].contains("Modelo: m.gguf"))
        for text in exports {
            #expect(!text.contains("/var/") && !text.contains("/Users/"))
            #expect(!text.contains("0F3A9C2E-7B1D-4E5F-9A8B-1C2D3E4F5A6B"))
            #expect(!text.contains("Ejemplo") && !text.contains("Example's"))
        }
    }
}
