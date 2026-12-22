import Foundation

/// Copy of the chat's composer, its «Añadir al chat» sheet and the empty transcript, in ``AppLanguage/current``.
public enum ChatComposerText {
    public static var placeholder: String {
        AppLanguage.current.pick(es: "Pide una orden…", en: "Ask for a command…")
    }
    public static var intro: String {
        AppLanguage.current.pick(
            es: "Pide lo que quieres hacer en la terminal. Cada orden se escribe en la Mac sin pulsar Enter: la "
                + "revisas allí y pulsas Enter tú.",
            en: "Ask for what you want to do in the terminal. Each command is typed on the Mac without pressing "
                + "Return: you review it there and press Return yourself.")
    }
    public static var noModels: String {
        switch AppLanguage.current {
        case .es:
            "No hay modelos en este iPhone. Toca " + ModelPickerText.chipReference + ", y busca uno en «"
                + ModelBrowserText.explore + "»."
        case .en:
            "There are no models on this iPhone. Tap " + ModelPickerText.chipReference + " and find one in “"
                + ModelBrowserText.explore + "”."
        }
    }

    public static var send: String { AppLanguage.current.pick(es: "Enviar", en: "Send") }
    public static let sendSymbol = "arrow.up"
    public static var stop: String { AppLanguage.current.pick(es: "Detener", en: "Stop") }
    public static let stopSymbol = "stop.fill"

    public static var addTitle: String { AppLanguage.current.pick(es: "Añadir al chat", en: "Add to Chat") }
    public static let addSymbol = "plus"
    public static var addHint: String {
        AppLanguage.current.pick(es: "Pega la salida del ordenador o añade la línea que limpia las capturas.",
                                 en: "Paste the computer's output or add the line that cleans up the captures.")
    }
    public static var done: String { AppLanguage.current.pick(es: "Listo", en: "Done") }

    /// The system paste control's label is always «Pegar», so this row title names the action.
    public static var pasteTitle: String {
        AppLanguage.current.pick(es: "Pegar salida del ordenador", en: "Paste Computer Output")
    }
    public static var pasteDetail: String {
        AppLanguage.current.pick(
            es: "Trae la salida que copiaste en la Mac. Antes de enviarla verás exactamente lo que recibe el modelo.",
            en: "Brings in the output you copied on the Mac. Before sending it you see exactly what the model gets.")
    }
    public static var pasteHint: String {
        AppLanguage.current.pick(
            es: "Trae al chat la salida copiada del ordenador; antes verás lo que recibe el modelo.",
            en: "Brings the output copied on the computer into the chat; first you see what the model gets.")
    }
    public static let pasteSymbol = "doc.on.clipboard"

    public static var cleanupTitle: String { AppLanguage.current.pick(es: "Limpiar capturas", en: "Clean Up Captures") }
    public static var cleanupDetail: String {
        AppLanguage.current.pick(es: "Añade la línea que borra los archivos de captura; la envías tú.",
                                 en: "Adds the line that deletes the capture files; you send it yourself.")
    }
    public static var cleanupHint: String { cleanupDetail }
    public static let cleanupSymbol = "text.badge.plus"

    public static var arrivalsHint: String {
        AppLanguage.current.pick(
            es: "Abre la revisión de la salida más antigua; nada va al modelo hasta que la envíes.",
            en: "Opens the review of the oldest output; nothing goes to the model until you send it.")
    }

    /// "3 salidas recibidas: revisar", from the arrivals queue's own badge text.
    public static func arrivalsBadge(_ badge: String) -> String {
        badge + AppLanguage.current.pick(es: ": revisar", en: ": review")
    }
}
