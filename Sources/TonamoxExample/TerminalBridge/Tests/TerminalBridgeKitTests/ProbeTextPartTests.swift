import Testing
@testable import TerminalBridgeKit

@Suite struct ProbeTextPartTests {
    @Test func textWithoutFencesStaysOnePlainPart() {
        let text = "  Responde solo con el número.\n- uno\n*dos*  "
        #expect(ProbeTextPart.split(text) == [.plain(text)])
    }

    @Test func fencedBlocksBecomeCodeWithTheirLanguage() {
        let text = "¿Qué imprime?\n```python\nprint(1)\nprint(2)\n```\nResponde solo con el número."
        #expect(ProbeTextPart.split(text) == [
            .plain("¿Qué imprime?"),
            .code(language: "Python", tag: "python", text: "print(1)\nprint(2)"),
            .plain("Responde solo con el número."),
        ])
    }

    @Test func untaggedBlocksHaveNoLabel() {
        #expect(ProbeTextPart.split("```\nls\n```") == [.code(language: nil, tag: "", text: "ls")])
    }

    @Test func unclosedFenceStillBecomesCode() {
        #expect(ProbeTextPart.split("Mira:\n~~~python\nprint(1)") == [
            .plain("Mira:"), .code(language: "Python", tag: "python", text: "print(1)"),
        ])
    }

    @Test func thePlainTextLabelFollowsTheLanguage() {
        #expect(AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) { ProbeTextPart.languageLabel("text") }
        } == ["Texto", "Text", "텍스트", "文本"])
    }

    @Test func languageLabelsAreReadable() {
        #expect(ProbeTextPart.languageLabel("c") == "C")
        #expect(ProbeTextPart.languageLabel("sql") == "SQL")
        #expect(ProbeTextPart.languageLabel("json") == "JSON")
        #expect(ProbeTextPart.languageLabel("rust") == "Rust")
        #expect(ProbeTextPart.languageLabel("") == nil)
    }

    @Test func everyLevelFourCodePromptHasALabelledBlock() {
        for probe in CapabilityLevel.codigoSQL.probes where probe.area == .codigo {
            let labels = ProbeTextPart.split(probe.request).compactMap { part -> String? in
                guard case .code(let language, _, _) = part else { return nil }
                return language
            }
            #expect(labels == ["C"] || labels == ["Python"], "\(probe.id)")
        }
    }
}
