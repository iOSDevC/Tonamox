/// Whether a running web server has to load its model again after the chat or the battery used an on-device one: their
/// load may have replaced the server's copy, or a load that failed for the server may work now.
public enum ServedCopyCheck {
    /// `copyIsLoaded`: whether the instance the server holds is still loaded, not another of its model; nil for an
    /// engine that keeps no copy in memory. A switch in progress loads the model anyway.
    /// `isHeldForMemory`: a critical memory event unloaded it, and loading it again at once could bring the next one.
    public static func needsReload(servedChoiceID: String?, copyIsLoaded: Bool?, isSwitching: Bool,
                                   isHeldForMemory: Bool = false) -> Bool {
        guard !isSwitching, !isHeldForMemory else { return false }
        return servedChoiceID == nil || copyIsLoaded == false
    }

    /// Whether the app becoming active loads the model again. `wasInBackground`: the background unloaded it, and iOS
    /// has had its memory back. Control Center or a call only make the app inactive, which does not end a hold.
    public static func reloadsOnReturn(wasInBackground: Bool, isHeldForMemory: Bool) -> Bool {
        wasInBackground || !isHeldForMemory
    }

    /// What the server's screen says about a hold: a server that is stopped is not open without a model.
    public static func shownHold(_ notice: String?, status: WebServerStatus) -> String? {
        status.isActive ? notice : nil
    }
}
