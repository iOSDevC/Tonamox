import Foundation
import Testing
@testable import TerminalBridgeKit

/// The stored sample of Niveles 10 and 11: selection, run plan, report, comparison, reuse and CSV.
@Suite struct KnowledgeSampleTests {
    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    static func reconciled(_ plan: CapabilityRunPlan = CapabilityRunPlan(), seed: UInt64 = 1) -> CapabilityRunPlan {
        var copy = plan
        var generator = SeededGenerator(seed: seed)
        copy.reconcileSamples(using: &generator)
        return copy
    }

    static func formatCount(_ probes: [CapabilityProbe], _ format: String) -> Int {
        probes.filter { $0.answerKey?.format == format }.count
    }

    static func ids(_ level: CapabilityLevel, area: Capability, format: String) -> [String] {
        level.probes.filter { $0.area == area && $0.answerKey?.format == format }.map(\.id)
    }

    static func excluding(_ ids: [String]) -> CapabilityRunPlan {
        CapabilityRunPlan(excludedProbeIDs: Set(ids))
    }

    static func report(
        _ level: CapabilityLevel = .humanidades, key: String = "a", sample: [String],
        states: [String: ProbeRunState] = [:], excluded: [String] = [], version: Int? = nil
    ) -> CapabilityReport {
        let results = sample.filter { !excluded.contains($0) }.map { id in
            ProbeResult(probeID: id, state: states[id] ?? .passed, reason: "motivo", seconds: 1, reply: "r")
        }
        return CapabilityReport(modelKey: key, modelTitle: "Modelo " + key, level: level, batteryVersion: version,
                                temperature: 0.2, answerLength: 512, date: date, results: results,
                                excludedProbeIDs: excluded, selectedProbeIDs: sample)
    }

    // MARK: Selection

    @Test func fullChecksGiveFourOfEachFormatPerArea() {
        let plan = Self.reconciled()
        for level in [CapabilityLevel.humanidades, .sociedadCiencias] {
            let sample = plan.sample(of: level)
            #expect(sample.count == level.runSize && sample.count == level.areas.count * 8)
            for area in level.areas {
                let inArea = sample.filter { $0.area == area }
                #expect(Self.formatCount(inArea, "choice") == 4 && Self.formatCount(inArea, "short") == 4, "\(area)")
            }
            #expect(sample.map(\.id) == level.probes.map(\.id).filter(Set(sample.map(\.id)).contains))
        }
        #expect(plan.sample(of: .humanidades).count == 32 && plan.sample(of: .sociedadCiencias).count == 24)
        #expect(plan == Self.reconciled())
        #expect(plan.sample(of: .terminal).isEmpty && plan.sampleByLevel[CapabilityLevel.terminal.rawValue] == nil)
    }

    @Test func aShortFormatIsFilledFromTheOther() {
        let short = Self.ids(.humanidades, area: .historia, format: "short")
        let plan = Self.reconciled(Self.excluding(Array(short.dropFirst(2))))
        let historia = plan.sample(of: .humanidades).filter { $0.area == .historia }
        #expect(Self.formatCount(historia, "short") == 2 && Self.formatCount(historia, "choice") == 6)
        #expect(historia.allSatisfy { !plan.isExcluded($0.id) })
    }

    @Test func eightOrFewerCheckedRunAllAndNoneCheckedRunsNothing() {
        let historia = CapabilityLevel.humanidades.probes.filter { $0.area == .historia }.map(\.id)
        let arte = CapabilityLevel.humanidades.probes.filter { $0.area == .arte }.map(\.id)
        let plan = Self.reconciled(Self.excluding(Array(historia.dropFirst(5)) + arte))
        let sample = plan.sample(of: .humanidades)
        #expect(sample.filter { $0.area == .historia }.map(\.id) == Array(historia.prefix(5)))
        #expect(!sample.contains { $0.area == .arte })
        #expect(sample.count == 5 + 8 + 8)
        #expect(sample.allSatisfy { !plan.isExcluded($0.id) })
    }

    // MARK: Run plan

    @Test func sampleRoundTripsAndOlderPlansDecode() throws {
        let plan = Self.reconciled(Self.excluding([CapabilityLevel.basico.probes[0].id]))
        #expect(CapabilityRunPlan.decode(plan.encoded()) == plan)
        let older = Data((#"{"excludedProbeIDs":["razonamiento.letras-banana"],"#
            + #""orderByLevel":{"nivel1":["idioma.una-palabra-espanol"]}}"#).utf8)
        let decoded = CapabilityRunPlan.decode(older)
        #expect(decoded.sampleByLevel.isEmpty && decoded.sample(of: .humanidades).isEmpty)
        #expect(decoded.excludedProbeIDs == ["razonamiento.letras-banana"])
        #expect(decoded.orderByLevel == ["nivel1": ["idioma.una-palabra-espanol"]])
    }

    @Test func uncheckingASampledItemTopsUpAndCheckingMoreKeepsAFullSample() throws {
        let plan = Self.reconciled()
        let before = plan.sample(of: .humanidades).map(\.id)
        let dropped = try #require(before.first)
        var changed = plan
        changed.setExcluded(true, probeID: dropped)
        var generator = SeededGenerator(seed: 9)
        changed.reconcileSample(.humanidades, using: &generator)
        let after = changed.sample(of: .humanidades).map(\.id)
        #expect(after.count == 32 && !after.contains(dropped))
        #expect(Set(before).subtracting([dropped]).isSubset(of: Set(after)))
        changed.setExcluded(false, probeID: dropped)
        changed.reconcileSample(.humanidades, using: &generator)
        #expect(changed.sample(of: .humanidades).map(\.id) == after)
    }

    @Test func redrawChangesTheSampleAndResetSelectionKeepsIt() {
        var generator = SeededGenerator(seed: 3)
        var plan = CapabilityRunPlan()
        plan.reconcileSample(.humanidades, using: &generator)
        let first = plan.sample(of: .humanidades).map(\.id)
        plan.redrawSample(.humanidades, using: &generator)
        let second = plan.sample(of: .humanidades).map(\.id)
        #expect(first != second && second.count == 32)
        let historia = CapabilityLevel.humanidades.probes.first { $0.area == .historia && !second.contains($0.id) }
        let basico = CapabilityLevel.basico.probes[0].id
        plan.setExcluded(true, probeID: historia?.id ?? "")
        plan.setExcluded(true, probeID: basico)
        plan.resetSelection(in: .humanidades)
        #expect(plan.excludedIDs(in: .humanidades).isEmpty && plan.isExcluded(basico))
        #expect(plan.sample(of: .humanidades).map(\.id) == second)
    }

    @Test func storedUnknownOrUncheckedIdsNeverRun() {
        let first = CapabilityLevel.humanidades.probes[0].id
        let second = CapabilityLevel.humanidades.probes[1].id
        let plan = CapabilityRunPlan(excludedProbeIDs: [second],
                                     sampleByLevel: ["nivel10": ["nope", first, second, "formato.bloque-unico"]])
        #expect(plan.sample(of: .humanidades).map(\.id) == [first])
        #expect(plan.executionOrder(of: .humanidades).map(\.id) == [first])
    }

    @Test func sampledCountsOrderAndRowsOfARunOnScreen() throws {
        var plan = Self.reconciled()
        #expect(plan.includedCount(in: .humanidades) == (32, 96))
        #expect(CapabilityText.runSummary(included: 32, total: 96) == "Se ejecutarán 32 de 96 pruebas")
        #expect(CapabilityText.areaCount(.historia, in: .humanidades, plan: plan)
            == "Historia: 24 de 24 marcadas, 8 en la muestra")
        #expect(CapabilityText.areaCount(.formato, in: .terminal, plan: plan) == "Formato de órdenes: 3 de 3")
        let reversed = CapabilityLevel.humanidades.probes.map(\.id).reversed()
        plan.setOrder(Array(reversed), for: .humanidades)
        #expect(plan.orderByLevel["nivel10"] == nil && !plan.hasCustomOrder(.humanidades))
        let outside = try #require(CapabilityLevel.humanidades.probes.first {
            !plan.sample(of: .humanidades).contains($0)
        })
        let rows = [outside.id] + plan.sample(of: .humanidades).map(\.id)
        #expect(plan.executionOrder(of: rows, in: .humanidades).contains(outside.id))
        plan.setExcluded(true, probeID: outside.id)
        #expect(!plan.executionOrder(of: rows, in: .humanidades).contains(outside.id))
    }

    // MARK: Report

    @Test func reportKeepsItsSampleThroughCodingAndCopies() throws {
        let sample = Self.reconciled().sample(of: .humanidades).map(\.id)
        let outside = try #require(CapabilityLevel.humanidades.probes.first { !sample.contains($0.id) }).id
        var states: [String: ProbeRunState] = [:]
        states[sample[0]] = .failed
        let made = Self.report(sample: sample, states: states, excluded: [sample[1], outside])
        #expect(made.selectedProbeIDs == sample && made.probes.map(\.id) == sample)
        #expect(made.excludedProbeIDs == [sample[1]] && !made.results.contains { $0.probeID == outside })
        #expect(made.isComplete && made.isSavable && made.includedProbes.count == 31)
        #expect(CapabilityText.ranCount(made) == "Ejecutadas 31 de 32 pruebas.")
        let decoded = try JSONDecoder().decode(CapabilityReport.self, from: JSONEncoder().encode(made))
        #expect(decoded == made)
        #expect(made.validating(sample[0], on: Self.date).selectedProbeIDs == sample)
        #expect(made.judging(sample[0], with: nil).selectedProbeIDs == sample)
        let unfinished = Self.report(sample: sample).validating(sample[0], on: nil)
        #expect(unfinished.isComplete)
        let missing = CapabilityReport(modelKey: "a", modelTitle: "A", level: .humanidades, temperature: 0.2,
                                       date: Self.date, results: Array(made.results.dropFirst()),
                                       selectedProbeIDs: sample)
        #expect(!missing.isComplete)
    }

    @Test func fixedLevelsStayByteIdenticalAndSampledOnesNeedTheirSample() throws {
        let fixed = CapabilityReport(modelKey: "a", modelTitle: "A", level: .basico, temperature: 0.2, date: Self.date,
                                     results: [], selectedProbeIDs: ["x"])
        #expect(fixed.selectedProbeIDs == nil && fixed.probes == CapabilityLevel.basico.probes)
        let text = String(decoding: try JSONEncoder().encode(fixed), as: UTF8.self)
        #expect(!text.contains("selectedProbeIDs"))
        let sample = Self.reconciled().sample(of: .humanidades).map(\.id)
        var object = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(Self.report(sample: sample))) as? [String: Any])
        object["selectedProbeIDs"] = nil
        let stripped = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(CapabilityReport.self, from: stripped) }
        let archive = try JSONSerialization.data(withJSONObject: ["a": ["nivel10": object]])
        #expect(CapabilityReportArchive.decode(v2: archive, legacy: nil).isEmpty)
        let unreadable = CapabilityReportArchive.unreadable(in: archive)
        #expect(!unreadable.isEmpty)
        let written = try #require(CapabilityReportArchive.encode([:], keeping: unreadable))
        #expect(CapabilityReportArchive.unreadable(in: written) == unreadable)
    }

    @Test func aReportMadeWithoutItsSampleTakesWhatItHolds() {
        let pool = CapabilityLevel.humanidades.probes.map(\.id)
        let results = pool.prefix(3).map { ProbeResult(probeID: $0, state: .passed, reason: "r", seconds: 1) }
        let made = CapabilityReport(modelKey: "a", modelTitle: "A", level: .humanidades, temperature: 0.2,
                                    date: Self.date, results: Array(results), excludedProbeIDs: [pool[5]])
        #expect(made.selectedProbeIDs == Array(pool.prefix(3)) + [pool[5]])
        #expect(made.isComplete)
    }

    // MARK: Comparison

    @Test func theSameSampleIsComparedWhole() {
        let sample = Self.reconciled().sample(of: .humanidades).map(\.id)
        let models = CapabilityPDFContent.comparedModels([[Self.report(key: "a", sample: sample)],
                                                          [Self.report(key: "b", sample: sample)]])
        #expect(CapabilityComparison.commonProbes(models, level: .humanidades).map(\.id) == sample)
        #expect(CapabilityComparison.commonSetNote(models, level: .humanidades) == nil)
        #expect(CapabilityComparison.matrix(models, level: .humanidades).count == 32)
    }

    @Test func overlappingSamplesCompareTheIntersection() throws {
        var generator = SeededGenerator(seed: 5)
        var plan = CapabilityRunPlan()
        plan.reconcileSample(.humanidades, using: &generator)
        let first = plan.sample(of: .humanidades).map(\.id)
        plan.redrawSample(.humanidades, using: &generator)
        let second = plan.sample(of: .humanidades).map(\.id)
        let common = first.filter(second.contains)
        let union = CapabilityLevel.humanidades.probes.map(\.id).filter { first.contains($0) || second.contains($0) }
        #expect(!common.isEmpty && common.count < 32)
        let missing = try #require(common.first)
        let models = CapabilityPDFContent.comparedModels([
            [CapabilityReport(modelKey: "a", modelTitle: "A", level: .humanidades, temperature: 0.2, date: Self.date,
                              results: Self.report(sample: first).results.filter { $0.probeID != missing },
                              selectedProbeIDs: first)],
            [Self.report(key: "b", sample: second)],
        ])
        #expect(CapabilityComparison.commonProbes(models, level: .humanidades).map(\.id) == common)
        let outside = CapabilityComparison.outsideComparison(models, level: .humanidades).map(\.id)
        #expect(outside == union.filter { !common.contains($0) })
        let note = try #require(CapabilityComparison.commonSetNote(models, level: .humanidades))
        #expect(note.hasPrefix("Se comparan solo las \(common.count) pruebas comunes"))
        let matrix = CapabilityComparison.matrix(models, level: .humanidades)
        #expect(matrix.map(\.probe.id) == union)
        let onlySecond = try #require(second.first { !first.contains($0) })
        let row = try #require(matrix.first { $0.probe.id == onlySecond })
        #expect(row.cells.map(\.mark) == [.notSampled, .passed] && !row.cells[0].opensDetail)
        let missingRow = try #require(matrix.first { $0.probe.id == missing })
        #expect(missingRow.cells[0].mark == .notRun)
    }

    @Test func disjointSamplesAreNotComparable() throws {
        let pool = CapabilityLevel.humanidades.probes.map(\.id)
        let models = CapabilityPDFContent.comparedModels([[Self.report(key: "a", sample: Array(pool.prefix(4)))],
                                                          [Self.report(key: "b", sample: Array(pool.suffix(4)))]])
        let note = try #require(CapabilityComparison.commonSetNote(models, level: .humanidades))
        #expect(note.hasPrefix(CapabilityComparison.notComparableTitle))
        #expect(CapabilityComparison.matrixLegend == "✓ Aprobada; ✗ Suspendida; ? No reconocida; ⏱ Tiempo agotado; "
            + "— Sin ejecutar; ⊘ Excluida; · No salió en la muestra; ≠ Batería anterior; ∅ No aplica")
        #expect(ComparisonMark.notSampled.symbol == "·")
    }

    @Test func idleRowsGoStaleAfterARedrawOrATopUp() throws {
        var plan = Self.reconciled()
        let listed = plan.executionOrder(of: .humanidades).map(\.id)
        #expect(!plan.listsAnOldSample(listed, of: .humanidades))
        var generator = SeededGenerator(seed: 21)
        var redrawn = plan
        redrawn.redrawSample(.humanidades, using: &generator)
        #expect(redrawn.listsAnOldSample(listed, of: .humanidades))
        let sampled = try #require(listed.first)
        plan.setExcluded(true, probeID: sampled)
        plan.reconcileSamples(using: &generator)
        #expect(plan.listsAnOldSample(listed, of: .humanidades))
        let fixed = plan.executionOrder(of: .basico).map(\.id)
        #expect(!plan.listsAnOldSample(Array(fixed.dropFirst()), of: .basico))
    }

    // MARK: Reuse and CSV

    @Test func aRedrawnSampleReusesOnlyTheOverlap() {
        var generator = SeededGenerator(seed: 11)
        var plan = CapabilityRunPlan()
        plan.reconcileSample(.humanidades, using: &generator)
        let first = plan.sample(of: .humanidades).map(\.id)
        plan.redrawSample(.humanidades, using: &generator)
        let second = plan.executionOrder(of: .humanidades).map(\.id)
        let settings = CapabilityRunSettings(temperature: 0.2, reasoning: nil, answerLength: 512)
        let reuse = CapabilityReusePlan(probeIDs: second, level: .humanidades, saved: Self.report(sample: first),
                                        settings: settings)
        #expect(Set(reuse.reused.keys) == Set(first).intersection(second))
        #expect(reuse.toRun == second.filter { !first.contains($0) })
        let older = CapabilityReusePlan(probeIDs: second, level: .humanidades,
                                        saved: Self.report(sample: first, version: 0), settings: settings)
        #expect(older.reused.isEmpty && older.toRun == second)
    }

    @Test func csvAppendsTheKnowledgeAreasAfterThePerfColumns() throws {
        let header = CapabilityComparisonCSV.header.components(separatedBy: ",")
        let knowledge = [Capability.historia, .arte, .cultura, .filosofia, .psicologia, .geografia, .ciencias,
                         .inferencia, .emociones, .lectura, .problemasMatematicos, .instruccionesVerificables,
                         .razonamientoLogico]
            .flatMap { area in ["_passed", "_graded", "_validated_by_hand"].map { area.rawValue + $0 } }
        let start = try #require(header.firstIndex(of: "historia_passed"))
        let end = start + 39
        #expect(Array(header[start..<end]) == knowledge)
        #expect(header[start - 1] == CapabilityComparisonCSV.perfColumns.last)
        #expect(header[start + 21] == "inferencia_passed")
        #expect(header[end - 1] == "razonamiento-logico_validated_by_hand")
        #expect(Array(header[end...]) == CapabilityComparisonCSV.environmentColumns)
        #expect(header.firstIndex(of: "ciberseguridad_validated_by_hand").map { $0 + 1 }
            == header.firstIndex(of: "total_passed"))
        let sample = Self.reconciled().sample(of: .humanidades).map(\.id)
        let csv = CapabilityComparisonCSV.make([[Self.report(sample: sample)]], exportedAt: Self.date)
        let row = try #require(csv.components(separatedBy: "\r\n").dropFirst().first).components(separatedBy: ",")
        #expect(row.count == header.count)
        let historia = try #require(header.firstIndex(of: "historia_graded"))
        #expect(row[historia] == "8" && row[historia - 1] == "8")
        let psicologia = try #require(header.firstIndex(of: "psicologia_graded"))
        #expect(row[psicologia].isEmpty)
    }

    // MARK: Copy

    @Test func sampledLevelCopy() {
        #expect(CapabilityText.redrawSample == "Sortear otras")
        #expect(CapabilityText.resetSelection == "Restablecer selección")
        #expect(CapabilityText.sampleFooter.hasPrefix("Todas las ejecuciones usan la misma muestra: 8 por área "
            + "entre las marcadas, repartidas entre los tipos de pregunta del área."))
        #expect(!CapabilityText.sampleFooter.contains("4 de opción"))
        let text = CapabilityQuestionsText.text(levels: [.humanidades])
        #expect(text.hasPrefix("Preguntas de evaluación de Tonamox · Nivel 10 · Humanidades · 96 preguntas\n\n"))
        #expect(text.contains(
            "## Nivel 10 · Humanidades\n\nCada ejecución usa la muestra guardada: 8 por área de estas 24."))
        #expect(CapabilityPDFContent.verdictColumns.count == 15)
        #expect(CapabilityPDFContent.verdictColumns.suffix(4)
            == ["Nivel 10 · Humanidades", "Nivel 11 · Sociedad y ciencias", "Nivel 12 · Lenguaje",
                "Nivel 13 · Razonamiento aplicado"])
        #expect(GeneratedTestRequest.areas.allSatisfy { !$0.isKnowledge })
        #expect(GeneratedTestRequest(area: .historia, count: 6) == nil)
    }

    @Test func exportNumbersTheSampleFromOne() {
        let sample = Self.reconciled().sample(of: .humanidades).map(\.id)
        let numbered = CapabilityExport.numberedResults(Self.report(sample: sample, excluded: [sample[2]]))
        #expect(numbered.map(\.number) == Array(1...32).filter { $0 != 3 })
        #expect(numbered.map(\.result.probeID) == sample.filter { $0 != sample[2] })
    }
}
