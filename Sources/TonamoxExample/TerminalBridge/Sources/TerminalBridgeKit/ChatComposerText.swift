import Foundation

/// Spanish copy of the chat's composer, its «Añadir al chat» sheet and the empty transcript.
public enum ChatComposerText {
    public static let placeholder = "Pide una orden…"
    public static let intro = "Pide lo que quieres hacer en la terminal. Cada orden se escribe en la Mac sin pulsar "
        + "Enter: la revisas allí y pulsas Enter tú."
    public static let noModels = "No hay modelos en este iPhone. Toca " + ModelPickerText.chipReference
        + ", y busca uno en «" + ModelBrowserText.explore + "»."

    public static let send = "Enviar"
    public static let sendSymbol = "arrow.up"
    public static let stop = "Detener"
    public static let stopSymbol = "stop.fill"

    public static let addTitle = "Añadir al chat"
    public static let addSymbol = "plus"
    public static let addHint = "Pega la salida del ordenador o añade la línea que limpia las capturas."
    public static let done = "Listo"

    /// The system paste control's label is always «Pegar», so this row title names the action.
    public static let pasteTitle = "Pegar salida del ordenador"
    public static let pasteDetail = "Trae la salida que copiaste en la Mac. Antes de enviarla verás exactamente lo "
        + "que recibe el modelo."
    public static let pasteHint = "Trae al chat la salida copiada del ordenador; antes verás lo que recibe el modelo."
    public static let pasteSymbol = "doc.on.clipboard"

    public static let cleanupTitle = "Limpiar capturas"
    public static let cleanupDetail = "Añade la línea que borra los archivos de captura; la envías tú."
    public static let cleanupHint = cleanupDetail
    public static let cleanupSymbol = "text.badge.plus"

    public static let arrivalsHint = "Abre la revisión de la salida más antigua; nada va al modelo hasta que la envíes."

    /// "3 salidas recibidas: revisar", from the arrivals queue's own badge text.
    public static func arrivalsBadge(_ badge: String) -> String {
        badge + ": revisar"
    }
}
