import Foundation
import TerminalBridgeKit
import TonamoxCore

// What the model cards need from the catalogue beyond the picker's rows.
extension LocalModelCatalog {
    /// The catalogue figure is an estimate in MiB, as MLXBackend reads it.
    static func mlxWeights(_ catalogModel: Model) -> LocalWeightsSummary {
        LocalWeightsSummary(format: .mlx, quantization: ModelPickerText.quantization(in: catalogModel.id),
                            byteCount: Int64(catalogModel.approximateSizeMB) * 1_048_576, sizeIsApproximate: true)
    }

    /// What a catalogue entry will be once downloaded; a GGUF's size is the catalogue estimate until then.
    static func catalogueWeights(_ catalogModel: Model) -> LocalWeightsSummary {
        switch catalogModel.format {
        case .mlx:
            return mlxWeights(catalogModel)
        case .gguf:
            let name = catalogModel.ggufFilename ?? catalogModel.id
            return LocalWeightsSummary(format: .gguf, quantization: ModelPickerText.quantization(in: name),
                                       byteCount: Int64(catalogModel.approximateSizeMB) * 1_048_576,
                                       sizeIsApproximate: true)
        }
    }

    /// Catalogue chat models not on disk that fit this device and have at least 1B parameters, general ones first.
    /// Smaller ones stay reachable through the Hugging Face search. Reads no network.
    static func catalogueOffers(profile: HardwareProfile = .current()) -> [Model] {
        let offers = Model.textModels.filter { entry in
            guard !entry.isDownloaded, !isBelowRecommendedSize(entry) else { return false }
            #if targetEnvironment(simulator)
            guard entry.format != .mlx else { return false }
            #endif
            // Layer streaming is off on iPhone and iPad (TD-074); a Mac still offers it.
            return HardwareAnalyzer.assess(entry, profile: profile).fitLevel.on(.current).isRunnable
        }
        return offers.filter { $0.domain == nil } + offers.filter { $0.domain != nil }
    }

    static func isBelowRecommendedSize(_ entry: Model) -> Bool {
        let weights = catalogueWeights(entry)
        return ModelParameterEstimate.isBelowRecommendedSize(
            names: [entry.displayName, entry.ggufFilename ?? "", entry.repoID, entry.id],
            byteCount: weights.byteCount, bitsPerWeight: weights.bitsPerWeight)
    }

    /// The window a GGUF gets here: every one loads as a local file without KV metadata (`fileChoice`), so this is
    /// the fallback tier, whatever the catalogue says.
    static func ggufContextWindow() -> Int {
        let placeholder = URL(filePath: "/placeholder.gguf")
        return Model.from(.localFile(placeholder)).map { HardwareAnalyzer.recommendedContextWindow(for: $0) } ?? 1024
    }
}
