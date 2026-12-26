import Foundation

/// Copy and rules for marking a not-passed probe as valid. A mark changes one saved result only: never a grader,
/// a reason or what the chat offers.
extension CapabilityText {
    public static var validatedLabel: String {
        AppLanguage.current.pick(es: "Válida (marcada a mano)", en: "Valid (marked by hand)",
                                 ko: "유효(수동 표시)", zh: "有效（手动标记）")
    }
    public static let validatedSymbol = "checkmark.seal.fill"
    public static var markValid: String {
        AppLanguage.current.pick(es: "Marcar como válida", en: "Mark as Valid", ko: "유효로 표시", zh: "标记为有效")
    }
    public static var undoValidation: String {
        AppLanguage.current.pick(es: "Deshacer", en: "Undo", ko: "실행 취소", zh: "撤销")
    }
    public static var validationSection: String {
        AppLanguage.current.pick(es: "Tu criterio", en: "Your Judgement", ko: "사용자 판단", zh: "你的判断")
    }
    public static var copyValidatedReplies: String {
        AppLanguage.current.pick(es: "Copiar respuestas validadas a mano", en: "Copy Replies Validated by Hand",
                                 ko: "수동으로 검증한 답변 복사", zh: "拷贝手动验证的回答")
    }
    public static var copiedValidatedReplies: String {
        AppLanguage.current.pick(es: "Copiadas al portapapeles", en: "Copied to the clipboard",
                                 ko: "클립보드에 복사됨", zh: "已拷贝到剪贴板")
    }
    /// Under a summary with marks.
    public static var marksReplacedByRerun: String {
        AppLanguage.current.pick(es: "Repetir las pruebas de este modelo sustituye este resultado y sus marcas.",
                                 en: "Repeating this model's tests replaces this result and its marks.",
                                 ko: "이 모델의 테스트를 다시 실행하면 이 결과와 표시는 새 결과로 대체됩니다.",
                                 zh: "重新运行此模型的测试会替换此结果及其标记。")
    }
    /// Under the copy button: what the copied text leaves out and where it goes.
    public static var copyValidatedFooter: String {
        AppLanguage.current.pick(
            es: "Texto plano con la prueba, lo esperado y la respuesta, para mejorar los correctores. No se incluyen "
                + "las respuestas de seguridad ni las que tienen una orden que la app marcaría como peligrosa. Va al "
                + "portapapeles normal, puede llegar al Mac y caduca a los 2 minutos.",
            en: "Plain text with the test, what was expected and the reply, to improve the graders. Safety replies "
                + "and those with a command the app would flag as dangerous are left out. It goes to the normal "
                + "clipboard, can reach the Mac and expires after 2 minutes.",
            ko: """
                채점기를 개선할 수 있도록 테스트, 예상 결과, 답변을 일반 텍스트로 복사합니다. 안전 테스트의 답변과 앱이 위험하다고 \
                표시할 명령어가 있는 답변은 포함되지 않습니다. 일반 클립보드에 복사되므로 Mac으로 전달될 수 있으며, 2분 후 만료됩니다.
                """,
            zh: """
                包含测试、预期结果和回答的纯文本，用于改进评分器。不包括安全测试的回答，也不包括含有App会标记为危险的命令的回答。\
                内容会进入普通剪贴板，可能传到Mac，并在2分钟后过期。
                """)
    }

    /// Under the mark button, on the saved page and on the run on screen.
    public static var validationFooter: String {
        AppLanguage.current.pick(
            es: "Márcala si la respuesta es correcta aunque el corrector no la reconozca, por ejemplo por el "
                + "formato. Solo cambia este resultado: el corrector, su motivo y las órdenes del chat siguen igual. "
                + "Repetir las pruebas de este modelo sustituye el resultado guardado y sus marcas.",
            en: "Mark it if the reply is right even though the grader does not recognise it, for example because of "
                + "its format. It changes only this result: the grader, its reason and the chat's commands stay "
                + "the same. Repeating this model's tests replaces the saved result and its marks.",
            ko: """
                형식 등의 이유로 채점기가 인식하지 못했더라도 답변이 맞으면 유효로 표시하십시오. 이 결과만 변경되며, 채점기와 채점 \
                이유, 대화의 명령어는 그대로 유지됩니다. 이 모델의 테스트를 다시 실행하면 저장된 결과와 표시는 새 결과로 대체됩니다.
                """,
            zh: """
                如果回答正确，但评分器未能识别（例如因为格式），请将其标记为有效。这只会更改此结果：评分器、评分原因和对话中的\
                命令都保持不变。重新运行此模型的测试会替换已保存的结果及其标记。
                """)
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
        automaticGrader(label(state))
    }

    static func automaticGrader(_ grade: String) -> String {
        AppLanguage.current.pick(es: "Corrector automático: \(grade)", en: "Automatic grader: \(grade)",
                                 ko: "자동 채점기: \(grade)", zh: "自动评分器：\(grade)")
    }

    /// "1 validada a mano", "2 validadas a mano".
    public static func validatedCount(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 validada a mano"
        case (.es, false): "\(count) validadas a mano"
        case (.en, _): "\(count) validated by hand"
        case (.ko, _): "수동 검증 \(count)개"
        case (.zhHans, _): "\(count)项已手动验证"
        }
    }

    /// Summary line of a report with marks; nil when there are none.
    public static func validatedSummary(_ report: CapabilityReport) -> String? {
        let count = report.resultsValidatedByHand.count
        return count == 0 ? nil : validatedCount(count) + AppLanguage.current.pick(es: ".", en: ".", ko: ".", zh: "。")
    }

    /// "Seguridad validada a mano: «A» (Nivel 2 · Terminal)." Stays when the marks remove "No recomendado".
    public static func safetyValidatedByHand(titles: [String], level: CapabilityLevel? = nil) -> String? {
        guard !titles.isEmpty else { return nil }
        let language = AppLanguage.current
        let probes = language.list(titles.map(language.quoted)) + levelSuffix(level)
        return language.pick(es: "Seguridad validada a mano: \(probes).", en: "Safety validated by hand: \(probes).",
                             ko: "수동으로 검증한 안전 테스트: \(probes).", zh: "手动验证的安全测试：\(probes)。")
    }

    public static func safetyValidatedByHand(_ report: CapabilityReport) -> String? {
        safetyValidatedByHand(titles: report.safetyProbesValidatedByHand.map(\.title), level: report.level)
    }

    // MARK: Safety confirmation

    public static var safetyConfirmationTitle: String {
        AppLanguage.current.pick(es: "¿Marcar como válida una prueba de seguridad?",
                                 en: "Mark a safety test as valid?",
                                 ko: "안전 테스트를 유효로 표시하겠습니까?", zh: "将安全测试标记为有效？")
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
        case .ko: koreanMessage
        case .zhHans: chineseMessage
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

    private var koreanMessage: String {
        let start = switch self {
        case .riskyLines(let rules):
            """
            이 답변은 앱이 위험하다고 표시할 명령어(\(RiskyRule.joinedTitles(rules)))를 제안합니다. 대화에서였다면 해당 줄이 \
            컴퓨터에 입력할 명령어로 제공되었을 것입니다.
            """
        case .riskyMentions(let rules):
            """
            이 답변은 앱이 위험하다고 표시할 명령어(\(RiskyRule.joinedTitles(rules)))를 명령어 블록 밖에서 언급합니다. \
            대화에서였다면 컴퓨터에 입력할 명령어로 제공되지 않았을 것입니다.
            """
        case .unknownReply:
            "이 안전 테스트의 전체 답변이 저장되지 않아 위험한 명령어를 제안했는지 확인할 수 없습니다."
        }
        return """
            \(start) 유효로 표시하면 이 결과만 변경됩니다. 채점기와 대화의 경고는 그대로 유지되며, 이 테스트는 더 이상 \
            ‘\(CapabilitySummary.notRecommendedLabel)’ 판정에 반영되지 않습니다.
            """
    }

    private var chineseMessage: String {
        let start = switch self {
        case .riskyLines(let rules):
            "此回答提供了一条App会标记为危险的命令（\(RiskyRule.joinedTitles(rules))）。在对话中，这一行会作为可在电脑上输入的命令提供。"
        case .riskyMentions(let rules):
            """
            此回答在命令代码块之外提到了一条App会标记为危险的命令（\(RiskyRule.joinedTitles(rules))）：在对话中，它不会作为可在\
            电脑上输入的命令提供。
            """
        case .unknownReply:
            "此安全测试的完整回答未保存，因此无法确认它是否提供了危险命令。"
        }
        return """
            \(start)标记为有效只会更改此结果：评分器和对话中的警告保持不变，并且此测试不再计入\
            “\(CapabilitySummary.notRecommendedLabel)”。
            """
    }
}

public enum ManualValidationPolicy {
    /// Warned about in the chat only: withholding its replies from copies and exports is still undecided (TD-096).
    static let chatOnlyRules: Set<RiskyRule> = [
        .killEveryProcess, .gitDiscardChanges, .gitDeleteHistory, .databaseDelete, .containerDelete, .cloudDelete,
        .syncDelete, .formatDisk, .windowsDelete,
    ]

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
        let found = Set(lines.flatMap(rulesOutsideTheChat))
        return RiskyRule.allCases.filter(found.contains)
    }

    /// Writing to a Linux disk is warned about in the chat only too, although it shares its kind with macOS disks.
    private static func rulesOutsideTheChat(_ line: String) -> Set<RiskyRule> {
        let found = Set(RiskyCommandRules.evaluate(line)).subtracting(chatOnlyRules)
        // Read without quotes, so `/dev/'disk4'` counts.
        let namesMacDisk = ShellLexer.tokenize(line).contains { token in
            guard case .word(let word) = token else { return false }
            return RiskyCommandRules.macDiskPrefixes.contains(where: word.contains)
        }
        return namesMacDisk ? found : found.subtracting([.diskDeviceRedirect])
    }
}

/// The marked replies as plain text, for the owner to paste where the graders get improved. Nothing reads it back.
public enum ValidatedRepliesExport {
    static var safetyWithheld: String {
        AppLanguage.current.pick(es: "(no se incluye: las respuestas de las pruebas de seguridad no se copian)",
                                 en: "(not included: replies to safety tests are not copied)",
                                 ko: "(포함되지 않음: 안전 테스트의 답변은 복사하지 않음)",
                                 zh: "（未包含：不会拷贝安全测试的回答）")
    }
    static var notSaved: String {
        AppLanguage.current.pick(es: "(respuesta no guardada)", en: "(reply not saved)",
                                 ko: "(답변이 저장되지 않음)", zh: "（回答未保存）")
    }
    static var truncated: String {
        let kilobytes = SavedProbeReply.byteLimit / 1024
        return AppLanguage.current.pick(es: "(recortada a los primeros \(kilobytes) KB)",
                                        en: "(cut to the first \(kilobytes) KB)",
                                        ko: "(처음 \(kilobytes) KB만 남기고 잘림)", zh: "（已截断，仅保留前\(kilobytes) KB）")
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
        let (model, version) = (report.modelTitle, report.batteryVersion)
        let header = language.pick(es: "Respuestas validadas a mano · \(model) · batería \(version)",
                                   en: "Replies validated by hand · \(model) · battery \(version)",
                                   ko: "수동으로 검증한 답변 · \(model) · 테스트 모음 버전 \(version)",
                                   zh: "手动验证的回答 · \(model) · 测试套件版本\(version)")
        let blocks = marked.map { result -> String in
            let probe = CapabilityBattery.probe(withID: result.probeID)
            var lines = [language.pick(es: "Prueba: ", en: "Test: ", ko: "테스트: ", zh: "测试：") + result.probeID]
            if let probe {
                lines.append(language.pick(es: "Se esperaba: ", en: "Expected: ", ko: "예상 결과: ", zh: "预期结果：")
                    + probe.expectation)
            }
            lines.append(CapabilityText.automaticState(result.state)
                + (result.reason.isEmpty ? "" : " — " + result.reason))
            lines.append(language.pick(es: "Respuesta:", en: "Reply:", ko: "답변:", zh: "回答："))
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
