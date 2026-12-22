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
            return BraveWebSearchSource(apiKey: BraveSearchKey.provider)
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
}
