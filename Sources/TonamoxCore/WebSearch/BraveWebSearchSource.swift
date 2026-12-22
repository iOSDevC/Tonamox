import Foundation

/// Why a Brave Search request failed. The description is Spanish user copy and never contains the key or the query.
public enum BraveWebSearchError: Error, Sendable, Equatable, CustomStringConvertible {
    case missingKey
    case emptyQuery
    case queryTooLong
    case invalidCursor
    /// 401, 403, or 422 `SUBSCRIPTION_TOKEN_INVALID`.
    case invalidKey
    /// 404 `SUBSCRIPTION_NOT_FOUND`.
    case noSubscription
    /// 402, or `CREDIT_EXHAUSTED` with any status.
    case billing
    /// 429 `RATE_LIMITED`, or a 429 without a billing or quota code.
    case rateLimited
    /// `QUOTA_LIMITED` or `USAGE_LIMIT_EXCEEDED` with any status: no retry helps until the quota resets.
    case quotaExhausted
    case redirected(Int)
    case server(Int)
    case http(Int)
    case malformedResponse
    /// `URLError` code only: its message can echo the URL, which holds the query.
    case network(code: Int)

    public var description: String {
        switch self {
        case .missingKey: "Falta la clave de Brave Search API."
        case .emptyQuery: "La búsqueda está vacía."
        case .queryTooLong: "La búsqueda es demasiado larga para Brave (máximo 600 caracteres y 75 palabras)."
        case .invalidCursor: "Página de resultados no válida."
        case .invalidKey: "Brave rechazó la clave API. Revísala en Proveedores › Búsqueda web."
        case .noSubscription: "La clave no tiene una suscripción activa de Brave Search API."
        case .billing: "La cuenta de Brave Search API no tiene crédito disponible."
        case .rateLimited: "Brave limitó la velocidad de las búsquedas. Prueba de nuevo en unos segundos."
        case .quotaExhausted: "Se agotó la cuota o el límite de uso de Brave Search API; reintentar no ayuda hasta que se renueve."
        case .redirected(let status): "Brave respondió con una redirección (HTTP \(status)); no se siguió."
        case .server(let status): "Error del servidor de Brave (HTTP \(status))."
        case .http(let status): "Brave respondió con un error (HTTP \(status))."
        case .malformedResponse: "La respuesta de Brave no se pudo leer."
        case .network(let code): "No se pudo contactar con Brave (error de red \(code))."
        }
    }
}

/// A ``WebSearchSource`` backed by the Brave Search API (`GET /res/v1/web/search`). The key is read from `apiKey`
/// for every request and only ever goes into the `X-Subscription-Token` header; redirects are refused so it never
/// reaches another host. Brave's terms allow only transient storage, so the default session has no `URLCache` and no
/// cookie storage, and an injected session's cache entry is evicted after each response.
/// The cursor token is Brave's `offset`, a zero-based page index (0-9) in pages of `resultsPerPage`.
public struct BraveWebSearchSource: WebSearchSource {
    public static let defaultEndpoint: URL = {
        guard let url = URL(string: "https://api.search.brave.com/res/v1/web/search") else {
            preconditionFailure("Invalid Brave endpoint")
        }
        return url
    }()
    public static let maxPageIndex = 9
    public static let maxQueryCharacters = 600
    public static let maxQueryWords = 75
    public static let resultsPerPageRange = 1...20

    /// Nothing written to disk or kept between requests: no response cache, no cookies.
    public static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    public static let sourceInfo = WebSearchSourceInfo(
        name: "Brave Search",
        egress: "La consulta (sin los datos personales que se detecten) y tu clave de Brave Search API se envían a "
            + "api.search.brave.com, junto con tu dirección IP. Cada búsqueda pide al menos dos páginas de "
            + "resultados: dos peticiones.",
        retentionNote: "Tonamox no guarda los resultados fuera de la respuesta. Brave trata las consultas según su "
            + "aviso de privacidad y no publica cuánto tiempo las conserva en este plan; la retención cero solo "
            + "figura en el plan Enterprise.")

    public let info: WebSearchSourceInfo
    private let apiKey: @Sendable () async -> String?
    let session: URLSession
    let resultsPerPage: Int
    let timeout: TimeInterval
    let endpoint: URL

    /// - Parameters:
    ///   - apiKey: called once per request; nil or blank fails with ``BraveWebSearchError/missingKey`` before
    ///     anything is sent.
    ///   - session: injected sessions keep their own cache and cookie settings; responses are still evicted from
    ///     their `URLCache`.
    ///   - resultsPerPage: Brave's `count`, clamped to 1...20.
    ///   - endpoint: for tests; defaults to ``defaultEndpoint``.
    public init(apiKey: @escaping @Sendable () async -> String?, session: URLSession = BraveWebSearchSource.defaultSession,
                resultsPerPage: Int = 10, timeout: TimeInterval = 15,
                endpoint: URL = BraveWebSearchSource.defaultEndpoint) {
        self.info = Self.sourceInfo
        self.apiKey = apiKey
        self.session = session
        self.resultsPerPage = min(max(resultsPerPage, Self.resultsPerPageRange.lowerBound),
                                  Self.resultsPerPageRange.upperBound)
        self.timeout = timeout
        self.endpoint = endpoint
    }

    public func page(query: String, cursor: WebSearchCursor?) async throws -> WebSearchPage {
        let pageIndex = try Self.pageIndex(cursor)
        let text = try Self.validated(query)
        guard let key = await apiKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw BraveWebSearchError.missingKey
        }
        try Task.checkCancellation()
        let request = Self.request(endpoint: endpoint, query: text, key: key, count: resultsPerPage,
                                   pageIndex: pageIndex, timeout: timeout)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: NoRedirectDelegate.shared)
        } catch {
            throw Self.transportError(error)
        }
        // For injected sessions: the cache policy only skips reading, URLSession still stores the response.
        session.configuration.urlCache?.removeCachedResponse(for: request)
        guard let http = response as? HTTPURLResponse else { throw BraveWebSearchError.malformedResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(status: http.statusCode, body: data)
        }
        return try Self.parse(data: data, pageIndex: pageIndex)
    }

    // MARK: Request

    static func pageIndex(_ cursor: WebSearchCursor?) throws -> Int {
        guard let cursor else { return 0 }
        guard let index = Int(cursor.token), (0...maxPageIndex).contains(index) else {
            throw BraveWebSearchError.invalidCursor
        }
        return index
    }

    static func validated(_ query: String) throws -> String {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw BraveWebSearchError.emptyQuery }
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        // Unicode scalars, not graphemes: Brave does not define its unit, and scalars are the stricter count.
        guard text.unicodeScalars.count <= maxQueryCharacters, words <= maxQueryWords else {
            throw BraveWebSearchError.queryTooLong
        }
        return text
    }

    /// Unreserved characters only, so `&`, `=`, `+`, `#` and `?` in the query cannot change its meaning.
    private static let queryValueAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func request(endpoint: URL, query: String, key: String, count: Int, pageIndex: Int,
                        timeout: TimeInterval) -> URLRequest {
        let pairs = [("q", query), ("count", String(count)), ("offset", String(pageIndex)),
                     ("text_decorations", "false")]
        let encoded = pairs.map { name, value in
            name + "=" + (value.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? "")
        }
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = encoded.joined(separator: "&")
        var request = URLRequest(url: components?.url ?? endpoint, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "X-Subscription-Token")
        return request
    }

    static func transportError(_ error: any Error) -> any Error {
        if error is CancellationError || Task.isCancelled { return CancellationError() }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return CancellationError() }
            return BraveWebSearchError.network(code: urlError.errorCode)
        }
        return BraveWebSearchError.network(code: -1)
    }

    // MARK: Response

    private struct SearchResponse: Decodable {
        let query: QueryInfo?
        let web: WebBlock?
    }

    private struct QueryInfo: Decodable {
        let moreResultsAvailable: Bool?

        enum CodingKeys: String, CodingKey {
            case moreResultsAvailable = "more_results_available"
        }
    }

    private struct WebBlock: Decodable {
        let results: [Item]?
    }

    private struct Item: Decodable {
        let title: String?
        let url: String?
        let description: String?
    }

    private struct ErrorResponse: Decodable {
        struct Detail: Decodable {
            let code: String?
        }

        let error: Detail?
    }

    static func parse(data: Data, pageIndex: Int) throws -> WebSearchPage {
        let decoded: SearchResponse
        do {
            decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        } catch {
            throw BraveWebSearchError.malformedResponse
        }
        let results = (decoded.web?.results ?? []).compactMap(result(from:))
        let hasMore = decoded.query?.moreResultsAvailable == true && pageIndex < maxPageIndex
        return WebSearchPage(results: results, next: hasMore ? WebSearchCursor(token: String(pageIndex + 1)) : nil)
    }

    private static func result(from item: Item) -> WebSearchResult? {
        guard let text = item.url, let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        let title = plainText(item.title ?? "")
        return WebSearchResult(title: title.isEmpty ? host : title, url: url,
                               snippet: plainText(item.description ?? ""))
    }

    static func error(status: Int, body: Data) -> BraveWebSearchError {
        let code = (try? JSONDecoder().decode(ErrorResponse.self, from: body))?.error?.code
        // Billing and quota codes win over the status: Brave does not say which status carries each of them.
        switch code {
        case "CREDIT_EXHAUSTED": return .billing
        case "QUOTA_LIMITED", "USAGE_LIMIT_EXCEEDED": return .quotaExhausted
        default: break
        }
        switch status {
        case 401, 403: return .invalidKey
        case 422: return code == "SUBSCRIPTION_TOKEN_INVALID" ? .invalidKey : .http(status)
        case 404: return code == "SUBSCRIPTION_NOT_FOUND" ? .noSubscription : .http(status)
        case 402: return .billing
        case 429: return .rateLimited
        case 300..<400: return .redirected(status)
        case 500..<600: return .server(status)
        default: return .http(status)
        }
    }

    // MARK: Plain text

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
    ]

    /// Tags removed (line-breaking ones become a space), entities decoded once, whitespace collapsed.
    static func plainText(_ html: String) -> String {
        let spaced = html.replacing(#/<\s*(br|/?p|/?div|/?li)\b[^<>]*>/#.ignoresCase(), with: " ")
        let untagged = spaced.replacing(#/<\/?[A-Za-z!][^<>]*>/#, with: "")
        let decoded = untagged.replacing(#/&(#[0-9]{1,7}|#[xX][0-9A-Fa-f]{1,6}|[A-Za-z]{2,8});/#) { match in
            entity(String(match.output.1)) ?? String(match.output.0)
        }
        return decoded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func entity(_ name: String) -> String? {
        if name.hasPrefix("#x") || name.hasPrefix("#X") {
            return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
        }
        if name.hasPrefix("#") {
            return UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
        }
        return namedEntities[name.lowercased()]
    }
}
