import TerminalBridgeKit
import TonamoxCore

/// The chat's web search source, decided at every read from the Brave key in the keychain: callers must not keep
/// the result, so adding or deleting the key in «Proveedores» shows or hides the toggle without a relaunch.
enum ChatWebSearchSources {
    #if DEBUG
    private static let isDebugBuild = true
    /// Built per read so its egress copy follows the app language; its name is an id, not the shown name.
    private static var simulated: ScriptedWebSearchSource {
        ScriptedWebSearchSource(
            info: WebSearchSourceInfo(
                name: WebSearchSourceKind.simulatedSourceID,
                egress: WebSearchChatText.simulatedEgress,
                retentionNote: WebSearchChatText.simulatedRetention),
            generatedPageCount: 2)
    }
    #else
    private static let isDebugBuild = false
    #endif

    static func kind() -> WebSearchSourceKind? {
        WebSearchSourceKind.current(hasBraveKey: BraveSearchKey.hasKey, isDebugBuild: isDebugBuild)
    }

    static func available() -> (any WebSearchSource)? {
        switch kind() {
        case .brave:
            return BraveChatSearchSource(base: BraveWebSearchSource(apiKey: BraveSearchKey.provider))
        case .simulated:
            #if DEBUG
            return simulated
            #else
            return nil
            #endif
        case nil:
            return nil
        }
    }

    /// By the id the request or log entry carries, so a sheet or label always matches the source actually used.
    static func isSimulated(sourceName: String) -> Bool {
        #if DEBUG
        return WebSearchSourceKind.isSimulated(sourceName: sourceName)
        #else
        return false
        #endif
    }

    /// What the consent sheet says the source receives: the SDK's Brave texts are Spanish copy.
    static func shownEgress(_ info: WebSearchSourceInfo) -> String {
        isBrave(info) ? WebSearchChatText.braveEgress(spanish: info.egress) : info.egress
    }

    static func shownRetention(_ info: WebSearchSourceInfo) -> String? {
        info.retentionNote.map { isBrave(info) ? WebSearchChatText.braveRetention(spanish: $0) : $0 }
    }

    private static func isBrave(_ info: WebSearchSourceInfo) -> Bool {
        info.name == BraveWebSearchSource.sourceInfo.name
    }
}

/// Brave with its last typed error kept: the search result only carries the error's Spanish text.
struct BraveChatSearchSource: WebSearchSource {
    actor FailureNote {
        private(set) var last: BraveSearchFailure?
        func record(_ failure: BraveSearchFailure) { last = failure }
    }

    let base: BraveWebSearchSource
    let failureNote = FailureNote()
    var info: WebSearchSourceInfo { base.info }

    func page(query: String, cursor: WebSearchCursor?) async throws -> WebSearchPage {
        do {
            return try await base.page(query: query, cursor: cursor)
        } catch let error as BraveWebSearchError {
            await failureNote.record(BraveSearchFailure(error))
            throw error
        }
    }
}

extension BraveSearchFailure {
    init(_ error: BraveWebSearchError) {
        self = switch error {
        case .missingKey: .missingKey
        case .emptyQuery: .emptyQuery
        case .queryTooLong:
            .queryTooLong(maxCharacters: BraveWebSearchSource.maxQueryCharacters,
                          maxWords: BraveWebSearchSource.maxQueryWords)
        case .invalidCursor: .invalidPage
        case .invalidKey: .invalidKey
        case .noSubscription: .noSubscription
        case .billing: .billing
        case .rateLimited: .rateLimited
        case .quotaExhausted: .quotaExhausted
        case .redirected(let status): .redirected(status)
        case .server(let status): .server(status)
        case .http(let status): .http(status)
        case .malformedResponse: .malformedResponse
        case .network(let code): .network(code: code)
        }
    }
}
