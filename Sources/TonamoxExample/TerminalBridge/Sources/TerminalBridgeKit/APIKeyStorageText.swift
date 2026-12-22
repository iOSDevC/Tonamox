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
        case (.memoryOnly, .es):
            "Este arranque no puede usar el llavero propio de la app: las claves duran hasta que cierres la app y "
                + "luego dejan de valer. Caducan a los 7 días."
        case (.memoryOnly, .en):
            "This launch cannot use the app's own Keychain: the keys last until you close the app and then stop "
                + "working. They expire after 7 days."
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
                    + "could read or change it). The keys of this launch are lost when the app closes.")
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
            en: "There are already \(maximumKeys) unexpired keys. Revoke one before creating another.")
    }

    /// The key was not issued: the SDK saves before it hands out the secret.
    public static func issueNotSaved(status: Int32?) -> String {
        AppLanguage.current.pick(
            es: "No se pudo guardar la clave en el llavero\(detail(status)), así que no se creó. Inténtalo otra vez.",
            en: "The key could not be saved in the Keychain\(detail(status)), so it was not created. Try again.")
    }

    /// The key no longer works in this launch but may still be in the keychain.
    public static func revokeNotSaved(status: Int32?) -> String {
        AppLanguage.current.pick(
            es: "La clave ya no vale mientras la app siga abierta, pero no se pudo borrar del llavero"
                + "\(detail(status)). Revócala otra vez; si cierras la app antes, volvería a valer.",
            en: "The key no longer works while the app stays open, but it could not be deleted from the Keychain"
                + "\(detail(status)). Revoke it again; if you close the app first, it would work again.")
    }

    public static func loadFailed(status: Int32?) -> String {
        AppLanguage.current.pick(
            es: "No se pudieron leer las claves guardadas en el llavero\(detail(status)). Para empezar de cero, toca "
                + "«Revocar todas».",
            en: "The keys stored in the Keychain could not be read\(detail(status)). To start from scratch, tap "
                + "“Revoke All”.")
    }

    /// Start is refused while stored keys cannot be read: the first new key would overwrite them.
    public static func startRefusedUnreadable(status: Int32?) -> String {
        loadFailed(status: status) + AppLanguage.current.pick(es: " El servidor no se inicia mientras tanto.",
                                                              en: " The server does not start in the meantime.")
    }

    public static var issueNeedsServer: String {
        AppLanguage.current.pick(
            es: "Para crear una clave, inicia el servidor: la dirección forma parte de las instrucciones. Las claves "
                + "guardadas se pueden revocar con el servidor detenido.",
            en: "To create a key, start the server: the address is part of the instructions. Stored keys can be "
                + "revoked with the server stopped.")
    }

    public static var noKeys: String {
        AppLanguage.current.pick(es: "No hay claves guardadas.", en: "No keys stored.")
    }

    public static func revokeAllTitle(count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "¿Revocar la clave?"
        case (.es, false): "¿Revocar las \(count) claves?"
        case (.en, true): "Revoke the Key?"
        case (.en, false): "Revoke the \(count) Keys?"
        }
    }

    public static var revokeAllMessage: String {
        AppLanguage.current.pick(
            es: "Dejan de valer al momento y se borran del llavero. Los navegadores emparejados no cambian.",
            en: "They stop working at once and are deleted from the Keychain. Paired browsers do not change.")
    }

    /// The expiry part of a key row; `formatted` is the host's rendering of `expiresAt`.
    public static func expiry(expiresAt: Date?, now: Date, formatted: String) -> String {
        let language = AppLanguage.current
        guard let expiresAt else { return language.pick(es: "sin caducidad", en: "no expiry") }
        return expiresAt <= now
            ? language.pick(es: "caducada (se borra al crear otra clave)",
                            en: "expired (deleted when another key is created)")
            : language.pick(es: "caduca ", en: "expires ") + formatted
    }

    public static func liveCount(expiries: [Date?], now: Date) -> Int {
        expiries.filter { $0.map { $0 > now } ?? true }.count
    }

    private static func detail(_ status: Int32?) -> String {
        status.map { " (OSStatus \($0))" } ?? ""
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
