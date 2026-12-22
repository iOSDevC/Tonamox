import Foundation

/// Copy and pure helpers for the «Búsqueda web» section of «Proveedores», where the Brave Search API key lives.
public enum BraveSearchKeyText {
    /// Keychain account of the key, next to the providers' `cloud.<id>` accounts.
    public static let keychainAccount = "websearch.brave"

    public static var sectionTitle: String { AppLanguage.current.pick(es: "Búsqueda web", en: "Web Search") }
    public static var keyField: String {
        AppLanguage.current.pick(es: "Clave de Brave Search API", en: "Brave Search API Key")
    }
    public static var replaceKeyPrompt: String {
        AppLanguage.current.pick(es: "Clave guardada; escribe otra para cambiarla",
                                 en: "Key saved; type another to change it")
    }
    public static var save: String { AppLanguage.current.pick(es: "Guardar", en: "Save") }
    public static var deleteKey: String { AppLanguage.current.pick(es: "Borrar clave", en: "Delete Key") }
    public static var storedKeyRow: String { AppLanguage.current.pick(es: "Clave guardada", en: "Saved Key") }
    public static var getKey: String { AppLanguage.current.pick(es: "Obtener una clave", en: "Get a Key") }
    public static let getKeySymbol = "arrow.up.right.square"
    public static var getKeyHint: String {
        AppLanguage.current.pick(es: "Abre el panel de Brave Search API en Safari.",
                                 en: "Opens the Brave Search API dashboard in Safari.")
    }
    public static var deleteConfirmation: String {
        AppLanguage.current.pick(es: "¿Borrar la clave de Brave Search API?", en: "Delete the Brave Search API Key?")
    }
    public static var enterKey: String { AppLanguage.current.pick(es: "Escribe la clave API.", en: "Type the API key.") }
    public static var saved: String { AppLanguage.current.pick(es: "Clave guardada.", en: "Key saved.") }
    public static var deleted: String { AppLanguage.current.pick(es: "Clave borrada.", en: "Key deleted.") }
    public static var saveFailed: String {
        AppLanguage.current.pick(es: "No se pudo guardar la clave en el llavero.",
                                 en: "The key could not be saved in the Keychain.")
    }

    public static let consoleURL: URL = {
        guard let url = URL(string: "https://api-dashboard.search.brave.com/app/keys") else {
            preconditionFailure("Invalid Brave console URL")
        }
        return url
    }()

    public static var egressNote: String {
        AppLanguage.current.pick(
            es: "Al buscar, la consulta (sin los datos personales que se detecten) y esta clave se envían a "
                + "api.search.brave.com, junto con tu dirección IP. Nada sale del iPhone hasta que apruebas la "
                + "búsqueda; cada aprobación cubre un número limitado de búsquedas.",
            en: "When searching, the query (without the personal data detected) and this key are sent to "
                + "api.search.brave.com, along with your IP address. Nothing leaves the iPhone until you approve the "
                + "search; each approval covers a limited number of searches.")
    }
    public static var costNote: String {
        AppLanguage.current.pick(
            es: "Brave cobra por petición y cada búsqueda son dos peticiones (dos páginas). Sus condiciones no "
                + "permiten guardar los resultados: Tonamox solo los usa para la respuesta.",
            en: "Brave charges per request and each search is two requests (two pages). Its terms do not allow "
                + "storing the results: Tonamox only uses them for the reply.")
    }
    public static var keyStorageNote: String { ProvidersFormText.keyFooter }

    public static var footer: String { [egressNote, costNote, keyStorageNote].joined(separator: " ") }

    /// VoiceOver label of the stored-key row; never reads the key itself.
    public static var storedKeySpokenLabel: String {
        AppLanguage.current.pick(es: "Clave de Brave Search API guardada", en: "Brave Search API key saved")
    }

    private static let bullets = String(repeating: "•", count: 8)
    private static let minimumLengthForSuffix = 16
    private static let suffixLength = 4

    /// Eight bullets, plus the last four characters when the key is long enough that they reveal little.
    public static func masked(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumLengthForSuffix else { return bullets }
        return bullets + String(trimmed.suffix(suffixLength))
    }
}
