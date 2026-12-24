import Foundation

/// The Live Activity's words, in ``AppLanguage/current``; the extension bootstraps its own language.
public enum DownloadActivityText {
    public static var stop: String { AppLanguage.current.pick(es: "Detener", en: "Stop", ko: "중단", zh: "停止") }
    public static var stopHint: String {
        AppLanguage.current.pick(es: "Cancela la descarga y borra lo descargado.",
                                 en: "Cancels the download and deletes what was downloaded.",
                                 ko: "다운로드를 취소하고 다운로드한 내용을 삭제합니다.", zh: "取消下载并删除已下载的内容。")
    }
    /// Shown when the activity is stale: the app is suspended and nothing moves it until it wakes.
    public static var inBackground: String {
        AppLanguage.current.pick(es: "En segundo plano", en: "In the background", ko: "백그라운드에 있음", zh: "在后台")
    }

    public static func state(_ state: DownloadActivityContent.Stage) -> String {
        let language = AppLanguage.current
        return switch state {
        case .downloading: language.pick(es: "Descargando", en: "Downloading", ko: "다운로드 중", zh: "正在下载")
        case .waitingForNetwork: language.pick(es: "Esperando Wi-Fi", en: "Waiting for Wi-Fi",
                                               ko: "Wi-Fi 대기 중", zh: "正在等待Wi-Fi")
        case .paused: language.pick(es: "En pausa", en: "Paused", ko: "일시 정지됨", zh: "已暂停")
        case .verifying: language.pick(es: "Verificando", en: "Verifying", ko: "검증 중", zh: "正在验证")
        case .finished: language.pick(es: "Descargado", en: "Downloaded", ko: "다운로드됨", zh: "已下载")
        case .failed: language.pick(es: "Error en la descarga", en: "Download failed", ko: "다운로드 실패", zh: "下载失败")
        case .cancelled: language.pick(es: "Cancelada", en: "Cancelled", ko: "취소됨", zh: "已取消")
        }
    }

    /// "1,2 GB de 4,5 GB", "1,2 GB" while the total is unknown, or the whole size once finished.
    public static func progress(_ content: DownloadActivityContent) -> String {
        let done = ModelPickerText.sizeText(content.done)
        guard content.total > 0 else { return done }
        if content.state == .finished { return ModelPickerText.sizeText(content.total) }
        let total = ModelPickerText.sizeText(content.total)
        return AppLanguage.current.pick(es: "\(done) de \(total)", en: "\(done) of \(total)",
                                        ko: "\(total) 중 \(done)", zh: "\(done)（共\(total)）")
    }

    /// "42 %" with the space Spanish puts before the sign, "42%" in English; "—" while the size is unknown.
    public static func percent(_ content: DownloadActivityContent) -> String {
        guard let fraction = content.fraction else { return "—" }
        let value = Int((fraction * 100).rounded(.down))
        return AppLanguage.current.pick(es: "\(value) %", en: "\(value)%", ko: "\(value)%", zh: "\(value)%")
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
    public static var section: String {
        AppLanguage.current.pick(es: "Descargas", en: "Downloads", ko: "다운로드", zh: "下载")
    }
    public static var cellular: String {
        AppLanguage.current.pick(es: "Descargar con datos móviles", en: "Download over Cellular",
                                 ko: "셀룰러 데이터로 다운로드", zh: "使用蜂窝数据下载")
    }
    public static var cellularFooter: String {
        AppLanguage.current.pick(
            es: "Las descargas de modelos, GGUF y MLX, siguen al salir de la app o bloquear el iPhone, no si la "
                + "cierras desde el selector de apps. Sin datos móviles esperan a una Wi-Fi; con el modo de datos "
                + "reducidos activado esperan siempre.",
            en: "Model downloads, GGUF and MLX, continue when you leave the app or lock the iPhone, not if you "
                + "close it from the app switcher. Without cellular data they wait for Wi-Fi; with Low Data Mode on "
                + "they always wait.",
            ko: """
                GGUF 및 MLX 모델 다운로드는 앱에서 나가거나 iPhone을 잠가도 계속되지만, 앱 전환기에서 앱을 닫으면 계속되지 않습니다. 셀룰러 데이터를 사용하지 않으면 Wi-Fi에 \
                연결될 때까지 대기하며, 저데이터 모드가 켜져 있으면 항상 대기합니다.
                """,
            zh: "离开App或锁定iPhone后，GGUF和MLX模型的下载仍会继续；如果从App切换器中关闭App，则不会继续。不使用蜂窝数据时，下载会等待Wi-Fi；低数据模式打开时，下载会始终等待。")
    }
}
