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
    public static var toggleTitle: String { AppLanguage.current.pick(es: "Búsqueda web", en: "Web Search") }
    public static var toggleFooter: String {
        AppLanguage.current.pick(
            es: "Antes de cada mensaje te pide permiso para enviar tu texto a la fuente de búsqueda. Los resultados "
                + "llegan al modelo como datos no fiables. Apagada, nunca se busca.",
            en: "Before each message it asks your permission to send your text to the search source. Results reach "
                + "the model as untrusted data. When off, nothing is ever searched.")
    }
    public static var simulatedBadge: String { AppLanguage.current.pick(es: "Simulada", en: "Simulated") }
    public static var simulatedFooter: String {
        AppLanguage.current.pick(
            es: "Fuente simulada (solo en compilaciones de depuración): resultados de ejemplo generados en el "
                + "iPhone, sin red.",
            en: "Simulated source (debug builds only): sample results generated on the iPhone, with no network.")
    }
    /// The DEBUG source's shown name; its identity is ``WebSearchSourceKind/simulatedSourceID``.
    public static var simulatedSourceName: String {
        AppLanguage.current.pick(es: "Simulada (DEBUG)", en: "Simulated (DEBUG)")
    }
    public static var simulatedEgress: String {
        AppLanguage.current.pick(
            es: "Nada: resultados de ejemplo generados en el iPhone, sin ninguna petición de red.",
            en: "Nothing: sample results generated on the iPhone, without any network request.")
    }
    public static var simulatedRetention: String {
        AppLanguage.current.pick(es: "No se guarda nada fuera del iPhone.",
                                 en: "Nothing is kept outside the iPhone.")
    }
    public static var progress: String {
        AppLanguage.current.pick(es: "Buscando en la web…", en: "Searching the web…")
    }

    public static var sheetTitle: String {
        AppLanguage.current.pick(es: "¿Buscar en la web?", en: "Search the Web?")
    }
    public static var sourceSection: String { AppLanguage.current.pick(es: "Fuente", en: "Source") }
    public static var querySection: String {
        AppLanguage.current.pick(es: "Consulta que se envía", en: "Query That Is Sent")
    }
    public static var queryFooter: String {
        AppLanguage.current.pick(
            es: "Se envía exactamente este texto. Correos, teléfonos y claves se sustituyen; otros datos no.",
            en: "Exactly this text is sent. Email addresses, phone numbers and keys are replaced; other data "
                + "is not.")
    }
    public static var egressSection: String {
        AppLanguage.current.pick(es: "Qué sale del iPhone", en: "What Leaves the iPhone")
    }
    public static var resultsFooter: String {
        AppLanguage.current.pick(
            es: "Los resultados entran en tu mensaje como datos no fiables: el modelo no debe seguir instrucciones "
                + "que aparezcan en ellos. Solo se usan títulos, direcciones y fragmentos; no se abren las páginas.",
            en: "The results enter your message as untrusted data: the model must not follow instructions that "
                + "appear in them. Only titles, addresses and snippets are used; the pages are not opened.")
    }
    public static var decline: String { AppLanguage.current.pick(es: "No buscar", en: "Don't Search") }
    public static var accept: String { AppLanguage.current.pick(es: "Buscar", en: "Search") }

    public static var notApproved: String {
        AppLanguage.current.pick(es: "Búsqueda web no aprobada: respondo sin resultados web.",
                                 en: "Web search not approved: answering without web results.")
    }
    public static var notUsed: String {
        AppLanguage.current.pick(es: "resultados no usados (detenido)", en: "results not used (stopped)")
    }
    public static var noQuery: String {
        AppLanguage.current.pick(es: "Búsqueda web: no quedó nada que buscar; respondo sin resultados web.",
                                 en: "Web search: nothing was left to search for; answering without web results.")
    }
    public static var uncensoredModelOff: String {
        AppLanguage.current.pick(
            es: "Desactivada con este modelo: tiene los filtros de seguridad quitados y seguiría con más facilidad "
                + "instrucciones escondidas en páginas web. Elige otro modelo para buscar.",
            en: "Off with this model: its safety filters were removed, so it would follow instructions hidden in "
                + "web pages more easily. Choose another model to search.")
    }
    public static var uncensoredModelAccessibility: String {
        AppLanguage.current.pick(
            es: "Búsqueda web desactivada con este modelo, que tiene los filtros de seguridad quitados. Elige otro "
                + "modelo para buscar.",
            en: "Web search is off with this model, whose safety filters were removed. Choose another model to "
                + "search.")
    }

    public static var modelChangedDuringSearch: String {
        AppLanguage.current.pick(
            es: "Cambiaste de modelo durante la búsqueda web: no se envió nada al modelo nuevo. Vuelve a enviar la "
                + "pregunta si quieres buscar con él.",
            en: "You changed models during the web search: nothing was sent to the new model. Send the question "
                + "again if you want to search with it.")
    }

    static let maxShownHosts = 4

    public static func pagesLine(_ pages: Int) -> String {
        switch AppLanguage.current {
        case .es: "\(pages) páginas de resultados por búsqueda (cuentan como una sola búsqueda)"
        case .en: "\(pages) pages of results per search (they count as a single search)"
        }
    }

    public static func failed(reason: String) -> String {
        switch AppLanguage.current {
        case .es: "Búsqueda web fallida (\(reason)): respondo sin resultados web."
        case .en: "Web search failed (\(reason)): answering without web results."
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
        let sent = AppLanguage.current.pick(es: "enviado: «\(summary.query)»", en: "sent: “\(summary.query)”")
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
        }
    }

    /// Distinct hosts in order, the first ``maxShownHosts`` named and the rest counted.
    public static func hostList(_ hosts: [String]) -> String? {
        let distinct = hosts.filter { !$0.isEmpty }.reduce(into: [String]()) { kept, host in
            if !kept.contains(host) { kept.append(host) }
        }
        guard !distinct.isEmpty else { return nil }
        let shown = distinct.prefix(maxShownHosts).joined(separator: ", ")
        let rest = distinct.count - maxShownHosts
        guard rest > 0 else { return shown }
        return AppLanguage.current.pick(es: "\(shown) y \(rest) más", en: "\(shown) and \(rest) more")
    }

    private static func pagesText(_ summary: WebSearchSentSummary) -> String {
        switch (AppLanguage.current, summary.pagesRequested == 1) {
        case (.es, true): "\(summary.pagesFetched) de 1 página"
        case (.es, false): "\(summary.pagesFetched) de \(summary.pagesRequested) páginas"
        case (.en, true): "\(summary.pagesFetched) of 1 page"
        case (.en, false): "\(summary.pagesFetched) of \(summary.pagesRequested) pages"
        }
    }

    private static func singlePageText(_ summary: WebSearchSentSummary) -> String {
        guard summary.singlePageSource else { return "" }
        return AppLanguage.current.pick(es: " (la fuente solo tenía una)", en: " (the source only had one)")
    }

    private static func resultsText(_ summary: WebSearchSentSummary) -> String {
        let language = AppLanguage.current
        let count: String
        switch (summary.resultCount, summary.totalResults) {
        case (0, _): return language.pick(es: "sin resultados", en: "no results")
        case (let used, let total) where total > used:
            count = language.pick(es: "\(used) de \(total) resultados", en: "\(used) of \(total) results")
        case (1, _): count = language.pick(es: "1 resultado", en: "1 result")
        default: count = language.pick(es: "\(summary.resultCount) resultados", en: "\(summary.resultCount) results")
        }
        guard let hosts = hostList(summary.hosts) else { return count }
        return language.pick(es: "\(count) de \(hosts)", en: "\(count) from \(hosts)")
    }
}
