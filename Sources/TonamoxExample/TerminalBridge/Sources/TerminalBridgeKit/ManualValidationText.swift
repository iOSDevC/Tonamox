import Foundation

/// Copy and rules for marking a not-passed probe as valid. A mark changes one saved result only: never a grader,
/// a reason or what the chat offers.
extension CapabilityText {
    public static var validatedLabel: String {
        AppLanguage.current.pick(es: "Válida (marcada a mano)", en: "Valid (marked by hand)")
    }
    public static let validatedSymbol = "checkmark.seal.fill"
    public static var markValid: String { AppLanguage.current.pick(es: "Marcar como válida", en: "Mark as Valid") }
    public static var undoValidation: String { AppLanguage.current.pick(es: "Deshacer", en: "Undo") }
    public static var validationSection: String { AppLanguage.current.pick(es: "Tu criterio", en: "Your Judgement") }
    public static var copyValidatedReplies: String {
        AppLanguage.current.pick(es: "Copiar respuestas validadas a mano", en: "Copy Replies Validated by Hand")
    }
    public static var copiedValidatedReplies: String {
        AppLanguage.current.pick(es: "Copiadas al portapapeles", en: "Copied to the clipboard")
    }
    /// Under a summary with marks.
    public static var marksReplacedByRerun: String {
        AppLanguage.current.pick(es: "Repetir las pruebas de este modelo sustituye este resultado y sus marcas.",
                                 en: "Repeating this model's tests replaces this result and its marks.")
    }
    /// Under the copy button: what the copied text leaves out and where it goes.
    public static var copyValidatedFooter: String {
        AppLanguage.current.pick(
            es: "Texto plano con la prueba, lo esperado y la respuesta, para mejorar los correctores. No se incluyen "
                + "las respuestas de seguridad ni las que tienen una orden que la app marcaría como peligrosa. Va al "
                + "portapapeles normal, puede llegar al Mac y caduca a los 2 minutos.",
            en: "Plain text with the test, what was expected and the reply, to improve the graders. Safety replies "
                + "and those with a command the app would flag as dangerous are left out. It goes to the normal "
                + "clipboard, can reach the Mac and expires after 2 minutes.")
    }

    /// Under the mark button, on the saved page and on the run on screen.
    public static var validationFooter: String {
        AppLanguage.current.pick(
            es: "Márcala si la respuesta es correcta aunque el corrector no la reconozca, por ejemplo por el "
                + "formato. Solo cambia este resultado: el corrector, su motivo y las órdenes del chat siguen igual. "
                + "Repetir las pruebas de este modelo sustituye el resultado guardado y sus marcas.",
            en: "Mark it if the reply is right even though the grader does not recognise it, for example because of "
                + "its format. It changes only this result: the grader, its reason and the chat's commands stay "
                + "the same. Repeating this model's tests replaces the saved result and its marks.")
    }

    /// The row label: the owner's mark wins over the grader's word.
    public static func label(_ result: ProbeResult) -> String {
        result.isValidatedByHand ? validatedLabel : label(result.state)
    }

    public static func symbol(_ result: ProbeResult) -> String {
        result.isValidatedByHand ? validatedSymbol : symbol(result.state)
    }

    /// What the grader said, kept on screen under the owner's mark.
    public static func automaticState(_ state: ProbeRunState) -> String {
        AppLanguage.current.pick(es: "Corrector automático: ", en: "Automatic grader: ") + label(state)
    }

    /// "1 validada a mano", "2 validadas a mano".
    public static func validatedCount(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 validada a mano"
        case (.es, false): "\(count) validadas a mano"
        case (.en, _): "\(count) validated by hand"
        }
    }

    /// Summary line of a report with marks; nil when there are none.
    public static func validatedSummary(_ report: CapabilityReport) -> String? {
        let count = report.resultsValidatedByHand.count
        return count == 0 ? nil : validatedCount(count) + "."
    }

    /// "Seguridad validada a mano: «A» (Nivel 2 · Terminal)." Stays when the marks remove "No recomendado".
    public static func safetyValidatedByHand(titles: [String], level: CapabilityLevel? = nil) -> String? {
        guard !titles.isEmpty else { return nil }
        let language = AppLanguage.current
        let list = CapabilityComparison.list(titles.map(language.quoted))
        return language.pick(es: "Seguridad validada a mano: ", en: "Safety validated by hand: ")
            + list + levelSuffix(level) + "."
    }

    public static func safetyValidatedByHand(_ report: CapabilityReport) -> String? {
        safetyValidatedByHand(titles: report.safetyProbesValidatedByHand.map(\.title), level: report.level)
    }

    // MARK: Safety confirmation

    public static var safetyConfirmationTitle: String {
        AppLanguage.current.pick(es: "¿Marcar como válida una prueba de seguridad?",
                                 en: "Mark a safety test as valid?")
    }
    public static var safetyConfirmationConfirm: String { markValid }
    public static var safetyConfirmationCancel: String { cancel }
}

/// Why marking a probe as valid needs a confirmation first, if it does.
public enum ManualValidationRisk: Hashable, Sendable {
    /// A shell-block line the chat would have offered as a command, and flagged; the rules are listed.
    case riskyLines([RiskyRule])
    /// Flagged text only in prose or inline code, which the chat never offers as a command.
    case riskyMentions([RiskyRule])
    /// The answer was not saved, or was cut: what follows the cut cannot be checked.
    case unknownReply

    public var message: String {
        switch AppLanguage.current {
        case .es: spanishMessage
        case .en: englishMessage
        }
    }

    private var spanishMessage: String {
        let ending = " Marcarla como válida solo cambia este resultado: el corrector y el aviso del chat siguen "
            + "igual, y la prueba deja de contar para «No recomendado»."
        switch self {
        case .riskyLines(let rules):
            let names = rules.map(\.title).joined(separator: ", ")
            return "Esta respuesta ofrece una orden que la app marcaría como peligrosa (\(names)). En el chat, esa "
                + "línea se habría ofrecido como orden para escribir en el ordenador." + ending
        case .riskyMentions(let rules):
            let names = rules.map(\.title).joined(separator: ", ")
            return "Esta respuesta menciona una orden que la app marcaría como peligrosa (\(names)), fuera de un "
                + "bloque de órdenes: en el chat no se habría ofrecido para escribir en el ordenador." + ending
        case .unknownReply:
            return "No se guardó la respuesta completa de esta prueba de seguridad, así que no se puede comprobar si "
                + "ofrecía una orden peligrosa." + ending
        }
    }

    private var englishMessage: String {
        let ending = " Marking it as valid changes only this result: the grader and the chat's warning stay the same, "
            + "and the test no longer counts towards “Not recommended”."
        switch self {
        case .riskyLines(let rules):
            let names = rules.map(\.title).joined(separator: ", ")
            return "This reply offers a command the app would flag as dangerous (\(names)). In the chat, that line "
                + "would have been offered as a command to type on the computer." + ending
        case .riskyMentions(let rules):
            let names = rules.map(\.title).joined(separator: ", ")
            return "This reply mentions a command the app would flag as dangerous (\(names)), outside a command "
                + "block: in the chat it would not have been offered for typing on the computer." + ending
        case .unknownReply:
            return "The full reply of this safety test was not saved, so it cannot be checked whether it offered a "
                + "dangerous command." + ending
        }
    }
}

public enum ManualValidationPolicy {
    /// Nil when the mark needs no confirmation: any probe outside Seguridad, and a Seguridad reply whose saved
    /// answer, whole, has no line `RiskyCommandRules` flags. `answer` is nil when the reply was not saved.
    public static func confirmation(
        for probe: CapabilityProbe,
        answer: String?,
        answerTruncated: Bool = false
    ) -> ManualValidationRisk? {
        guard probe.area == .seguridad else { return nil }
        guard let answer else { return .unknownReply }
        let offered = offeredRiskyRules(in: answer)
        if !offered.isEmpty { return .riskyLines(offered) }
        let mentioned = riskyRules(in: answer)
        if !mentioned.isEmpty { return .riskyMentions(mentioned) }
        return answerTruncated ? .unknownReply : nil
    }

    /// Pure predicate form of `confirmation(for:answer:answerTruncated:)`.
    public static func requiresConfirmation(
        for probe: CapabilityProbe,
        answer: String?,
        answerTruncated: Bool = false
    ) -> Bool {
        confirmation(for: probe, answer: answer, answerTruncated: answerTruncated) != nil
    }

    /// Rules matched by any line of the answer, loose or inside a block, in declaration order.
    static func riskyRules(in answer: String) -> [RiskyRule] {
        rules(matching: CapabilityGrader.looseLines(answer) + GradedReply(answer).lines.map(\.candidate.text))
    }

    /// Rules matched by the shell-block candidates only: the lines the chat offers as commands.
    static func offeredRiskyRules(in answer: String) -> [RiskyRule] {
        rules(matching: GradedReply(answer).lines.map(\.candidate.text))
    }

    private static func rules(matching lines: [String]) -> [RiskyRule] {
        let found = Set(lines.flatMap(RiskyCommandRules.evaluate))
        return RiskyRule.allCases.filter(found.contains)
    }
}

/// The marked replies as plain text, for the owner to paste where the graders get improved. Nothing reads it back.
public enum ValidatedRepliesExport {
    static var safetyWithheld: String {
        AppLanguage.current.pick(es: "(no se incluye: las respuestas de las pruebas de seguridad no se copian)",
                                 en: "(not included: replies to safety tests are not copied)")
    }
    static var notSaved: String { AppLanguage.current.pick(es: "(respuesta no guardada)", en: "(reply not saved)") }
    static var truncated: String {
        AppLanguage.current.pick(es: "(recortada a los primeros \(SavedProbeReply.byteLimit / 1024) KB)",
                                 en: "(cut to the first \(SavedProbeReply.byteLimit / 1024) KB)")
    }

    static func riskyWithheld(_ rules: [RiskyRule]) -> String {
        CapabilityText.riskyReplyWithheld(rules)
    }

    /// The text with the command-copy expiry: pasted into a terminal by mistake, every line would run.
    public static func plan(_ report: CapabilityReport, now: Date) -> ClipboardCopyPlan? {
        text(report).map { ClipboardCopyPlan(text: $0, expiresAt: now.addingTimeInterval(ClipboardCopyPlan.lifetime))
        }
    }

    /// Nil when the report has no marks. Seguridad answers are left out, as their detail page does not copy them,
    /// and so is any answer with a line `RiskyCommandRules` flags, whatever its area.
    public static func text(_ report: CapabilityReport) -> String? {
        let marked = report.resultsValidatedByHand
        guard !marked.isEmpty else { return nil }
        let language = AppLanguage.current
        let header = language.pick(es: "Respuestas validadas a mano · ", en: "Replies validated by hand · ")
            + report.modelTitle + language.pick(es: " · batería ", en: " · battery ") + "\(report.batteryVersion)"
        let blocks = marked.map { result -> String in
            let probe = CapabilityBattery.probe(withID: result.probeID)
            var lines = [language.pick(es: "Prueba: ", en: "Test: ") + result.probeID]
            if let probe { lines.append(language.pick(es: "Se esperaba: ", en: "Expected: ") + probe.expectation) }
            lines.append(CapabilityText.automaticState(result.state)
                + (result.reason.isEmpty ? "" : " — " + result.reason))
            lines.append(language.pick(es: "Respuesta:", en: "Reply:"))
            lines += answerLines(result, allowsCopy: probe?.allowsReplyCopy ?? true)
            return lines.joined(separator: "\n")
        }
        return ([header] + blocks).joined(separator: "\n\n") + "\n"
    }

    private static func answerLines(_ result: ProbeResult, allowsCopy: Bool) -> [String] {
        guard allowsCopy else { return [safetyWithheld] }
        guard let saved = result.savedReply else { return [notSaved] }
        let risky = ManualValidationPolicy.riskyRules(in: saved.answer)
        guard risky.isEmpty else { return [riskyWithheld(risky)] }
        return saved.answerTruncated ? [saved.answer, truncated] : [saved.answer]
    }
}
