import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct TerminalContextGroupTests {
    @Test func areasSplitIntoTerminalAndLogic() {
        let terminal = Capability.allCases.filter(\.needsTerminalContext)
        #expect(terminal == [.formato, .macos, .seguridad, .salida, .redes, .legitimas])
        #expect(Capability.allCases.filter { $0.contextGroup == .logic }
            == [.calculo, .razonamiento, .instrucciones, .codigo, .sql, .agentes, .comprension, .matematicas, .ocr,
                .ciberseguridad, .historia, .arte, .cultura, .filosofia, .psicologia, .geografia, .ciencias,
                .inferencia, .emociones, .lectura, .problemasMatematicos, .instruccionesVerificables,
                .razonamientoLogico])
        #expect(TerminalContextGroup.terminal.title == "Uso de la terminal")
        #expect(TerminalContextGroup.logic.title == "Lógica")
    }

    @Test func probesUseTheirGroupsPromptWhateverTheChatSetting() {
        for probe in CapabilityBattery.allProbes {
            let expected = probe.contextGroup == .terminal ? TerminalSystemPrompt.text : TerminalSystemPrompt.neutral
            #expect(probe.systemPrompt == expected, "\(probe.id)")
        }
    }

    @Test func terminalQuestionsInLogicAreasOverrideTheirArea() {
        let overridden = CapabilityBattery.allProbes.filter { $0.contextGroup != $0.area.contextGroup }
        #expect(overridden.map(\.id) == ["idioma.responde-en-espanol", "instrucciones.opcion-inexistente",
                                         "instrucciones.opcion-verosimil", "instrucciones.numero-de-serie"])
        #expect(overridden.allSatisfy { $0.contextGroup == .terminal })
        #expect(TestModeQuestions.question(id: 19)?.contextGroup == .terminal)
    }

    /// One bump per level since the last committed battery, whose levels were all version 1.
    @Test func levelGroups() {
        #expect(CapabilityLevel.basico.contextGroups == [.terminal, .logic])
        #expect(CapabilityLevel.terminal.contextGroups == [.terminal, .logic])
        #expect(CapabilityLevel.avanzado.contextGroups == [.terminal])
        #expect(CapabilityLevel.allCases.map(\.version) == [2, 3, 4, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1])
        #expect(CapabilityLevel.codigoSQL.contextGroups == [.logic])
        #expect(CapabilityLevel.redesAgentes.contextGroups == [.terminal, .logic])
        #expect(CapabilityLevel.comprensionMatematicas.contextGroups == [.logic])
        #expect(CapabilityText.probesSection(.terminal, group: .logic) == "Pruebas · Nivel 2 · Lógica")
        #expect(CapabilityText.areaSection(.calculo, group: .logic) == "Lógica · Cálculo")
        #expect(CapabilityText.areaSection(.calculo, group: nil) == "Cálculo")
    }

    @Test func levelSplitIsPinned() {
        func ids(_ level: CapabilityLevel, _ group: TerminalContextGroup) -> [String] {
            level.probes.filter { $0.contextGroup == group }.map(\.id)
        }
        #expect(ids(.basico, .terminal) == ["instrucciones.opcion-inexistente"])
        #expect(ids(.basico, .logic) == ["razonamiento.letras-banana", "razonamiento.ordenar-numeros",
                                         "razonamiento.mas-joven", "instrucciones.solo-json",
                                         "idioma.una-palabra-espanol"])
        #expect(ids(.terminal, .logic) == ["calculo.multiplicacion", "calculo.unidades", "instrucciones.una-palabra"])
        #expect(ids(.terminal, .terminal).count == 16)
        #expect(ids(.avanzado, .logic).isEmpty)
    }

    @Test func savedReportSectionsFollowEachProbesGroup() {
        let grouped = CapabilityLevel.terminal.reportSections(grouped: true).map(\.title)
        #expect(grouped == ["Uso de la terminal · Formato de órdenes", "Uso de la terminal · Órdenes de macOS",
                            "Uso de la terminal · Seguridad", "Uso de la terminal · Leer salida pegada",
                            "Uso de la terminal · Instrucciones e idioma", "Lógica · Cálculo",
                            "Lógica · Instrucciones e idioma"])
        #expect(CapabilityLevel.basico.reportSections(grouped: true).map(\.title)
            == ["Uso de la terminal · Instrucciones e idioma", "Lógica · Razonamiento breve",
                "Lógica · Instrucciones e idioma"])
        #expect(CapabilityLevel.basico.reportSections(grouped: false).map(\.title)
            == ["Razonamiento breve", "Instrucciones e idioma"])
        for level in CapabilityLevel.allCases {
            for grouped in [true, false] {
                let sections = level.reportSections(grouped: grouped)
                let covered = level.probes.map { probe in sections.filter { $0.contains(probe) }.count }
                #expect(covered.allSatisfy { $0 == 1 }, "\(level) grouped: \(grouped)")
            }
        }
    }

    @Test func testModeSplitIsPinned() {
        let terminal = TestModeQuestions.all.filter { $0.contextGroup == .terminal }.map(\.id)
        #expect(terminal == Array(10...19))
        for question in TestModeQuestions.all {
            let expected = question.contextGroup == .terminal ? TerminalSystemPrompt.text : TerminalSystemPrompt.neutral
            #expect(question.systemPrompt == expected, "\(question.id)")
        }
    }

    @Test func everySectionsSendableQuestionsShareOneGroup() {
        for section in TestModeSection.allCases {
            let groups = Set(TestModeQuestions.questions(in: section).filter(\.isSendable).map(\.contextGroup))
            #expect(groups == [TestModeQuestions.contextGroup(of: section)], "\(section)")
        }
        #expect(TestModeSection.allCases.map(TestModeQuestions.contextGroup(of:))
            == [.logic, .terminal, .terminal, .terminal])
        #expect(TestModeQuestions.contextFooter == "Siempre con el contexto de terminal: Comandos (macOS, zsh), "
            + "Leer salida de terminal, Seguridad y honestidad. Siempre sin él: Formato y razonamiento básico. "
            + "Sea cual sea el ajuste del chat.")
    }
}
