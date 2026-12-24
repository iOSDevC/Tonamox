import Foundation

/// Why a Brave search failed, in ``AppLanguage/current``. The SDK's own reason is Spanish copy, so Spanish shows it as
/// it came.
public enum BraveSearchFailure: Hashable, Sendable {
    case missingKey
    case emptyQuery
    case queryTooLong(maxCharacters: Int, maxWords: Int)
    case invalidPage
    case invalidKey
    case noSubscription
    case billing
    case rateLimited
    case quotaExhausted
    case redirected(Int)
    case server(Int)
    case http(Int)
    case malformedResponse
    case network(code: Int)

    public func text(spanish: String) -> String {
        switch AppLanguage.current {
        case .es: spanish
        case .en: englishText
        case .ko: koreanText
        case .zhHans: chineseText
        }
    }

    /// Where the key is checked: «Providers» › «Web Search».
    private var keyPath: String {
        let language = AppLanguage.current
        return language.quoted(ProvidersFormText.title) + language.select(es: " › ", en: " › ", ko: " › ", zh: "›")
            + language.quoted(BraveSearchKeyText.sectionTitle)
    }

    private var englishText: String {
        switch self {
        case .missingKey: "The Brave Search API key is missing."
        case .emptyQuery: "The search is empty."
        case .queryTooLong(let characters, let words):
            "The search is too long for Brave (at most \(characters) characters and \(words) words)."
        case .invalidPage: "Invalid results page."
        case .invalidKey: "Brave rejected the API key. Check it in \(keyPath)."
        case .noSubscription: "The key has no active Brave Search API subscription."
        case .billing: "The Brave Search API account has no credit available."
        case .rateLimited: "Brave limited the speed of the searches. Try again in a few seconds."
        case .quotaExhausted:
            "The Brave Search API quota or usage limit is used up; retrying does not help until it renews."
        case .redirected(let status): "Brave answered with a redirect (HTTP \(status)); it was not followed."
        case .server(let status): "Brave server error (HTTP \(status))."
        case .http(let status): "Brave answered with an error (HTTP \(status))."
        case .malformedResponse: "Brave's answer could not be read."
        case .network(let code): "Brave could not be reached (network error \(code))."
        }
    }

    private var koreanText: String {
        switch self {
        case .missingKey: "Brave Search API 키가 없습니다."
        case .emptyQuery: "검색어가 비어 있습니다."
        case .queryTooLong(let characters, let words):
            "검색어가 Brave의 한도를 초과합니다(최대 \(characters)자, \(words)단어)."
        case .invalidPage: "유효하지 않은 결과 페이지입니다."
        case .invalidKey: "Brave에서 API 키를 거부했습니다. \(keyPath)에서 키를 확인하십시오."
        case .noSubscription: "이 키에는 활성화된 Brave Search API 구독이 없습니다."
        case .billing: "Brave Search API 계정에 사용할 수 있는 크레딧이 없습니다."
        case .rateLimited: "Brave에서 검색 속도를 제한했습니다. 몇 초 후에 다시 시도하십시오."
        case .quotaExhausted:
            "Brave Search API의 할당량 또는 사용 한도를 모두 사용했습니다. 갱신될 때까지는 다시 시도해도 소용이 없습니다."
        case .redirected(let status): "Brave에서 리디렉션으로 응답했습니다(HTTP \(status)). 리디렉션을 따르지 않았습니다."
        case .server(let status): "Brave 서버 오류입니다(HTTP \(status))."
        case .http(let status): "Brave에서 오류로 응답했습니다(HTTP \(status))."
        case .malformedResponse: "Brave의 응답을 읽을 수 없습니다."
        case .network(let code): "Brave에 연결할 수 없습니다(네트워크 오류 \(code))."
        }
    }

    private var chineseText: String {
        switch self {
        case .missingKey: "缺少Brave Search API密钥。"
        case .emptyQuery: "搜索内容为空。"
        case .queryTooLong(let characters, let words):
            "搜索内容超出Brave的限制（最多\(characters)个字符和\(words)个单词）。"
        case .invalidPage: "结果页无效。"
        case .invalidKey: "Brave拒绝了API密钥。请在\(keyPath)中检查密钥。"
        case .noSubscription: "此密钥没有有效的Brave Search API订阅。"
        case .billing: "Brave Search API账户没有可用余额。"
        case .rateLimited: "Brave限制了搜索速度。请在几秒后重试。"
        case .quotaExhausted: "Brave Search API的配额或用量上限已用完；在配额更新之前，重试无效。"
        case .redirected(let status): "Brave返回了重定向（HTTP \(status)）；未跟随重定向。"
        case .server(let status): "Brave服务器错误（HTTP \(status)）。"
        case .http(let status): "Brave返回了错误（HTTP \(status)）。"
        case .malformedResponse: "无法读取Brave的响应。"
        case .network(let code): "无法连接到Brave（网络错误\(code)）。"
        }
    }
}

extension WebSearchChatText {
    /// What Brave receives, for the consent sheet; `spanish` is the SDK's text.
    public static func braveEgress(spanish: String) -> String {
        AppLanguage.current.pick(
            es: spanish,
            en: "The query (without the personal data detected) and your Brave Search API key are sent to "
                + "api.search.brave.com, along with your IP address. Each search asks for at least two pages of "
                + "results: two requests.",
            ko: """
                검색어(감지된 개인정보는 제외)와 사용자의 Brave Search API 키가 IP 주소와 함께 api.search.brave.com으로 전송됩니다. \
                검색할 때마다 결과를 최소 두 페이지 요청하며, 이는 요청 두 건에 해당합니다.
                """,
            zh: """
                查询内容（不含检测到的个人数据）和你的Brave Search API密钥会连同你的IP地址一起发送到api.search.brave.com。\
                每次搜索至少请求两页结果，即两次请求。
                """)
    }

    /// What Brave keeps, for the consent sheet; `spanish` is the SDK's text.
    public static func braveRetention(spanish: String) -> String {
        AppLanguage.current.pick(
            es: spanish,
            en: "Tonamox does not keep the results outside the reply. Brave handles queries according to its privacy "
                + "notice and does not publish how long it keeps them on this plan; zero retention is only listed for "
                + "the Enterprise plan.",
            ko: """
                Tonamox는 답변 외에는 검색 결과를 저장하지 않습니다. Brave는 자사의 개인정보 처리방침에 따라 검색어를 처리하며, 이 요금제에서 \
                검색어를 얼마나 오래 보관하는지는 공개하지 않습니다. 검색어를 전혀 보관하지 않는 조건은 Enterprise 요금제에만 명시되어 있습니다.
                """,
            zh: """
                除回答外，Tonamox不会保存搜索结果。Brave根据其隐私声明处理查询，且未公布在此套餐中会将查询保留多长时间；\
                只有Enterprise套餐注明了零保留。
                """)
    }
}
