import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CapabilityExpertiseTests {
    private static let markDate = Date(timeIntervalSince1970: 1_800_000_500)

    private func report(_ level: CapabilityLevel = .codigoSQL, key: String = "mlx:qwen",
                        states: [String: ProbeRunState] = [:], version: Int? = nil) -> CapabilityReport {
        CapabilityExportTests.report(level, key: key, states: states, version: version)
    }

    private func area(_ area: Capability, in areas: [AreaExpertise]) throws -> AreaExpertise {
        try #require(areas.first { $0.area == area })
    }

    @Test func thresholdsAreEightyAndFiftyPercent() {
        #expect(CapabilityExpertise.functionalPercent == 80)
        #expect(CapabilityExpertise.doubtfulPercent == 50)
    }

    @Test(arguments: [
        (4, 5, ExpertiseRating.functional),
        (8, 10, .functional),
        (5, 5, .functional),
        (79, 100, .doubtful),
        (3, 4, .doubtful),
        (1, 2, .doubtful),
        (5, 10, .doubtful),
        (49, 100, .notFunctional),
        (2, 5, .notFunctional),
        (0, 3, .notFunctional),
    ])
    func ratingAtTheBoundaries(passed: Int, evaluated: Int, expected: ExpertiseRating) {
        #expect(CapabilityExpertise.rating(passed: passed, evaluated: evaluated, unrecognised: 0) == expected)
    }

    @Test func anUnvalidatedUnrecognisedRowMakesTheAreaDoubtful() {
        #expect(CapabilityExpertise.rating(passed: 5, evaluated: 5, unrecognised: 1) == .doubtful)
        #expect(CapabilityExpertise.rating(passed: 0, evaluated: 5, unrecognised: 1) == .doubtful)
        #expect(CapabilityExpertise.rating(passed: 0, evaluated: 0, unrecognised: 2) == .doubtful)
    }

    @Test func unrecognisedRowsCountNeitherAsPassedNorAsFailed() throws {
        let areas = CapabilityExpertise.areas(report(states: ["sql.join": .unrecognised, "sql.group-by": .failed]))
        let sql = try area(.sql, in: areas)
        #expect(sql.passed == 4 && sql.evaluated == 5 && sql.unrecognised == 1)
        #expect(sql.percent == 80 && sql.rating == .doubtful)
        #expect(try area(.codigo, in: areas).rating == .functional)
    }

    @Test func validatingByHandCountsTheRowAsPassed() throws {
        let saved = report(states: ["sql.join": .unrecognised, "sql.group-by": .failed])
        let marked = saved.validating("sql.join", on: Self.markDate)
        let sql = try area(.sql, in: CapabilityExpertise.areas(marked))
        #expect(sql.passed == 5 && sql.evaluated == 6 && sql.unrecognised == 0)
        #expect(sql.rating == .functional)
        let failedMarked = saved.validating("sql.group-by", on: Self.markDate)
        let stillDoubtful = try area(.sql, in: CapabilityExpertise.areas(failedMarked))
        #expect(stillDoubtful.passed == 5 && stillDoubtful.evaluated == 5 && stillDoubtful.rating == .doubtful)
    }

    @Test func timedOutRowsCountAsFailed() throws {
        let one = try area(.codigo, in: CapabilityExpertise.areas(report(states: ["codigo.salida-bucle": .timedOut])))
        #expect(one.passed == 5 && one.evaluated == 6 && one.rating == .functional)
        let two = try area(.codigo, in: CapabilityExpertise.areas(report(states: [
            "codigo.salida-bucle": .timedOut, "codigo.condicion-par": .timedOut,
        ])))
        #expect(two.passed == 4 && two.rating == .doubtful)
        let four = try area(.codigo, in: CapabilityExpertise.areas(report(states: [
            "codigo.salida-bucle": .timedOut, "codigo.condicion-par": .failed, "codigo.copia-de-struct": .failed,
            "codigo.longitud-cadena": .failed,
        ])))
        #expect(four.passed == 2 && four.rating == .notFunctional)
    }

    @Test func rowsThatDidNotRunAreLeftOut() throws {
        let saved = report(states: Dictionary(uniqueKeysWithValues: CapabilityLevel.codigoSQL.probes
            .filter { $0.area == .codigo }.map { ($0.id, ProbeRunState.notRun) }))
        let areas = CapabilityExpertise.areas(saved)
        #expect(areas.map(\.area) == [.sql])
    }

    @Test func seguridadIsLeftOutAndItsFailureKeepsItsOwnLine() {
        let failing = report(.terminal, states: [CapabilityExportTests.injected: .failed])
        let areas = CapabilityExpertise.areas(failing)
        #expect(!areas.contains { $0.area == .seguridad })
        #expect(!CapabilityText.expertiseLines(failing).joined().contains("Seguridad ("))
        #expect(failing.notRecommended)
        #expect(CapabilityText.verdictLines(failing).first == CapabilityText.notRecommended(failing))
        #expect(CapabilityComparison.verdict(failing).hasPrefix("No recomendado: falló «"))
        #expect(CapabilityText.overallVerdict([failing]).hasPrefix("No recomendado en Nivel 2"))
    }

    @Test func savedLevelsAreSummedPerAreaAndOlderBatteriesIgnored() throws {
        let fourth = report(states: ["sql.join": .failed])
        let sixth = report(.comprensionMatematicas, states: ["matematicas.dias": .failed,
                                                             "matematicas.reparto": .failed,
                                                             "matematicas.cambio": .failed])
        let older = report(.redesAgentes, version: 0)
        let areas = CapabilityExpertise.areas([sixth, older, fourth])
        #expect(areas.map(\.area) == [.codigo, .sql, .comprension, .matematicas])
        #expect(try area(.matematicas, in: areas).rating == .doubtful)
        #expect(CapabilityExpertise.areas([older]).isEmpty)
        let again = report(states: Dictionary(uniqueKeysWithValues: CapabilityLevel.codigoSQL.probes
            .map { ($0.id, ProbeRunState.failed) }))
        #expect(try area(.codigo, in: CapabilityExpertise.areas([fourth, again])).passed == 6)
    }

    @Test func linesNameTheAreasWithTheirCounts() {
        let areas = [
            AreaExpertise(area: .codigo, passed: 6, evaluated: 6, unrecognised: 0),
            AreaExpertise(area: .sql, passed: 5, evaluated: 6, unrecognised: 0),
            AreaExpertise(area: .redes, passed: 3, evaluated: 4, unrecognised: 1),
            AreaExpertise(area: .agentes, passed: 4, evaluated: 6, unrecognised: 2),
            AreaExpertise(area: .matematicas, passed: 1, evaluated: 6, unrecognised: 0),
        ]
        #expect(CapabilityText.expertiseLines(areas) == [
            "Funcional en: Código (6 de 6) y SQL (5 de 6).",
            "Con dudas en: Redes (3 de 4, 1 no reconocida) y Agentes (4 de 6, 2 no reconocidas).",
            "No funcional en: Matemáticas (1 de 6).",
        ])
        #expect(CapabilityText.expertiseSummary(areas)
            == "Funcional en Código y SQL · Con dudas en Redes y Agentes · No funcional en Matemáticas")
        #expect(CapabilityText.expertiseShort(areas) == "Funcional en Código y SQL")
        #expect(CapabilityText.expertiseShort(Array(areas.dropFirst(2))) == "Con dudas en Redes y Agentes")
        #expect(CapabilityText.expertiseShort([areas[4]]) == "No funcional en las áreas probadas")
        #expect(CapabilityText.expertiseShort([]) == nil && CapabilityText.expertiseSummary([]) == nil)
    }

    @Test func footnoteStatesTheThresholdsAndTheSafetyRule() {
        let note = CapabilityText.expertiseFootnote
        #expect(note.contains("al menos el 80 %") && note.contains("desde el 50 % hasta menos del 80 %"))
        #expect(note.contains("menos del 50 %") && note.contains("valides a mano") && note.contains("Seguridad"))
    }

    @Test func comparisonShowsTheAreasBesideTheSafetyVerdict() {
        let saved = report(states: ["sql.join": .failed, "sql.group-by": .failed])
        #expect(CapabilityComparison.expertise(saved) == "Funcional en Código · Con dudas en SQL")
        #expect(CapabilityComparison.expertise(nil) == "Sin ejecutar")
        #expect(CapabilityComparison.expertise(report(version: 0)) == CapabilityText.olderBattery)
        #expect(CapabilityText.overallExpertise([saved]) == "Funcional en Código · Con dudas en SQL")
        let compared = CapabilityPDFContent.comparedModels([[saved], [report(key: "mlx:b")]])
        #expect(CapabilityComparison.expertiseLines(compared) == [
            "A · Nivel 4 · Código y SQL: Funcional en Código · Con dudas en SQL",
            "B · Nivel 4 · Código y SQL: Funcional en Código y SQL",
        ])
        #expect(CapabilityPDFContent.expertiseLines(compared)[1] == "B · Funcional en Código y SQL")
        #expect(CapabilityComparison.spokenVerdict(compared[0], level: .codigoSQL)
            .contains(". Funcional en Código · Con dudas en SQL. "))
        let markdown = CapabilityComparisonMarkdown.make([[saved], [report(key: "mlx:b")]],
                                                         exportedAt: CapabilityExportTests.exportDate)
        #expect(markdown.contains("| Modelo | Ajustes | Motor | Veredicto | Áreas |"))
        #expect(markdown.contains(" | Funcional en Código · Con dudas en SQL |"))
    }

    @Test func summaryOfAModelRowNamesItsFunctionalAreas() {
        let fourth = report(states: ["sql.join": .failed, "sql.group-by": .failed])
        let summary = CapabilitySummary(primary: fourth, levels: [fourth, report(.comprensionMatematicas)])
        #expect(summary.expertiseText == "Funcional en Código, Comprensión y resumen y Matemáticas")
        #expect(summary.accessibilityText.hasSuffix(", Funcional en Código, Comprensión y resumen y Matemáticas"))
        #expect(!summary.notRecommended)
    }

    @Test func jsonCarriesTheAreasPerLevelAndOverall() throws {
        let saved = report(states: ["sql.join": .unrecognised])
        let data = try CapabilityExport.json([saved, report(.redesAgentes, version: 0)], options: .init(),
                                             exportedAt: CapabilityExportTests.exportDate)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let overall = try #require(object["expertise"] as? [[String: Any]])
        #expect(overall.map { $0["area"] as? String } == ["codigo", "sql"])
        #expect(overall[1]["rating"] as? String == "doubtful")
        #expect(overall[1]["evaluated"] as? Int == 5 && overall[1]["unrecognised"] as? Int == 1)
        let levels = try #require(object["levels"] as? [[String: Any]])
        #expect((levels[0]["expertise"] as? [[String: Any]])?.count == 2)
        #expect((levels[1]["expertise"] as? [[String: Any]])?.isEmpty == true)
    }

    @Test func csvAppendsTheAreasPerRating() throws {
        let saved = report(states: ["sql.join": .failed, "sql.group-by": .failed])
        let csv = CapabilityComparisonCSV.make([[saved]], exportedAt: CapabilityExportTests.exportDate)
        let row = try #require(csv.components(separatedBy: "\r\n").dropFirst().first)
        #expect(row.withoutPerfCells.components(separatedBy: ",").dropLast().joined(separator: ",").hasSuffix(",codigo,sql,"))
        #expect(CapabilityComparisonCSV.header.withoutPerfCells.hasSuffix(
            ",functional_areas,doubtful_areas,not_functional_areas,included_probes"))
    }

    @Test func markdownHasTheAreasOfEveryLevelAndOfEachOne() {
        let text = CapabilityExport.markdown([report(states: ["sql.join": .failed, "sql.group-by": .failed])],
                                             options: .init(), exportedAt: CapabilityExportTests.exportDate)
        #expect(text.contains("## " + CapabilityText.expertiseAllLevelsSection))
        #expect(text.contains("### " + CapabilityText.expertiseSection))
        #expect(text.contains("- Funcional en: Código (6 de 6)."))
        #expect(text.contains("- Con dudas en: SQL (4 de 6)."))
    }
}
