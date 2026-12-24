import Foundation
import Testing
@testable import TerminalBridgeKit

private func download(_ stage: DownloadActivityContent.Stage, done: Int64 = 1_200_000_000,
                      total: Int64 = 4_500_000_000, format: String = "GGUF",
                      message: String? = nil) -> DownloadActivityContent {
    DownloadActivityContent(name: "Qwen3 1.7B", format: format, done: done, total: total, state: stage,
                            message: message)
}

@Suite struct DrawerDownloadsTests {
    @Test func inProgressAndFailedAreListedFinishedAndCancelledAreNot() {
        let listed = DownloadActivityContent.Stage.allCases.filter(DrawerDownloads.isListed)
        #expect(listed == [.downloading, .waitingForNetwork, .paused, .verifying, .failed])
        #expect(DrawerDownloads.row(fileKey: "k", content: download(.finished)) == nil)
        #expect(DrawerDownloads.row(fileKey: "k", content: download(.cancelled)) == nil)
        #expect(DrawerDownloads.row(fileKey: "k", content: download(.failed))?.isFailed == true)
    }

    @Test func knownTotalShowsFractionBytesAndPercentForVoiceOver() throws {
        let row = try #require(DrawerDownloads.row(fileKey: "org/repo/q.gguf", content: download(.downloading)))
        #expect(row.id == "org/repo/q.gguf")
        #expect(abs((row.fraction ?? 0) - 1.2 / 4.5) < 0.0001)
        #expect(row.stateText == "Descargando")
        #expect(row.progressText == "1,2 GB de 4,5 GB")
        #expect(row.accessibilityLabel == "Qwen3 1.7B, GGUF")
        #expect(row.accessibilityValue == "Descargando, 26 %")
    }

    @Test func unknownTotalIsIndeterminateAndSpeaksTheBytes() throws {
        let row = try #require(DrawerDownloads.row(fileKey: "k", content: download(.downloading, done: 350_000_000,
                                                                                     total: 0, format: "MLX")))
        #expect(row.fraction == nil)
        #expect(row.progressText == "350 MB")
        #expect(row.accessibilityLabel == "Qwen3 1.7B, MLX")
        #expect(row.accessibilityValue == "Descargando, 350 MB")
    }

    @Test func nothingTransferredYetShowsOnlyTheState() throws {
        let row = try #require(DrawerDownloads.row(fileKey: "k", content: download(.waitingForNetwork, done: 0,
                                                                                     total: 0)))
        #expect(row.progressText.isEmpty)
        #expect(row.accessibilityValue == "Esperando Wi-Fi")
    }

    @Test func pausedAndFailedKeepTheirStateWords() throws {
        let paused = try #require(DrawerDownloads.row(fileKey: "k", content: download(.paused)))
        #expect(paused.accessibilityValue == "En pausa, 26 %")
        #expect(!paused.isFailed)
        let failed = try #require(DrawerDownloads.row(fileKey: "k", content: download(.failed)))
        #expect(failed.state == .failed)
        #expect(failed.stateText == "Error en la descarga")
        #expect(DrawerDownloads.title == "Descargas en curso")
    }

    @Test func titleAndHintFollowTheAppLanguage() {
        AppLanguage.$override.withValue(.en) {
            #expect(DrawerDownloads.title == "Downloads in Progress")
            #expect(DrawerDownloads.rowHint == "Opens Downloads.")
        }
        AppLanguage.$override.withValue(.es) {
            #expect(DrawerDownloads.title == "Descargas en curso")
            #expect(DrawerDownloads.rowHint == "Abre Descargas.")
        }
    }

    @Test func failedWithAReasonShowsTheReasonInTheCaptionAndVoiceOver() throws {
        let failed = try #require(DrawerDownloads.row(fileKey: "k", content: download(.failed,
                                                                                        message: "Sin conexión")))
        #expect(failed.stateText == "Sin conexión")
        #expect(failed.accessibilityValue == "Sin conexión, 26 %")
        let paused = try #require(DrawerDownloads.row(fileKey: "k", content: download(.paused, message: "Sin conexión")))
        #expect(paused.stateText == "En pausa")
    }
}
