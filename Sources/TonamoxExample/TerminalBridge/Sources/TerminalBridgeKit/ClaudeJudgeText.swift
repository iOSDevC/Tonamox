import Foundation

/// Copy of «Evaluar con Claude», in ``AppLanguage/current``. Amounts as the consent sheet writes them: "$0.0123".
public enum ClaudeJudgeText {
    public static var modelSetting: String { AppLanguage.current.pick(es: "Modelo juez", en: "Judge Model") }
    public static var confirmationTitle: String {
        AppLanguage.current.pick(es: "¿Evaluar con Claude?", en: "Evaluate with Claude?")
    }
    public static var running: String { AppLanguage.current.pick(es: "Evaluando con Claude…", en: "Evaluating with Claude…") }
    public static func progress(finished: Int, total: Int) -> String {
        running + AppLanguage.current.pick(es: " \(finished) de \(total)", en: " \(finished) of \(total)")
    }
    public static var cancel: String { AppLanguage.current.pick(es: "Cancelar evaluación", en: "Cancel Evaluation") }
    public static var apply: String { AppLanguage.current.pick(es: "Aplicar", en: "Apply") }
    public static var secondOpinionSection: String {
        AppLanguage.current.pick(es: "Segunda opinión (Claude)", en: "Second Opinion (Claude)")
    }
    public static var missingKey: String {
        AppLanguage.current.pick(es: "Falta la clave de Claude.", en: "The Claude key is missing.")
    }
    public static var cloudNotAllowed: String {
        AppLanguage.current.pick(
            es: "Evaluar con Claude necesita permiso para enviar a la nube: actívalo en «Claves API y envío remoto».",
            en: "Evaluating with Claude needs permission to send to the cloud: turn it on in “API Keys and Remote "
                + "Sending”.")
    }
    public static var unreadable: String {
        AppLanguage.current.pick(es: "Respuesta de Claude ilegible.", en: "Claude's reply could not be read.")
    }
    public static var invalidJudgment: String {
        AppLanguage.current.pick(es: "Claude no devolvió un juicio válido.", en: "Claude did not return a valid judgment.")
    }
    public static var cutOff: String {
        AppLanguage.current.pick(es: "Claude se quedó sin espacio antes de dar su juicio.",
                                 en: "Claude ran out of room before giving its judgment.")
    }
    public static var whatIsSent: String {
        AppLanguage.current.pick(
            es: "Se envían a Anthropic con tu clave, de cada una: la pregunta, lo esperado, el resultado del "
                + "calificador y la respuesta del modelo, sin su razonamiento.",
            en: "Sent to Anthropic with your key, for each one: the question, what was expected, the grader's "
                + "result and the model's reply, without its reasoning.")
    }
    public static var secondOpinionNote: String {
        AppLanguage.current.pick(
            es: "Es una segunda opinión: no cambia los resultados hasta que pulses «" + apply + "».",
            en: "It is a second opinion: it does not change the results until you tap “" + apply + "”.")
    }

    public static func button(count: Int) -> String {
        AppLanguage.current.pick(es: "Evaluar con Claude (\(count))", en: "Evaluate with Claude (\(count))")
    }

    public static func sendButton(count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "Enviar 1 prueba a Claude"
        case (.es, false): "Enviar \(count) pruebas a Claude"
        case (.en, true): "Send 1 Test to Claude"
        case (.en, false): "Send \(count) Tests to Claude"
        }
    }

    /// «Enviar 7 de 12 pruebas a Claude» when the session cap leaves room for only part of the batch.
    public static func sendButton(count: Int, of total: Int) -> String {
        guard count < total else { return sendButton(count: count) }
        return AppLanguage.current.pick(es: "Enviar \(count) de \(total) pruebas a Claude",
                                        en: "Send \(count) of \(total) Tests to Claude")
    }

    /// Why the confirmation offers only the first `count`.
    public static func partialBatch(count: Int, of total: Int) -> String {
        AppLanguage.current.pick(
            es: "Lo que queda del límite de la sesión solo alcanza para las \(count) primeras de \(total); las demás "
                + "siguen pendientes.",
            en: "What is left of the session limit covers only the first \(count) of \(total); the rest stay "
                + "pending.")
    }

    /// Mode «Off» locks every remote path, this one included.
    public static var remoteOff: String { RemoteLock.remoteOff.message }

    public static func usd(_ value: Decimal) -> String {
        String(format: "$%.4f", NSDecimalNumber(decimal: value).doubleValue)
    }

    public static func estimateLine(_ estimate: ClaudeJudgeEstimate) -> String {
        AppLanguage.current.pick(
            es: "Coste estimado: entre " + usd(estimate.lowUSD) + " y " + usd(estimate.highUSD) + " (precios del "
                + ClaudeJudgePrices.checkedOn + ").",
            en: "Estimated cost: between " + usd(estimate.lowUSD) + " and " + usd(estimate.highUSD) + " (prices of "
                + ClaudeJudgePrices.checkedOn + ").")
    }

    public static func confirmationMessage(
        model: ClaudeJudgeModel,
        estimate: ClaudeJudgeEstimate,
        totalCount: Int? = nil
    ) -> String {
        let partial = totalCount.flatMap { total in
            estimate.requestCount < total ? partialBatch(count: estimate.requestCount, of: total) : nil
        }
        return [whatIsSent, modelSetting + ": " + model.title + ".", estimateLine(estimate), partial,
                secondOpinionNote].compactMap { $0 }.joined(separator: " ")
    }

    /// Why a batch is refused before anything is sent.
    public static func capExceeded(_ estimate: ClaudeJudgeEstimate, capUSD: Decimal, spentUSD: Decimal) -> String {
        let remaining = max(capUSD - spentUSD, 0)
        return AppLanguage.current.pick(
            es: "No se envía: el coste máximo estimado (" + usd(estimate.highUSD) + ") supera lo que queda del "
                + "límite de la sesión (" + usd(remaining) + ").",
            en: "Not sent: the estimated maximum cost (" + usd(estimate.highUSD) + ") exceeds what is left of the "
                + "session limit (" + usd(remaining) + ").")
    }

    public static func httpError(_ status: Int, type: String? = nil) -> String {
        AppLanguage.current.pick(es: "Claude respondió con el error \(status)", en: "Claude replied with error \(status)")
            + (type.map { " (" + $0 + ")" } ?? "") + "."
    }

    public static func unexpectedStop(_ reason: String?) -> String {
        AppLanguage.current.pick(es: "Claude terminó sin dar su juicio (", en: "Claude ended without giving its judgment (")
            + (reason ?? AppLanguage.current.pick(es: "sin motivo", en: "no reason")) + ")."
    }

    /// The explanation, when Claude gave one, folded to one line like a judgment's reason.
    public static func refused(category: String?, explanation: String? = nil) -> String {
        let why = explanation.map(ClaudeJudgment.oneLine).flatMap { $0.isEmpty ? nil : " — " + $0 } ?? ""
        return AppLanguage.current.pick(es: "Claude se negó a evaluar esta prueba", en: "Claude refused to evaluate this test")
            + (category.map { " (" + $0 + ")" } ?? "") + why + (why.isEmpty ? "." : "")
    }

    /// The row line for an outcome: the judgment, or why there is none.
    public static func outcomeLine(_ outcome: ClaudeJudgeOutcome) -> String {
        switch outcome {
        case .judged(let judgment): judgment.text
        case .refused(let category, let explanation):
            "Claude: " + refused(category: category, explanation: explanation)
        case .cutOff: "Claude: " + cutOff
        case .failed(let message):
            "Claude: " + AppLanguage.current.pick(es: "no se pudo evaluar — ", en: "could not evaluate — ") + message
        }
    }

    /// The two lines exports print under «Segunda opinión (Claude)»: the judgment, then who gave it and when.
    /// `withheldReason` stands in for the reason when the reply it is about is not shown.
    public static func exportLines(_ judgment: ClaudeJudgment, withheldReason: String? = nil) -> [String] {
        let first = withheldReason.map { judgment.verdictText + " — " + $0 } ?? judgment.text
        return [first, judgment.judgeModelText + " · " + ExportText.isoDate(judgment.date)]
    }
}
