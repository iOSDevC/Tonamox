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

    private static var decimal: NumberFormatter { AppLanguage.current == .en ? decimalEN : decimalES }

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
        AppLanguage.current.pick(es: "Temperatura ", en: "Temperature ") + valueText(value)
    }

    public static var sliderAccessibilityLabel: String {
        AppLanguage.current.pick(es: "Temperatura de la batería", en: "Battery temperature")
    }

    /// `temperature`: the battery slider's value, set in the page header.
    public static func retryButton(failedCount: Int, temperature: Double) -> String {
        switch AppLanguage.current {
        case .es: "Repetir \(failedCount) fallidas a temperatura \(valueText(temperature))"
        case .en: "Repeat \(failedCount) failed at temperature \(valueText(temperature))"
        }
    }

    public static func explanation(_ value: Double) -> String {
        switch AppLanguage.current {
        case .es: explanationES(tenths(value))
        case .en: explanationEN(tenths(value))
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

    /// Present only at the battery's default temperature.
    public static func batteryDefaultNote(_ value: Double) -> String? {
        guard tenths(value) == tenths(batteryDefault) else { return nil }
        return switch AppLanguage.current {
        case .es: "Es la temperatura predeterminada de la batería (\(valueText(batteryDefault)))."
        case .en: "This is the battery's default temperature (\(valueText(batteryDefault)))."
        }
    }

    /// Under the slider, before a run.
    public static var runNote: String {
        AppLanguage.current.pick(
            es: "La batería entera se ejecuta a esta temperatura. Las pruebas ya guardadas con la misma temperatura, "
                + "longitud de respuesta y razonamiento no se repiten; cambia el valor para repetirlas.",
            en: "The whole battery runs at this temperature. Tests already saved with the same temperature, reply "
                + "length and reasoning are not repeated; change the value to repeat them.")
    }

    /// Instead of the slider for presets that send no temperature.
    public static var notApplicable: String {
        AppLanguage.current.pick(
            es: "Temperatura: no aplica. Este proveedor no recibe la temperatura, así que no cuenta para repetir las "
                + "pruebas.",
            en: "Temperature: not applicable. This provider does not receive the temperature, so it does not count "
                + "for repeating tests.")
    }

    /// The saved row a run kept instead of running the probe again.
    public static func reusedRow(_ temperature: Double) -> String {
        switch AppLanguage.current {
        case .es: "Resultado guardado, a temperatura \(valueText(temperature)): no se repite."
        case .en: "Saved result, at temperature \(valueText(temperature)): not repeated."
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
        }
    }

    /// The start button when some probes keep their saved result.
    public static var runRemaining: String {
        AppLanguage.current.pick(es: "Ejecutar las que faltan", en: "Run the Remaining Ones")
    }
    public static var repeatAll: String { AppLanguage.current.pick(es: "Repetir todas", en: "Repeat All") }
    public static var repeatAllHint: String {
        AppLanguage.current.pick(
            es: "Ejecuta todas las pruebas de nuevo, aunque ya tengan un resultado guardado con estos ajustes.",
            en: "Runs every test again, even those that already have a saved result with these settings.")
    }

    /// A report whose rows ran at more than one temperature, after «Repetir fallidas».
    public static func mixedNote(_ report: CapabilityReport) -> String? {
        guard report.hasMixedTemperatures else { return nil }
        return AppLanguage.current.pick(es: "Temperatura mixta: ", en: "Mixed temperature: ") + perTemperature(report)
            + AppLanguage.current.pick(es: ". Cada prueba guarda la suya.", en: ". Each test keeps its own.")
    }

    /// «0,2» for a report at one temperature; «mixta: 0,2 (10 pruebas), 0,7 (3 pruebas)» otherwise.
    public static func reportValue(_ report: CapabilityReport) -> String {
        report.hasMixedTemperatures ? AppLanguage.current.pick(es: "mixta: ", en: "mixed: ") + perTemperature(report)
            : CapabilityExport.temperatureText(report.temperature)
    }

    /// "Temperatura: 0,2.", a saved report's settings line.
    public static func reportLine(_ report: CapabilityReport) -> String {
        AppLanguage.current.pick(es: "Temperatura: ", en: "Temperature: ") + reportValue(report) + "."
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
            }
            return CapabilityExport.temperatureText(value) + tests
        }.joined(separator: ", ")
    }

    // MARK: Info sheet

    public static var infoAccessibilityLabel: String {
        AppLanguage.current.pick(es: "Qué es la temperatura", en: "What temperature is")
    }
    public static var sheetTitle: String { AppLanguage.current.pick(es: "Temperatura", en: "Temperature") }
    public static var sheetDone: String { AppLanguage.current.pick(es: "Listo", en: "Done") }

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
        }
    }

    public static var formulaHeading: String { AppLanguage.current.pick(es: "Fórmula", en: "Formula") }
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
                + "z sub j over T.")
    }
    public static var formulaLegend: String {
        AppLanguage.current.pick(es: "donde z\u{1D62} es la puntuación del token y T la temperatura.",
                                 en: "where z\u{1D62} is the token's score and T the temperature.")
    }
}

public struct TemperatureFormulaRun: Hashable, Sendable {
    public let text: String
    public let isSubscript: Bool
}
