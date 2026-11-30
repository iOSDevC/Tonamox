import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct TemperatureTextTests {
    private static let steps = (0...12).map { Double($0) / 10 }

    @Test func everyStepHasSpanishValueAndExplanation() {
        let expected: [(String, String)] = [
            ("0,0", "Determinista"), ("0,1", "Factual"), ("0,2", "Factual"), ("0,3", "Factual"),
            ("0,4", "Casi preciso"), ("0,5", "Natural"), ("0,6", "Natural"), ("0,7", "Natural"),
            ("0,8", "Divergente"), ("0,9", "Divergente"), ("1,0", "Divergente"), ("1,1", "Muy arriesgado"),
            ("1,2", "Muy arriesgado"),
        ]
        #expect(Self.steps.count == expected.count)
        for (value, pair) in zip(Self.steps, expected) {
            #expect(TemperatureText.valueText(value) == pair.0)
            #expect(TemperatureText.title(value) == "Temperatura \(pair.0)")
            #expect(TemperatureText.explanation(value).hasPrefix(pair.1), "at \(value)")
        }
    }

    @Test func explanationsMatchTheOwnerCopy() {
        #expect(TemperatureText.explanation(0)
            == "Determinista: elige siempre el token más probable; misma respuesta ante la misma pregunta.")
        #expect(TemperatureText.explanation(0.4) == "Casi preciso, con algo de variedad.")
        #expect(TemperatureText.explanation(1.2)
            == "Muy arriesgado: por encima de 1,0 crece el riesgo de alucinaciones e incoherencias.")
    }

    @Test func floatingPointSliderValuesSnapToTheirStep() {
        #expect(TemperatureText.snapped(0.30000000000000004) == 0.3)
        #expect(TemperatureText.snapped(0.7999999) == 0.8)
        #expect(TemperatureText.snapped(-1) == 0)
        #expect(TemperatureText.snapped(5) == 1.2)
        #expect(TemperatureText.snapped(.nan) == TemperatureText.initialValue)
        #expect(TemperatureText.explanation(0.30000000000000004).hasPrefix("Factual"))
        #expect(TemperatureText.explanation(1.0000001).hasPrefix("Divergente"))
    }

    @Test func batteryDefaultNoteOnlyAtPointTwo() {
        let noted = Self.steps.filter { TemperatureText.batteryDefaultNote($0) != nil }
        #expect(noted == [0.2])
        #expect(TemperatureText.batteryDefaultNote(0.2)?.contains("(0,2)") == true)
    }

    @Test func retryCopyAndBatteryDefault() {
        #expect(TemperatureText.retryButton(failedCount: 3, temperature: 0.7) == "Repetir 3 fallidas a temperatura 0,7")
        #expect(TemperatureText.range == 0...1.2)
        #expect(TemperatureText.initialValue == 0.2)
        #expect(TemperatureText.defaultsKey == "capabilityTests.temperature")
        #expect(TemperatureText.runNote.contains("no se repiten"))
    }

    @Test func infoSheetCopy() {
        #expect(TemperatureText.infoAccessibilityLabel == "Qué es la temperatura")
        #expect(TemperatureText.sheetTitle == "Temperatura")
        let body = TemperatureText.sheetParagraphs.joined(separator: " ")
        for fragment in ["siguiente token", "vocabulario", "T = 0", "Top-P"] {
            #expect(body.contains(fragment), "missing \(fragment)")
        }
        let plain: ([TemperatureFormulaRun]) -> String = { $0.map(\.text).joined() }
        #expect(plain(TemperatureText.formulaLeftRuns) == "Pi =")
        #expect(plain(TemperatureText.formulaNumeratorRuns) == "exp(zi / T)")
        #expect(plain(TemperatureText.formulaDenominatorRuns) == "Σj exp(zj / T)")
        #expect(TemperatureText.formulaDenominatorRuns.filter(\.isSubscript).map(\.text) == ["j", "j"])
        #expect(TemperatureText.formulaAccessibilityLabel.contains("suma sobre j"))
        #expect(TemperatureText.formulaLegend == "donde zᵢ es la puntuación del token y T la temperatura.")
    }
}
