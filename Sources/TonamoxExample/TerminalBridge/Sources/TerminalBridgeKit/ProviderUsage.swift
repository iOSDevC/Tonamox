import Foundation

// Pure parts of the provider usage display: reading the allow-listed response headers of Venice and Anthropic, the
// balance a turn leaves, the Spanish usage line under a remote reply and the provider card summary. The app passes
// headers as lower-cased name → value, already filtered by TonamoxCore's allow-list; nothing here touches the network.

/// One rate limit the provider reported.
public struct ProviderRateLimit: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case requests
        case tokens
        case inputTokens
        case outputTokens
    }

    public let metric: Kind
    public let limit: Int?
    public let remaining: Int
    /// Venice: when the window resets. Anthropic: when the bucket is full again.
    public let resetsAt: Date?

    public init(metric: Kind, limit: Int?, remaining: Int, resetsAt: Date?) {
        self.metric = metric
        self.limit = limit
        self.remaining = remaining
        self.resetsAt = resetsAt
    }

    /// Remaining at or below 20 % of the limit.
    public var isLow: Bool {
        guard let limit, limit > 0 else { return false }
        return remaining * 5 <= limit
    }

    /// The most constrained of `limits`: the lowest remaining share; one without a limit only when none has one.
    public static func tightest(_ limits: [ProviderRateLimit]) -> ProviderRateLimit? {
        let bounded = limits.filter { ($0.limit ?? 0) > 0 }
        guard !bounded.isEmpty else { return limits.min { $0.remaining < $1.remaining } }
        return bounded.min { lhs, rhs in
            Double(lhs.remaining) / Double(lhs.limit ?? 1) < Double(rhs.remaining) / Double(rhs.limit ?? 1)
        }
    }
}

/// A balance in the provider's two currencies; either may be unknown.
public struct ProviderBalance: Codable, Hashable, Sendable {
    public let usd: Decimal?
    public let diem: Decimal?

    public init(usd: Decimal?, diem: Decimal?) {
        self.usd = usd
        self.diem = diem
    }

    public var isEmpty: Bool { usd == nil && diem == nil }

    /// Per currency: before minus that currency's cost; a currency whose before-value or cost part is missing is
    /// nil. Never below zero: other spending in between makes the figure approximate anyway.
    public static func after(before: ProviderBalance, costUSD: Decimal?, costDiem: Decimal?) -> ProviderBalance {
        func subtract(_ value: Decimal?, _ cost: Decimal?) -> Decimal? {
            guard let value, let cost else { return nil }
            return max(0, value - cost)
        }
        return ProviderBalance(usd: subtract(before.usd, costUSD), diem: subtract(before.diem, costDiem))
    }

    /// Per currency `after`, else `before`: what to store and warn on, so a turn without a cost part never erases a
    /// balance the header did report. The before-value is an upper bound, which keeps the low-balance rule sound.
    public static func remembered(before: ProviderBalance, after: ProviderBalance) -> ProviderBalance {
        ProviderBalance(usd: after.usd ?? before.usd, diem: after.diem ?? before.diem)
    }
}

/// Venice's `x-venice-balance-*` and `x-ratelimit-*` headers. Never throws: anything missing or malformed is nil.
public enum VeniceHeaderParser {
    /// The balance **before** the request.
    public static func balanceBefore(_ headers: [String: String]) -> ProviderBalance {
        ProviderBalance(usd: HeaderNumbers.decimal(headers["x-venice-balance-usd"]),
                        diem: HeaderNumbers.decimal(headers["x-venice-balance-diem"]))
    }

    /// Request and token windows; resets are Unix milliseconds.
    public static func rateLimits(_ headers: [String: String], now: Date) -> [ProviderRateLimit] {
        [(ProviderRateLimit.Kind.requests, "requests"), (.tokens, "tokens")].compactMap { kind, suffix in
            guard let remaining = HeaderNumbers.integer(headers["x-ratelimit-remaining-" + suffix]) else { return nil }
            return ProviderRateLimit(
                metric: kind, limit: HeaderNumbers.integer(headers["x-ratelimit-limit-" + suffix]),
                remaining: remaining,
                resetsAt: HeaderNumbers.millisecondsReset(headers["x-ratelimit-reset-" + suffix], now: now))
        }
    }
}

/// Anthropic's `anthropic-ratelimit-*` headers; resets are RFC 3339.
public enum AnthropicHeaderParser {
    public static func rateLimits(_ headers: [String: String], now: Date) -> [ProviderRateLimit] {
        let kinds: [(ProviderRateLimit.Kind, String)] = [
            (.requests, "requests"), (.tokens, "tokens"), (.inputTokens, "input-tokens"),
            (.outputTokens, "output-tokens"),
        ]
        return kinds.compactMap { kind, name in
            let prefix = "anthropic-ratelimit-" + name + "-"
            guard let remaining = HeaderNumbers.integer(headers[prefix + "remaining"]) else { return nil }
            return ProviderRateLimit(
                metric: kind, limit: HeaderNumbers.integer(headers[prefix + "limit"]), remaining: remaining,
                resetsAt: HeaderNumbers.rfc3339Reset(headers[prefix + "reset"], now: now))
        }
    }

    /// `retry-after` in seconds.
    public static func retryAfter(_ headers: [String: String]) -> Int? {
        HeaderNumbers.integer(headers["retry-after"])
    }
}

enum HeaderNumbers {
    /// A reset further than this is not believed (a seconds-sized value read as milliseconds lands in 1970).
    static let maximumResetAhead: TimeInterval = 24 * 60 * 60

    /// Plain `123` or `-1.5`, POSIX decimal point only; a decimal comma or trailing text is rejected.
    static func decimal(_ text: String?) -> Decimal? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), isPlainNumber(text) else { return nil }
        return Decimal(string: text, locale: posix)
    }

    static func integer(_ text: String?) -> Int? {
        guard let text = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        return Int(text)
    }

    static func millisecondsReset(_ text: String?, now: Date) -> Date? {
        guard let millis = integer(text) else { return nil }
        return plausible(Date(timeIntervalSince1970: TimeInterval(millis) / 1000), now: now)
    }

    static func rfc3339Reset(_ text: String?, now: Date) -> Date? {
        guard let text else { return nil }
        guard let date = fractionalDates.date(from: text) ?? wholeSecondDates.date(from: text) else { return nil }
        return plausible(date, now: now)
    }

    private static func plausible(_ date: Date, now: Date) -> Date? {
        let ahead = date.timeIntervalSince(now)
        return ahead >= 0 && ahead <= maximumResetAhead ? date : nil
    }

    private static func isPlainNumber(_ text: String) -> Bool {
        text.range(of: #"^-?[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    nonisolated(unsafe) private static let fractionalDates: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let wholeSecondDates: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}

/// The last balance and rate limits the app saw for one provider. Holds numbers and dates only: never a header
/// value as text, a request id or a key.
public struct ProviderAccountSnapshot: Codable, Hashable, Sendable {
    /// The balance after the last turn that reported one.
    public var balance: ProviderBalance
    /// When `balance` was seen (or, when exhausted, when the 402 came).
    public var observedAt: Date
    /// The app launch that saw it; a snapshot from an earlier launch is never shown as current.
    public var launchID: String
    /// A 402 said the balance ran out after `balance` was seen.
    public var isExhausted: Bool
    public var rateLimits: [ProviderRateLimit]

    public init(balance: ProviderBalance, observedAt: Date, launchID: String, isExhausted: Bool = false,
                rateLimits: [ProviderRateLimit] = []) {
        self.balance = balance
        self.observedAt = observedAt
        self.launchID = launchID
        self.isExhausted = isExhausted
        self.rateLimits = rateLimits
    }

    /// After a Venice turn: the header's before-value minus that turn's cost (``ProviderBalance/remembered(before:after:)``)
    /// replaces the stored balance; without balance headers the stored balance stays and only the rate limits are
    /// refreshed. A turn that `succeeded` (a real 2xx, not a cache hit) proves there is credit and clears «agotado».
    public static func afterVeniceTurn(
        previous: ProviderAccountSnapshot?, headers: [String: String], costUSD: Decimal?, costDiem: Decimal?,
        succeeded: Bool, now: Date, launchID: String
    ) -> ProviderAccountSnapshot? {
        let before = VeniceHeaderParser.balanceBefore(headers)
        let limits = VeniceHeaderParser.rateLimits(headers, now: now)
        guard !before.isEmpty else {
            guard var kept = previous else {
                return limits.isEmpty ? nil : ProviderAccountSnapshot(
                    balance: ProviderBalance(usd: nil, diem: nil), observedAt: now, launchID: launchID,
                    rateLimits: limits)
            }
            if !limits.isEmpty { kept.rateLimits = limits }
            if succeeded { kept.isExhausted = false }
            return kept
        }
        let after = ProviderBalance.after(before: before, costUSD: costUSD, costDiem: costDiem)
        return ProviderAccountSnapshot(
            balance: .remembered(before: before, after: after), observedAt: now, launchID: launchID,
            rateLimits: limits)
    }

    /// After a Claude turn: only the rate limits.
    public static func afterAnthropicTurn(
        previous: ProviderAccountSnapshot?, headers: [String: String], now: Date, launchID: String
    ) -> ProviderAccountSnapshot? {
        let limits = AnthropicHeaderParser.rateLimits(headers, now: now)
        guard !limits.isEmpty else { return previous }
        var updated = previous ?? ProviderAccountSnapshot(
            balance: ProviderBalance(usd: nil, diem: nil), observedAt: now, launchID: launchID)
        updated.rateLimits = limits
        updated.observedAt = now
        updated.launchID = launchID
        return updated
    }

    /// A 402 `INSUFFICIENT_BALANCE`: keeps the last balance seen and marks it run out.
    public static func exhausted(previous: ProviderAccountSnapshot?, now: Date, launchID: String)
        -> ProviderAccountSnapshot {
        var updated = previous ?? ProviderAccountSnapshot(
            balance: ProviderBalance(usd: nil, diem: nil), observedAt: now, launchID: launchID)
        updated.isExhausted = true
        updated.observedAt = now
        updated.launchID = launchID
        return updated
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public static func decoded(_ data: Data?) -> ProviderAccountSnapshot? {
        data.flatMap { try? JSONDecoder().decode(ProviderAccountSnapshot.self, from: $0) }
    }
}

/// Where a remote reply's cost figure came from, as the usage line names it.
public enum RemoteCostOrigin: Hashable, Sendable {
    /// The provider reported it; the name goes in parentheses.
    case reported(providerName: String)
    case priceTable
    case estimate
    case localNetwork
    case unknown
}

/// What one remote reply consumed, in the Kit's own terms (the app maps the SDK's record onto it).
public struct RemoteUsageFacts: Hashable, Sendable {
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var cachedInputTokens: Int?
    public var costUSD: Decimal?
    public var costDiem: Decimal?
    public var costOrigin: RemoteCostOrigin
    public var fromCache: Bool
    /// After the turn, when the provider sent its balance.
    public var balanceAfter: ProviderBalance?
    public var rateLimits: [ProviderRateLimit]
    public var statusCode: Int?
    /// Anthropic resets refill a token bucket instead of starting a new window.
    public var resetIsBucketRefill: Bool

    public init(
        inputTokens: Int? = nil, outputTokens: Int? = nil, cachedInputTokens: Int? = nil, costUSD: Decimal? = nil,
        costDiem: Decimal? = nil, costOrigin: RemoteCostOrigin = .unknown, fromCache: Bool = false,
        balanceAfter: ProviderBalance? = nil, rateLimits: [ProviderRateLimit] = [], statusCode: Int? = nil,
        resetIsBucketRefill: Bool = false
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.costUSD = costUSD
        self.costDiem = costDiem
        self.costOrigin = costOrigin
        self.fromCache = fromCache
        self.balanceAfter = balanceAfter
        self.rateLimits = rateLimits
        self.statusCode = statusCode
        self.resetIsBucketRefill = resetIsBucketRefill
    }
}

/// The one short line inside a remote reply's bubble: "1240 → 380 tokens · 900 en caché · 0,0042 $ (Venice)".
public enum RemoteUsageLine {
    public static var cacheHit: String {
        AppLanguage.current.pick(es: "0 $ · respuesta guardada, no se envió nada",
                                 en: "$0 · saved reply, nothing was sent",
                                 ko: "$0 · 저장된 답변, 아무것도 보내지 않음", zh: "$0 · 已保存的回答，未发送任何内容")
    }
    public static var unknownCost: String { AppLanguage.current.pick(es: "coste desconocido", en: "unknown cost",
                                                                     ko: "비용 알 수 없음", zh: "费用未知") }
    public static var priceTable: String { AppLanguage.current.pick(es: "precio de tabla", en: "table price",
                                                                    ko: "가격표 기준", zh: "价格表价格") }
    public static var estimated: String { AppLanguage.current.pick(es: "estimado", en: "estimated",
                                                                   ko: "추정", zh: "估算") }

    public static func text(_ facts: RemoteUsageFacts, now: Date) -> String {
        if facts.fromCache { return cacheHit }
        var parts: [String] = []
        if let input = facts.inputTokens, let output = facts.outputTokens {
            let flow = "\(MoneyText.count(input)) → \(MoneyText.count(output))"
            parts.append(AppLanguage.current.pick(es: "\(flow) tokens", en: "\(flow) tokens",
                                                  ko: "\(flow)토큰", zh: "\(flow)个token"))
        }
        return (parts + details(facts, now: now)).joined(separator: " · ")
    }

    /// VoiceOver: the same facts with the arrow spelled out.
    public static func spoken(_ facts: RemoteUsageFacts, now: Date) -> String {
        if facts.fromCache { return cacheHit }
        let language = AppLanguage.current
        var parts: [String] = []
        if let input = facts.inputTokens, let output = facts.outputTokens {
            parts.append(language.pick(
                es: "\(MoneyText.count(input)) tokens de entrada y \(MoneyText.count(output)) de salida",
                en: "\(MoneyText.count(input)) input tokens and \(MoneyText.count(output)) output",
                ko: "입력 \(MoneyText.count(input))토큰, 출력 \(MoneyText.count(output))토큰",
                zh: "输入\(MoneyText.count(input))个token，输出\(MoneyText.count(output))个token"))
        }
        return language.pick(es: "Uso: ", en: "Usage: ", ko: "사용량: ", zh: "用量：")
            + (parts + details(facts, now: now)).joined(separator: language.pick(es: "; ", en: "; ", ko: "; ", zh: "；"))
            .replacingOccurrences(of: "≈", with: language.pick(es: "unos", en: "about", ko: "약", zh: "约"))
    }

    private static func details(_ facts: RemoteUsageFacts, now: Date) -> [String] {
        var parts: [String] = []
        if facts.inputTokens != nil, facts.outputTokens != nil, let cached = facts.cachedInputTokens, cached > 0 {
            parts.append(AppLanguage.current.pick(es: "\(MoneyText.count(cached)) en caché",
                                                  en: "\(MoneyText.count(cached)) cached",
                                                  ko: "캐시 \(MoneyText.count(cached))",
                                                  zh: "缓存\(MoneyText.count(cached))"))
        }
        parts.append(cost(facts))
        if let diem = facts.costDiem, diem > 0 { parts.append(MoneyText.diem(diem)) }
        if let balance = facts.balanceAfter.flatMap(balanceText) { parts.append(balance) }
        if let limit = rateLimitText(facts, now: now) { parts.append(limit) }
        return parts
    }

    static func cost(_ facts: RemoteUsageFacts) -> String {
        switch facts.costOrigin {
        case .localNetwork: return AppLanguage.current.pick(es: "0 $ (tu red)", en: "$0 (your network)",
                                                            ko: "$0(로컬 네트워크)", zh: "$0（本地网络）")
        case .unknown: return unknownCost
        case .reported(let name):
            return facts.costUSD.map { noted(MoneyText.usd($0), name) } ?? unknownCost
        case .priceTable:
            return facts.costUSD.map { noted(MoneyText.usd($0), priceTable) } ?? unknownCost
        case .estimate:
            return facts.costUSD.map { noted("≈ " + MoneyText.usd($0), estimated) } ?? unknownCost
        }
    }

    private static func noted(_ amount: String, _ note: String) -> String {
        AppLanguage.current.pick(es: "\(amount) (\(note))", en: "\(amount) (\(note))",
                                 ko: "\(amount)(\(note))", zh: "\(amount)（\(note)）")
    }

    static func balanceText(_ balance: ProviderBalance) -> String? {
        let parts = [balance.usd.map { MoneyText.balanceUSD($0) }, balance.diem.flatMap { $0 > 0 ? MoneyText.diem($0) : nil }]
            .compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        let language = AppLanguage.current
        return language.pick(es: "saldo ≈ ", en: "balance ≈ ", ko: "잔액 ≈ ", zh: "余额 ≈ ") + language.list(parts)
    }

    /// Only when a limit is at or below 20 % of itself, or on a 429.
    static func rateLimitText(_ facts: RemoteUsageFacts, now: Date) -> String? {
        guard let limit = ProviderRateLimit.tightest(facts.rateLimits),
              limit.isLow || facts.statusCode == 429 else { return nil }
        return ProviderAccountText.remaining(limit, bucketRefill: facts.resetIsBucketRefill, now: now)
    }
}

/// The low-balance notice: once per cost session, when the Venice USD balance after a turn falls below the
/// threshold set on the card. DIEM is not watched.
public enum LowBalanceRule {
    public static let defaultThresholdUSD: Decimal = 1
    public static let thresholdDefaultsKeySuffix = ".lowBalanceThreshold"

    public static func shouldWarn(balanceAfter: ProviderBalance?, thresholdUSD: Decimal, alreadyWarned: Bool) -> Bool {
        guard !alreadyWarned, thresholdUSD > 0, let usd = balanceAfter?.usd else { return false }
        return usd < thresholdUSD
    }

    public static func notice(providerName: String, balanceUSD: Decimal, thresholdUSD: Decimal) -> String {
        let balance = MoneyText.balanceUSD(balanceUSD)
        let threshold = MoneyText.balanceUSD(thresholdUSD)
        return AppLanguage.current.pick(
            es: "Saldo bajo en \(providerName): quedan ≈ \(balance) (avisas por debajo de \(threshold)).",
            en: "Low balance on \(providerName): ≈ \(balance) left (you are warned below \(threshold)).",
            ko: "\(providerName)의 잔액이 부족합니다. ≈ \(balance) 남음(\(threshold) 미만이면 경고).",
            zh: "\(providerName)余额不足：剩余 ≈ \(balance)（低于\(threshold)时提醒你）。")
    }

    /// A stored value that is not a positive number reads as the default.
    public static func threshold(stored: Double?) -> Decimal {
        guard let stored, stored > 0, stored.isFinite else { return defaultThresholdUSD }
        return Decimal(stored)
    }
}

/// The provider cards' account lines.
public enum ProviderAccountText {
    public static var veniceNotSeen: String {
        AppLanguage.current.pick(es: "Saldo aún no visto: aparece tras el primer mensaje.",
                                 en: "Balance not seen yet: it appears after the first message.",
                                 ko: "아직 확인된 잔액이 없습니다. 첫 번째 메시지를 보낸 후 표시됩니다.", zh: "尚无余额信息：将在发送第一条消息后显示。")
    }
    public static var claudeNoBalance: String {
        AppLanguage.current.pick(es: "Anthropic no da el saldo a una clave normal.",
                                 en: "Anthropic does not give the balance to a regular key.",
                                 ko: "Anthropic은 일반 키에 잔액을 제공하지 않습니다.", zh: "Anthropic不会向普通密钥提供余额信息。")
    }
    public static let claudeBillingURL: URL = {
        guard let url = URL(string: "https://platform.claude.com/settings/billing") else {
            preconditionFailure("Invalid billing URL")
        }
        return url
    }()
    public static var claudeBillingLink: String {
        AppLanguage.current.pick(es: "Ver saldo y facturación en la consola de Claude",
                                 en: "See Balance and Billing in the Claude Console",
                                 ko: "Claude 콘솔에서 잔액 및 청구 보기", zh: "在Claude控制台中查看余额和账单")
    }
    public static var thresholdTitle: String {
        AppLanguage.current.pick(es: "Avisar con saldo por debajo de", en: "Warn with balance below",
                                 ko: "경고 기준 잔액", zh: "余额提醒下限")
    }
    public static var thresholdFooter: String {
        AppLanguage.current.pick(
            es: "Un aviso por sesión de gasto cuando el saldo en USD de Venice, tras un mensaje, baja de esta cifra. "
                + "El saldo sale de las cabeceras de cada respuesta y es aproximado.",
            en: "One warning per spending session when the Venice USD balance, after a message, drops below this "
                + "figure. The balance comes from each reply's headers and is approximate.",
            ko: "메시지를 보낸 후 Venice의 USD 잔액이 이 금액 미만으로 떨어지면 비용 집계 세션마다 한 번 경고합니다. 잔액은 각 답변의 헤더에서 가져오며 근사치입니다.",
            zh: "发送消息后，如果Venice的USD余额低于此数值，每个费用统计会话提醒一次。余额来自每条回答的标头，为近似值。")
    }
    /// "Avisar con saldo por debajo de 1,00 $".
    public static func thresholdLabel(_ usd: Decimal) -> String {
        let figure = MoneyText.balanceUSD(usd)
        return AppLanguage.current.pick(es: "\(thresholdTitle) \(figure)", en: "\(thresholdTitle) \(figure)",
                                        ko: "\(thresholdTitle): \(figure)", zh: "\(thresholdTitle)：\(figure)")
    }

    /// Older than this, or from an earlier launch, a balance is history, not the current one.
    public static let staleAfter: TimeInterval = 24 * 60 * 60

    public static func venice(_ snapshot: ProviderAccountSnapshot?, now: Date, launchID: String) -> String {
        guard let snapshot else { return veniceNotSeen }
        let language = AppLanguage.current
        let age = ProviderAccountText.age(since: snapshot.observedAt, now: now)
        if snapshot.isExhausted {
            return language.pick(es: "Saldo agotado según la última respuesta (\(age)).",
                                 en: "Balance used up according to the last reply (\(age)).",
                                 ko: "마지막 답변에 따르면 잔액이 소진되었습니다(\(age)).", zh: "根据上次回答，余额已用完（\(age)）。")
        }
        let balance = [snapshot.balance.usd.map { MoneyText.balanceUSD($0) },
                       snapshot.balance.diem.map { MoneyText.diem($0) }].compactMap { $0 }
        guard !balance.isEmpty else { return veniceNotSeen }
        let figures = balance.joined(separator: " · ")
        let isStale = snapshot.launchID != launchID || now.timeIntervalSince(snapshot.observedAt) > staleAfter
        return isStale
            ? language.pick(es: "Último saldo visto \(age): ≈ \(figures).", en: "Last balance seen \(age): ≈ \(figures).",
                            ko: "마지막으로 확인한 잔액(\(age)): ≈ \(figures).", zh: "上次看到的余额（\(age)）：≈ \(figures)。")
            : language.pick(es: "Saldo ≈ \(figures) · tras el mensaje de \(age).",
                            en: "Balance ≈ \(figures) · after the message \(age).",
                            ko: "잔액 ≈ \(figures) · \(age) 메시지 기준.", zh: "余额 ≈ \(figures) · 上次消息后的数值（\(age)）。")
    }

    /// The requests figure only from this launch and before its bucket refills: Anthropic's refills within minutes,
    /// so an older count would be shown as current.
    public static func claude(sessionCostUSD: Decimal, snapshot: ProviderAccountSnapshot?, now: Date,
                              launchID: String) -> String {
        let language = AppLanguage.current
        var text = language.pick(es: "Esta sesión (incluye el juez): ", en: "This session (judge included): ",
                                 ko: "이 세션(평가 모델 포함): ", zh: "本次会话（包括裁判模型）：")
            + MoneyText.usd(sessionCostUSD)
        if let snapshot, snapshot.launchID == launchID, now.timeIntervalSince(snapshot.observedAt) <= staleAfter,
           let requests = snapshot.rateLimits.first(where: { $0.metric == .requests }), let limit = requests.limit,
           requests.resetsAt.map({ $0 > now }) ?? true {
            let left = MoneyText.count(requests.remaining)
            let total = MoneyText.count(limit)
            text += language.pick(es: " · quedan \(left) de \(total) peticiones",
                                  en: " · \(left) of \(total) requests left",
                                  ko: " · 요청 \(total)회 중 \(left)회 남음", zh: " · 剩余\(left)次请求，共\(total)次")
        }
        let period = language.pick(es: ".", en: ".", ko: ".", zh: "。")
        return language.sentences([claudeNoBalance, text + period])
    }

    /// "quedan 3 peticiones (se reponen en 40 s)".
    public static func remaining(_ limit: ProviderRateLimit, bucketRefill: Bool, now: Date) -> String {
        let count = MoneyText.count(limit.remaining)
        let one = limit.remaining == 1
        let base: String
        switch AppLanguage.current {
        case .es:
            let unit = switch limit.metric {
            case .requests: one ? "petición" : "peticiones"
            case .tokens: "tokens"
            case .inputTokens: "tokens de entrada"
            case .outputTokens: "tokens de salida"
            }
            base = "\(one ? "queda" : "quedan") \(count) \(unit)"
        case .en:
            let unit = switch limit.metric {
            case .requests: one ? "request" : "requests"
            case .tokens: one ? "token" : "tokens"
            case .inputTokens: one ? "input token" : "input tokens"
            case .outputTokens: one ? "output token" : "output tokens"
            }
            base = "\(count) \(unit) left"
        case .ko:
            base = switch limit.metric {
            case .requests: "요청 \(count)회 남음"
            case .tokens: "\(count)토큰 남음"
            case .inputTokens: "입력 \(count)토큰 남음"
            case .outputTokens: "출력 \(count)토큰 남음"
            }
        case .zhHans:
            base = switch limit.metric {
            case .requests: "剩余\(count)次请求"
            case .tokens: "剩余\(count)个token"
            case .inputTokens: "剩余\(count)个输入token"
            case .outputTokens: "剩余\(count)个输出token"
            }
        }
        guard let reset = limit.resetsAt else { return base }
        let wait = duration(max(0, reset.timeIntervalSince(now)))
        let refill = switch (AppLanguage.current, bucketRefill) {
        case (.es, true): " (se reponen del todo en \(wait))"
        case (.es, false): " (se reponen en \(wait))"
        case (.en, true): " (fully refilled in \(wait))"
        case (.en, false): " (refilled in \(wait))"
        case (.ko, true): "(\(wait) 후 전부 다시 채워짐)"
        case (.ko, false): "(\(wait) 후 다시 채워짐)"
        case (.zhHans, true): "（\(wait)后完全恢复）"
        case (.zhHans, false): "（\(wait)后恢复）"
        }
        return base + refill
    }

    /// "hace 5 min", "hace 2 h", "hace 3 días"; under a minute, "hace un momento".
    public static func age(since date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        let language = AppLanguage.current
        if seconds < 60 { return language.pick(es: "hace un momento", en: "a moment ago", ko: "방금 전", zh: "刚刚") }
        if seconds < 86_400 {
            let time = duration(seconds)
            return language.pick(es: "hace \(time)", en: "\(time) ago", ko: "\(time) 전", zh: "\(time)前")
        }
        let days = Int(seconds / 86_400)
        return switch (language, days == 1) {
        case (.es, true): "hace 1 día"
        case (.es, false): "hace \(days) días"
        case (.en, true): "1 day ago"
        case (.en, false): "\(days) days ago"
        case (.ko, _): "\(days)일 전"
        case (.zhHans, _): "\(days)天前"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        let language = AppLanguage.current
        if whole < 60 {
            return language.pick(es: "\(whole) s", en: "\(whole) s", ko: "\(whole)초", zh: "\(whole)秒")
        }
        if whole < 3600 {
            let minutes = whole / 60
            return language.pick(es: "\(minutes) min", en: "\(minutes) min", ko: "\(minutes)분", zh: "\(minutes)分钟")
        }
        let hours = whole / 3600
        return language.pick(es: "\(hours) h", en: "\(hours) h", ko: "\(hours)시간", zh: "\(hours)小时")
    }
}

/// Money and counts in the app language («0,0042 $» / "$0.0042"), from static formatters configured once.
enum MoneyText {
    /// Below this a cost prints as «< 0,0001 $», never «0,0000 $».
    static let smallest = Decimal(1) / 10_000

    static func usd(_ value: Decimal) -> String {
        if value > 0 && value < smallest { return "< " + dollars(costs.string(from: smallest as NSDecimalNumber) ?? "0.0001") }
        return dollars(costs.string(from: value as NSDecimalNumber) ?? "\(value)")
    }

    static func balanceUSD(_ value: Decimal) -> String {
        dollars(balances.string(from: value as NSDecimalNumber) ?? "\(value)")
    }

    /// The sign after the figure in Spanish, before it in the others.
    private static func dollars(_ figure: String) -> String {
        AppLanguage.current.pick(es: "\(figure) $", en: "$\(figure)", ko: "$\(figure)", zh: "$\(figure)")
    }

    static func diem(_ value: Decimal) -> String {
        (balances.string(from: value as NSDecimalNumber) ?? "\(value)") + " DIEM"
    }

    static func count(_ value: Int) -> String {
        counts.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static let costsES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 4
        return formatter
    }()

    private static let costsEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 4
        return formatter
    }()

    private static var costs: NumberFormatter {
        AppLanguage.current.select(es: costsES, en: costsEN, ko: costsEN, zh: costsEN)
    }

    private static let balancesES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static let balancesEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static var balances: NumberFormatter {
        AppLanguage.current.select(es: balancesES, en: balancesEN, ko: balancesEN, zh: balancesEN)
    }

    private static let countsES: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static let countsEN: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static var counts: NumberFormatter {
        AppLanguage.current.select(es: countsES, en: countsEN, ko: countsEN, zh: countsEN)
    }
}

/// Provider limit errors worth naming, read from a non-2xx body.
public enum RemoteLimitKind: String, Hashable, Sendable {
    case insufficientBalance
    case keyUSDSpendLimit
    case keyDiemSpendLimit
    case missingCredentials
    case monthlySpendCap
    case rampLimit
    case userSpendLimit

    /// Matches the documented codes only; anything else is nil.
    public static func detect(status: Int, body: String) -> RemoteLimitKind? {
        switch status {
        case 402:
            if body.contains("API_KEY_USD_SPEND_LIMIT_EXCEEDED") { return .keyUSDSpendLimit }
            if body.contains("API_KEY_DIEM_SPEND_LIMIT_EXCEEDED") { return .keyDiemSpendLimit }
            if body.contains("INSUFFICIENT_BALANCE") { return .insufficientBalance }
            if body.contains("x402Version") { return .missingCredentials }
        case 429:
            if body.contains("enforced_spend_limit_reached") { return .monthlySpendCap }
            if body.contains("ramp_limit_exceeded") { return .rampLimit }
        case 400:
            if body.contains("reached your specified") && body.contains("API usage limits") { return .userSpendLimit }
        default:
            break
        }
        return nil
    }

    /// Replaces the generic sentence for the status.
    func sentence(providerName name: String, code: String, consoleURL: URL?) -> String {
        switch AppLanguage.current {
        case .es: spanishSentence(providerName: name, code: code, consoleURL: consoleURL)
        case .en: englishSentence(providerName: name, code: code, consoleURL: consoleURL)
        case .ko: koreanSentence(providerName: name, code: code, consoleURL: consoleURL)
        case .zhHans: chineseSentence(providerName: name, code: code, consoleURL: consoleURL)
        }
    }

    private func koreanSentence(providerName name: String, code: String, consoleURL: URL?) -> String {
        let console = consoleURL.map { " (콘솔: \($0.absoluteString))" } ?? ""
        return switch self {
        case .insufficientBalance:
            "\(name)의 잔액이 소진되었습니다\(code). 계속하려면 크레딧을 충전하십시오.\(console)"
        case .keyUSDSpendLimit:
            "\(name)에서 키가 USD 비용 한도에 도달했습니다\(code). 콘솔에서 한도를 높이십시오.\(console)"
        case .keyDiemSpendLimit:
            "\(name)에서 키가 DIEM 비용 한도에 도달했습니다\(code). 콘솔에서 한도를 높이십시오.\(console)"
        case .missingCredentials:
            "\(name)에서 유효한 키를 받지 못했습니다\(code). 저장된 키를 확인하십시오."
        case .monthlySpendCap:
            "\(name)에서 현재 등급의 월별 비용 한도에 도달했습니다\(code). 콘솔에서 등급을 높이거나 다음 달까지 기다리십시오."
        case .rampLimit:
            "사용량이 늘어나는 동안 \(name)에서 속도를 제한합니다\(code). 잠시 후 다시 시도하십시오."
        case .userSpendLimit:
            "\(name)에서 사용자가 설정한 비용 한도에 도달했습니다\(code). 계속하려면 콘솔에서 한도를 높이십시오."
        }
    }

    private func chineseSentence(providerName name: String, code: String, consoleURL: URL?) -> String {
        let console = consoleURL.map { "（控制台：\($0.absoluteString)）" } ?? ""
        return switch self {
        case .insufficientBalance: "你在\(name)的余额已用完\(code)。请充值后继续。\(console)"
        case .keyUSDSpendLimit: "密钥已达到其在\(name)的USD费用上限\(code)。请在控制台中提高上限。\(console)"
        case .keyDiemSpendLimit: "密钥已达到其在\(name)的DIEM费用上限\(code)。请在控制台中提高上限。\(console)"
        case .missingCredentials: "\(name)未收到有效的密钥\(code)。请检查已保存的密钥。"
        case .monthlySpendCap: "已达到\(name)对你当前级别设定的每月费用上限\(code)。请在控制台中提升级别，或等到下个月。"
        case .rampLimit: "\(name)会在你的用量增长期间限制速度\(code)。请稍后再试。"
        case .userSpendLimit: "你已达到自己在\(name)设置的费用上限\(code)。请在其控制台中提高上限后继续。"
        }
    }

    private func englishSentence(providerName name: String, code: String, consoleURL: URL?) -> String {
        let console = consoleURL.map { " Console: \($0.absoluteString)" } ?? ""
        let subject = name.prefix(1).uppercased() + name.dropFirst()
        return switch self {
        case .insufficientBalance: "Balance used up on \(name) \(code). Add credits to continue.\(console)"
        case .keyUSDSpendLimit:
            "The key reached its USD spend limit on \(name) \(code). Raise it in the console.\(console)"
        case .keyDiemSpendLimit:
            "The key reached its DIEM spend limit on \(name) \(code). Raise it in the console.\(console)"
        case .missingCredentials: "\(subject) did not receive a valid key \(code). Check the saved key."
        case .monthlySpendCap:
            "\(subject) reached your tier's monthly spend limit \(code). Move up a tier in the console or wait for "
                + "next month."
        case .rampLimit: "\(subject) slows the pace while your usage grows \(code). Wait and try again."
        case .userSpendLimit:
            "You reached the spend limit you set on \(name) \(code). Raise it in its console to continue."
        }
    }

    private func spanishSentence(providerName name: String, code: String, consoleURL: URL?) -> String {
        let console = consoleURL.map { " Consola: \($0.absoluteString)" } ?? ""
        let subject = name.prefix(1).uppercased() + name.dropFirst()
        return switch self {
        case .insufficientBalance: "Saldo agotado en \(name) \(code). Añade créditos para seguir.\(console)"
        case .keyUSDSpendLimit:
            "La clave alcanzó su límite de gasto en USD en \(name) \(code). Súbelo en la consola.\(console)"
        case .keyDiemSpendLimit:
            "La clave alcanzó su límite de gasto en DIEM en \(name) \(code). Súbelo en la consola.\(console)"
        case .missingCredentials: "\(subject) no recibió una clave válida \(code). Revisa la clave guardada."
        case .monthlySpendCap:
            "\(subject) alcanzó el límite de gasto mensual de tu nivel \(code). Sube de nivel en la consola o espera al "
                + "próximo mes."
        case .rampLimit: "\(subject) frena el ritmo mientras tu uso crece \(code). Espera y vuelve a intentarlo."
        case .userSpendLimit:
            "Alcanzaste el límite de gasto que pusiste en \(name) \(code). Súbelo en su consola para seguir."
        }
    }
}
