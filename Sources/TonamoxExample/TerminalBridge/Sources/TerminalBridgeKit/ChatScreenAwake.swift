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
                + "the app or lock the iPhone, the model still leaves memory; for long sessions, use Guided Access.",
            ko: """
                자동 잠금을 막아 대화의 모델이 로드된 상태로 유지되게 합니다. 대신 배터리를 더 많이 사용합니다. 이 설정을 켜도 앱에서 나가거나 iPhone을 잠그면 모델은 메모리에서 \
                제거됩니다. 오래 사용할 때는 ‘사용법 유도’를 이용하십시오.
                """,
            zh: "防止自动锁定，让模型在对话中保持加载状态，但会消耗更多电量。如果离开App或锁定iPhone，模型仍会从内存中移除；长时间使用时，请使用“引导式访问”。")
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
