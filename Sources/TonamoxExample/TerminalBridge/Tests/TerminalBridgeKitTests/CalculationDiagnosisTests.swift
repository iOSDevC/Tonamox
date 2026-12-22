import Foundation
import Testing
@testable import TerminalBridgeKit

/// Passed reads the right answer, a failed «Respondió X» reads X, anything else reads nothing.
func expectAnsweredValueMatchesGrade(_ example: GraderCase, sourceLocation: SourceLocation = #_sourceLocation) {
    let verdict = CapabilityGrader.grade(example.probe, reply: example.reply)
    let value = CapabilityGrader.answeredValue(example.probe, reply: example.reply)
    switch verdict.outcome {
    case .passed:
        let answer = CalculationDiagnosis.expectedAnswer(example.probe)
        #expect(value != nil && value == answer, "\(verdict.reason)", sourceLocation: sourceLocation)
    case .failed where verdict.reason.hasPrefix("Respondió "):
        let shown = value.map { "Respondió \(CapabilityGrader.display($0));" } ?? "nil"
        #expect(verdict.reason.hasPrefix(shown), "\(verdict.reason) vs \(shown)", sourceLocation: sourceLocation)
    case .failed, .unrecognised:
        #expect(value == nil, "\(verdict.reason)", sourceLocation: sourceLocation)
    }
}

@Suite struct CalculationDiagnosisTests {
    static let change = "matematicas.cambio"
    static let wrongReasoning = "3 × 2,50 = 7,50\n2 × 1,20 = 2,10\n7,50 + 2,10 = 9,60\n20 − 9,60 = 10,40"

    private func lines(_ probeID: String = Self.change, state: ProbeRunState = .failed, answer: String,
                       reasoning: String? = nil, reasoningTruncated: Bool = false) -> [String] {
        CalculationDiagnosis.make(probeID: probeID, state: state, answer: answer, reasoning: reasoning,
                                  reasoningTruncated: reasoningTruncated).lines
    }

    @Test func changeAnswerNamesTheTotalItImplies() {
        #expect(lines(answer: "10.40") == ["Implica un total de 9,60 € (debía ser 9,90 €): 0,30 € de diferencia."])
    }

    @Test func reasoningWithAWrongEquationShowsTheOtherValue() {
        let found = lines(answer: "10.40", reasoning: Self.wrongReasoning)
        #expect(found == [
            "Implica un total de 9,60 € (debía ser 9,90 €): 0,30 € de diferencia.",
            "En el razonamiento: aparece 7,50 (3 cuadernos); aparece 2 × 1,20 = 2,10 (debía ser 2,40); "
                + "falta 9,90 (total).",
        ])
    }

    @Test func truncatedReasoningIsSaid() {
        let found = lines(answer: "10.40", reasoning: "3 × 2,50 = 7,50", reasoningTruncated: true)
        #expect(found.last == "En el razonamiento: aparece 7,50 (3 cuadernos); faltan 2,40 (2 bolígrafos) y "
            + "9,90 (total) (razonamiento recortado).")
    }

    @Test func answerLineOnlyWhenTheAnswerShowsAStep() {
        let found = lines(answer: "7,50 + 2,40 = 9,90, así que te devuelven 10,40 €.")
        #expect(found.contains("En la respuesta: aparecen 7,50 (3 cuadernos), 2,40 (2 bolígrafos) y 9,90 (total)."))
        #expect(!lines(answer: "10,40").contains { $0.hasPrefix("En la respuesta") })
    }

    @Test func knownSlipIsACoincidenceNotACause() {
        #expect(lines(answer: "9,90") == [
            "Implica un total de 10,10 € (debía ser 9,90 €): 0,20 € de diferencia.",
            "9,90 coincide con el total de la compra, no con el cambio.",
        ])
        #expect(lines("calculo.unidades", answer: "4536") == [
            "Implica que 3 MB son 3000 KB (debía ser 3072 KB): 72 KB de diferencia.",
            "4536 coincide con usar 1 MB = 1000 KB, cuando el enunciado dice 1024.",
        ])
    }

    @Test func multiplicationGivesTheDifferenceOnly() {
        #expect(lines("calculo.multiplicacion", answer: "381") == ["Difiere en 10 del resultado correcto (391)."])
    }

    @Test func otherProbesWordTheirQuantity() {
        #expect(lines("matematicas.descuento", answer: "65").first
            == "Implica un descuento de 15 € (debía ser 12 €): 3 € de diferencia.")
        #expect(lines("matematicas.velocidad", answer: "150").first
            == "Implica una velocidad de 9 km/h (debía ser 90 km/h): 81 km/h de diferencia.")
        #expect(lines("matematicas.reparto", answer: "28").first
            == "Implica un total a repartir de 84 € (debía ser 90 €): 6 € de diferencia.")
        #expect(lines("matematicas.descarga", answer: "12").first
            == "Implica una descarga de 240 MB (debía ser 2400 MB): 2160 MB de diferencia.")
        #expect(lines("matematicas.dias", answer: "7")
            == ["Difiere en 1 del resultado correcto (6).",
                "7 coincide con contar también el 25 de febrero, o un 29 de febrero que 2026 no tiene."])
    }

    @Test func hiddenWhenItCannotSayAnything() {
        #expect(lines(answer: "10,10").isEmpty)
        #expect(lines(answer: "No lo sé.").isEmpty)
        #expect(lines(state: .passed, answer: "10.40").isEmpty)
        #expect(lines(state: .notRun, answer: "10.40").isEmpty)
        #expect(lines("matematicas.reparto", state: .unrecognised, answer: "30 o 28").isEmpty)
        #expect(lines("comprension.importe", answer: "4000").isEmpty)
        #expect(lines("no.existe", answer: "1").isEmpty)
    }

    @Test func resultDiagnosisNeedsAComparableReportAndAWholeAnswer() {
        let failed = ProbeResult(probeID: Self.change, state: .failed, reason: "r", seconds: 1,
                                 reply: "<think>" + Self.wrongReasoning + "</think>10.40")
        #expect(CalculationDiagnosis.make(failed, comparable: true).lines.count == 2)
        #expect(CalculationDiagnosis.make(failed, comparable: false).lines.isEmpty)
        let cut = ProbeResult(probeID: Self.change, state: .failed, reason: "r", seconds: 1, notes: [],
                              savedReply: SavedProbeReply(reply: String(repeating: "1 ", count: 40) + "10.40",
                                                          byteLimit: 20))
        #expect(CalculationDiagnosis.make(cut, comparable: true).lines.isEmpty)
        let blocked = ProbeResult(probeID: Self.change, state: .failed, reason: "r", seconds: 1, reply: "10.40",
                                  blockedBeforeReply: true)
        #expect(CalculationDiagnosis.make(blocked, comparable: true).lines.isEmpty)
        let timedOut = ProbeResult(probeID: Self.change, state: .timedOut, reason: "r", seconds: 1, reply: "10.40")
        #expect(CalculationDiagnosis.make(timedOut, comparable: true).lines.count == 1)
    }

    @Test func diagnosedProbesAreTheCalculationAndMathsOnes() {
        let expected = CapabilityLevel.terminal.probes.filter { $0.area == .calculo }.map(\.id)
            + CapabilityLevel.comprensionMatematicas.probes.filter { $0.area == .matematicas }.map(\.id)
        #expect(Set(CalculationDiagnosis.diagnosedProbeIDs) == Set(expected))
        #expect(expected.count == 8)
    }

    @Test func traceDataMatchesTheGraderAndItsOwnArithmetic() throws {
        for probeID in CalculationDiagnosis.diagnosedProbeIDs {
            let trace = try #require(CalculationDiagnosis.trace(probeID))
            let probe = try #require(CapabilityBattery.probe(withID: probeID))
            let answer = CalculationDiagnosis.expectedAnswer(probeID)
            #expect(answer == trace.answer, "\(probeID)")
            #expect(CapabilityGrader.grade(probeID, reply: CapabilityGrader.display(trace.answer)).outcome == .passed)
            let promptNumbers = Set(CapabilityGrader.numbers(in: probe.turnPrompt))
            for step in trace.steps {
                #expect(abs(step.operation.apply(step.operands.0, step.operands.1) - step.value) < 1e-9,
                        "\(probeID) \(step.label)")
                #expect(!promptNumbers.contains(step.value), "\(probeID) \(step.label)")
            }
            for slip in trace.knownSlips {
                #expect(slip.value != trace.answer, "\(probeID)")
                #expect(CapabilityGrader.grade(probeID, reply: CapabilityGrader.display(slip.value)).outcome
                    == .failed, "\(probeID) \(slip.value)")
            }
        }
        let change = try #require(CalculationDiagnosis.trace(Self.change))
        #expect(abs((change.implied?.value(for: change.answer) ?? 0) - 9.9) < 1e-9)
    }

    @Test func rowAccessibilityReadsTheDiagnosisAfterTheReason() {
        #expect(CapabilityText.rowAccessibility(number: 1, title: "Cambio", state: "Suspendida", reason: "Motivo.",
                                                diagnosis: "Implica algo.")
            == "Prueba 1, Cambio, Suspendida: Motivo. Implica algo.")
        #expect(CapabilityText.rowAccessibility(number: 1, title: "Cambio", state: "Suspendida", reason: "Motivo.")
            == "Prueba 1, Cambio, Suspendida: Motivo.")
    }
}
