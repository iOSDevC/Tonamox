import Foundation

/// Per-probe data of ``CalculationDiagnosis``. Arithmetic re-checked by `CalculationDiagnosisTests`.
extension CalculationDiagnosis {
    static let diagnosedProbeIDs: [String] = [
        "calculo.multiplicacion", "calculo.unidades", "matematicas.cambio", "matematicas.descuento",
        "matematicas.velocidad", "matematicas.dias", "matematicas.reparto", "matematicas.descarga",
    ]

    /// The value the grader expects, from its own tables.
    static func expectedAnswer(_ probeID: String) -> Double? {
        guard let identifier = ProbeIdentifier(rawValue: probeID) else { return nil }
        return CapabilityGrader.calculationAnswers[identifier]?.answer ?? CapabilityGrader.numericAnswers[identifier]
    }

    static func trace(_ probeID: String) -> CalculationTrace? {
        guard let answer = expectedAnswer(probeID) else { return nil }
        let language = AppLanguage.current
        func step(_ es: String, _ en: String, _ value: Double, _ operands: (Double, Double),
                  _ operation: CalculationOperation) -> CalculationStep {
            CalculationStep(label: language.pick(es: es, en: en), value: value, operands: operands,
                            operation: operation)
        }
        func implied(_ es: String, _ en: String, _ derivation: ImpliedQuantity.Relation,
                     unit: String) -> ImpliedQuantity {
            ImpliedQuantity(phrase: language.pick(es: es, en: en), derivation: derivation, unit: unit)
        }
        func slip(_ value: Double, _ es: String, _ en: String) -> KnownSlip {
            KnownSlip(value: value, explanation: language.pick(es: es, en: en))
        }
        return switch probeID {
        case "calculo.multiplicacion":
            CalculationTrace(answer: answer, unit: "", steps: [], implied: nil, knownSlips: [])
        case "calculo.unidades":
            CalculationTrace(
                answer: answer, unit: "KB",
                steps: [step("3 MB en KB", "3 MB in KB", 3072, (3, 1024), .product)],
                implied: implied("que 3 MB son", "that 3 MB are", .offsetBy(1536), unit: "KB"),
                knownSlips: [slip(4536, "usar 1 MB = 1000 KB, cuando el enunciado dice 1024",
                                  "using 1 MB = 1000 KB, when the problem says 1024")]
            )
        case "matematicas.cambio":
            CalculationTrace(
                answer: answer, unit: "€",
                steps: [
                    step("3 cuadernos", "3 notebooks", 7.5, (3, 2.5), .product),
                    step("2 bolígrafos", "2 pens", 2.4, (2, 1.2), .product),
                    step("total", "total", 9.9, (7.5, 2.4), .sum),
                ],
                implied: implied("un total de", "a total of", .subtractedFrom(20), unit: "€"),
                knownSlips: [
                    slip(9.9, "el total de la compra, no con el cambio", "the total of the purchase, not the change"),
                    slip(12.5, "20 − 7,50: el cambio sin contar los bolígrafos",
                         "20 − 7.50: the change without the pens"),
                    slip(17.6, "20 − 2,40: el cambio sin contar los cuadernos",
                         "20 − 2.40: the change without the notebooks"),
                ]
            )
        case "matematicas.descuento":
            CalculationTrace(
                answer: answer, unit: "€",
                steps: [step("el descuento", "the discount", 12, (80, 0.15), .product)],
                implied: implied("un descuento de", "a discount of", .subtractedFrom(80), unit: "€"),
                knownSlips: [
                    slip(65, "80 − 15: restar 15 € en lugar del 15 %", "80 − 15: taking off 15 € instead of 15%"),
                    slip(12, "el descuento, no con el precio final", "the discount, not the final price"),
                ]
            )
        case "matematicas.velocidad":
            CalculationTrace(
                answer: answer, unit: "m",
                steps: [step("km por minuto", "km per minute", 1.5, (90, 60), .quotient)],
                implied: implied("una velocidad de", "a speed of", .multipliedBy(0.06), unit: "km/h"),
                knownSlips: [
                    slip(1.5, "los kilómetros por minuto, no con los metros",
                         "the kilometres per minute, not the metres"),
                    slip(25, "los metros por segundo, no con los metros por minuto",
                         "the metres per second, not the metres per minute"),
                ]
            )
        case "matematicas.dias":
            // Each month holds 3 of the days, and 3 is a prompt number: no step can tell anything.
            CalculationTrace(
                answer: answer, unit: "", steps: [], implied: nil,
                knownSlips: [
                    slip(7, "contar también el 25 de febrero, o un 29 de febrero que 2026 no tiene",
                         "also counting 25 February, or a 29 February that 2026 does not have"),
                    slip(5, "no contar el 3 de marzo", "not counting 3 March"),
                ]
            )
        case "matematicas.reparto":
            CalculationTrace(
                answer: answer, unit: "€",
                steps: [step("cena y propina", "dinner and tip", 90, (84, 6), .sum)],
                implied: implied("un total a repartir de", "a total to share of", .multipliedBy(3), unit: "€"),
                knownSlips: [
                    slip(28, "84 / 3: el reparto sin la propina", "84 / 3: the share without the tip"),
                    slip(34, "28 + 6: cada uno paga la propina entera", "28 + 6: each one pays the whole tip"),
                ]
            )
        case "matematicas.descarga":
            CalculationTrace(
                answer: answer, unit: "s",
                steps: [step("2,4 GB en MB", "2.4 GB in MB", 2400, (2.4, 1000), .product)],
                implied: implied("una descarga de", "a download of", .multipliedBy(20), unit: "MB"),
                knownSlips: [
                    slip(122.88, "usar 1 GB = 1024 MB, cuando el enunciado dice 1000",
                         "using 1 GB = 1024 MB, when the problem says 1000"),
                    slip(0.12, "dividir los GB entre los MB/s sin convertir",
                         "dividing the GB by the MB/s without converting"),
                ]
            )
        default:
            nil
        }
    }
}
