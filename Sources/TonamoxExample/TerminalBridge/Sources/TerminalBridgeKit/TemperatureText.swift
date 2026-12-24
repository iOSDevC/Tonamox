import Foundation

/// Copy and value handling for the capability battery's temperature slider, its info sheet, and the reuse of saved
/// results run at the same temperature.
public enum TemperatureText {
    /// The battery's temperature, used by a whole run and by «Repetir fallidas». The retry-only slider stored its
    /// value under `capabilityTests.retryTemperature` with 0,7 as default; that key is no longer read.
    public static let defaultsKey = "capabilityTests.temperature"
    public static let range: ClosedRange<Double> = 0...1.2
    public static let step = 0.1
    /// The battery's default temperature (`ReplyEngines.defaultTemperature` in the app).
    public static let batteryDefault = 0.2
    public static let initialValue = batteryDefault

    private static let decimalES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static let decimalEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static var decimal: NumberFormatter {
        AppLanguage.current.select(es: decimalES, en: decimalEN, ko: decimalEN, zh: decimalEN)
    }

    /// Clamped to ``range`` and rounded to the nearest ``step``; a non-finite value gives ``initialValue``.
    public static func snapped(_ value: Double) -> Double {
        guard value.isFinite else { return initialValue }
        return Double(tenths(value)) / 10
    }

    /// The value in tenths (0…12), the unit the explanation ranges use.
    public static func tenths(_ value: Double) -> Int {
        guard value.isFinite else { return Int((initialValue * 10).rounded()) }
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        return Int((clamped * 10).rounded())
    }

    /// «0,4» («0.4» in English): also the slider's VoiceOver value.
    public static func valueText(_ value: Double) -> String {
        decimal.string(from: NSNumber(value: snapped(value))) ?? "\(snapped(value))"
    }

    public static func title(_ value: Double) -> String {
        AppLanguage.current.pick(es: "Temperatura ", en: "Temperature ", ko: "온도 ", zh: "温度") + valueText(value)
    }

    public static var sliderAccessibilityLabel: String {
        AppLanguage.current.pick(es: "Temperatura de la batería", en: "Battery temperature",
                                 ko: "테스트 모음 온도", zh: "测试套件温度")
    }

    /// `temperature`: the battery slider's value, set in the page header.
    public static func retryButton(failedCount: Int, temperature: Double) -> String {
        switch AppLanguage.current {
        case .es: "Repetir \(failedCount) fallidas a temperatura \(valueText(temperature))"
        case .en: "Repeat \(failedCount) failed at temperature \(valueText(temperature))"
        case .ko: "온도 \(valueText(temperature))에서 미통과 \(failedCount)개 다시 실행"
        case .zhHans: "以温度\(valueText(temperature))重新运行\(failedCount)项未通过的测试"
        }
    }

    public static func explanation(_ value: Double) -> String {
        switch AppLanguage.current {
        case .es: explanationES(tenths(value))
        case .en: explanationEN(tenths(value))
        case .ko: explanationKO(tenths(value))
        case .zhHans: explanationZH(tenths(value))
        }
    }

    private static func explanationES(_ tenths: Int) -> String {
        switch tenths {
        case 0: "Determinista: elige siempre el token más probable; misma respuesta ante la misma pregunta."
        case 1...3: "Factual y preciso: código, extracción de datos, clasificación, matemáticas, soporte técnico."
        case 4: "Casi preciso, con algo de variedad."
        case 5...7: "Natural y equilibrado: conversación, resúmenes, correos, explicaciones."
        case 8...10: "Divergente: lluvia de ideas, escritura creativa, nombres."
        default: "Muy arriesgado: por encima de 1,0 crece el riesgo de alucinaciones e incoherencias."
        }
    }

    private static func explanationEN(_ tenths: Int) -> String {
        switch tenths {
        case 0: "Deterministic: always picks the most likely token; same answer to the same question."
        case 1...3: "Factual and precise: code, data extraction, classification, maths, technical support."
        case 4: "Almost precise, with some variety."
        case 5...7: "Natural and balanced: conversation, summaries, emails, explanations."
        case 8...10: "Divergent: brainstorming, creative writing, naming."
        default: "Very risky: above 1.0 the risk of hallucinations and incoherence grows."
        }
    }

    private static func explanationKO(_ tenths: Int) -> String {
        switch tenths {
        case 0: "결정적: 항상 확률이 가장 높은 토큰을 선택하므로 같은 질문에는 같은 답변이 나옵니다."
        case 1...3: "사실적이고 정확함: 코드, 데이터 추출, 분류, 수학, 기술 지원."
        case 4: "거의 정확하면서 약간의 변화가 있습니다."
        case 5...7: "자연스럽고 균형 잡힘: 대화, 요약, 이메일, 설명."
        case 8...10: "발산적: 브레인스토밍, 창의적인 글쓰기, 이름 짓기."
        default: "매우 위험함: 1.0을 넘으면 환각과 일관성 없는 답변의 위험이 커집니다."
        }
    }

    private static func explanationZH(_ tenths: Int) -> String {
        switch tenths {
        case 0: "确定性：始终选择概率最高的token；相同的问题得到相同的回答。"
        case 1...3: "注重事实、精确：代码、数据提取、分类、数学、技术支持。"
        case 4: "接近精确，略有变化。"
        case 5...7: "自然、均衡：对话、摘要、邮件、解释说明。"
        case 8...10: "发散：头脑风暴、创意写作、起名。"
        default: "风险很高：超过1.0后，出现幻觉和前后不连贯的风险会增加。"
        }
    }

    /// Present only at the battery's default temperature.
    public static func batteryDefaultNote(_ value: Double) -> String? {
        guard tenths(value) == tenths(batteryDefault) else { return nil }
        return switch AppLanguage.current {
        case .es: "Es la temperatura predeterminada de la batería (\(valueText(batteryDefault)))."
        case .en: "This is the battery's default temperature (\(valueText(batteryDefault)))."
        case .ko: "테스트 모음의 기본 온도(\(valueText(batteryDefault)))입니다."
        case .zhHans: "这是测试套件的默认温度（\(valueText(batteryDefault))）。"
        }
    }

    /// Under the slider, before a run.
    public static var runNote: String {
        AppLanguage.current.pick(
            es: "La batería entera se ejecuta a esta temperatura. Las pruebas ya guardadas con la misma temperatura, "
                + "longitud de respuesta y razonamiento no se repiten; cambia el valor para repetirlas.",
            en: "The whole battery runs at this temperature. Tests already saved with the same temperature, reply "
                + "length and reasoning are not repeated; change the value to repeat them.",
            ko: "테스트 모음 전체가 이 온도로 실행됩니다. 같은 온도, 답변 길이, 추론 설정으로 이미 저장된 테스트는 다시 실행하지 않습니다. 다시 실행하려면 값을 변경하십시오.",
            zh: "整个测试套件都以此温度运行。已在相同的温度、回答长度和推理设置下保存的测试不会重复运行；若要重新运行，请更改此值。")
    }

    /// Instead of the slider for presets that send no temperature.
    public static var notApplicable: String {
        AppLanguage.current.pick(
            es: "Temperatura: no aplica. Este proveedor no recibe la temperatura, así que no cuenta para repetir las "
                + "pruebas.",
            en: "Temperature: not applicable. This provider does not receive the temperature, so it does not count "
                + "for repeating tests.",
            ko: "온도: 해당 없음. 이 제공업체는 온도를 받지 않으므로 테스트를 다시 실행할지 판단할 때 온도를 고려하지 않습니다.",
            zh: "温度：不适用。此提供商不接收温度，因此判断是否重复运行测试时不考虑温度。")
    }

    /// The saved row a run kept instead of running the probe again.
    public static func reusedRow(_ temperature: Double) -> String {
        switch AppLanguage.current {
        case .es: "Resultado guardado, a temperatura \(valueText(temperature)): no se repite."
        case .en: "Saved result, at temperature \(valueText(temperature)): not repeated."
        case .ko: "저장된 결과(온도 \(valueText(temperature))): 다시 실행하지 않습니다."
        case .zhHans: "已保存的结果（温度\(valueText(temperature))）：不再重复运行。"
        }
    }

    /// Above Empezar when some probes keep their saved result.
    public static func reuseSummary(reused: Int, toRun: Int, temperature: Double?) -> String {
        switch AppLanguage.current {
        case .es:
            let at = temperature.map { " a temperatura \(valueText($0))" } ?? ""
            let kept = reused == 1 ? "Se conserva 1 resultado guardado" : "Se conservan \(reused) resultados guardados"
            let run = toRun == 1 ? "se ejecuta 1 prueba" : "se ejecutan \(toRun) pruebas"
            return kept + at + "; " + run + "."
        case .en:
            let at = temperature.map { " at temperature \(valueText($0))" } ?? ""
            let kept = reused == 1 ? "1 saved result is kept" : "\(reused) saved results are kept"
            let run = toRun == 1 ? "1 test runs" : "\(toRun) tests run"
            return kept + at + "; " + run + "."
        case .ko:
            let saved = temperature.map { "온도 \(valueText($0))에서 저장된" } ?? "저장된"
            return "\(saved) 결과 \(reused)개를 유지하고 테스트 \(toRun)개를 실행합니다."
        case .zhHans:
            let saved = temperature.map { "以温度\(valueText($0))保存的" } ?? "已保存的"
            return "保留\(reused)项\(saved)结果，运行\(toRun)项测试。"
        }
    }

    /// Instead of starting when every probe already has a saved result with these settings.
    public static func nothingToRun(temperature: Double?) -> String {
        switch AppLanguage.current {
        case .es:
            let at = temperature.map { "a temperatura \(valueText($0)), " } ?? ""
            return "Todas las pruebas ya tienen un resultado guardado " + at + "con esta longitud de respuesta y este "
                + "razonamiento. Cambia la temperatura o pulsa «" + repeatAll + "» para ejecutarlas de nuevo."
        case .en:
            let at = temperature.map { "at temperature \(valueText($0)), " } ?? ""
            return "Every test already has a saved result " + at + "with this reply length and this reasoning. "
                + "Change the temperature or tap “" + repeatAll + "” to run them again."
        case .ko:
            let at = temperature.map { "온도 \(valueText($0)), " } ?? ""
            return """
                모든 테스트에 \(at)현재 답변 길이 및 추론 설정으로 저장된 결과가 이미 있습니다. 다시 실행하려면 온도를 변경하거나 \
                ‘\(repeatAll)’ 버튼을 탭하십시오.
                """
        case .zhHans:
            let at = temperature.map { "温度\(valueText($0))、" } ?? ""
            return "所有测试在\(at)当前回答长度和推理设置下都已有保存的结果。更改温度或轻点“\(repeatAll)”可重新运行这些测试。"
        }
    }

    /// The start button when some probes keep their saved result.
    public static var runRemaining: String {
        AppLanguage.current.pick(es: "Ejecutar las que faltan", en: "Run the Remaining Ones",
                                 ko: "나머지 실행", zh: "运行剩余测试")
    }
    public static var repeatAll: String {
        AppLanguage.current.pick(es: "Repetir todas", en: "Repeat All", ko: "모두 다시 실행", zh: "全部重新运行")
    }
    public static var repeatAllHint: String {
        AppLanguage.current.pick(
            es: "Ejecuta todas las pruebas de nuevo, aunque ya tengan un resultado guardado con estos ajustes.",
            en: "Runs every test again, even those that already have a saved result with these settings.",
            ko: "이 설정으로 저장된 결과가 이미 있는 테스트를 포함하여 모든 테스트를 다시 실행합니다.",
            zh: "重新运行所有测试，包括在这些设置下已有保存结果的测试。")
    }

    /// A report whose rows ran at more than one temperature, after «Repetir fallidas».
    public static func mixedNote(_ report: CapabilityReport) -> String? {
        guard report.hasMixedTemperatures else { return nil }
        return AppLanguage.current.pick(es: "Temperatura mixta: ", en: "Mixed temperature: ",
                                        ko: "혼합 온도: ", zh: "混合温度：") + perTemperature(report)
            + AppLanguage.current.pick(es: ". Cada prueba guarda la suya.", en: ". Each test keeps its own.",
                                       ko: ". 각 테스트의 온도는 따로 저장됩니다.", zh: "。每项测试保留各自的温度。")
    }

    /// «0,2» for a report at one temperature; «mixta: 0,2 (10 pruebas), 0,7 (3 pruebas)» otherwise.
    public static func reportValue(_ report: CapabilityReport) -> String {
        report.hasMixedTemperatures ? AppLanguage.current.pick(es: "mixta: ", en: "mixed: ",
                                                               ko: "혼합: ", zh: "混合：") + perTemperature(report)
            : CapabilityExport.temperatureText(report.temperature)
    }

    /// "Temperatura: 0,2.", a saved report's settings line.
    public static func reportLine(_ report: CapabilityReport) -> String {
        let value = reportValue(report)
        return AppLanguage.current.pick(es: "Temperatura: \(value).", en: "Temperature: \(value).",
                                        ko: "온도: \(value).", zh: "温度：\(value)。")
    }

    private static func perTemperature(_ report: CapabilityReport) -> String {
        let ran = report.results.filter(\.state.reachedEngine)
        let language = AppLanguage.current
        return report.resultTemperatures.map { value in
            let count = ran.filter { report.temperature(of: $0) == value }.count
            let tests = switch (language, count == 1) {
            case (.es, true): " (1 prueba)"
            case (.es, false): " (\(count) pruebas)"
            case (.en, true): " (1 test)"
            case (.en, false): " (\(count) tests)"
            case (.ko, _): "(테스트 \(count)개)"
            case (.zhHans, _): "（\(count)项测试）"
            }
            return CapabilityExport.temperatureText(value) + tests
        }.joined(separator: language.clauseComma)
    }

    // MARK: Info sheet

    public static var infoAccessibilityLabel: String {
        AppLanguage.current.pick(es: "Qué es la temperatura", en: "What temperature is", ko: "온도에 대한 설명", zh: "什么是温度")
    }
    public static var sheetTitle: String {
        AppLanguage.current.pick(es: "Temperatura", en: "Temperature", ko: "온도", zh: "温度")
    }
    public static var sheetDone: String { AppLanguage.current.pick(es: "Listo", en: "Done", ko: "완료", zh: "完成") }

    public static var sheetParagraphs: [String] {
        switch AppLanguage.current {
        case .es: [
            "La temperatura controla el azar al elegir el siguiente token. Para cada paso, el modelo calcula una "
                + "probabilidad para cada token de su vocabulario, y la temperatura reajusta esas probabilidades "
                + "antes de elegir.",
            "Con T = 0 el modelo elige siempre el token más probable (decodificación voraz). Una temperatura baja "
                + "concentra la probabilidad en los tokens más probables; una alta la reparte y da más opciones a los "
                + "menos probables.",
            "Suele combinarse con Top-P, que limita la elección a los tokens más probables cuya probabilidad suma P.",
        ]
        case .en: [
            "Temperature controls the randomness of choosing the next token. At each step the model computes a "
                + "probability for every token in its vocabulary, and the temperature reshapes those probabilities "
                + "before choosing.",
            "At T = 0 the model always picks the most likely token (greedy decoding). A low temperature concentrates "
                + "the probability on the most likely tokens; a high one spreads it out and gives the less likely "
                + "ones more of a chance.",
            "It is often combined with Top-P, which limits the choice to the most likely tokens whose probabilities "
                + "add up to P.",
        ]
        case .ko: [
            """
            온도는 다음 토큰을 선택할 때의 무작위성을 조절합니다. 모델은 단계마다 어휘에 있는 모든 토큰의 확률을 계산하고, \
            온도는 선택하기 전에 이 확률을 다시 조정합니다.
            """,
            """
            T = 0이면 모델은 항상 확률이 가장 높은 토큰을 선택합니다(탐욕적 디코딩). 온도가 낮으면 확률이 가장 유력한 토큰에 \
            집중되고, 온도가 높으면 확률이 분산되어 덜 유력한 토큰에도 더 많은 기회가 주어집니다.
            """,
            "Top-P와 함께 사용하는 경우가 많습니다. Top-P는 확률의 합이 P가 되는 가장 유력한 토큰으로 선택을 제한합니다.",
        ]
        case .zhHans: [
            """
            温度控制选择下一个token时的随机性。在每一步，模型都会为词表中的每个token计算一个概率，\
            温度会在选择之前重新调整这些概率。
            """,
            """
            当T = 0时，模型始终选择概率最高的token（贪婪解码）。温度较低时，概率会集中在最有可能的token上；\
            温度较高时，概率会分散开来，让可能性较低的token有更多机会。
            """,
            "它常与Top-P配合使用；Top-P只允许从概率之和达到P的最有可能的token中选择。",
        ]
        }
    }

    public static var formulaHeading: String {
        AppLanguage.current.pick(es: "Fórmula", en: "Formula", ko: "공식", zh: "公式")
    }
    /// Formula terms split into runs, so the view draws subscripts with a baseline offset.
    public static let formulaLeftRuns = runs("P", "i", " =")
    public static let formulaNumeratorRuns = runs("exp(z", "i", " / T)")
    public static let formulaDenominatorRuns = runs("Σ", "j", " exp(z", "j", " / T)")

    /// Alternating plain and subscript text, starting with plain.
    private static func runs(_ parts: String...) -> [TemperatureFormulaRun] {
        parts.enumerated().map { TemperatureFormulaRun(text: $0.element, isSubscript: $0.offset % 2 == 1) }
    }
    public static var formulaAccessibilityLabel: String {
        AppLanguage.current.pick(
            es: "P sub i es igual a la exponencial de z sub i entre T, dividida por la suma sobre j de la "
                + "exponencial de z sub j entre T.",
            en: "P sub i equals the exponential of z sub i over T, divided by the sum over j of the exponential of "
                + "z sub j over T.",
            ko: "P 아래 첨자 i는 z 아래 첨자 i를 T로 나눈 값의 지수 함수를, 모든 j에 대해 z 아래 첨자 j를 T로 나눈 값의 지수 함수를 더한 합으로 나눈 값입니다.",
            zh: "P下标i等于e的“z下标i除以T”次方，除以所有j对应的e的“z下标j除以T”次方之和。")
    }
    public static var formulaLegend: String {
        AppLanguage.current.pick(es: "donde z\u{1D62} es la puntuación del token y T la temperatura.",
                                 en: "where z\u{1D62} is the token's score and T the temperature.",
                                 ko: "여기서 z\u{1D62} 값은 토큰의 점수이고 T는 온도입니다.", zh: "其中z\u{1D62}是token的分数，T是温度。")
    }
}

public struct TemperatureFormulaRun: Hashable, Sendable {
    public let text: String
    public let isSubscript: Bool
}
