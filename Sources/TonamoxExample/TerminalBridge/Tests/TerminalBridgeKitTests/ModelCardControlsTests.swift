import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ModelParameterEstimateTests {
    @Test(arguments: [
        ("gemma-3-270m-it-Q8_0.gguf", 0.27),
        ("Qwen3-0.6B-Q4_K_M.gguf", 0.6),
        ("Qwen3-1.7B-Q8_0.gguf", 1.7),
        ("SmolLM2-135M-Instruct", 0.135),
        ("Llama-3.2-1B-Instruct-Q4_K_M.gguf", 1.0),
        ("gemma-4-E2B-it-Q4_K_M.gguf", 2.0),
        ("Qwen2.5-Coder-1.5B-Instruct", 1.5),
        ("Mistral-7B-Instruct-v0.3", 7.0),
        ("Qwen3-4B-Instruct-2507", 4.0)
    ])
    func readsTheFigureInTheName(name: String, billions: Double) throws {
        let parsed = try #require(ModelParameterEstimate.billions(inName: name))
        #expect(abs(parsed - billions) < 0.0001)
    }

    @Test func activeParametersOfAMixtureAreNotTheTotal() {
        #expect(ModelParameterEstimate.billions(inName: "Qwen3-30B-A3B-Q4_K_M.gguf") == 30)
    }

    @Test(arguments: ["phi-4-mini-Q4_K_M.gguf", "Mixtral-8x7B", "model-Q4_K_M.gguf", "gemma 4 it 4 bits"])
    func namesWithoutASeparateFigureGiveNothing(name: String) {
        #expect(ModelParameterEstimate.billions(inName: name) == nil)
    }

    @Test func theNameWinsOverTheSize() {
        let estimate = ModelParameterEstimate.billions(names: ["Qwen3-0.6B"], byteCount: 4_000_000_000, bitsPerWeight: 4)
        #expect(estimate == 0.6)
    }

    @Test func theFirstNameWithAFigureIsUsed() {
        let estimate = ModelParameterEstimate.billions(names: ["Gemma tiny", "gemma-3-270m-it"], byteCount: nil,
                                                       bitsPerWeight: nil)
        #expect(estimate == 0.27)
    }

    @Test func withoutAFigureTheSizeAndBitsDecide() throws {
        // 400 MB at 4 bits is 0.8 billion weights.
        let small = try #require(ModelParameterEstimate.billions(names: ["tiny-chat"], byteCount: 400_000_000,
                                                                 bitsPerWeight: 4))
        #expect(abs(small - 0.8) < 0.0001)
        #expect(ModelParameterEstimate.isBelowRecommendedSize(names: ["tiny-chat"], byteCount: 400_000_000,
                                                              bitsPerWeight: 4))
        #expect(!ModelParameterEstimate.isBelowRecommendedSize(names: ["chat"], byteCount: 2_000_000_000,
                                                               bitsPerWeight: 4))
    }

    @Test func ownerApprovedSmallCatalogueModelsStayRecommended() {
        for id in ["qwen35_0_8b", "lfm2_5_230m_gguf", "lfm2_5_350m_gguf"] {
            #expect(!ModelParameterEstimate.isBelowRecommendedSize(catalogueID: id, names: ["Qwen3.5-0.8B"],
                                                                   byteCount: nil, bitsPerWeight: nil))
        }
        #expect(ModelParameterEstimate.isBelowRecommendedSize(catalogueID: "qwen3_0_6b", names: ["Qwen3-0.6B"],
                                                              byteCount: nil, bitsPerWeight: nil))
    }

    @Test func belowTheFloorOnlyUnderOneBillion() {
        #expect(ModelParameterEstimate.isBelowRecommendedSize(names: ["Qwen3-0.6B"], byteCount: nil, bitsPerWeight: nil))
        #expect(ModelParameterEstimate.isBelowRecommendedSize(names: ["gemma-3-270m"], byteCount: nil,
                                                              bitsPerWeight: nil))
        #expect(!ModelParameterEstimate.isBelowRecommendedSize(names: ["Llama-3.2-1B"], byteCount: nil,
                                                               bitsPerWeight: nil))
        #expect(!ModelParameterEstimate.isBelowRecommendedSize(names: ["Qwen3-1.7B"], byteCount: nil,
                                                               bitsPerWeight: nil))
    }

    @Test func anUnknownEstimateIsKept() {
        #expect(!ModelParameterEstimate.isBelowRecommendedSize(names: ["chat"], byteCount: 300_000_000,
                                                               bitsPerWeight: nil))
        #expect(!ModelParameterEstimate.isBelowRecommendedSize(names: [], byteCount: nil, bitsPerWeight: 4))
    }
}

@Suite struct ModelCardDownloadTextTests {
    @Test func percentRoundsDownAndClamps() {
        #expect(ModelCardDownloadText.percent(0.426) == "42\u{00A0}%")
        #expect(ModelCardDownloadText.percent(0.999) == "99\u{00A0}%")
        #expect(ModelCardDownloadText.percent(1) == "100\u{00A0}%")
        #expect(ModelCardDownloadText.percent(-0.2) == "0\u{00A0}%")
    }

    @Test func statusWordHasNoPercentage() {
        #expect(ModelCardDownloadText.statusWord(.downloading(fraction: 0.5)) == "Descargando")
        #expect(ModelCardDownloadText.statusWord(.paused(fraction: 0.5)) == "En pausa")
        #expect(ModelCardDownloadText.statusWord(.failed(message: "x", canResume: true)) == "La descarga falló")
    }

    @Test func statusLines() {
        #expect(ModelCardDownloadText.statusLine(.downloading(fraction: 0.5)) == "Descargando · 50\u{00A0}%")
        #expect(ModelCardDownloadText.statusLine(.downloading(fraction: nil)) == "Descargando…")
        #expect(ModelCardDownloadText.statusLine(.paused(fraction: 0.25)) == "En pausa · 25\u{00A0}%")
        #expect(ModelCardDownloadText.statusLine(.paused(fraction: nil)) == "En pausa")
        #expect(ModelCardDownloadText.statusLine(.failed(message: "Sin conexión.", canResume: true))
            == "La descarga falló: Sin conexión.")
    }

    @Test func spokenProgressSaysThePercentage() {
        #expect(ModelCardDownloadText.spokenProgress(.paused(fraction: 0.1)) == "10\u{00A0}% descargado")
        #expect(ModelCardDownloadText.spokenProgress(.downloading(fraction: nil)) == "Descargando…")
    }

    @Test func controlsFollowTheState() {
        let running = CardDownloadState.downloading(fraction: 0.3)
        #expect(running.isTransferring && running.canCancel && !running.canResume)
        let paused = CardDownloadState.paused(fraction: nil)
        #expect(!paused.isTransferring && paused.canCancel && paused.canResume)
        let failedWithPartial = CardDownloadState.failed(message: "x", canResume: true)
        #expect(failedWithPartial.canResume && failedWithPartial.canCancel)
        let failedEmpty = CardDownloadState.failed(message: "x", canResume: false)
        #expect(!failedEmpty.canResume && !failedEmpty.canCancel)
        #expect(failedEmpty.fraction == nil)
    }

    @Test func onlyAFailureWithNothingOnDiskOffersRetry() {
        #expect(CardDownloadState.failed(message: "x", canResume: false).canRetry)
        #expect(!CardDownloadState.failed(message: "x", canResume: true).canRetry)
        #expect(!CardDownloadState.paused(fraction: 0.5).canRetry)
        #expect(!CardDownloadState.downloading(fraction: nil).canRetry)
        #expect(ModelCardDownloadText.retryLabel(name: "Gemma") == "Reintentar la descarga de Gemma")
    }

    @Test func cancellingASplitSaysWhichPartsAreKept() {
        let single = ModelCardDownloadText.cancelConfirmMessage()
        let split = ModelCardDownloadText.cancelConfirmMessage(isSplit: true)
        #expect(single.contains("empieza de cero"))
        #expect(split.contains("las partes que ya estaban completas se conservan"))
        #expect(!split.contains("empieza de cero"))
        AppLanguage.$override.withValue(.en) {
            #expect(ModelCardDownloadText.cancelConfirmMessage(isSplit: true)
                .contains("parts that were already complete are kept"))
        }
    }

    @Test func labelsNameTheModel() {
        #expect(ModelCardDownloadText.pauseLabel(name: "Gemma") == "Pausar la descarga de Gemma")
        #expect(ModelCardDownloadText.resumeLabel(name: "Gemma") == "Reanudar la descarga de Gemma")
        #expect(ModelCardDownloadText.cancelLabel(name: "Gemma") == "Cancelar la descarga de Gemma")
    }
}

@Suite struct ModelCardDeleteTextTests {
    private let weights = LocalWeightsSummary(format: .gguf, quantization: "Q4_K_M", byteCount: 3_200_000_000)

    @Test func confirmationNamesTheVersionAndTheSpaceItFrees() {
        #expect(ModelCardDeleteText.confirmTitle(name: "Gemma 4 E2B", weights: weights) == "¿Borrar Gemma 4 E2B Q4_K_M?")
        #expect(ModelCardDeleteText.confirmMessage(weights: weights).hasPrefix("Se liberarán 3,2 GB. "))
        #expect(ModelCardDeleteText.buttonLabel(name: "Gemma 4 E2B", weights: weights) == "Borrar Gemma 4 E2B Q4_K_M")
    }

    @Test func anUnknownSizeIsNotGuessed() {
        let unsized = LocalWeightsSummary(format: .mlx, quantization: nil, byteCount: nil)
        #expect(!ModelCardDeleteText.confirmMessage(weights: unsized).contains("liberarán"))
        #expect(ModelCardDeleteText.confirmTitle(name: "Qwen", weights: unsized) == "¿Borrar Qwen?")
    }

    @Test func anApproximateSizeSaysSo() {
        let approximate = LocalWeightsSummary(format: .mlx, quantization: "4 bits", byteCount: 1_100_000_000,
                                              sizeIsApproximate: true)
        #expect(ModelCardDeleteText.confirmMessage(weights: approximate).hasPrefix("Se liberarán aprox. 1,1 GB."))
    }

    @Test func announcementReportsTheBytesFreed() {
        #expect(ModelCardDeleteText.deleted(freedBytes: 3_200_000_000) == "Borrado. Se liberaron 3,2 GB.")
        #expect(ModelCardDeleteText.deleted(freedBytes: 0) == "Borrado.")
    }

    @Test func selectedModelRefusalSaysWhatToDo() {
        #expect(ModelCardDeleteText.selectedRefusal(name: "Gemma").hasPrefix("Gemma es el modelo elegido"))
        #expect(ModelCardDeleteText.selectedRefusal(name: "Gemma").contains("Elige otro modelo"))
    }
}

@Suite struct DeviceFitCopyTests {
    @Test func tooLargeSaysItWillNotRunHere() {
        #expect(DeviceFit.tooLarge.title.hasPrefix("No funcionará aquí"))
        #expect(DeviceFit.tooLarge.cardNote == DeviceFit.tooLarge.title)
    }

    @Test func anOlderChipIsNamedAsTheReasonInEveryLanguage() {
        let titles = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) { DeviceFit.needsNewerChip.title }
        }
        #expect(Set(titles).count == AppLanguage.allCases.count)
        for title in titles {
            #expect(["GGUF", "A13", "M1", "iPad", "MLX"].allSatisfy(title.contains), "\(title)")
        }
        #expect(DeviceFit.needsNewerChip.title.hasPrefix("No funcionará aquí"))
        #expect(DeviceFit.needsNewerChip.cardNote == DeviceFit.needsNewerChip.title)
    }
}
