import Foundation

/// Copy of «Evaluar con Claude», in ``AppLanguage/current``. Amounts as the consent sheet writes them: "$0.0123".
public enum ClaudeJudgeText {
    public static var modelSetting: String {
        AppLanguage.current.pick(es: "Modelo juez", en: "Judge Model", ko: "평가 모델", zh: "裁判模型")
    }
    public static var confirmationTitle: String {
        AppLanguage.current.pick(es: "¿Evaluar con Claude?", en: "Evaluate with Claude?",
                                 ko: "Claude로 평가하겠습니까?", zh: "用Claude评估？")
    }
    public static var running: String {
        AppLanguage.current.pick(es: "Evaluando con Claude…", en: "Evaluating with Claude…",
                                 ko: "Claude로 평가 중…", zh: "正在用Claude评估…")
    }
    public static func progress(finished: Int, total: Int) -> String {
        AppLanguage.current.pick(es: "\(running) \(finished) de \(total)", en: "\(running) \(finished) of \(total)",
                                 ko: "\(running) \(finished)/\(total)개", zh: "\(running) \(finished)/\(total)项")
    }
    public static var cancel: String {
        AppLanguage.current.pick(es: "Cancelar evaluación", en: "Cancel Evaluation", ko: "평가 취소", zh: "取消评估")
    }
    public static var apply: String { AppLanguage.current.pick(es: "Aplicar", en: "Apply", ko: "적용", zh: "应用") }
    public static var secondOpinionSection: String {
        AppLanguage.current.pick(es: "Segunda opinión (Claude)", en: "Second Opinion (Claude)",
                                 ko: "2차 의견(Claude)", zh: "第二意见（Claude）")
    }
    public static var missingKey: String {
        AppLanguage.current.pick(es: "Falta la clave de Claude.", en: "The Claude key is missing.",
                                 ko: "Claude 키가 없습니다.", zh: "缺少Claude密钥。")
    }
    public static var cloudNotAllowed: String {
        let page = SettingsMenuEntry.remoteSettings.title
        return AppLanguage.current.pick(
            es: "Evaluar con Claude necesita permiso para enviar a la nube: actívalo en «\(page)».",
            en: "Evaluating with Claude needs permission to send to the cloud: turn it on in “\(page)”.",
            ko: "Claude로 평가하려면 클라우드로 보내기를 허용해야 합니다. ‘\(page)’에서 켜십시오.",
            zh: "用Claude评估需要允许发送到云端：请在“\(page)”中打开。")
    }
    public static var unreadable: String {
        AppLanguage.current.pick(es: "Respuesta de Claude ilegible.", en: "Claude's reply could not be read.",
                                 ko: "Claude의 답변을 읽을 수 없습니다.", zh: "无法读取Claude的回答。")
    }
    public static var invalidJudgment: String {
        AppLanguage.current.pick(es: "Claude no devolvió un juicio válido.",
                                 en: "Claude did not return a valid judgment.",
                                 ko: "Claude가 유효한 판단을 반환하지 않았습니다.", zh: "Claude未返回有效的判断。")
    }
    public static var cutOff: String {
        AppLanguage.current.pick(es: "Claude se quedó sin espacio antes de dar su juicio.",
                                 en: "Claude ran out of room before giving its judgment.",
                                 ko: "Claude가 판단을 내리기 전에 출력 공간이 부족해졌습니다.",
                                 zh: "Claude在给出判断之前已用完输出空间。")
    }
    public static var whatIsSent: String {
        AppLanguage.current.pick(
            es: "Se envían a Anthropic con tu clave, de cada una: la pregunta, lo esperado, el resultado del "
                + "calificador y la respuesta del modelo, sin su razonamiento.",
            en: "Sent to Anthropic with your key, for each one: the question, what was expected, the grader's "
                + "result and the model's reply, without its reasoning.",
            ko: "사용자의 키로 Anthropic에 각 테스트의 질문, 예상 결과, 채점기의 결과, 모델의 답변을 보냅니다. 모델의 추론은 보내지 않습니다.",
            zh: "将使用你的密钥向Anthropic发送每项测试的问题、预期结果、评分器的结果和模型的回答，不会发送模型的推理内容。")
    }
    public static var secondOpinionNote: String {
        AppLanguage.current.pick(
            es: "Es una segunda opinión: no cambia los resultados hasta que pulses «\(apply)».",
            en: "It is a second opinion: it does not change the results until you tap “\(apply)”.",
            ko: "이것은 2차 의견입니다. ‘\(apply)’ 버튼을 탭하기 전까지 결과는 변경되지 않습니다.",
            zh: "这是第二意见：在你轻点“\(apply)”之前，不会更改结果。")
    }

    public static func button(count: Int) -> String {
        AppLanguage.current.pick(es: "Evaluar con Claude (\(count))", en: "Evaluate with Claude (\(count))",
                                 ko: "Claude로 평가(\(count))", zh: "用Claude评估（\(count)）")
    }

    public static func sendButton(count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "Enviar 1 prueba a Claude"
        case (.es, false): "Enviar \(count) pruebas a Claude"
        case (.en, true): "Send 1 Test to Claude"
        case (.en, false): "Send \(count) Tests to Claude"
        case (.ko, _): "테스트 \(count)개를 Claude에 보내기"
        case (.zhHans, _): "向Claude发送\(count)项测试"
        }
    }

    /// «Enviar 7 de 12 pruebas a Claude» when the session cap leaves room for only part of the batch.
    public static func sendButton(count: Int, of total: Int) -> String {
        guard count < total else { return sendButton(count: count) }
        return AppLanguage.current.pick(es: "Enviar \(count) de \(total) pruebas a Claude",
                                        en: "Send \(count) of \(total) Tests to Claude",
                                        ko: "테스트 \(total)개 중 \(count)개를 Claude에 보내기",
                                        zh: "向Claude发送\(total)项测试中的\(count)项")
    }

    /// Why the confirmation offers only the first `count`.
    public static func partialBatch(count: Int, of total: Int) -> String {
        AppLanguage.current.pick(
            es: "Lo que queda del límite de la sesión solo alcanza para las \(count) primeras de \(total); las demás "
                + "siguen pendientes.",
            en: "What is left of the session limit covers only the first \(count) of \(total); the rest stay "
                + "pending.",
            ko: "세션의 남은 비용 한도로는 \(total)개 중 처음 \(count)개만 보낼 수 있으며, 나머지는 대기 상태로 남습니다.",
            zh: "本次会话的剩余费用额度只够发送\(total)项中的前\(count)项；其余仍待处理。")
    }

    /// Mode «Off» locks every remote path, this one included.
    public static var remoteOff: String { RemoteLock.remoteOff.message }

    public static func usd(_ value: Decimal) -> String {
        String(format: "$%.4f", NSDecimalNumber(decimal: value).doubleValue)
    }

    public static func estimateLine(_ estimate: ClaudeJudgeEstimate) -> String {
        let (low, high, date) = (usd(estimate.lowUSD), usd(estimate.highUSD), ClaudeJudgePrices.checkedOn)
        return AppLanguage.current.pick(
            es: "Coste estimado: entre \(low) y \(high) (precios del \(date)).",
            en: "Estimated cost: between \(low) and \(high) (prices of \(date)).",
            ko: "예상 비용: 최소 \(low), 최대 \(high)(\(date) 기준 가격).",
            zh: "预计费用：\(low)至\(high)（\(date)的价格）。")
    }

    public static func confirmationMessage(
        model: ClaudeJudgeModel,
        estimate: ClaudeJudgeEstimate,
        totalCount: Int? = nil
    ) -> String {
        let partial = totalCount.flatMap { total in
            estimate.requestCount < total ? partialBatch(count: estimate.requestCount, of: total) : nil
        }
        let judge = AppLanguage.current.pick(es: "\(modelSetting): \(model.title).",
                                             en: "\(modelSetting): \(model.title).",
                                             ko: "\(modelSetting): \(model.title).",
                                             zh: "\(modelSetting)：\(model.title)。")
        return AppLanguage.current.sentences([whatIsSent, judge, estimateLine(estimate), partial, secondOpinionNote]
            .compactMap { $0 })
    }

    /// Why a batch is refused before anything is sent.
    public static func capExceeded(_ estimate: ClaudeJudgeEstimate, capUSD: Decimal, spentUSD: Decimal) -> String {
        let (cost, remaining) = (usd(estimate.highUSD), usd(max(capUSD - spentUSD, 0)))
        return AppLanguage.current.pick(
            es: "No se envía: el coste máximo estimado (\(cost)) supera lo que queda del límite de la sesión "
                + "(\(remaining)).",
            en: "Not sent: the estimated maximum cost (\(cost)) exceeds what is left of the session limit "
                + "(\(remaining)).",
            ko: "보내지 않음: 예상 최대 비용이 세션의 남은 비용 한도를 초과합니다(\(cost) > \(remaining)).",
            zh: "未发送：预计最高费用（\(cost)）超过了本次会话的剩余费用额度（\(remaining)）。")
    }

    public static func httpError(_ status: Int, type: String? = nil) -> String {
        let kind = type.map(bracketed) ?? ""
        return AppLanguage.current.pick(es: "Claude respondió con el error \(status)\(kind).",
                                        en: "Claude replied with error \(status)\(kind).",
                                        ko: "Claude의 응답: 오류 \(status)\(kind).", zh: "Claude返回错误\(status)\(kind)。")
    }

    public static func unexpectedStop(_ reason: String?) -> String {
        let language = AppLanguage.current
        let why = bracketed(reason ?? language.pick(es: "sin motivo", en: "no reason", ko: "이유 없음", zh: "未说明原因"))
        return language.pick(es: "Claude terminó sin dar su juicio\(why).",
                             en: "Claude ended without giving its judgment\(why).",
                             ko: "Claude가 판단을 내리지 않고 종료했습니다\(why).", zh: "Claude未给出判断就结束了\(why)。")
    }

    /// " (x)" after a word, as each language writes it.
    private static func bracketed(_ text: String) -> String {
        AppLanguage.current.pick(es: " (\(text))", en: " (\(text))", ko: "(\(text))", zh: "（\(text)）")
    }

    /// The explanation, when Claude gave one, folded to one line like a judgment's reason.
    public static func refused(category: String?, explanation: String? = nil) -> String {
        let kind = category.map(bracketed) ?? ""
        let refusal = AppLanguage.current.pick(es: "Claude se negó a evaluar esta prueba\(kind)",
                                               en: "Claude refused to evaluate this test\(kind)",
                                               ko: "Claude가 이 테스트의 평가를 거부했습니다\(kind)", zh: "Claude拒绝评估此测试\(kind)")
        guard let why = explanation.map(ClaudeJudgment.oneLine), !why.isEmpty else {
            return refusal + AppLanguage.current.pick(es: ".", en: ".", ko: ".", zh: "。")
        }
        return refusal + " — " + why
    }

    /// The row line for an outcome: the judgment, or why there is none.
    public static func outcomeLine(_ outcome: ClaudeJudgeOutcome) -> String {
        switch outcome {
        case .judged(let judgment): judgment.text
        case .refused(let category, let explanation):
            fromClaude(refused(category: category, explanation: explanation))
        case .cutOff: fromClaude(cutOff)
        case .failed(let message):
            fromClaude(AppLanguage.current.pick(es: "no se pudo evaluar — \(message)",
                                                en: "could not evaluate — \(message)",
                                                ko: "평가할 수 없음 — \(message)", zh: "无法评估 — \(message)"))
        }
    }

    /// "Claude: x".
    static func fromClaude(_ text: String) -> String {
        AppLanguage.current.pick(es: "Claude: \(text)", en: "Claude: \(text)", ko: "Claude: \(text)",
                                 zh: "Claude：\(text)")
    }

    /// The two lines exports print under «Segunda opinión (Claude)»: the judgment, then who gave it and when.
    /// `withheldReason` stands in for the reason when the reply it is about is not shown.
    public static func exportLines(_ judgment: ClaudeJudgment, withheldReason: String? = nil) -> [String] {
        let first = withheldReason.map { judgment.verdictText + " — " + $0 } ?? judgment.text
        return [first, judgment.judgeModelText + " · " + ExportText.isoDate(judgment.date)]
    }
}
