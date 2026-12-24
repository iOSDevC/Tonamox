import Foundation

/// One in-progress download as the side drawer lists it.
public struct DrawerDownloadRow: Hashable, Sendable, Identifiable {
    /// The download's file key.
    public let id: String
    public let name: String
    /// «GGUF» or «MLX».
    public let format: String
    public let state: DownloadActivityContent.Stage
    /// Done over total; `nil` while the size is unknown, drawn as an indeterminate bar.
    public let fraction: Double?
    /// The state word, or the failure's reason when there is one.
    public let stateText: String
    /// «1,2 GB de 4,5 GB», the bytes so far while the total is unknown, or empty before the first byte.
    public let progressText: String
    /// «Qwen3 1.7B, GGUF».
    public let accessibilityLabel: String
    /// «Descargando, 42 %», or the bytes when the size is unknown.
    public let accessibilityValue: String

    public var isFailed: Bool { state == .failed }
}

/// Which downloads the drawer's «Descargas en curso» section shows, and their words.
public enum DrawerDownloads {
    public static var title: String {
        AppLanguage.current.pick(es: "Descargas en curso", en: "Downloads in Progress",
                                 ko: "진행 중인 다운로드", zh: "正在进行的下载")
    }
    public static var rowHint: String { AppLanguage.current.pick(es: "Abre Descargas.", en: "Opens Downloads.",
                                                                 ko: "‘다운로드’를 엽니다.", zh: "打开“下载”。") }

    /// A failed download stays until it is resumed, cancelled or another one starts; finished and cancelled leave.
    public static func isListed(_ stage: DownloadActivityContent.Stage) -> Bool {
        switch stage {
        case .downloading, .waitingForNetwork, .verifying, .paused, .failed: true
        case .finished, .cancelled: false
        }
    }

    /// `nil` when `content` is not in progress.
    public static func row(fileKey: String, content: DownloadActivityContent) -> DrawerDownloadRow? {
        guard isListed(content.state) else { return nil }
        let stateText = DownloadActivityText.status(content, isStale: false)
        // Nothing transferred and no size yet: «1 KB» would be wrong, so only the state is shown.
        let progress = content.done == 0 && content.total == 0 ? "" : DownloadActivityText.progress(content)
        let amount = content.fraction == nil ? progress : DownloadActivityText.percent(content)
        let comma = AppLanguage.current.clauseComma
        let label = content.format.isEmpty ? content.name : content.name + comma + content.format
        return DrawerDownloadRow(id: fileKey, name: content.name, format: content.format, state: content.state,
                                 fraction: content.fraction, stateText: stateText, progressText: progress,
                                 accessibilityLabel: label,
                                 accessibilityValue: amount.isEmpty ? stateText : stateText + comma + amount)
    }
}
