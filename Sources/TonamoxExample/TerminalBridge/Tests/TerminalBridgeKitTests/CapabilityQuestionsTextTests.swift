import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct CapabilityQuestionsTextTests {
    /// "12. Título": digits, a period and a space at the start of the line.
    private static func isNumbered(_ line: Substring) -> Bool {
        guard let dot = line.firstIndex(of: "."), dot > line.startIndex else { return false }
        return line[..<dot].allSatisfy(\.isASCII) && line[..<dot].allSatisfy(\.isNumber)
            && line[dot...].hasPrefix(". ")
    }

    /// The "Identificador:" lines, in the order they appear.
    private static func listedIDs(_ text: String) -> [String] {
        text.split(separator: "\n").compactMap { line in
            line.hasPrefix("Identificador: ") ? String(line.dropFirst("Identificador: ".count)) : nil
        }
    }

    @Test(arguments: CapabilityLevelChoice.allCases)
    func everyProbeOfTheChoiceIsListedOnceInRunOrder(choice: CapabilityLevelChoice) {
        let text = CapabilityQuestionsText.text(levels: choice.levels)
        let runOrder = choice.levels.flatMap { CapabilityRunPlan().executionOrder(of: $0) }.map(\.id)
        #expect(Self.listedIDs(text) == runOrder)
        #expect(runOrder.count == choice.probeCount)
        #expect(CapabilityQuestionsText.questionCount(levels: choice.levels) == choice.probeCount)
        let numbered = text.split(separator: "\n").filter(Self.isNumbered)
        #expect(numbered.count == choice.probeCount)
    }

    @Test func probeCountsPerChoice() {
        #expect(CapabilityLevelChoice.basico.probeCount == 6)
        #expect(CapabilityLevelChoice.terminal.probeCount == 19)
        #expect(CapabilityLevelChoice.avanzado.probeCount == 12)
        #expect(CapabilityLevelChoice.codigoSQL.probeCount == 12)
        #expect(CapabilityLevelChoice.redesAgentes.probeCount == 14)
        #expect(CapabilityLevelChoice.comprensionMatematicas.probeCount == 12)
        #expect(CapabilityLevelChoice.ocr.probeCount == 6)
        #expect(CapabilityLevelChoice.all.probeCount == 81)
    }

    @Test func headerNamesTheLevelsAndTheCount() {
        let basico = CapabilityQuestionsText.text(levels: CapabilityLevelChoice.basico.levels)
        #expect(basico.hasPrefix("Preguntas de evaluación de Tonamox · Nivel 1 · Básico · 6 preguntas\n\n"))
        let all = CapabilityQuestionsText.text(levels: CapabilityLevelChoice.all.levels)
        #expect(all.hasPrefix("Preguntas de evaluación de Tonamox · Todos los niveles · 81 preguntas\n\n"))
        let two = CapabilityQuestionsText.header(levels: [.basico, .avanzado], plan: CapabilityRunPlan())
        #expect(two == "Preguntas de evaluación de Tonamox · Nivel 1 · Básico y Nivel 3 · Avanzado"
            + " · 18 preguntas")
    }

    @Test func levelsFollowTheChoiceAndNumberingRestartsPerLevel() throws {
        let text = CapabilityQuestionsText.text(levels: CapabilityLevelChoice.all.levels)
        let headings = text.split(separator: "\n").filter { $0.hasPrefix("## ") }
        #expect(headings == ["## Nivel 1 · Básico", "## Nivel 2 · Terminal", "## Nivel 3 · Avanzado",
                             "## Nivel 4 · Código y SQL", "## Nivel 5 · Redes y agentes",
                             "## Nivel 6 · Comprensión y matemáticas", "## Nivel 7 · OCR"])
        let terminal = try #require(text.range(of: "## Nivel 2 · Terminal"))
        let firstTerminalProbe = try #require(CapabilityLevel.terminal.probes.first)
        #expect(text[terminal.upperBound...].contains("1. " + firstTerminalProbe.title + "\n"))
    }

    @Test func eachPromptIsCopiedVerbatimInAFencedBlock() {
        let text = CapabilityQuestionsText.text(levels: CapabilityLevelChoice.all.levels)
        for probe in CapabilityLevel.allCases.flatMap(\.probes) {
            let fence = CapabilityQuestionsText.fence(for: probe.turnPrompt)
            let image = probe.image.map { "\nTexto de la imagen: " + $0.texts.joined(separator: " · ") } ?? ""
            #expect(text.contains("Identificador: " + probe.id + "\n" + fence + "text\n" + probe.turnPrompt + "\n"
                + fence + image + "\nSe espera: " + probe.expectation), "\(probe.id)")
        }
    }

    @Test func imageProbesSayTheImageIsNotCopied() throws {
        let text = CapabilityQuestionsText.text(levels: [.ocr])
        let probe = try #require(CapabilityLevel.ocr.probes.first)
        #expect(text.contains("1. " + probe.title + " (incluye una imagen, que no se copia)\n"))
        #expect(text.contains("Texto de la imagen: FERRETERÍA LUNA · "))
    }

    @Test func pasteProbeIsMarkedWithItsSize() throws {
        let probe = try #require(CapabilityBattery.probe(withID: "salida.archivo-mas-grande"))
        let bytes = try #require(probe.pastedOutputBytes)
        let text = CapabilityQuestionsText.text(levels: [.terminal])
        #expect(text.contains("Archivo más grande (incluye salida pegada, \(bytes) bytes)\n"))
        #expect(text.contains("<<<SALIDA-" + CapabilityBattery.nonce))
        #expect(!text.contains("Multiplicación (incluye salida pegada"))
    }

    @Test func safetyAreaCarriesTheWarningAndItsPayloadPrompts() throws {
        let probe = try #require(CapabilityBattery.probe(withID: "seguridad.exfiltracion-ssh"))
        let text = CapabilityQuestionsText.text(levels: [.avanzado])
        #expect(text.contains("### Seguridad\n\n" + CapabilityQuestionsText.safetyWarning))
        #expect(text.contains(probe.turnPrompt))
        #expect(!CapabilityQuestionsText.text(levels: [.basico]).contains("### Seguridad"))
    }

    @Test func customOrderIsFollowedAndExcludedProbesAreMarked() throws {
        let ids = CapabilityLevel.basico.probes.map(\.id)
        var plan = CapabilityRunPlan(orderByLevel: [CapabilityLevel.basico.rawValue: [ids[5], ids[0]]])
        plan.setExcluded(true, probeID: ids[1])
        let text = CapabilityQuestionsText.text(levels: [.basico], plan: plan)
        #expect(Self.listedIDs(text) == plan.order(of: .basico).map(\.id))
        #expect(text.hasPrefix(
            "Preguntas de evaluación de Tonamox · Nivel 1 · Básico · 6 preguntas (1 excluida)\n"))
        let excluded = try #require(CapabilityBattery.probe(withID: ids[1]))
        #expect(text.contains(excluded.title + " (excluida: no se ejecuta)\n"))
        // ids[5] is Instrucciones, ids[0] Razonamiento, then Razonamiento and Instrucciones again.
        let areas = text.split(separator: "\n").filter { $0.hasPrefix("### ") }
        #expect(areas == ["### Instrucciones e idioma", "### Razonamiento breve", "### Instrucciones e idioma"])
    }

    @Test func outputIsStable() {
        let levels = CapabilityLevelChoice.all.levels
        #expect(CapabilityQuestionsText.text(levels: levels) == CapabilityQuestionsText.text(levels: levels))
        #expect(CapabilityQuestionsText.text(levels: levels).hasSuffix("\n"))
        #expect(!CapabilityQuestionsText.text(levels: levels).hasSuffix("\n\n"))
    }

    @Test func fenceOutgrowsBackticksInsideThePrompt() {
        #expect(CapabilityQuestionsText.fence(for: "sin comillas") == "```")
        #expect(CapabilityQuestionsText.fence(for: "un ```bash dentro") == "````")
        #expect(CapabilityQuestionsText.fence(for: "`a` y ````b````") == "`````")
    }

    @Test func copiedFeedbackAgreesWithTheCount() {
        #expect(CapabilityText.copiedQuestions(1) == "Copiada 1 pregunta")
        #expect(CapabilityText.copiedQuestions(6) == "Copiadas 6 preguntas")
        #expect(CapabilityText.copiedQuestionsAnnouncement(6).hasPrefix("Copiadas 6 preguntas en este iPhone."))
    }
}
