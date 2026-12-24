import Foundation

/// Who produced an entry of a task, as plain values: the Kit does not import TonamoxCore.
public enum TaskEntryOrigin: Hashable, Sendable {
    case user
    case localEngine(String)
    case remoteEngine(provider: String, model: String)
    /// The tool's wire name: "documents", "recall", "webSearch", "pastedOutput" or any other.
    case tool(String)
    /// A URL or the name of a search source.
    case web(String)

    var isWeb: Bool {
        switch self {
        case .web, .tool("webSearch"): true
        case .user, .localEngine, .remoteEngine, .tool: false
        }
    }

    var isPastedOutput: Bool { self == .tool("pastedOutput") }
}

/// What a step cost, so an unknown cost is never shown as zero.
public enum TaskStepCost: Hashable, Sendable {
    case onDevice
    case cached
    case known(Decimal)
    case unknown
}

/// The remote calls of a task so far.
public struct TaskSpendFigures: Hashable, Sendable {
    /// Every remote call that was made, cached ones and those that failed or were stopped included.
    public let callCount: Int
    public let cachedCount: Int
    public let unknownCostCount: Int
    /// Sum of the known costs.
    public let knownCostUSD: Decimal

    public init(callCount: Int, cachedCount: Int, unknownCostCount: Int, knownCostUSD: Decimal) {
        self.callCount = callCount
        self.cachedCount = cachedCount
        self.unknownCostCount = unknownCostCount
        self.knownCostUSD = knownCostUSD
    }
}

/// What the user approved for a task and how much of it is used.
public struct TaskAllowanceFigures: Hashable, Sendable {
    public let approvedTokens: Int
    public let usedTokens: Int
    /// Nil when the target has no known price, so only tokens count.
    public let approvedCostUSD: Decimal?
    public let usedCostUSD: Decimal

    public init(approvedTokens: Int, usedTokens: Int = 0, approvedCostUSD: Decimal?, usedCostUSD: Decimal = 0) {
        self.approvedTokens = approvedTokens
        self.usedTokens = usedTokens
        self.approvedCostUSD = approvedCostUSD
        self.usedCostUSD = usedCostUSD
    }
}

/// Why the task offers the remote engine: before a step that does not fit, or after a local one.
public enum TaskOfferReason: Hashable, Sendable {
    case noProgress(steps: Int)
    case reviewEvery(steps: Int)
    case repeatedState(times: Int)
    case suspiciousDone
    case sizeOverflow
    case lowConfidence
}

/// Copy of the chat's task mode, in ``AppLanguage/current``. Engine, tool and source names come from outside the app,
/// so every one goes through ``shown(_:)``.
public enum TaskModeText {
    static let separator = " · "

    // MARK: Chips

    /// «GGUF · iPhone», «Claude · Nube · de la caché».
    public static func engineChip(name: String, placement: ModelPlacement, fromCache: Bool = false) -> String {
        let cached = AppLanguage.current.pick(es: "de la caché", en: "from cache", ko: "캐시 사용", zh: "来自缓存")
        return ([shown(name), placement.chipWord] + (fromCache ? [cached] : [])).joined(separator: separator)
    }

    public static func engineAccessibilityLabel(name: String, placement: ModelPlacement,
                                                fromCache: Bool = false) -> String {
        let language = AppLanguage.current
        let base = language.pick(es: "Paso hecho con ", en: "Step done with ",
                                 ko: "단계 실행 엔진: ", zh: "步骤运行引擎：")
            + shown(name) + language.clauseComma + placement.spokenPhrase
        return base + (fromCache ? language.pick(es: ", respuesta de la caché", en: ", answer from cache",
                                                 ko: ", 캐시의 답변", zh: "，回答来自缓存") : "")
    }

    /// The origin, then what limits its use: «Web · example.test · no fiable».
    public static func originChip(_ source: TaskEntryOrigin, isUntrusted: Bool, isPrivate: Bool) -> String {
        let language = AppLanguage.current
        var parts = [originName(source)]
        if isUntrusted { parts.append(language.pick(es: "no fiable", en: "untrusted", ko: "신뢰 불가", zh: "不可信")) }
        if isPrivate { parts.append(language.pick(es: "privado", en: "private", ko: "비공개", zh: "私密")) }
        return parts.joined(separator: separator)
    }

    static func originName(_ source: TaskEntryOrigin) -> String {
        let language = AppLanguage.current
        switch source {
        case .user:
            return language.pick(es: "Tú", en: "You", ko: "사용자", zh: "你")
        case .localEngine(let engine):
            return language.pick(es: "Motor local: ", en: "Local engine: ",
                                 ko: "로컬 실행 엔진: ", zh: "本地引擎：") + shown(engine)
        case .remoteEngine(let provider, let model):
            return language.pick(es: "Motor remoto: ", en: "Remote engine: ", ko: "원격 실행 엔진: ", zh: "远程引擎：")
                + shown(provider) + language.clauseComma + shown(model)
        case .tool("documents"):
            return language.pick(es: "Documentos", en: "Documents", ko: "문서", zh: "文档")
        case .tool("recall"):
            return language.pick(es: "Conversaciones guardadas", en: "Saved conversations", ko: "저장된 대화", zh: "已保存的对话")
        case .tool("webSearch"):
            return language.pick(es: "Búsqueda web", en: "Web search", ko: "웹 검색", zh: "网页搜索")
        case .tool("pastedOutput"):
            return language.pick(es: "Salida de terminal pegada", en: "Pasted terminal output",
                                 ko: "붙여넣은 터미널 출력", zh: "粘贴的终端输出")
        case .tool(let name):
            return language.pick(es: "Herramienta: ", en: "Tool: ", ko: "도구: ", zh: "工具：") + shown(name)
        case .web(let address):
            return language.pick(es: "Web: ", en: "Web: ", ko: "웹: ", zh: "网页：")
                + (host(of: address).map(shownHost) ?? shown(address))
        }
    }

    // MARK: Tokens and cost

    /// Nil token counts were not reported by the engine and are said so, never shown as 0.
    public static func stepUsage(inputTokens: Int?, outputTokens: Int?, cost: TaskStepCost) -> String {
        let language = AppLanguage.current
        var parts: [String] = []
        if let inputTokens {
            let count = tokens(inputTokens)
            parts.append(language.pick(es: "\(count) de entrada", en: "\(count) in",
                                       ko: "입력 \(count)", zh: "输入\(count)"))
        }
        if let outputTokens {
            let count = tokens(outputTokens)
            parts.append(language.pick(es: "\(count) de salida", en: "\(count) out",
                                       ko: "출력 \(count)", zh: "输出\(count)"))
        }
        if parts.isEmpty { parts.append(language.pick(es: "tokens no informados", en: "tokens not reported",
                                                      ko: "토큰 수가 보고되지 않음", zh: "未报告token数量")) }
        parts.append(costText(cost))
        return parts.joined(separator: separator)
    }

    /// The task's remote spend; a lower bound while any call has no known cost.
    public static func spend(_ figures: TaskSpendFigures) -> String {
        let language = AppLanguage.current
        guard figures.callCount > 0 else {
            return language.pick(es: "Sin llamadas remotas contabilizadas", en: "No remote calls counted",
                                 ko: "집계된 원격 호출 없음", zh: "没有计入的远程调用")
        }
        let count = figures.callCount
        let calls = switch (language, count == 1) {
        case (.es, true): "1 llamada remota"
        case (.es, false): "\(count) llamadas remotas"
        case (.en, true): "1 remote call"
        case (.en, false): "\(count) remote calls"
        case (.ko, _): "원격 호출 \(count)회"
        case (.zhHans, _): "\(count)次远程调用"
        }
        var parts = [calls]
        let billed = figures.callCount - figures.cachedCount
        if billed > 0 { parts.append(billedCost(figures, billed: billed)) }
        if figures.cachedCount > 0 {
            parts.append(language.pick(es: "\(figures.cachedCount) de la caché, sin coste",
                                       en: "\(figures.cachedCount) from cache, no cost",
                                       ko: "캐시 \(figures.cachedCount)회, 비용 없음", zh: "\(figures.cachedCount)次来自缓存，无费用"))
        }
        return parts.joined(separator: separator)
    }

    private static func billedCost(_ figures: TaskSpendFigures, billed: Int) -> String {
        let known = MoneyText.usd(figures.knownCostUSD)
        guard figures.unknownCostCount > 0 else { return known }
        guard figures.unknownCostCount < billed else { return costText(.unknown) }
        return AppLanguage.current.pick(
            es: "al menos \(known) (\(figures.unknownCostCount) sin coste conocido)",
            en: "at least \(known) (\(figures.unknownCostCount) with unknown cost)",
            ko: "최소 \(known)(비용을 알 수 없는 호출 \(figures.unknownCostCount)회)",
            zh: "至少\(known)（\(figures.unknownCostCount)次费用未知）")
    }

    private static func costText(_ cost: TaskStepCost) -> String {
        let language = AppLanguage.current
        return switch cost {
        case .onDevice: language.pick(es: "en el iPhone, sin coste", en: "on the iPhone, no cost",
                                      ko: "iPhone에서 실행, 비용 없음", zh: "在iPhone上运行，无费用")
        case .cached: language.pick(es: "de la caché, sin coste", en: "from cache, no cost",
                                    ko: "캐시 사용, 비용 없음", zh: "来自缓存，无费用")
        case .known(let amount): MoneyText.usd(amount)
        case .unknown: language.pick(es: "coste desconocido", en: "unknown cost", ko: "비용 알 수 없음", zh: "费用未知")
        }
    }

    // MARK: Approval

    public static var approvalTitle: String {
        AppLanguage.current.pick(es: "¿Autorizar envíos en esta tarea?", en: "Allow Sending in This Task?",
                                 ko: "이 작업에서 전송을 허용하겠습니까?", zh: "要允许在此任务中发送吗？")
    }
    public static var approveTask: String {
        AppLanguage.current.pick(es: "Autorizar en esta tarea", en: "Allow for This Task",
                                 ko: "이 작업에서 허용", zh: "在此任务中允许")
    }
    public static var approveCall: String {
        AppLanguage.current.pick(es: "Autorizar solo esta llamada", en: "Allow This Call Only",
                                 ko: "이 호출만 허용", zh: "仅允许此次调用")
    }
    public static var decline: String { AppLanguage.current.pick(es: "No enviar", en: "Don't Send",
                                                                 ko: "보내지 않음", zh: "不发送") }

    /// The task's first approval: how much may go and when it asks again.
    public static func approval(_ figures: TaskAllowanceFigures, destination: String) -> String {
        let name = shown(destination)
        let limit = tokensAndCost(figures.approvedTokens, figures.approvedCostUSD)
        let language = AppLanguage.current
        return language.sentences([language.pick(
            es: "Autorizas hasta \(limit) hacia \(name) en esta tarea. Al llegar al límite se vuelve a preguntar.",
            en: "You allow up to \(limit) to \(name) in this task. It asks again at the limit.",
            ko: "이 작업에서 \(name)에 대한 전송을 최대 \(limit)까지 허용합니다. 한도에 도달하면 다시 묻습니다.",
            zh: "你允许在此任务中向\(name)发送内容，上限为\(limit)。达到上限时会再次询问。")] + unpricedNote(figures))
    }

    public static var limitTitle: String {
        AppLanguage.current.pick(es: "Límite de la tarea alcanzado", en: "Task Limit Reached",
                                 ko: "작업 한도에 도달함", zh: "已达到任务上限")
    }

    /// The re-ask, when the next call would not fit in what was approved.
    public static func limitReached(_ figures: TaskAllowanceFigures, destination: String) -> String {
        let name = shown(destination)
        let used = tokensAndCost(figures.usedTokens, figures.approvedCostUSD.map { _ in figures.usedCostUSD })
        let limit = tokensAndCost(figures.approvedTokens, figures.approvedCostUSD)
        let language = AppLanguage.current
        return language.sentences([language.pick(
            es: "La siguiente llamada a \(name) no cabe en lo que autorizaste: usado \(used), autorizado \(limit). "
                + "No se envía nada más si no lo autorizas de nuevo.",
            en: "The next call to \(name) does not fit in what you allowed: used \(used), allowed \(limit). "
                + "Nothing else is sent unless you allow it again.",
            ko: """
                \(name)에 대한 다음 호출은 허용한 한도를 초과합니다. 사용: \(used), 허용: \(limit). 다시 허용하지 않으면 더 이상 \
                아무것도 전송되지 않습니다.
                """,
            zh: "对\(name)的下一次调用超出了你允许的范围：已使用\(used)，已允许\(limit)。除非你再次允许，否则不会再发送任何内容。")]
            + unpricedNote(figures))
    }

    public static var taintedNeedsApproval: String {
        AppLanguage.current.pick(
            es: "Esta tarea ha leído contenido no fiable (web o salida pegada): cada llamada remota pide permiso, "
                + "aunque ya hayas autorizado otras.",
            en: "This task has read untrusted content (web or pasted output): every remote call asks for permission, "
                + "even if you already allowed others.",
            ko: "이 작업은 신뢰할 수 없는 콘텐츠(웹 또는 붙여넣은 출력)를 읽었습니다. 이미 다른 호출을 허용했더라도 원격 호출마다 승인을 요청합니다.",
            zh: "此任务已读取不可信内容（网页或粘贴的输出）：即使你已允许过其他调用，每次远程调用仍会请求你的批准。")
    }

    private static func tokensAndCost(_ count: Int, _ cost: Decimal?) -> String {
        let estimate = "≈ " + tokens(count)
        guard let cost else { return estimate }
        return AppLanguage.current.list([estimate, MoneyText.usd(cost)])
    }

    private static func unpricedNote(_ figures: TaskAllowanceFigures) -> [String] {
        guard figures.approvedCostUSD == nil else { return [] }
        return [AppLanguage.current.pick(es: "El coste no se conoce: solo cuenta el límite de tokens.",
                                         en: "The cost is unknown: only the token limit counts.",
                                         ko: "비용을 알 수 없으므로 토큰 한도만 적용됩니다.",
                                         zh: "费用未知：只有token上限有效。")]
    }

    // MARK: Refusals and offers

    /// `until` is nil while a test call is in flight. What the step did instead is ``TaskChatText/fallback(_:)``'s.
    public static func breakerOpen(destination: String, until: Date?, now: Date) -> String {
        let language = AppLanguage.current
        let name = shown(destination)
        let failed = language.pick(es: "\(name) falló varias veces seguidas.",
                                   en: "\(name) failed several times in a row.",
                                   ko: "\(name): 여러 번 연속으로 실패했습니다.", zh: "\(name)已连续多次失败。")
        guard let until else {
            return language.sentences([failed, language.pick(
                es: "Hay una llamada de prueba en curso.", en: "A test call is in progress.",
                ko: "테스트 호출이 진행 중입니다.", zh: "正在进行一次测试调用。")])
        }
        guard until > now else {
            return language.sentences([failed, language.pick(
                es: "Ya se puede volver a probar.", en: "It can be tried again now.",
                ko: "이제 다시 시도할 수 있습니다.", zh: "现在可以重试。")])
        }
        let time = clockTimes.string(from: until)
        let article = time.hasPrefix("1:") ? "la" : "las"
        return language.sentences([failed, language.pick(
            es: "No se le envía nada hasta \(article) \(time).", en: "Nothing is sent to it until \(time).",
            ko: "\(time)까지 이 대상으로는 아무것도 전송하지 않습니다.", zh: "在\(time)之前不会向其发送任何内容。")])
    }

    /// The step guard's refusal. It has no override, so the text offers none.
    public static var guardRefusal: String {
        AppLanguage.current.pick(
            es: "Paso no permitido: juntaría contenido no fiable, datos privados y un envío fuera del iPhone. "
                + "No se puede autorizar; quita uno de los tres.",
            en: "Step not allowed: it would combine untrusted content, private data and sending outside the iPhone. "
                + "It cannot be allowed; remove one of the three.",
            ko: "허용되지 않는 단계: 신뢰할 수 없는 콘텐츠, 비공개 데이터, iPhone 외부로의 전송이 결합됩니다. 이 단계는 허용할 수 없습니다. 셋 중 하나를 제거하십시오.",
            zh: "不允许执行此步骤：它会将不可信内容、私密数据和向iPhone外部发送结合在一起。此步骤无法获得允许；请去掉三者之一。")
    }

    public static func offer(_ cause: TaskOfferReason) -> String {
        AppLanguage.current.pick(es: "Se ofrece el motor remoto: ", en: "The remote engine is offered: ",
                                 ko: "원격 실행 엔진 제안: ", zh: "建议使用远程引擎：")
            + causeText(cause)
    }

    private static func causeText(_ cause: TaskOfferReason) -> String {
        let language = AppLanguage.current
        return switch cause {
        case .noProgress(let steps):
            steps == 1
                ? language.pick(es: "el último paso no aportó nada nuevo.", en: "the last step added nothing new.",
                                ko: "마지막 단계에서 새로운 내용이 나오지 않았습니다.", zh: "上一步没有带来新内容。")
                : language.pick(es: "\(steps) pasos seguidos sin nada nuevo.",
                                en: "\(steps) steps in a row added nothing new.",
                                ko: "\(steps)단계 연속으로 새로운 내용이 나오지 않았습니다.", zh: "连续\(steps)步没有新内容。")
        case .reviewEvery(let steps):
            steps == 1
                ? language.pick(es: "revisión después de cada paso.", en: "review after every step.",
                                ko: "단계마다 검토합니다.", zh: "每一步之后都审阅。")
                : language.pick(es: "revisión cada \(steps) pasos.", en: "review every \(steps) steps.",
                                ko: "\(steps)단계마다 검토합니다.", zh: "每\(steps)步审阅一次。")
        case .repeatedState(let times):
            times == 1
                ? language.pick(es: "se repite un resultado.", en: "a result repeats.",
                                ko: "같은 결과가 반복됩니다.", zh: "出现了重复的结果。")
                : language.pick(es: "el mismo resultado ha salido \(times) veces.",
                                en: "the same result came up \(times) times.",
                                ko: "같은 결과가 \(times)번 나왔습니다.", zh: "同一结果已出现\(times)次。")
        case .suspiciousDone:
            language.pick(es: "un paso se dio por hecho, pero su texto dice que no se pudo.",
                          en: "a step was marked done, but its text says it could not be done.",
                          ko: "한 단계가 완료로 표시되었지만, 그 텍스트에는 완료할 수 없었다고 나와 있습니다.", zh: "有一个步骤被标记为完成，但其文本表明未能完成。")
        case .sizeOverflow:
            language.pick(es: "el paso no cabe en el modelo del iPhone.",
                          en: "the step does not fit in the iPhone's model.",
                          ko: "이 단계는 iPhone의 모델에서 처리하기에 너무 큽니다.", zh: "该步骤超出了iPhone上模型的容量。")
        case .lowConfidence:
            language.pick(es: "la respuesta del iPhone parece incompleta o poco segura.",
                          en: "the iPhone's answer looks incomplete or unsure.",
                          ko: "iPhone의 답변이 불완전하거나 확실하지 않아 보입니다.", zh: "iPhone的回答看起来不完整或不够确定。")
        }
    }

    // MARK: Export

    public static var exportTitle: String { AppLanguage.current.pick(es: "Exportar", en: "Export",
                                                                     ko: "내보내기", zh: "导出") }
    public static var exportNote: String {
        AppLanguage.current.pick(
            es: "El enmascarado es solo una ayuda: sustituye correos, claves y contraseñas con formatos conocidos "
                + "y direcciones IPv4. No quita nombres de usuario, rutas, nombres de equipo, direcciones IPv6 ni "
                + "claves o contraseñas en otros formatos. "
                + "Revisa los archivos antes de compartirlos.",
            en: "Masking is best effort: it replaces email addresses, keys and passwords in known formats and IPv4 "
                + "addresses. It does not remove usernames, paths, host names, IPv6 addresses, or keys or passwords in "
                + "other formats. Check the files before you share them.",
            ko: """
                가림 처리는 보조 수단일 뿐입니다. 이메일 주소, 알려진 형식의 키와 암호, IPv4 주소를 대치합니다. 사용자 이름, 경로, 호스트 이름, IPv6 주소, 다른 형식의 키나 암호는 \
                제거하지 않습니다. 파일을 공유하기 전에 확인하십시오.
                """,
            zh: "脱敏只能起到辅助作用：它会替换电子邮件地址、已知格式的密钥和密码以及IPv4地址，但不会移除用户名、路径、主机名、IPv6地址，也不会移除其他格式的密钥或密码。共享文件前请先检查。")
    }

    // MARK: Pieces

    static func tokens(_ count: Int) -> String {
        let figure = MoneyText.count(count)
        let latin = figure + (count == 1 ? " token" : " tokens")
        return AppLanguage.current.pick(es: latin, en: latin, ko: "\(figure)토큰", zh: "\(figure)个token")
    }

    /// One capped line without control or bidi characters. The separator goes too, so a name cannot add a field.
    static func shown(_ name: String) -> String {
        let clean = OfflineAttachmentText.cleaned(name.replacingOccurrences(of: "·", with: " "))
        return clean.isEmpty ? AppLanguage.current.pick(es: "sin nombre", en: "unnamed", ko: "이름 없음", zh: "未命名") : clean
    }

    /// A long host loses its start: its end names who owns it.
    private static func shownHost(_ host: String) -> String {
        let scalars = host.unicodeScalars
        guard scalars.count > OfflineAttachmentText.maxAltScalars else { return shown(host) }
        return "…" + shown(String(String.UnicodeScalarView(scalars.suffix(OfflineAttachmentText.maxAltScalars))))
    }

    /// Only the host is shown: a page chooses its own path and query.
    private static func host(of address: String) -> String? {
        guard let parts = URLComponents(string: address), parts.scheme != nil, let host = parts.host,
              !host.isEmpty else { return nil }
        return host
    }

    private static let clockTimesES: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "H:mm"
        return formatter
    }()

    private static let clockTimesEN: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    private static let clockTimesKO: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.ko.formattingLocale
        formatter.dateFormat = "a h:mm"
        return formatter
    }()

    private static let clockTimesZH: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.zhHans.formattingLocale
        formatter.dateFormat = "H:mm"
        return formatter
    }()

    private static var clockTimes: DateFormatter {
        AppLanguage.current.select(es: clockTimesES, en: clockTimesEN, ko: clockTimesKO, zh: clockTimesZH)
    }
}
