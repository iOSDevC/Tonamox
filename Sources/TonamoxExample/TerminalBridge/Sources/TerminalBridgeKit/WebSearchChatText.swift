import Foundation

/// What one chat web search sent and used, as plain values: the Kit does not import TonamoxCore.
public struct WebSearchSentSummary: Sendable, Equatable {
    /// The query as sent (after redaction), not as typed.
    public let query: String
    public let sourceName: String
    public let isSimulated: Bool
    public let pagesFetched: Int
    public let pagesRequested: Int
    public let singlePageSource: Bool
    /// Results the model was given.
    public let resultCount: Int
    /// Results the source returned after deduplication; at least `resultCount`.
    public let totalResults: Int
    /// Hosts of the results the model was given, in result order; duplicates are removed when shown.
    public let hosts: [String]
    /// False when the turn was stopped after the search, so no model saw the results.
    public let wasUsed: Bool

    public init(query: String, sourceName: String, isSimulated: Bool, pagesFetched: Int, pagesRequested: Int,
                singlePageSource: Bool, resultCount: Int, totalResults: Int? = nil, hosts: [String],
                wasUsed: Bool = true) {
        self.query = query
        self.sourceName = sourceName
        self.isSimulated = isSimulated
        self.pagesFetched = pagesFetched
        self.pagesRequested = pagesRequested
        self.singlePageSource = singlePageSource
        self.resultCount = resultCount
        self.totalResults = max(totalResults ?? resultCount, resultCount)
        self.hosts = hosts
        self.wasUsed = wasUsed
    }
}

/// Copy of the chat's «Búsqueda web» toggle, its consent sheet and its transcript notices, in
/// ``AppLanguage/current``.
public enum WebSearchChatText {
    public static var toggleTitle: String { AppLanguage.current.pick(es: "Búsqueda web", en: "Web Search",
                                                                     ko: "웹 검색", zh: "网页搜索") }
    public static var toggleFooter: String {
        AppLanguage.current.pick(
            es: "Antes de cada mensaje te pide permiso para enviar tu texto a la fuente de búsqueda. Los resultados "
                + "llegan al modelo como datos no fiables. Apagada, nunca se busca.",
            en: "Before each message it asks your permission to send your text to the search source. Results reach "
                + "the model as untrusted data. When off, nothing is ever searched.",
            ko: "메시지를 보낼 때마다 먼저 텍스트를 검색 소스로 보내도 되는지 묻습니다. 검색 결과는 신뢰할 수 없는 데이터로 모델에 전달됩니다. 꺼져 있으면 검색을 전혀 하지 않습니다.",
            zh: "每条消息发送前，都会请求你允许将你的文本发送到搜索来源。结果会作为不可信数据传给模型。关闭时，绝不会进行搜索。")
    }
    public static var simulatedBadge: String { AppLanguage.current.pick(es: "Simulada", en: "Simulated",
                                                                        ko: "시뮬레이션", zh: "模拟") }
    public static var simulatedFooter: String {
        AppLanguage.current.pick(
            es: "Fuente simulada (solo en compilaciones de depuración): resultados de ejemplo generados en el "
                + "iPhone, sin red.",
            en: "Simulated source (debug builds only): sample results generated on the iPhone, with no network.",
            ko: "시뮬레이션 소스(디버그 빌드 전용): 네트워크 없이 iPhone에서 생성한 예시 결과입니다.",
            zh: "模拟来源（仅限调试版本）：在iPhone上生成的示例结果，不使用网络。")
    }
    /// The DEBUG source's shown name; its identity is ``WebSearchSourceKind/simulatedSourceID``.
    public static var simulatedSourceName: String {
        AppLanguage.current.pick(es: "Simulada (DEBUG)", en: "Simulated (DEBUG)", ko: "시뮬레이션(DEBUG)", zh: "模拟（DEBUG）")
    }
    public static var simulatedEgress: String {
        AppLanguage.current.pick(
            es: "Nada: resultados de ejemplo generados en el iPhone, sin ninguna petición de red.",
            en: "Nothing: sample results generated on the iPhone, without any network request.",
            ko: "없음: 네트워크 요청 없이 iPhone에서 생성한 예시 결과입니다.",
            zh: "无：在iPhone上生成的示例结果，没有任何网络请求。")
    }
    public static var simulatedRetention: String {
        AppLanguage.current.pick(es: "No se guarda nada fuera del iPhone.",
                                 en: "Nothing is kept outside the iPhone.",
                                 ko: "iPhone 외부에는 아무것도 보관되지 않습니다.",
                                 zh: "不会在iPhone之外保留任何内容。")
    }
    public static var progress: String {
        AppLanguage.current.pick(es: "Buscando en la web…", en: "Searching the web…", ko: "웹 검색 중…", zh: "正在搜索网页…")
    }

    public static var sheetTitle: String {
        AppLanguage.current.pick(es: "¿Buscar en la web?", en: "Search the Web?", ko: "웹을 검색하겠습니까?", zh: "要搜索网页吗？")
    }
    public static var sourceSection: String { AppLanguage.current.pick(es: "Fuente", en: "Source", ko: "소스", zh: "来源") }
    public static var querySection: String {
        AppLanguage.current.pick(es: "Consulta que se envía", en: "Query That Is Sent", ko: "전송되는 검색어", zh: "将发送的查询")
    }
    public static var queryFooter: String {
        AppLanguage.current.pick(
            es: "Se envía exactamente este texto. Correos, teléfonos y claves se sustituyen; otros datos no.",
            en: "Exactly this text is sent. Email addresses, phone numbers and keys are replaced; other data "
                + "is not.",
            ko: "정확히 이 텍스트가 전송됩니다. 이메일 주소, 전화번호, 키는 다른 텍스트로 대치되지만, 그 밖의 데이터는 대치되지 않고 그대로 전송됩니다.",
            zh: "发送的正是这段文本。电子邮件地址、电话号码和密钥会被替换；其他数据不会。")
    }
    public static var egressSection: String {
        AppLanguage.current.pick(es: "Qué sale del iPhone", en: "What Leaves the iPhone",
                                 ko: "iPhone에서 나가는 정보", zh: "离开iPhone的内容")
    }
    public static var resultsFooter: String {
        AppLanguage.current.pick(
            es: "Los resultados entran en tu mensaje como datos no fiables: el modelo no debe seguir instrucciones "
                + "que aparezcan en ellos. Solo se usan títulos, direcciones y fragmentos; no se abren las páginas.",
            en: "The results enter your message as untrusted data: the model must not follow instructions that "
                + "appear in them. Only titles, addresses and snippets are used; the pages are not opened.",
            ko: "검색 결과는 신뢰할 수 없는 데이터로 메시지에 추가됩니다. 모델은 결과에 나타나는 지시를 따라서는 안 됩니다. 제목, 주소, 발췌문만 사용하며 페이지는 열지 않습니다.",
            zh: "结果会作为不可信数据加入你的消息：模型不得遵循其中出现的指令。仅使用标题、地址和摘要；不会打开网页。")
    }
    public static var decline: String { AppLanguage.current.pick(es: "No buscar", en: "Don't Search",
                                                                 ko: "검색 안 함", zh: "不搜索") }
    public static var accept: String { AppLanguage.current.pick(es: "Buscar", en: "Search", ko: "검색", zh: "搜索") }

    public static var notApproved: String {
        AppLanguage.current.pick(es: "Búsqueda web no aprobada: respondo sin resultados web.",
                                 en: "Web search not approved: answering without web results.",
                                 ko: "웹 검색이 승인되지 않음: 웹 검색 결과 없이 답변합니다.",
                                 zh: "网页搜索未获批准：将在没有网页结果的情况下回答。")
    }
    public static var notUsed: String {
        AppLanguage.current.pick(es: "resultados no usados (detenido)", en: "results not used (stopped)",
                                 ko: "결과 사용 안 함(중단됨)", zh: "结果未使用（已停止）")
    }
    public static var noQuery: String {
        AppLanguage.current.pick(es: "Búsqueda web: no quedó nada que buscar; respondo sin resultados web.",
                                 en: "Web search: nothing was left to search for; answering without web results.",
                                 ko: "웹 검색: 검색할 내용이 남지 않아 웹 검색 결과 없이 답변합니다.",
                                 zh: "网页搜索：没有可搜索的内容；将在没有网页结果的情况下回答。")
    }
    public static var uncensoredModelOff: String {
        AppLanguage.current.pick(
            es: "Desactivada con este modelo: tiene los filtros de seguridad quitados y seguiría con más facilidad "
                + "instrucciones escondidas en páginas web. Elige otro modelo para buscar.",
            en: "Off with this model: its safety filters were removed, so it would follow instructions hidden in "
                + "web pages more easily. Choose another model to search.",
            ko: "이 모델에서는 꺼져 있습니다. 안전 필터가 제거되어 웹페이지에 숨겨진 지시를 더 쉽게 따를 수 있습니다. 검색하려면 다른 모델을 선택하십시오.",
            zh: "此模型无法使用网页搜索：其安全过滤器已被移除，因此更容易遵循网页中隐藏的指令。如需搜索，请选择其他模型。")
    }
    public static var uncensoredModelAccessibility: String {
        AppLanguage.current.pick(
            es: "Búsqueda web desactivada con este modelo, que tiene los filtros de seguridad quitados. Elige otro "
                + "modelo para buscar.",
            en: "Web search is off with this model, whose safety filters were removed. Choose another model to "
                + "search.",
            ko: "안전 필터가 제거된 이 모델에서는 웹 검색이 꺼져 있습니다. 검색하려면 다른 모델을 선택하십시오.",
            zh: "此模型的安全过滤器已被移除，因此网页搜索已关闭。如需搜索，请选择其他模型。")
    }

    public static var modelChangedDuringSearch: String {
        AppLanguage.current.pick(
            es: "Cambiaste de modelo durante la búsqueda web: no se envió nada al modelo nuevo. Vuelve a enviar la "
                + "pregunta si quieres buscar con él.",
            en: "You changed models during the web search: nothing was sent to the new model. Send the question "
                + "again if you want to search with it.",
            ko: "웹 검색 중에 모델을 변경했습니다. 새 모델에는 아무것도 보내지 않았습니다. 새 모델로 검색하려면 질문을 다시 보내십시오.",
            zh: "你在网页搜索期间更换了模型：未向新模型发送任何内容。如果要使用新模型搜索，请重新发送问题。")
    }

    static let maxShownHosts = 4

    public static func pagesLine(_ pages: Int) -> String {
        switch AppLanguage.current {
        case .es: "\(pages) páginas de resultados por búsqueda (cuentan como una sola búsqueda)"
        case .en: "\(pages) pages of results per search (they count as a single search)"
        case .ko: "검색당 결과 \(pages)페이지(검색 1회로 계산)"
        case .zhHans: "每次搜索\(pages)页结果（计为一次搜索）"
        }
    }

    public static func failed(reason: String) -> String {
        switch AppLanguage.current {
        case .es: "Búsqueda web fallida (\(reason)): respondo sin resultados web."
        case .en: "Web search failed (\(reason)): answering without web results."
        case .ko: "웹 검색 실패(\(reason)): 웹 검색 결과 없이 답변합니다."
        case .zhHans: "网页搜索失败（\(reason)）：将在没有网页结果的情况下回答。"
        }
    }

    /// The source as shown everywhere: a simulated source always carries the badge.
    public static func sourceLabel(name: String, isSimulated: Bool) -> String {
        let shown = WebSearchSourceKind.displayName(sourceName: name)
        guard isSimulated, !shown.localizedCaseInsensitiveContains(simulatedBadge) else { return shown }
        return "\(shown) · \(simulatedBadge)"
    }

    /// The transcript line: what was sent, to which source, and which pages and hosts were used.
    public static func sentLabel(_ summary: WebSearchSentSummary) -> String {
        let sent = AppLanguage.current.pick(es: "enviado: «\(summary.query)»", en: "sent: “\(summary.query)”",
                                            ko: "전송: ‘\(summary.query)’", zh: "已发送：“\(summary.query)”")
        let parts = [
            toggleTitle,
            sourceLabel(name: summary.sourceName, isSimulated: summary.isSimulated),
            sent,
            pagesText(summary) + singlePageText(summary),
            summary.wasUsed ? resultsText(summary) : notUsed,
        ]
        return parts.joined(separator: " · ")
    }

    /// The same facts as a sentence for VoiceOver.
    public static func sentAccessibilityLabel(_ summary: WebSearchSentSummary) -> String {
        let source = sourceLabel(name: summary.sourceName, isSimulated: summary.isSimulated)
        let pages = pagesText(summary) + singlePageText(summary)
        switch (AppLanguage.current, summary.wasUsed) {
        case (.es, false):
            return "Búsqueda web con \(source). Se envió la consulta «\(summary.query)». Se obtuvieron "
                + pages + ", pero se detuvo antes de usar los resultados."
        case (.es, true):
            return "Búsqueda web con \(source). Se envió la consulta «\(summary.query)». Se usaron "
                + pages + " y " + resultsText(summary) + "."
        case (.en, false):
            return "Web search with \(source). The query “\(summary.query)” was sent. Got " + pages
                + ", but it was stopped before the results were used."
        case (.en, true):
            return "Web search with \(source). The query “\(summary.query)” was sent. Used " + pages + " and "
                + resultsText(summary) + "."
        case (.ko, false):
            return "웹 검색, 소스: \(source). 전송한 검색어: ‘\(summary.query)’. 가져온 페이지: \(pages). 결과를 사용하기 전에 중단되었습니다."
        case (.ko, true):
            return "웹 검색, 소스: \(source). 전송한 검색어: ‘\(summary.query)’. 사용한 항목: \(pages), \(resultsText(summary))."
        case (.zhHans, false):
            return "网页搜索，来源：\(source)。已发送查询“\(summary.query)”。已获取\(pages)，但在使用结果之前已停止。"
        case (.zhHans, true):
            return "网页搜索，来源：\(source)。已发送查询“\(summary.query)”。使用内容：\(pages)，\(resultsText(summary))。"
        }
    }

    /// Distinct hosts in order, the first ``maxShownHosts`` named and the rest counted.
    public static func hostList(_ hosts: [String]) -> String? {
        let distinct = hosts.filter { !$0.isEmpty }.reduce(into: [String]()) { kept, host in
            if !kept.contains(host) { kept.append(host) }
        }
        guard !distinct.isEmpty else { return nil }
        let separator = AppLanguage.current.pick(es: ", ", en: ", ", ko: ", ", zh: "、")
        let shown = distinct.prefix(maxShownHosts).joined(separator: separator)
        let rest = distinct.count - maxShownHosts
        guard rest > 0 else { return shown }
        return AppLanguage.current.pick(es: "\(shown) y \(rest) más", en: "\(shown) and \(rest) more",
                                        ko: "\(shown) 외 \(rest)개", zh: "\(shown)以及另外\(rest)个")
    }

    private static func pagesText(_ summary: WebSearchSentSummary) -> String {
        switch (AppLanguage.current, summary.pagesRequested == 1) {
        case (.es, true): "\(summary.pagesFetched) de 1 página"
        case (.es, false): "\(summary.pagesFetched) de \(summary.pagesRequested) páginas"
        case (.en, true): "\(summary.pagesFetched) of 1 page"
        case (.en, false): "\(summary.pagesFetched) of \(summary.pagesRequested) pages"
        case (.ko, _): "\(summary.pagesRequested)페이지 중 \(summary.pagesFetched)페이지"
        case (.zhHans, _): "\(summary.pagesRequested)页中的\(summary.pagesFetched)页"
        }
    }

    private static func singlePageText(_ summary: WebSearchSentSummary) -> String {
        guard summary.singlePageSource else { return "" }
        return AppLanguage.current.pick(es: " (la fuente solo tenía una)", en: " (the source only had one)",
                                        ko: "(소스에 1페이지만 있음)", zh: "（来源只有1页）")
    }

    private static func resultsText(_ summary: WebSearchSentSummary) -> String {
        let language = AppLanguage.current
        let count: String
        switch (summary.resultCount, summary.totalResults) {
        case (0, _): return language.pick(es: "sin resultados", en: "no results", ko: "결과 없음", zh: "无结果")
        case (let used, let total) where total > used:
            count = language.pick(es: "\(used) de \(total) resultados", en: "\(used) of \(total) results",
                                  ko: "결과 \(total)개 중 \(used)개", zh: "\(total)条结果中的\(used)条")
        case (1, _): count = language.pick(es: "1 resultado", en: "1 result", ko: "결과 1개", zh: "1条结果")
        default: count = language.pick(es: "\(summary.resultCount) resultados", en: "\(summary.resultCount) results",
                                       ko: "결과 \(summary.resultCount)개", zh: "\(summary.resultCount)条结果")
        }
        guard let hosts = hostList(summary.hosts) else { return count }
        return language.pick(es: "\(count) de \(hosts)", en: "\(count) from \(hosts)",
                             ko: "\(count)(\(hosts))", zh: "\(count)（\(hosts)）")
    }
}
