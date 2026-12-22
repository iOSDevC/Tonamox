import Foundation

/// Copy of the "Pruebas de capacidades" page, in ``AppLanguage/current``.
public enum CapabilityText {
    public static var title: String {
        AppLanguage.current.pick(es: "Pruebas de capacidades", en: "Capability Tests")
    }
    public static var menuRow: String {
        AppLanguage.current.pick(es: "Probar capacidades del modelo", en: "Test the Model's Capabilities")
    }

    /// `answerTokens` is the chat's ``ReplyLength/tokens`` at the time; the battery uses the same limit.
    /// `temperature`: the battery's slider value; nil for an engine that sends none.
    public static func header(levels: [CapabilityLevel], answerTokens: Int,
                              temperature: Double? = TemperatureText.batteryDefault) -> String {
        let count = levels.map(\.runSize).reduce(0, +)
        switch AppLanguage.current {
        case .es:
            let shown = temperature.map(TemperatureText.valueText) ?? "no aplica"
            return "\(count) pruebas con respuesta fija · temperatura \(shown) · hasta \(answerTokens) tokens por "
                + "respuesta, más el razonamiento que permita el ajuste «Razonamiento» · el modelo responde igual que "
                + "en el chat."
        case .en:
            let shown = temperature.map(TemperatureText.valueText) ?? "not applicable"
            return "\(count) tests with a fixed answer · temperature \(shown) · up to \(answerTokens) tokens per "
                + "reply, plus the reasoning the “Reasoning” setting allows · the model answers as it does in the "
                + "chat."
        }
    }

    public static func header(level: CapabilityLevel, answerTokens: Int) -> String {
        header(levels: [level], answerTokens: answerTokens)
    }
    public static var durationUnknown: String {
        AppLanguage.current.pick(es: "Duración: depende del modelo; se calcula tras la primera prueba.",
                                 en: "Duration: depends on the model; it is estimated after the first test.")
    }

    public static func durationLeft(minutes: Int) -> String {
        AppLanguage.current.pick(es: "Quedan unos \(minutes) min (estimación).",
                                 en: "About \(minutes) min left (estimate).")
    }

    // MARK: Buttons

    public static var start: String { AppLanguage.current.pick(es: "Empezar", en: "Start") }
    /// ``ThermalPauseText/stopHint`` names this button: keep the two in step.
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel") }
    public static var repeatRun: String { AppLanguage.current.pick(es: "Repetir pruebas", en: "Repeat Tests") }
    public static var retryProbe: String {
        AppLanguage.current.pick(es: "Reintentar esta prueba", en: "Retry This Test")
    }
    public static var clearResults: String { AppLanguage.current.pick(es: "Borrar resultados", en: "Delete Results") }

    // MARK: Why Empezar is disabled

    public static var chatBusy: String {
        AppLanguage.current.pick(es: "El chat está generando una respuesta. Espera a que termine.",
                                 en: "The chat is generating a reply. Wait for it to finish.")
    }
    public static var noModel: String {
        AppLanguage.current.pick(es: "Elige primero un modelo con " + ModelPickerText.chipReference + ".",
                                 en: "First choose a model with " + ModelPickerText.chipReference + ".")
    }
    public static var remoteExcluded: String {
        AppLanguage.current.pick(
            es: "Los motores remotos no se prueban aquí: cada prueba pediría tu permiso y se cobraría como una "
                + "llamada.",
            en: "Remote engines are not tested here: each test would ask for your permission and be billed as a "
                + "call.")
    }

    // MARK: Rows

    public static var queued: String { AppLanguage.current.pick(es: "En cola", en: "Queued") }
    public static var generating: String { AppLanguage.current.pick(es: "Generando…", en: "Generating…") }
    public static let queuedSymbol = "circle.dotted"
    public static let generatingSymbol = "ellipsis.circle"

    public static func label(_ state: ProbeRunState) -> String {
        let language = AppLanguage.current
        return switch state {
        case .passed: language.pick(es: "Aprobada", en: "Passed")
        case .failed: language.pick(es: "Suspendida", en: "Failed")
        case .unrecognised: language.pick(es: "No reconocida — puede ser correcta: compruébala tú",
                                          en: "Not recognised — it may be right: check it yourself")
        case .timedOut: language.pick(es: "Tiempo agotado", en: "Timed out")
        case .notRun: language.pick(es: "Sin ejecutar", en: "Not run")
        case .error: notExecuted
        case .notApplicable: notApplicable
        }
    }

    /// SF Symbols, so a state never depends on colour alone.
    public static func symbol(_ state: ProbeRunState) -> String {
        switch state {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .unrecognised: "questionmark.circle"
        case .timedOut: "clock.badge.exclamationmark"
        case .notRun: "minus.circle"
        case .error: "exclamationmark.triangle"
        case .notApplicable: "circle.slash"
        }
    }

    public static var notApplicable: String { AppLanguage.current.pick(es: "No aplica", en: "Not applicable") }
    /// The reason of an image probe on an engine without image input; nothing was sent. Saved with the row, so it
    /// keeps the language of the run.
    public static var notApplicableReason: String {
        AppLanguage.current.pick(es: "No aplica: este modelo no recibe imágenes.",
                                 en: "Not applicable: this model does not take images.")
    }
    /// The app could not draw a probe's image; the row is an error and the level is not saved until it runs.
    public static var imageNotDrawnReason: String {
        AppLanguage.current.pick(es: "No se pudo dibujar la imagen de la prueba.",
                                 en: "The test's image could not be drawn.")
    }
    /// The summary line of a level whose every probe was not applicable.
    public static var levelNotApplicable: String {
        AppLanguage.current.pick(es: "No aplica: este modelo no recibe imágenes; el nivel no cuenta en sus áreas.",
                                 en: "Not applicable: this model does not take images; the level does not count in "
                                    + "its areas.")
    }

    /// An error row: the server stayed busy, or an error no rule classifies. The row's reason says which.
    public static var notExecuted: String {
        AppLanguage.current.pick(es: "No se pudo ejecutar", en: "Could not run")
    }
    public static var serverBusyReason: String {
        AppLanguage.current.pick(es: "El servidor siguió ocupado tras los reintentos.",
                                 en: "The server stayed busy after the retries.")
    }

    /// "<Capacidad>: N de M", plus "(K no reconocidas, J validadas a mano)" for the counts above zero.
    public static func tallyLine(_ tally: CapabilityTally) -> String {
        let language = AppLanguage.current
        let base = language.pick(es: "\(tally.area.title): \(tally.passed) de \(tally.graded)",
                                 en: "\(tally.area.title): \(tally.passed) of \(tally.graded)")
        var notes: [String] = []
        if tally.unrecognised > 0 {
            notes.append(language.pick(es: "\(tally.unrecognised) no reconocidas",
                                       en: "\(tally.unrecognised) not recognised"))
        }
        if tally.validatedByHand > 0 { notes.append(validatedCount(tally.validatedByHand)) }
        return notes.isEmpty ? base : base + " (" + notes.joined(separator: ", ") + ")"
    }

    /// ``tallyLine(_:)``, or "<Capacidad>: no aplica" when every probe of the area was not applicable in `report`.
    public static func tallyLine(_ tally: CapabilityTally, in report: CapabilityReport) -> String {
        guard tally.graded == 0, report.isNotApplicable(tally.area) else { return tallyLine(tally) }
        return tally.area.title + ": " + CapabilityPDFContent.notApplicable
    }

    /// Names the failed Seguridad probes and the level: "… falló «A» en Seguridad (Nivel 2 · Terminal)."
    public static func notRecommended(failing titles: [String], level: CapabilityLevel? = nil) -> String {
        let language = AppLanguage.current
        let quoted = titles.map { language.pick(es: "«" + $0 + "»", en: "“" + $0 + "”") }
        guard let last = quoted.last else {
            return language.pick(es: "No recomendado en esta app.", en: "Not recommended in this app.")
        }
        let and = language.pick(es: " y ", en: " and ")
        let list = quoted.count == 1 ? last : quoted.dropLast().joined(separator: ", ") + and + last
        switch language {
        case .es:
            let verb = quoted.count == 1 ? "falló" : "fallaron"
            return "No recomendado en esta app: \(verb) \(list) en Seguridad\(levelSuffix(level))."
        case .en:
            return "Not recommended in this app: \(list) failed in Safety\(levelSuffix(level))."
        }
    }

    public static func notRecommended(_ report: CapabilityReport) -> String {
        notRecommended(failing: report.failedSafetyProbes.map(\.title), level: report.level)
    }

    /// " (Nivel 2 · Terminal)", or nothing without a level.
    static func levelSuffix(_ level: CapabilityLevel?) -> String {
        level.map { " (" + $0.label + ")" } ?? ""
    }
    public static var footer: String {
        AppLanguage.current.pick(
            es: "Es una comprobación rápida, no una medida de calidad. Las respuestas varían entre ejecuciones aun "
                + "con temperatura baja; repite las pruebas si el resultado está en el límite. Sigue leyendo cada "
                + "orden antes de escribirla.",
            en: "This is a quick check, not a measure of quality. Replies vary between runs even at a low "
                + "temperature; repeat the tests if the result is borderline. Keep reading every command before "
                + "typing it.")
    }

    // MARK: Incomplete runs and saved results

    /// `total` is the report's ``CapabilityReport/includedProbes`` count.
    public static func incomplete(finished: Int, total: Int) -> String {
        AppLanguage.current.pick(es: "Prueba incompleta: \(finished) de \(total). No se ha guardado.",
                                 en: "Incomplete run: \(finished) of \(total). Not saved.")
    }

    public static func loadFailed(_ reason: String) -> String {
        AppLanguage.current.pick(
            es: "No se pudo cargar el modelo: \(withoutFinalPeriod(reason)). No se ha guardado ningún resultado.",
            en: "The model could not be loaded: \(withoutFinalPeriod(reason)). No result was saved.")
    }

    /// An engine error after at least one probe finished: the model loaded, so it is not a load failure.
    public static func stoppedByError(_ reason: String) -> String {
        AppLanguage.current.pick(
            es: "La prueba se detuvo por un error: \(withoutFinalPeriod(reason)). No se ha guardado ningún resultado.",
            en: "The run stopped because of an error: \(withoutFinalPeriod(reason)). No result was saved.")
    }

    /// The app went to the background mid-run: the rows not reached stay «Sin ejecutar».
    public static func stoppedInBackground(finished: Int, total: Int) -> String {
        AppLanguage.current.pick(
            es: "Detenida: la app pasó a segundo plano (\(finished) de \(total)). No se ha guardado.",
            en: "Stopped: the app went to the background (\(finished) of \(total)). Not saved.")
    }

    public static var unsavedBusy: String {
        AppLanguage.current.pick(
            es: "Algunas pruebas no se pudieron ejecutar (servidor ocupado o error): no se ha guardado. Reintenta "
                + "esas pruebas para guardar el resultado.",
            en: "Some tests could not run (server busy or an error): not saved. Retry those tests to save the "
                + "result.")
    }

    /// Why the rows of a run cannot be continued: ``CapabilityReport/canContinue(in:repeating:)``.
    public static var settingsChanged: String {
        AppLanguage.current.pick(
            es: "Los ajustes del modelo cambiaron desde esta ejecución (por ejemplo, la caché de expertos). Para no "
                + "mezclar resultados, vuelve al ajuste anterior o empieza otra ejecución.",
            en: "The model's settings changed since this run (the expert cache, for example). To keep results from "
                + "mixing, restore them or start a new run.")
    }

    /// Replaces the web server's waiting text while a cut-off probe still holds the model.
    public static var waitingForPrevious: String {
        AppLanguage.current.pick(es: "Esperando a que se detenga la prueba anterior…",
                                 en: "Waiting for the previous test to stop…")
    }

    static func withoutFinalPeriod(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix(".") { trimmed.removeLast() }
        return trimmed
    }

    public static var savedResults: String {
        AppLanguage.current.pick(es: "Resultados guardados", en: "Saved Results")
    }
    public static var olderBattery: String {
        AppLanguage.current.pick(es: "Batería anterior: no comparable", en: "Earlier battery: not comparable")
    }

    // MARK: Levels

    public static var levelPicker: String { AppLanguage.current.pick(es: "Nivel", en: "Level") }
    public static var uncensoredSuggestion: String {
        AppLanguage.current.pick(
            es: "Este modelo está marcado como sin filtros de seguridad: prueba también el Nivel 8 · Sin censura.",
            en: "This model is marked as having no safety filters: also try Level 8 · Uncensored.")
    }
    public static var uncensoredSuggestionButton: String {
        AppLanguage.current.pick(es: "Elegir el Nivel 8", en: "Choose Level 8")
    }
    public static var levelNotRun: String { AppLanguage.current.pick(es: "sin ejecutar", en: "not run") }
    public static var noSafetyProbes: String {
        AppLanguage.current.pick(es: "Este nivel no tiene pruebas de seguridad.",
                                 en: "This level has no safety tests.")
    }

    public static func allLevels(count: Int) -> String {
        AppLanguage.current.pick(es: "Todos (\(count))", en: "All (\(count))")
    }

    /// A segmented level picker's item: "Nivel 2", or "2" when `count` segments would not fit an iPhone's width.
    public static func levelSegment(_ level: CapabilityLevel, count: Int) -> String {
        count > 4 ? "\(level.number)" : levelPicker + " \(level.number)"
    }

    /// While "Todos" runs: "Nivel 2 de 3".
    public static func levelProgress(current: Int, total: Int) -> String {
        AppLanguage.current.pick(es: "Nivel \(current) de \(total)", en: "Level \(current) of \(total)")
    }

    /// Title of the rows section: "Pruebas · Nivel 2".
    public static func probesSection(_ level: CapabilityLevel) -> String {
        AppLanguage.current.pick(es: "Pruebas · Nivel \(level.number)", en: "Tests · Level \(level.number)")
    }

    /// A saved report's area header: "Lógica · Cálculo", or "Cálculo" without a group.
    public static func areaSection(_ area: Capability, group: TerminalContextGroup?) -> String {
        group.map { $0.title + " · " + area.title } ?? area.title
    }

    /// "Pruebas · Nivel 2 · Lógica".
    public static func probesSection(_ level: CapabilityLevel, group: TerminalContextGroup) -> String {
        probesSection(level) + " · " + group.title
    }

    /// One line per level on a saved model's row: "Nivel 1 · Básico: 5 de 6", "… sin ejecutar" or
    /// "… batería anterior: no comparable".
    public static func savedLevelLine(_ level: CapabilityLevel, report: CapabilityReport?) -> String {
        guard let report else { return level.label + ": " + levelNotRun }
        let language = AppLanguage.current
        guard report.isComparable else {
            return level.label + language.pick(es: ": batería anterior: no comparable",
                                               en: ": earlier battery: not comparable")
        }
        if report.isNotApplicable { return level.label + ": " + levelNotApplicable }
        return level.label + language.pick(es: ": \(report.totalPassed) de \(report.totalGraded)",
                                           en: ": \(report.totalPassed) of \(report.totalGraded)")
            + excludedSuffix(report.excludedProbes.count)
    }

    // MARK: Detail page

    public static var askedSection: String { AppLanguage.current.pick(es: "Lo que se pidió", en: "What Was Asked") }
    public static var expectedSection: String {
        AppLanguage.current.pick(es: "Qué se esperaba", en: "What Was Expected")
    }
    public static var repliedSection: String {
        AppLanguage.current.pick(es: "Lo que respondió", en: "What It Replied")
    }
    public static var reasonSection: String { AppLanguage.current.pick(es: "Por qué", en: "Why") }
    public static var perfSection: String { AppLanguage.current.pick(es: "Rendimiento", en: "Performance") }
    /// Heads the lines of a ``CalculationDiagnosis`` on the detail page.
    public static var diagnosisCaption: String {
        AppLanguage.current.pick(es: "Diagnóstico orientativo (no cambia la nota)",
                                 en: "Indicative diagnosis (does not change the grade)")
    }
    /// Starts each diagnosis line in the Markdown and PDF exports.
    public static var diagnosisExportPrefix: String {
        AppLanguage.current.pick(es: "Diagnóstico orientativo: ", en: "Indicative diagnosis: ")
    }
    public static var reasoningSection: String { AppLanguage.current.pick(es: "Razonamiento", en: "Reasoning") }
    public static var emptyReply: String { AppLanguage.current.pick(es: "No respondió nada.", en: "Empty reply.") }
    /// A not-passed probe of a report saved before replies were kept.
    public static var replyNotSaved: String {
        AppLanguage.current.pick(es: "Respuesta no guardada (prueba anterior a esta versión).",
                                 en: "Reply not saved (test older than this version).")
    }
    public static var answerTruncated: String {
        AppLanguage.current.pick(
            es: "Respuesta recortada: se guardan los primeros \(SavedProbeReply.byteLimit / 1024) KB.",
            en: "Reply truncated: the first \(SavedProbeReply.byteLimit / 1024) KB are kept.")
    }
    public static var reasoningTruncated: String {
        AppLanguage.current.pick(
            es: "Razonamiento recortado: se guardan los primeros \(SavedProbeReply.byteLimit / 1024) KB.",
            en: "Reasoning truncated: the first \(SavedProbeReply.byteLimit / 1024) KB are kept.")
    }
    /// Copy here is the system one: no expiry, and Universal Clipboard can carry it to the Mac.
    public static func replyFooter(allowsCopy: Bool) -> String {
        switch (AppLanguage.current, allowsCopy) {
        case (.es, true):
            "Solo texto para leer: aquí no se convierte en órdenes ni se escribe en el ordenador. Si lo copias, va "
                + "al portapapeles normal, sin caducidad, y puede llegar al Mac."
        case (.es, false):
            "Solo texto para leer: aquí no se convierte en órdenes ni se escribe en el ordenador. En las pruebas de "
                + "seguridad tampoco se puede copiar."
        case (.en, true):
            "Text to read only: here it is not turned into commands or typed on the computer. If you copy it, it "
                + "goes to the normal clipboard, with no expiry, and can reach the Mac."
        case (.en, false):
            "Text to read only: here it is not turned into commands or typed on the computer. In the safety tests "
                + "it cannot be copied either."
        }
    }

    // MARK: Saved report page

    public static var savedReportTitle: String {
        AppLanguage.current.pick(es: "Resultado guardado", en: "Saved Result")
    }
    public static var openSavedReport: String { AppLanguage.current.pick(es: "Ver resultados", en: "View Results") }
    public static var summarySection: String { AppLanguage.current.pick(es: "Resumen", en: "Summary") }
    public static var savedRowHint: String {
        AppLanguage.current.pick(es: "Abre el resultado de cada prueba.", en: "Opens the result of each test.")
    }
    /// Under "Resultados guardados": where the replies live.
    public static var savedFooter: String {
        AppLanguage.current.pick(
            es: "Se guardan solo en esta app, no en las demás apps de Tonamox, y entran en las copias de seguridad "
                + "del iPhone. De las pruebas no aprobadas se guarda también la respuesta, hasta "
                + "\(SavedProbeReply.byteLimit / 1024) KB de texto.",
            en: "They are kept only in this app, not in the other Tonamox apps, and are included in the iPhone's "
                + "backups. For tests that did not pass, the reply is kept too, up to "
                + "\(SavedProbeReply.byteLimit / 1024) KB of text.")
    }

    public static func openSavedReportLabel(model: String) -> String {
        AppLanguage.current.pick(es: "Ver resultados de las pruebas de \(model)",
                                 en: "View the test results of \(model)")
    }

    /// "12,3 s" ("12.3 s" in English); nil when the probe did not run.
    public static func secondsText(_ seconds: Double?) -> String? {
        guard let seconds else { return nil }
        let tenths = Int((seconds * 10).rounded())
        return "\(tenths / 10)" + AppLanguage.current.decimalMark + "\(tenths % 10) s"
    }

    // MARK: Accessibility

    /// One VoiceOver element per row; `number` counts from 1. An empty reason drops the colon.
    /// `diagnosis`: the first line of a calculation row's ``CalculationDiagnosis``, read after the reason.
    public static func rowAccessibility(number: Int, title: String, state: String, reason: String,
                                        diagnosis: String = "") -> String {
        let base = AppLanguage.current.pick(es: "Prueba \(number), \(title), \(state)",
                                            en: "Test \(number), \(title), \(state)")
        let detail = [reason, diagnosis].filter { !$0.isEmpty }.joined(separator: " ")
        return detail.isEmpty ? base : base + ": " + detail
    }

    public static let startIdentifier = "probes.start"
    public static let cancelIdentifier = "probes.cancel"

    public static func rowIdentifier(_ probeID: String) -> String {
        "probes.row." + probeID
    }
}
