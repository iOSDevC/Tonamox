/// Whether a running web server has to load its model again after the chat or the battery used an on-device one: their
/// load may have replaced the server's copy, or a load that failed for the server may work now.
public enum ServedCopyCheck {
    /// `copyIsLoaded`: nil for an engine that keeps no copy in memory. A switch in progress loads the model anyway.
    public static func needsReload(servedChoiceID: String?, copyIsLoaded: Bool?, isSwitching: Bool) -> Bool {
        guard !isSwitching else { return false }
        return servedChoiceID == nil || copyIsLoaded == false
    }
}
