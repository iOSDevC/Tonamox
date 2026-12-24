import Foundation

/// Which source backs the chat's «Búsqueda web».
public enum WebSearchSourceKind: Sendable, Equatable {
    case brave
    case simulated

    /// Decided at every read, so adding or deleting the key in «Proveedores» applies without a relaunch. Without a
    /// key only DEBUG builds fall back to the network-free simulated source; release builds have none.
    public static func current(hasBraveKey: Bool, isDebugBuild: Bool) -> WebSearchSourceKind? {
        if hasBraveKey { return .brave }
        return isDebugBuild ? .simulated : nil
    }

    public var isSimulated: Bool { self == .simulated }

    /// The DEBUG source's name as the SDK carries it: an id, so the check below survives a language change between
    /// the request and its transcript line; shown through ``displayName(sourceName:)``.
    public static let simulatedSourceID = "tonamox.simulated-web-search"

    public static func isSimulated(sourceName: String) -> Bool {
        sourceName == simulatedSourceID
    }

    public static func displayName(sourceName: String) -> String {
        isSimulated(sourceName: sourceName) ? WebSearchChatText.simulatedSourceName : sourceName
    }
}

extension WebSearchChatPolicy {
    /// The toggle shows only in «Añadir al chat» and only while a source exists.
    public static func offersToggle(onChatPage: Bool, source: WebSearchSourceKind?) -> Bool {
        onChatPage && source != nil
    }
}

extension WebSearchChatText {
    /// How many searches one «Buscar» covers; the chat asks again on the next message.
    public static func approvalScope(searches: Int) -> String {
        switch (AppLanguage.current, searches == 1) {
        case (.es, true): "Esta aprobación cubre 1 búsqueda, solo para este mensaje; el siguiente vuelve a preguntar."
        case (.es, false):
            "Esta aprobación cubre \(searches) búsquedas, solo para este mensaje; el siguiente vuelve a preguntar."
        case (.en, true): "This approval covers 1 search, for this message only; the next one asks again."
        case (.en, false): "This approval covers \(searches) searches, for this message only; the next one asks again."
        case (.ko, _): "이 승인은 이 메시지의 검색 \(searches)회에만 적용됩니다. 다음 메시지에서는 다시 묻습니다."
        case (.zhHans, _): "此次批准仅涵盖本条消息的\(searches)次搜索；下一条消息会再次询问。"
        }
    }
}
