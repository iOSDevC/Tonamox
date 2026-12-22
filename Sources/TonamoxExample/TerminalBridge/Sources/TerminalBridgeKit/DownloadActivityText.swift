import Foundation

/// The Live Activity's words, in ``AppLanguage/current``; the extension bootstraps its own language.
public enum DownloadActivityText {
    public static var stop: String { AppLanguage.current.pick(es: "Detener", en: "Stop") }
    public static var stopHint: String {
        AppLanguage.current.pick(es: "Cancela la descarga y borra lo descargado.",
                                 en: "Cancels the download and deletes what was downloaded.")
    }
    /// Shown when the activity is stale: the app is suspended and nothing moves it until it wakes.
    public static var inBackground: String { AppLanguage.current.pick(es: "En segundo plano", en: "In the background") }

    public static func state(_ state: DownloadActivityContent.Stage) -> String {
        let language = AppLanguage.current
        return switch state {
        case .downloading: language.pick(es: "Descargando", en: "Downloading")
        case .waitingForNetwork: language.pick(es: "Esperando Wi-Fi", en: "Waiting for Wi-Fi")
        case .paused: language.pick(es: "En pausa", en: "Paused")
        case .verifying: language.pick(es: "Verificando", en: "Verifying")
        case .finished: language.pick(es: "Descargado", en: "Downloaded")
        case .failed: language.pick(es: "Error en la descarga", en: "Download failed")
        case .cancelled: language.pick(es: "Cancelada", en: "Cancelled")
        }
    }

    /// "1,2 GB de 4,5 GB", "1,2 GB" while the total is unknown, or the whole size once finished.
    public static func progress(_ content: DownloadActivityContent) -> String {
        let done = ModelPickerText.sizeText(content.done)
        guard content.total > 0 else { return done }
        if content.state == .finished { return ModelPickerText.sizeText(content.total) }
        return done + AppLanguage.current.pick(es: " de ", en: " of ") + ModelPickerText.sizeText(content.total)
    }

    /// "42 %" with the space Spanish puts before the sign, "42%" in English; "—" while the size is unknown.
    public static func percent(_ content: DownloadActivityContent) -> String {
        guard let fraction = content.fraction else { return "—" }
        let value = Int((fraction * 100).rounded(.down))
        return AppLanguage.current.pick(es: "\(value) %", en: "\(value)%")
    }

    /// "Qwen3 1.7B · GGUF".
    public static func title(_ content: DownloadActivityContent) -> String {
        content.format.isEmpty ? content.name : content.name + " · " + content.format
    }

    /// The line under the title: the state, or the failure's reason, or «En segundo plano» when stale.
    public static func status(_ content: DownloadActivityContent, isStale: Bool) -> String {
        if content.state == .failed, let message = content.message, !message.isEmpty { return message }
        if isStale, content.state.expectsUpdates { return inBackground }
        return state(content.state)
    }
}

/// The download setting under «Explorar modelos».
public enum DownloadSettingsText {
    public static var section: String { AppLanguage.current.pick(es: "Descargas", en: "Downloads") }
    public static var cellular: String {
        AppLanguage.current.pick(es: "Descargar con datos móviles", en: "Download over Cellular")
    }
    public static var cellularFooter: String {
        AppLanguage.current.pick(
            es: "Las descargas de modelos, GGUF y MLX, siguen al salir de la app o bloquear el iPhone, no si la "
                + "cierras desde el selector de apps. Sin datos móviles esperan a una Wi-Fi; con el modo de datos "
                + "reducidos activado esperan siempre.",
            en: "Model downloads, GGUF and MLX, continue when you leave the app or lock the iPhone, not if you "
                + "close it from the app switcher. Without cellular data they wait for Wi-Fi; with Low Data Mode on "
                + "they always wait.")
    }
}
