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
        func step(_ label: LocalizedCopy, _ value: Double, _ operands: (Double, Double),
                  _ operation: CalculationOperation) -> CalculationStep {
            CalculationStep(label: label.text, value: value, operands: operands, operation: operation)
        }
        func implied(_ phrase: LocalizedCopy, _ derivation: ImpliedQuantity.Relation, unit: String) -> ImpliedQuantity {
            ImpliedQuantity(phrase: phrase.text, derivation: derivation, unit: unit)
        }
        func slip(_ value: Double, _ explanation: LocalizedCopy) -> KnownSlip {
            KnownSlip(value: value, explanation: explanation.text)
        }
        return switch probeID {
        case "calculo.multiplicacion":
            CalculationTrace(answer: answer, unit: "", steps: [], implied: nil, knownSlips: [])
        case "calculo.unidades":
            CalculationTrace(
                answer: answer, unit: "KB",
                steps: [step(LocalizedCopy(es: "3 MB en KB", en: "3 MB in KB",
                                           ko: "3 MB의 KB 값", zh: "3 MB换算为KB"), 3072, (3, 1024), .product)],
                implied: implied(LocalizedCopy(es: "que 3 MB son", en: "that 3 MB are",
                                               ko: "3 MB의 값", zh: "3 MB的大小"), .offsetBy(1536), unit: "KB"),
                knownSlips: [slip(4536, LocalizedCopy(es: "usar 1 MB = 1000 KB, cuando el enunciado dice 1024",
                                                      en: "using 1 MB = 1000 KB, when the problem says 1024",
                                                      ko: "1 MB = 1000 KB로 계산한 값(문제에서는 1024로 제시)",
                                                      zh: "按1 MB = 1000 KB计算得出的结果（题目说明为1024）"))]
            )
        case "matematicas.cambio":
            CalculationTrace(
                answer: answer, unit: "€",
                steps: [
                    step(LocalizedCopy(es: "3 cuadernos", en: "3 notebooks",
                                       ko: "공책 3권", zh: "3本笔记本"), 7.5, (3, 2.5), .product),
                    step(LocalizedCopy(es: "2 bolígrafos", en: "2 pens",
                                       ko: "볼펜 2자루", zh: "2支圆珠笔"), 2.4, (2, 1.2), .product),
                    step(LocalizedCopy(es: "total", en: "total", ko: "합계", zh: "总计"), 9.9, (7.5, 2.4), .sum),
                ],
                implied: implied(LocalizedCopy(es: "un total de", en: "a total of",
                                               ko: "합계", zh: "总计"), .subtractedFrom(20), unit: "€"),
                knownSlips: [
                    slip(9.9, LocalizedCopy(es: "el total de la compra, no con el cambio",
                                            en: "the total of the purchase, not the change",
                                            ko: "거스름돈이 아닌 구매 합계", zh: "购买总计，而不是找零")),
                    slip(12.5, LocalizedCopy(es: "20 − 7,50: el cambio sin contar los bolígrafos",
                                             en: "20 − 7.50: the change without the pens",
                                             ko: "20 − 7.50, 즉 볼펜을 빼고 계산한 거스름돈", zh: "20 − 7.50，即未计入圆珠笔的找零")),
                    slip(17.6, LocalizedCopy(es: "20 − 2,40: el cambio sin contar los cuadernos",
                                             en: "20 − 2.40: the change without the notebooks",
                                             ko: "20 − 2.40, 즉 공책을 빼고 계산한 거스름돈", zh: "20 − 2.40，即未计入笔记本的找零")),
                ]
            )
        case "matematicas.descuento":
            CalculationTrace(
                answer: answer, unit: "€",
                steps: [step(LocalizedCopy(es: "el descuento", en: "the discount",
                                           ko: "할인액", zh: "折扣金额"), 12, (80, 0.15), .product)],
                implied: implied(LocalizedCopy(es: "un descuento de", en: "a discount of",
                                               ko: "할인액", zh: "折扣金额"), .subtractedFrom(80), unit: "€"),
                knownSlips: [
                    slip(65, LocalizedCopy(es: "80 − 15: restar 15 € en lugar del 15 %",
                                           en: "80 − 15: taking off 15 € instead of 15%",
                                           ko: "80 − 15, 즉 15% 대신 15 €를 뺀 값", zh: "80 − 15，即减去15 €而不是15%")),
                    slip(12, LocalizedCopy(es: "el descuento, no con el precio final",
                                           en: "the discount, not the final price",
                                           ko: "최종 가격이 아닌 할인액", zh: "折扣金额，而不是最终价格")),
                ]
            )
        case "matematicas.velocidad":
            CalculationTrace(
                answer: answer, unit: "m",
                steps: [step(LocalizedCopy(es: "km por minuto", en: "km per minute",
                                           ko: "분당 km", zh: "每分钟公里数"), 1.5, (90, 60), .quotient)],
                implied: implied(LocalizedCopy(es: "una velocidad de", en: "a speed of",
                                               ko: "속도", zh: "速度"), .multipliedBy(0.06), unit: "km/h"),
                knownSlips: [
                    slip(1.5, LocalizedCopy(es: "los kilómetros por minuto, no con los metros",
                                            en: "the kilometres per minute, not the metres",
                                            ko: "미터가 아닌 분당 킬로미터", zh: "每分钟的公里数，而不是米数")),
                    slip(25, LocalizedCopy(es: "los metros por segundo, no con los metros por minuto",
                                           en: "the metres per second, not the metres per minute",
                                           ko: "분당 미터가 아닌 초당 미터", zh: "每秒的米数，而不是每分钟的米数")),
                ]
            )
        case "matematicas.dias":
            // Each month holds 3 of the days, and 3 is a prompt number: no step can tell anything.
            CalculationTrace(
                answer: answer, unit: "", steps: [], implied: nil,
                knownSlips: [
                    slip(7, LocalizedCopy(es: "contar también el 25 de febrero, o un 29 de febrero que 2026 no tiene",
                                          en: "also counting 25 February, or a 29 February that 2026 does not have",
                                          ko: "2월 25일도 세거나 2026년에 없는 2월 29일을 센 값", zh: "把2月25日也计算在内，或计入2026年没有的2月29日的结果")),
                    slip(5, LocalizedCopy(es: "no contar el 3 de marzo", en: "not counting 3 March",
                                          ko: "3월 3일을 세지 않은 값", zh: "未计入3月3日的结果")),
                ]
            )
        case "matematicas.reparto":
            CalculationTrace(
                answer: answer, unit: "€",
                steps: [step(LocalizedCopy(es: "cena y propina", en: "dinner and tip",
                                           ko: "저녁 식사와 팁", zh: "晚餐和小费"), 90, (84, 6), .sum)],
                implied: implied(LocalizedCopy(es: "un total a repartir de", en: "a total to share of",
                                               ko: "분담할 총액", zh: "待分摊的总额"), .multipliedBy(3), unit: "€"),
                knownSlips: [
                    slip(28, LocalizedCopy(es: "84 / 3: el reparto sin la propina",
                                           en: "84 / 3: the share without the tip",
                                           ko: "84 / 3, 즉 팁을 빼고 나눈 금액", zh: "84 / 3，即未计小费的分摊金额")),
                    slip(34, LocalizedCopy(es: "28 + 6: cada uno paga la propina entera",
                                           en: "28 + 6: each one pays the whole tip",
                                           ko: "28 + 6, 즉 각자 팁 전액을 낼 때의 금액", zh: "28 + 6，即每人都支付全部小费")),
                ]
            )
        case "matematicas.descarga":
            CalculationTrace(
                answer: answer, unit: "s",
                steps: [step(LocalizedCopy(es: "2,4 GB en MB", en: "2.4 GB in MB",
                                           ko: "2.4 GB의 MB 값", zh: "2.4 GB换算为MB"), 2400, (2.4, 1000), .product)],
                implied: implied(LocalizedCopy(es: "una descarga de", en: "a download of",
                                               ko: "다운로드 크기", zh: "下载量"), .multipliedBy(20), unit: "MB"),
                knownSlips: [
                    slip(122.88, LocalizedCopy(es: "usar 1 GB = 1024 MB, cuando el enunciado dice 1000",
                                               en: "using 1 GB = 1024 MB, when the problem says 1000",
                                               ko: "1 GB = 1024 MB로 계산한 값(문제에서는 1000으로 제시)",
                                               zh: "按1 GB = 1024 MB计算得出的结果（题目说明为1000）")),
                    slip(0.12, LocalizedCopy(es: "dividir los GB entre los MB/s sin convertir",
                                             en: "dividing the GB by the MB/s without converting",
                                             ko: "변환하지 않고 GB를 MB/s로 나눈 값", zh: "未经换算直接用GB除以MB/s的结果")),
                ]
            )
        default:
            nil
        }
    }
}
