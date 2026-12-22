import AppIntents
import TerminalBridgeKit

/// The Live Activity's stop button. The system runs a `LiveActivityIntent` in the app's process, launching it in the
/// background if needed, so the cancel registered at launch reaches the transfer; in the extension the route is empty.
struct StopDownloadIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Detener descarga"
    static let isDiscoverable = false

    @Parameter(title: "Archivo")
    var fileKey: String

    init() {}

    init(fileKey: String) {
        self.fileKey = fileKey
    }

    func perform() async throws -> some IntentResult {
        let key = fileKey
        await MainActor.run { StopDownloadRoute.cancel?(key) }
        return .result()
    }
}

/// Set by Tonamox Remote at launch; the widget extension never sets it.
@MainActor
enum StopDownloadRoute {
    static var cancel: ((String) -> Void)?
}
