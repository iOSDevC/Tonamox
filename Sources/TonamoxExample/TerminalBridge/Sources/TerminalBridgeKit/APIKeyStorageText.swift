import Foundation

/// Where TonamoxTerminal keeps the server's API keys (their SHA-256 digests and metadata, never the key itself).
public enum APIKeyStorage: Hashable, Sendable {
    /// The app's own keychain access group, `WhenUnlockedThisDeviceOnly`, never synced.
    case keychain
    /// The app's own keychain group could not be determined, so nothing is written to the keychain.
    case memoryOnly

    public var footer: String {
        switch (self, AppLanguage.current) {
        case (.keychain, .es):
            "Se guardan en el llavero de este iPhone, solo con su huella SHA-256, su nombre, permisos, fechas, "
                + "último uso y la dirección del último equipo que la usó: la clave en sí se muestra una vez y no se "
                + "guarda. No pasan a iCloud ni a otro dispositivo por "
                + "copia de seguridad, y ninguna otra app las ve. Siguen tras cerrar la app y caducan a los 7 días."
        case (.keychain, .en):
            "They are stored in this iPhone's Keychain, only as their SHA-256 fingerprint, name, permissions, dates, "
                + "last use and the address of the last device that used them: the key itself is shown once and not "
                + "stored. They do not go to iCloud or to another device through a backup, and no other app sees "
                + "them. They survive closing the app and expire after 7 days."
        case (.keychain, .ko):
            """
            이 iPhone의 키체인에 SHA-256 지문, 이름, 권한, 날짜, 마지막 사용 시간, 키를 마지막으로 사용한 기기의 주소만 저장됩니다. \
            키 자체는 한 번만 표시되고 저장되지 않습니다. iCloud로 전송되거나 백업을 통해 다른 기기로 옮겨지지 않으며, 다른 앱은 볼 수 \
            없습니다. 앱을 닫아도 유지되며 7일 후에 만료됩니다.
            """
        case (.keychain, .zhHans):
            """
            密钥保存在此iPhone的钥匙串中，但仅保存其SHA-256指纹、名称、权限、日期、上次使用时间，以及上次使用该密钥的设备的地址：\
            密钥本身只显示一次，不会保存。这些内容不会传到iCloud，也不会通过备份传到其他设备，其他App都无法看到。\
            关闭App后密钥仍会保留，并在7天后过期。
            """
        case (.memoryOnly, .es):
            "Este arranque no puede usar el llavero propio de la app: las claves duran hasta que cierres la app y "
                + "luego dejan de valer. Caducan a los 7 días."
        case (.memoryOnly, .en):
            "This launch cannot use the app's own Keychain: the keys last until you close the app and then stop "
                + "working. They expire after 7 days."
        case (.memoryOnly, .ko):
            "이번 실행에서는 앱 전용 키체인을 사용할 수 없습니다. 키는 앱을 닫을 때까지만 유지되고 그 후에는 작동하지 않습니다. 키는 7일 후에 만료됩니다."
        case (.memoryOnly, .zhHans):
            "本次启动无法使用App专用的钥匙串：密钥仅在关闭App之前有效，之后便会失效。密钥在7天后过期。"
        }
    }

    /// Shown above the list when keys will not survive the app closing.
    public var warning: String? {
        switch self {
        case .keychain: nil
        case .memoryOnly:
            AppLanguage.current.pick(
                es: "No se pudo fijar el grupo propio del llavero, así que no se guarda nada en él (otra app de "
                    + "Tonamox podría leerlo o cambiarlo). Las claves de este arranque se pierden al cerrar la app.",
                en: "The app's own Keychain group could not be set, so nothing is stored in it (another Tonamox app "
                    + "could read or change it). The keys of this launch are lost when the app closes.",
                ko: """
                    앱 전용 키체인 그룹을 설정할 수 없어 키체인에 아무것도 저장하지 않습니다(다른 Tonamox 앱이 읽거나 변경할 수 있기 \
                    때문입니다). 이번 실행의 키는 앱을 닫으면 사라집니다.
                    """,
                zh: "无法设置App专用的钥匙串群组，因此不会在钥匙串中保存任何内容（其他Tonamox App可能会读取或更改）。本次启动的密钥会在关闭App时丢失。")
        }
    }
}

public enum APIKeyStorageText {
    /// Bounds the keychain item; expired keys are removed whenever a new key is issued.
    public static let maximumKeys = 20

    /// Nil when one more key may be issued.
    public static func issueRefusal(liveKeys: Int) -> String? {
        guard liveKeys >= maximumKeys else { return nil }
        return AppLanguage.current.pick(
            es: "Ya hay \(maximumKeys) claves sin caducar. Revoca alguna antes de crear otra.",
            en: "There are already \(maximumKeys) unexpired keys. Revoke one before creating another.",
            ko: "만료되지 않은 키가 이미 \(maximumKeys)개 있습니다. 다른 키를 만들기 전에 하나를 철회하십시오.",
            zh: "已有\(maximumKeys)个未过期的密钥。请先撤销一个，再创建新的密钥。")
    }

    /// The key was not issued: the SDK saves before it hands out the secret.
    public static func issueNotSaved(status: Int32?) -> String {
        AppLanguage.current.pick(
            es: "No se pudo guardar la clave en el llavero\(detail(status)), así que no se creó. Inténtalo otra vez.",
            en: "The key could not be saved in the Keychain\(detail(status)), so it was not created. Try again.",
            ko: "키를 키체인에 저장할 수 없습니다\(detail(status)). 따라서 키가 생성되지 않았습니다. 다시 시도하십시오.",
            zh: "无法将密钥保存到钥匙串\(detail(status))，因此未创建密钥。请重试。")
    }

    /// The key no longer works in this launch but may still be in the keychain.
    public static func revokeNotSaved(status: Int32?) -> String {
        AppLanguage.current.pick(
            es: "La clave ya no vale mientras la app siga abierta, pero no se pudo borrar del llavero"
                + "\(detail(status)). Revócala otra vez; si cierras la app antes, volvería a valer.",
            en: "The key no longer works while the app stays open, but it could not be deleted from the Keychain"
                + "\(detail(status)). Revoke it again; if you close the app first, it would work again.",
            ko: """
                앱이 열려 있는 동안 이 키는 더 이상 작동하지 않지만, 키체인에서 삭제할 수 없었습니다\(detail(status)). 다시 \
                철회하십시오. 그 전에 앱을 닫으면 키가 다시 작동하게 됩니다.
                """,
            zh: "在App保持打开期间，此密钥已失效，但无法将其从钥匙串中删除\(detail(status))。请再次撤销；如果在此之前关闭App，密钥会重新生效。")
    }

    public static func loadFailed(status: Int32?) -> String {
        AppLanguage.current.pick(
            es: "No se pudieron leer las claves guardadas en el llavero\(detail(status)). Para empezar de cero, toca "
                + "«Revocar todas».",
            en: "The keys stored in the Keychain could not be read\(detail(status)). To start from scratch, tap "
                + "“Revoke All”.",
            ko: "키체인에 저장된 키를 읽을 수 없습니다\(detail(status)). 처음부터 다시 시작하려면 ‘모두 철회’를 탭하십시오.",
            zh: "无法读取保存在钥匙串中的密钥\(detail(status))。要从头开始，请轻点“全部撤销”。")
    }

    /// Start is refused while stored keys cannot be read: the first new key would overwrite them.
    public static func startRefusedUnreadable(status: Int32?) -> String {
        let consequence = AppLanguage.current.pick(es: "El servidor no se inicia mientras tanto.",
                                                   en: "The server does not start in the meantime.",
                                                   ko: "그때까지 서버는 시작되지 않습니다.", zh: "在此期间，服务器不会启动。")
        return AppLanguage.current.sentences([loadFailed(status: status), consequence])
    }

    public static var issueNeedsServer: String {
        AppLanguage.current.pick(
            es: "Para crear una clave, inicia el servidor: la dirección forma parte de las instrucciones. Las claves "
                + "guardadas se pueden revocar con el servidor detenido.",
            en: "To create a key, start the server: the address is part of the instructions. Stored keys can be "
                + "revoked with the server stopped.",
            ko: "키를 만들려면 서버를 시작하십시오. 사용 방법에 서버 주소가 포함되기 때문입니다. 저장된 키는 서버가 중단된 상태에서도 철회할 수 있습니다.",
            zh: "要创建密钥，请启动服务器：使用说明中包含服务器的地址。服务器停止时也可以撤销已保存的密钥。")
    }

    public static var noKeys: String {
        AppLanguage.current.pick(es: "No hay claves guardadas.", en: "No keys stored.", ko: "저장된 키가 없습니다.",
                                 zh: "没有保存的密钥。")
    }

    public static func revokeAllTitle(count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "¿Revocar la clave?"
        case (.es, false): "¿Revocar las \(count) claves?"
        case (.en, true): "Revoke the Key?"
        case (.en, false): "Revoke the \(count) Keys?"
        case (.ko, true): "키를 철회하겠습니까?"
        case (.ko, false): "키 \(count)개를 철회하겠습니까?"
        case (.zhHans, true): "撤销密钥？"
        case (.zhHans, false): "撤销\(count)个密钥？"
        }
    }

    public static var revokeAllMessage: String {
        AppLanguage.current.pick(
            es: "Dejan de valer al momento y se borran del llavero. Los navegadores emparejados no cambian.",
            en: "They stop working at once and are deleted from the Keychain. Paired browsers do not change.",
            ko: "키는 즉시 작동을 멈추고 키체인에서 삭제됩니다. 페어링된 브라우저는 변경되지 않습니다.",
            zh: "密钥会立即失效，并从钥匙串中删除。已配对的浏览器不受影响。")
    }

    /// The expiry part of a key row; `formatted` is the host's rendering of `expiresAt`.
    public static func expiry(expiresAt: Date?, now: Date, formatted: String) -> String {
        let language = AppLanguage.current
        guard let expiresAt else { return language.pick(es: "sin caducidad", en: "no expiry", ko: "만료 없음", zh: "永不过期") }
        return expiresAt <= now
            ? language.pick(es: "caducada (se borra al crear otra clave)",
                            en: "expired (deleted when another key is created)",
                            ko: "만료됨(다른 키를 만들 때 삭제됨)", zh: "已过期（创建其他密钥时删除）")
            : language.pick(es: "caduca \(formatted)", en: "expires \(formatted)", ko: "만료: \(formatted)",
                            zh: "将于\(formatted)过期")
    }

    public static func liveCount(expiries: [Date?], now: Date) -> Int {
        expiries.filter { $0.map { $0 > now } ?? true }.count
    }

    private static func detail(_ status: Int32?) -> String {
        guard let status else { return "" }
        let code = "OSStatus \(status)"
        return AppLanguage.current.select(es: " (\(code))", en: " (\(code))", ko: "(\(code))", zh: "（\(code)）")
    }
}

/// Keys revoked in memory whose removal the store has not confirmed: a later load hides them and a later
/// successful save, which no longer lists them, confirms it.
public struct PendingRevocations: Hashable, Sendable {
    public private(set) var ids: Set<UUID> = []

    public init() {}

    /// A failed save removed `known - attempted` from the list it meant to write.
    public mutating func recordFailedSave(known: Set<UUID>, attempted: Set<UUID>) {
        ids.formUnion(known.subtracting(attempted))
    }

    /// The ids a store should write or show: the pending ones are left out.
    public func filter(_ candidates: [UUID]) -> Set<UUID> {
        Set(candidates).subtracting(ids)
    }

    /// A save of a list without the pending ids succeeded, so the store no longer has them.
    public mutating func confirmSaved() {
        ids = []
    }
}
