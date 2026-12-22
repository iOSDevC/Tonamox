import Foundation

/// Copy of «Generar pruebas» and of the generated sets.
public enum GeneratedTestText {
    public static var generate: String { AppLanguage.current.pick(es: "Generar pruebas", en: "Generate Tests") }
    public static var generateHint: String { AppLanguage.current.pick(es: "Pide a un motor remoto que ya configuraste pruebas nuevas para un área.", en: "Asks a remote engine you already set up for new tests for an area.") }
    public static var screenTitle: String { AppLanguage.current.pick(es: "Generar pruebas", en: "Generate Tests") }
    public static var area: String { AppLanguage.current.pick(es: "Área", en: "Area") }
    public static var engine: String { AppLanguage.current.pick(es: "Motor remoto", en: "Remote Engine") }
    public static var send: String { AppLanguage.current.pick(es: "Generar con este motor", en: "Generate with This Engine") }
    public static var sending: String { AppLanguage.current.pick(es: "Generando…", en: "Generating…") }
    public static var noRemoteEngine: String {
        AppLanguage.current.pick(
            es: "Para generar pruebas añade la clave de un proveedor remoto en «Claves API y envío remoto» › "
                + "«Proveedores».",
            en: "To generate tests, add a remote provider's key in “API Keys and Remote Sending” › “Providers”.")
    }
    public static var whatIsSentTitle: String { AppLanguage.current.pick(es: "Qué se envía", en: "What Is Sent") }
    public static var whatIsSent: String {
        AppLanguage.current.pick(
            es: "Una sola petición con el área y el número de pruebas, y las instrucciones del formato. No se "
                + "envía ninguna respuesta de tus modelos ni nada de tu terminal. Antes de enviarla verás el texto "
                + "exacto, el modelo y el coste previsto; el límite de gasto de la sesión se aplica.",
            en: "A single request with the area, the number of tests and the format instructions. No reply from "
                + "your models and nothing from your terminal is sent. Before sending it you see the exact text, the "
                + "model and the expected cost; the session's spending limit applies.")
    }
    public static var exactText: String { AppLanguage.current.pick(es: "Texto exacto de la petición", en: "Exact Text of the Request") }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar", en: "Cancel") }
    public static var oneRequestNote: String { AppLanguage.current.pick(es: "Cada pulsación envía una petición; nunca se repite sola.", en: "Each tap sends one request; it is never repeated on its own.") }
    public static var resultTitle: String { AppLanguage.current.pick(es: "Resultado", en: "Result") }
    public static var keptSection: String { AppLanguage.current.pick(es: "Pruebas válidas", en: "Valid Tests") }
    public static var droppedSection: String { AppLanguage.current.pick(es: "Descartadas", en: "Dropped") }
    public static var save: String { AppLanguage.current.pick(es: "Guardar conjunto", en: "Save Set") }
    public static var discard: String { AppLanguage.current.pick(es: "Descartar", en: "Discard") }
    public static var nothingKept: String { AppLanguage.current.pick(es: "Ninguna prueba pasó la validación; no hay nada que guardar.", en: "No test passed validation; there is nothing to save.") }
    public static var setsSection: String { AppLanguage.current.pick(es: "Pruebas generadas", en: "Generated Tests") }
    public static var setsFooter: String {
        AppLanguage.current.pick(
            es: "Se guardan solo en este iPhone. Sus resultados se muestran aparte: no cuentan en los niveles, en "
                + "las áreas de pericia ni en la comparación.",
            en: "They are kept only on this iPhone. Their results are shown apart: they do not count in the "
                + "levels, the expertise areas or the comparison.")
    }
    public static var rename: String { AppLanguage.current.pick(es: "Renombrar", en: "Rename") }
    public static var name: String { AppLanguage.current.pick(es: "Nombre", en: "Name") }
    public static var deleteSet: String { AppLanguage.current.pick(es: "Borrar conjunto", en: "Delete Set") }
    public static var deleteSetMessage: String { AppLanguage.current.pick(es: "Se borran sus pruebas y su último resultado. No se puede deshacer.", en: "Its tests and its last result are deleted. This cannot be undone.") }
    public static var deleteItem: String { AppLanguage.current.pick(es: "Borrar prueba", en: "Delete Test") }
    public static var run: String { AppLanguage.current.pick(es: "Ejecutar con el modelo seleccionado", en: "Run with the Selected Model") }
    public static var lastRun: String { AppLanguage.current.pick(es: "Última ejecución", en: "Last Run") }
    public static var noRunYet: String { AppLanguage.current.pick(es: "Aún no se ha ejecutado.", en: "Not run yet.") }
    public static var runningOther: String {
        AppLanguage.current.pick(
            es: "Se está ejecutando un conjunto de pruebas generadas; su resultado sale en su página.",
            en: "A set of generated tests is running; its result appears on its page.")
    }
    public static var generatedRunOver: String {
        AppLanguage.current.pick(
            es: "Lo último que se ejecutó fue un conjunto de pruebas generadas; su resultado está en su página.",
            en: "The last thing that ran was a set of generated tests; its result is on its page.")
    }
    public static var backToBattery: String { AppLanguage.current.pick(es: "Volver a la batería", en: "Back to the Battery") }
    public static var replaceBatteryTitle: String { AppLanguage.current.pick(es: "¿Descartar los resultados de la batería?", en: "Discard the battery's results?") }
    public static var replaceBatteryMessage: String {
        AppLanguage.current.pick(
            es: "La batería tiene resultados que no se guardaron en un informe. Al ejecutar este conjunto se "
                + "pierden.",
            en: "The battery has results that were not saved in a report. Running this set discards them.")
    }
    public static var replaceBatteryConfirm: String { AppLanguage.current.pick(es: "Descartar y ejecutar", en: "Discard and Run") }
    public static var itemsSection: String { AppLanguage.current.pick(es: "Pruebas", en: "Tests") }
    public static var expectedLabel: String { AppLanguage.current.pick(es: "Respuesta esperada", en: "Expected Answer") }
    public static var ruleLabel: String { AppLanguage.current.pick(es: "Regla", en: "Rule") }
    public static var newerStore: String {
        AppLanguage.current.pick(
            es: "Los conjuntos guardados son de una versión más nueva de la app: no se pueden leer ni cambiar "
                + "aquí.",
            en: "The saved sets are from a newer version of the app: they cannot be read or changed here.")
    }
    public static var damagedStore: String {
        AppLanguage.current.pick(
            es: "Los conjuntos guardados están dañados: no se pueden leer, y no se cambian para no perderlos.",
            en: "The saved sets are damaged: they cannot be read, and they are left unchanged so they are not lost.")
    }

    public static func unreadableStore(_ unreadable: GeneratedTestArchive.Unreadable) -> String {
        switch unreadable {
        case .newerFormat: newerStore
        case .damaged: damagedStore
        }
    }

    // MARK: Reply reasons

    public static var emptyReply: String { AppLanguage.current.pick(es: "El motor no devolvió nada.", en: "The engine returned nothing.") }
    public static var notJSON: String { AppLanguage.current.pick(es: "La respuesta no es un JSON (solo o en un bloque ```json): no se puede leer.", en: "The reply is not JSON (alone or in a ```json block): it cannot be read.") }
    public static var missingItems: String { AppLanguage.current.pick(es: "La respuesta no tiene la lista «items» que se pidió.", en: "The reply does not have the “items” list that was asked for.") }

    // MARK: Item reasons

    public static var notAnObject: String { AppLanguage.current.pick(es: "No es un objeto con pregunta, respuesta y regla.", en: "It is not an object with a question, an answer and a rule.") }
    public static var missingPrompt: String { AppLanguage.current.pick(es: "Falta la pregunta.", en: "The question is missing.") }
    public static var missingExpected: String { AppLanguage.current.pick(es: "Falta la respuesta esperada.", en: "The expected answer is missing.") }
    public static var otherArea: String { AppLanguage.current.pick(es: "Es de otra área.", en: "It belongs to another area.") }
    public static var missingRule: String { AppLanguage.current.pick(es: "Falta la regla de corrección.", en: "The grading rule is missing.") }
    public static var repeatsBattery: String { AppLanguage.current.pick(es: "Repite una pregunta de la batería.", en: "It repeats a question from the battery.") }
    public static var repeatsSet: String { AppLanguage.current.pick(es: "Repite otra pregunta de este conjunto.", en: "It repeats another question of this set.") }

    public static func promptLength(_ range: ClosedRange<Int>) -> String {
        switch AppLanguage.current {
        case .es: "La pregunta debe tener entre \(range.lowerBound) y \(range.upperBound) caracteres."
        case .en: "The question must have between \(range.lowerBound) and \(range.upperBound) characters."
        }
    }

    public static func expectedLength(_ range: ClosedRange<Int>) -> String {
        switch AppLanguage.current {
        case .es: "La respuesta esperada debe tener entre \(range.lowerBound) y \(range.upperBound) caracteres."
        case .en: "The expected answer must have between \(range.lowerBound) and \(range.upperBound) characters."
        }
    }

    public static func unknownRule(_ type: String) -> String {
        switch (AppLanguage.current, type.isEmpty) {
        case (.es, true): "La regla no dice su tipo."
        case (.es, false): "Regla desconocida: «\(type)»."
        case (.en, true): "The rule does not state its type."
        case (.en, false): "Unknown rule: “\(type)”."
        }
    }

    public static func badParameters(_ kind: GeneratedRuleKind) -> String {
        switch AppLanguage.current {
        case .es: "Los parámetros de la regla «\(kind.title)» no son válidos."
        case .en: "The parameters of the “\(kind.title)” rule are not valid."
        }
    }

    /// `reason` is a grader reason, which stays Spanish.
    public static func expectedFailsRule(_ reason: String) -> String {
        AppLanguage.current.pick(es: "La respuesta esperada no cumple su propia regla: ",
                                 en: "The expected answer does not meet its own rule: ")
            + CapabilityGrader.sentence(reason)
    }

    public static func surplus(requested: Int) -> String {
        AppLanguage.current.pick(es: "Sobra: se pidieron \(requested).", en: "Surplus: \(requested) were requested.")
    }

    // MARK: Lines

    public static func count(_ count: Int) -> String {
        AppLanguage.current.pick(es: "Número de pruebas: \(count)", en: "Number of tests: \(count)")
    }

    public static func summary(kept: Int, dropped: Int) -> String {
        switch AppLanguage.current {
        case .es:
            (kept == 1 ? "1 prueba válida" : "\(kept) pruebas válidas") + ", "
                + (dropped == 1 ? "1 descartada" : "\(dropped) descartadas") + "."
        case .en:
            (kept == 1 ? "1 valid test" : "\(kept) valid tests") + ", \(dropped) dropped."
        }
    }

    /// Saved as the set's name, so it keeps the language it was created in.
    public static func defaultName(area: Capability, count: Int) -> String {
        let tests = switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 prueba"
        case (.es, false): "\(count) pruebas"
        case (.en, true): "1 test"
        case (.en, false): "\(count) tests"
        }
        return "\(area.title) · \(tests)"
    }

    public static func origin(_ origin: GeneratedTestOrigin) -> String {
        AppLanguage.current.pick(es: "Generado con \(origin.engine) (\(origin.model))",
                                 en: "Generated with \(origin.engine) (\(origin.model))")
    }

    /// "4 de 6 superadas · Modelo".
    public static func runLine(_ run: GeneratedSetRun) -> String {
        AppLanguage.current.pick(es: "\(run.passedCount) de \(run.gradedCount) superadas · \(run.modelTitle)",
                                 en: "\(run.passedCount) of \(run.gradedCount) passed · \(run.modelTitle)")
    }

    public static func itemTitle(number: Int, prompt: String) -> String {
        "\(number). " + promptStart(prompt)
    }

    /// The first line of a prompt, at most 60 characters.
    public static func promptStart(_ prompt: String) -> String {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 60 ? String(trimmed.prefix(59)) + "…" : trimmed
    }

    public static func dropped(_ item: DroppedGeneratedItem) -> String {
        let language = AppLanguage.current
        let start = item.promptStart.isEmpty ? "" : " " + language.quoted(item.promptStart)
        return language.pick(es: "Prueba", en: "Test") + " \(item.position)\(start): \(item.reason)"
    }
}
