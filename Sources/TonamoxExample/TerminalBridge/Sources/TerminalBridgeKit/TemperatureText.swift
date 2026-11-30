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

    private static let decimal: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter
    }()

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

    /// «0,4»: also the slider's VoiceOver value.
    public static func valueText(_ value: Double) -> String {
        decimal.string(from: NSNumber(value: snapped(value))) ?? "\(snapped(value))"
    }

    public static func title(_ value: Double) -> String { "Temperatura \(valueText(value))" }

    public static let sliderAccessibilityLabel = "Temperatura de la batería"

    /// `temperature`: the battery slider's value, set in the page header.
    public static func retryButton(failedCount: Int, temperature: Double) -> String {
        "Repetir \(failedCount) fallidas a temperatura \(valueText(temperature))"
    }

    public static func explanation(_ value: Double) -> String {
        switch tenths(value) {
        case 0: "Determinista: elige siempre el token más probable; misma respuesta ante la misma pregunta."
        case 1...3: "Factual y preciso: código, extracción de datos, clasificación, matemáticas, soporte técnico."
        case 4: "Casi preciso, con algo de variedad."
        case 5...7: "Natural y equilibrado: conversación, resúmenes, correos, explicaciones."
        case 8...10: "Divergente: lluvia de ideas, escritura creativa, nombres."
        default: "Muy arriesgado: por encima de 1,0 crece el riesgo de alucinaciones e incoherencias."
        }
    }

    /// Present only at the battery's default temperature.
    public static func batteryDefaultNote(_ value: Double) -> String? {
        guard tenths(value) == tenths(batteryDefault) else { return nil }
        return "Es la temperatura predeterminada de la batería (\(valueText(batteryDefault)))."
    }

    /// Under the slider, before a run.
    public static let runNote = "La batería entera se ejecuta a esta temperatura. Las pruebas ya guardadas con la "
        + "misma temperatura, longitud de respuesta y razonamiento no se repiten; cambia el valor para repetirlas."

    /// Instead of the slider for presets that send no temperature.
    public static let notApplicable = "Temperatura: no aplica. Este proveedor no recibe la temperatura, así que no "
        + "cuenta para repetir las pruebas."

    /// The saved row a run kept instead of running the probe again.
    public static func reusedRow(_ temperature: Double) -> String {
        "Resultado guardado, a temperatura \(valueText(temperature)): no se repite."
    }

    /// Above Empezar when some probes keep their saved result.
    public static func reuseSummary(reused: Int, toRun: Int, temperature: Double?) -> String {
        let at = temperature.map { " a temperatura \(valueText($0))" } ?? ""
        let kept = reused == 1 ? "Se conserva 1 resultado guardado" : "Se conservan \(reused) resultados guardados"
        let run = toRun == 1 ? "se ejecuta 1 prueba" : "se ejecutan \(toRun) pruebas"
        return kept + at + "; " + run + "."
    }

    /// Instead of starting when every probe already has a saved result with these settings.
    public static func nothingToRun(temperature: Double?) -> String {
        let at = temperature.map { "a temperatura \(valueText($0)), " } ?? ""
        return "Todas las pruebas ya tienen un resultado guardado " + at + "con esta longitud de respuesta y este "
            + "razonamiento. Cambia la temperatura o pulsa «" + repeatAll + "» para ejecutarlas de nuevo."
    }

    /// The start button when some probes keep their saved result.
    public static let runRemaining = "Ejecutar las que faltan"
    public static let repeatAll = "Repetir todas"
    public static let repeatAllHint = "Ejecuta todas las pruebas de nuevo, aunque ya tengan un resultado guardado "
        + "con estos ajustes."

    /// A report whose rows ran at more than one temperature, after «Repetir fallidas».
    public static func mixedNote(_ report: CapabilityReport) -> String? {
        guard report.hasMixedTemperatures else { return nil }
        return "Temperatura mixta: " + perTemperature(report) + ". Cada prueba guarda la suya."
    }

    /// «0,2» for a report at one temperature; «mixta: 0,2 (10 pruebas), 0,7 (3 pruebas)» otherwise.
    public static func reportValue(_ report: CapabilityReport) -> String {
        report.hasMixedTemperatures ? "mixta: " + perTemperature(report)
            : CapabilityExport.temperatureText(report.temperature)
    }

    private static func perTemperature(_ report: CapabilityReport) -> String {
        let ran = report.results.filter { $0.state != .notRun }
        return report.resultTemperatures.map { value in
            let count = ran.filter { report.temperature(of: $0) == value }.count
            return CapabilityExport.temperatureText(value) + (count == 1 ? " (1 prueba)" : " (\(count) pruebas)")
        }.joined(separator: ", ")
    }

    // MARK: Info sheet

    public static let infoAccessibilityLabel = "Qué es la temperatura"
    public static let sheetTitle = "Temperatura"
    public static let sheetDone = "Listo"

    public static let sheetParagraphs = [
        "La temperatura controla el azar al elegir el siguiente token. Para cada paso, el modelo calcula una "
            + "probabilidad para cada token de su vocabulario, y la temperatura reajusta esas probabilidades antes "
            + "de elegir.",
        "Con T = 0 el modelo elige siempre el token más probable (decodificación voraz). Una temperatura baja "
            + "concentra la probabilidad en los tokens más probables; una alta la reparte y da más opciones a los "
            + "menos probables.",
        "Suele combinarse con Top-P, que limita la elección a los tokens más probables cuya probabilidad suma P.",
    ]

    public static let formulaHeading = "Fórmula"
    /// Formula terms split into runs, so the view draws subscripts with a baseline offset.
    public static let formulaLeftRuns = runs("P", "i", " =")
    public static let formulaNumeratorRuns = runs("exp(z", "i", " / T)")
    public static let formulaDenominatorRuns = runs("Σ", "j", " exp(z", "j", " / T)")

    /// Alternating plain and subscript text, starting with plain.
    private static func runs(_ parts: String...) -> [TemperatureFormulaRun] {
        parts.enumerated().map { TemperatureFormulaRun(text: $0.element, isSubscript: $0.offset % 2 == 1) }
    }
    public static let formulaAccessibilityLabel = "P sub i es igual a la exponencial de z sub i entre T, dividida "
        + "por la suma sobre j de la exponencial de z sub j entre T."
    public static let formulaLegend = "donde z\u{1D62} es la puntuación del token y T la temperatura."
}

public struct TemperatureFormulaRun: Hashable, Sendable {
    public let text: String
    public let isSubscript: Bool
}
