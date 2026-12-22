/// The drawer's «Mantener la pantalla encendida»: keeps Auto-Lock off while the app is in front, so the chat's model
/// is not unloaded by the trip to the background. Independent of the web server's own switch.
public enum ChatScreenAwake {
    public static let defaultsKey = "chat.keepsScreenAwake"
    /// Off by default: it costs battery and only helps long sessions.
    public static let defaultEnabled = false

    public static var caption: String {
        AppLanguage.current.pick(
            es: "Evita el bloqueo automático para que el modelo siga cargado en el chat, a cambio "
                + "de más batería. Si sales de la app o bloqueas el iPhone, el modelo sale de la memoria igual; para "
                + "sesiones largas, usa Acceso Guiado.",
            en: "Keeps Auto-Lock off so the model stays loaded in the chat, at the cost of more battery. If you leave "
                + "the app or lock the iPhone, the model still leaves memory; for long sessions, use Guided Access.")
    }

    /// A missing value is the default, so the toggle starts off.
    public static func isEnabled(stored: Bool?) -> Bool {
        stored ?? defaultEnabled
    }

    /// Held only with the toggle on and the scene active; any other phase releases it until the app is back.
    public static func holdsScreen(enabled: Bool, isSceneActive: Bool) -> Bool {
        enabled && isSceneActive
    }
}
