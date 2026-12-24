import Foundation

/// One entry of what a task's remote call would send, as plain values from the SDK's manifest.
public struct TaskConsentItem: Hashable, Sendable {
    public enum Inclusion: Hashable, Sendable {
        case whole
        case shortened
        /// Left out because no useful part of it fitted.
        case omitted
    }

    public let producer: TaskEntryOrigin
    public let isUntrusted: Bool
    public let isPrivate: Bool
    /// Sent between delimiters that mark it as data.
    public let isFramed: Bool
    public let originalTokens: Int
    public let sentTokens: Int
    public let redactedCount: Int
    public let disposition: Inclusion

    public init(producer: TaskEntryOrigin, isUntrusted: Bool, isPrivate: Bool, isFramed: Bool, originalTokens: Int,
                sentTokens: Int, redactedCount: Int, disposition: Inclusion) {
        self.producer = producer
        self.isUntrusted = isUntrusted
        self.isPrivate = isPrivate
        self.isFramed = isFramed
        self.originalTokens = originalTokens
        self.sentTokens = sentTokens
        self.redactedCount = redactedCount
        self.disposition = disposition
    }
}

/// Everything one remote call of a task would send.
public struct TaskConsentSummary: Hashable, Sendable {
    public let destination: String
    public let modelID: String
    public let isLocalNetwork: Bool
    public let redactionEnabled: Bool
    public let questionTokens: Int
    public let questionRedactedCount: Int
    /// Nil when no system prompt is sent.
    public let systemPromptTokens: Int?
    public let items: [TaskConsentItem]
    /// Estimated input of the whole request.
    public let totalTokens: Int

    public init(destination: String, modelID: String, isLocalNetwork: Bool, redactionEnabled: Bool,
                questionTokens: Int, questionRedactedCount: Int, systemPromptTokens: Int?, items: [TaskConsentItem],
                totalTokens: Int) {
        self.destination = destination
        self.modelID = modelID
        self.isLocalNetwork = isLocalNetwork
        self.redactionEnabled = redactionEnabled
        self.questionTokens = questionTokens
        self.questionRedactedCount = questionRedactedCount
        self.systemPromptTokens = systemPromptTokens
        self.items = items
        self.totalTokens = totalTokens
    }
}

/// The lines of a task's consent sheet: what leaves the device, entry by entry, in ``AppLanguage/current``.
public enum TaskConsentText {
    /// Destination, the question, the system prompt, each entry, what they include, the total and the redaction note.
    public static func lines(_ summary: TaskConsentSummary) -> [String] {
        let system = summary.systemPromptTokens.map(systemPromptLine)
        let entries = summary.items.map { line($0, redactionEnabled: summary.redactionEnabled) }
        return [destinationLine(summary), questionLine(summary)] + [system].compactMap { $0 } + entries
            + inclusionLines(summary.items) + [totalLine(summary.totalTokens), redactionNote(summary)]
    }

    /// «Salida de terminal pegada · no fiable · ≈ 300 tokens · entre delimitadores · 2 datos sustituidos».
    public static func line(_ item: TaskConsentItem, redactionEnabled: Bool) -> String {
        let language = AppLanguage.current
        let name = TaskModeText.originChip(item.producer, isUntrusted: item.isUntrusted, isPrivate: item.isPrivate)
        guard item.disposition != .omitted else {
            return [name, language.pick(es: "no se envía: no cabía", en: "not sent: it did not fit",
                                        ko: "보내지 않음: 길이 초과", zh: "不发送：超出长度限制")]
                .joined(separator: TaskModeText.separator)
        }
        var parts = [name, sizeText(item)]
        if item.isFramed { parts.append(language.pick(es: "entre delimitadores", en: "between delimiters",
                                                      ko: "구분자 사이에 넣음", zh: "置于分隔符之间")) }
        parts.append(redactionText(item.redactedCount, isEnabled: redactionEnabled))
        return parts.joined(separator: TaskModeText.separator)
    }

    /// Computed from the entries that are sent, never from the omitted ones.
    static func inclusionLines(_ items: [TaskConsentItem]) -> [String] {
        let language = AppLanguage.current
        let sent = items.filter { $0.disposition != .omitted }
        var lines: [String] = []
        if sent.contains(where: \.producer.isWeb) {
            lines.append(language.pick(es: "Incluye resultados web.", en: "Includes web results.",
                                       ko: "웹 검색 결과가 포함됩니다.", zh: "包含网页搜索结果。"))
        }
        if sent.contains(where: \.producer.isPastedOutput) {
            lines.append(language.pick(es: "Incluye salida de terminal pegada.",
                                       en: "Includes pasted terminal output.",
                                       ko: "붙여넣은 터미널 출력이 포함됩니다.", zh: "包含粘贴的终端输出。"))
        }
        if sent.contains(where: { $0.isUntrusted && !$0.producer.isWeb && !$0.producer.isPastedOutput }) {
            lines.append(language.pick(es: "Incluye texto obtenido a partir de contenido no fiable.",
                                       en: "Includes text derived from untrusted content.",
                                       ko: "신뢰할 수 없는 콘텐츠에서 얻은 텍스트가 포함됩니다.", zh: "包含源自不可信内容的文本。"))
        }
        if sent.contains(where: \.isPrivate) {
            lines.append(language.pick(es: "Incluye datos privados o texto obtenido de ellos.",
                                       en: "Includes private data or text derived from it.",
                                       ko: "비공개 데이터 또는 비공개 데이터에서 얻은 텍스트가 포함됩니다.", zh: "包含私密数据或源自私密数据的文本。"))
        }
        return lines
    }

    private static func destinationLine(_ summary: TaskConsentSummary) -> String {
        let name = TaskModeText.shown(summary.destination)
        let model = TaskModeText.shown(summary.modelID)
        return summary.isLocalNetwork
            ? AppLanguage.current.pick(
                es: "Va a \(name) (\(model)), un servidor de tu red local; no se comprobó que sea tuyo.",
                en: "Goes to \(name) (\(model)), a server on your local network; it was not checked to be yours.",
                ko: "전송 대상: \(name)(\(model)). 로컬 네트워크에 있는 서버이며, 사용자의 서버인지는 확인하지 않았습니다.",
                zh: "将发送到\(name)（\(model)），这是你本地网络上的服务器；未核实它是否属于你。")
            : AppLanguage.current.pick(
                es: "Sale de tu red hacia \(name) (\(model)), un servidor de internet.",
                en: "Leaves your network for \(name) (\(model)), an internet server.",
                ko: "로컬 네트워크를 벗어나 인터넷 서버로 전송됩니다. 전송 대상: \(name)(\(model)).",
                zh: "将离开你的网络，发送到\(name)（\(model)），这是一台互联网服务器。")
    }

    private static func questionLine(_ summary: TaskConsentSummary) -> String {
        [AppLanguage.current.pick(es: "Tu petición", en: "Your request",
                                  ko: "사용자의 요청", zh: "你的请求"), estimate(summary.questionTokens),
         redactionText(summary.questionRedactedCount, isEnabled: summary.redactionEnabled)]
            .joined(separator: TaskModeText.separator)
    }

    /// The SDK never redacts the system prompt, whatever the policy says.
    private static func systemPromptLine(_ tokens: Int) -> String {
        [AppLanguage.current.pick(es: "Instrucciones del sistema", en: "System prompt",
                                  ko: "시스템 프롬프트", zh: "系统提示词"), estimate(tokens),
         redactionText(0, isEnabled: false)].joined(separator: TaskModeText.separator)
    }

    private static func totalLine(_ tokens: Int) -> String {
        let total = estimate(tokens)
        return AppLanguage.current.pick(es: "En total: \(total).", en: "In total: \(total).",
                                        ko: "합계: \(total).", zh: "总计：\(total)。")
    }

    private static func redactionNote(_ summary: TaskConsentSummary) -> String {
        summary.redactionEnabled
            ? AppLanguage.current.pick(
                es: "La redacción automática es solo una ayuda: pueden quedar rutas, nombres de usuario o secretos.",
                en: "Automatic redaction is best effort: paths, usernames or secrets may remain.",
                ko: "자동 가림 처리는 보조 수단일 뿐입니다. 경로, 사용자 이름 또는 비밀 정보가 남아 있을 수 있습니다.", zh: "自动脱敏只能起到辅助作用：文本中可能仍有路径、用户名或机密信息。")
            : AppLanguage.current.pick(
                es: "La redacción automática está desactivada: el texto sale tal cual.",
                en: "Automatic redaction is off: the text leaves as it is.",
                ko: "자동 가림 처리가 꺼져 있습니다. 텍스트가 있는 그대로 전송됩니다.", zh: "自动脱敏已关闭：文本将原样发送。")
    }

    private static func sizeText(_ item: TaskConsentItem) -> String {
        guard item.disposition == .shortened else { return estimate(item.sentTokens) }
        let original = MoneyText.count(item.originalTokens)
        return estimate(item.sentTokens)
            + AppLanguage.current.pick(es: ", recortada (original: ≈ \(original))",
                                       en: ", shortened (original: ≈ \(original))",
                                       ko: ", 줄임(원본: ≈ \(original))", zh: "，已缩短（原文：≈ \(original)）")
    }

    private static func redactionText(_ count: Int, isEnabled: Bool) -> String {
        let language = AppLanguage.current
        guard isEnabled else { return language.pick(es: "sin redactar", en: "not redacted",
                                                    ko: "가림 처리 안 함", zh: "未脱敏") }
        return switch count {
        case 0: language.pick(es: "nada sustituido", en: "nothing replaced", ko: "대치된 항목 없음", zh: "未替换任何内容")
        case 1: language.pick(es: "1 dato sustituido", en: "1 item replaced", ko: "항목 1개 대치됨", zh: "已替换1项")
        default: language.pick(es: "\(count) datos sustituidos", en: "\(count) items replaced",
                               ko: "항목 \(count)개 대치됨", zh: "已替换\(count)项")
        }
    }

    private static func estimate(_ count: Int) -> String { "≈ " + TaskModeText.tokens(count) }
}
