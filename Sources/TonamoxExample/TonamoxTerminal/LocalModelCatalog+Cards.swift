import Foundation
import TerminalBridgeKit
import TonamoxCore

// What the model cards need from the catalogue beyond the picker's rows.
extension LocalModelCatalog {
    /// The catalogue figure is an estimate in MiB, as MLXBackend reads it. Few MLX ids name the quantization; the
    /// repo usually does.
    static func mlxWeights(_ catalogModel: Model) -> LocalWeightsSummary {
        let quantization = ModelPickerText.quantization(inFirstOf: [catalogModel.id, catalogModel.repoID])
        return LocalWeightsSummary(format: .mlx, quantization: quantization,
                                   byteCount: Int64(catalogModel.approximateSizeMB) * 1_048_576,
                                   sizeIsApproximate: true)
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

    /// Catalogue chat models not on disk with at least 1B parameters (save the exceptions in
    /// `ModelParameterEstimate.recommendedDespiteSize`) that `Array.suggestions` offers here, general ones first.
    /// Those without safety filters only with `includeUncensored`. `keeping` keeps an entry whose download is in
    /// flight or paused whatever its fit or that switch, so its controls stay reachable. Smaller ones stay
    /// reachable through the Hugging Face search. Reads no network. An entry already downloaded leaves the list and
    /// the other versions of its model stay in it.
    static func catalogueOffers(profile: HardwareProfile = .current(), includeTight: Bool,
                                includeUncensored: Bool,
                                keeping: (Model) -> Bool = { _ in false }) -> [Model] {
        let listed = Model.allModels.textCandidates(includeUncensored: includeUncensored, keeping: keeping)
        let candidates = listed.filter { entry in
            guard !entry.isDownloaded, !isBelowRecommendedSize(entry) else { return false }
            #if targetEnvironment(simulator)
            guard entry.format != .mlx else { return false }
            #endif
            return true
        }
        // Layer streaming is off on iPhone and iPad; a Mac still offers it, as a tight fit.
        return candidates.suggestions(profile: profile, platform: .current, includeTight: includeTight,
                                      keeping: keeping)
    }

    static func isBelowRecommendedSize(_ entry: Model) -> Bool {
        let weights = catalogueWeights(entry)
        return ModelParameterEstimate.isBelowRecommendedSize(
            catalogueID: entry.id, names: [entry.displayName, entry.ggufFilename ?? "", entry.repoID, entry.id],
            byteCount: weights.byteCount, bitsPerWeight: weights.bitsPerWeight)
    }

    /// Header reads of files outside the catalogue, by path, so a settings render reads each file once.
    @MainActor private static var headerSized: [String: Model] = [:]

    /// `local` with the figures its window is sized from: the catalogue entry's when the file is its download (the
    /// checker read them from the same header the router reads at load), else the file's own header. Keeps
    /// `local`'s id, chosen window and expert cache.
    @MainActor
    static func sizingModel(for local: Model, catalogueID: String?) -> Model {
        if let catalogueID, let entry = ModelRegistry.shared.model(id: catalogueID) {
            return local.loadedInPlace(from: entry)
        }
        guard local.format == .gguf, let path = local.resolvedFileURL?.path(percentEncoded: false) else { return local }
        let read = headerSized[path] ?? local.withLocalHeaderMetadata() ?? local
        headerSized[path] = read
        return read.withContextWindow(local.contextWindowOverride).withExpertCache(local.expertCache)
    }

    /// Whether each file's header says it is a mixture of experts, by path: the check reads the header every time.
    @MainActor private static var cacheableFiles: [String: Bool] = [:]

    /// Whether a load of `sizing` (``sizingModel(for:catalogueID:)``) would use an expert cache: it runs with its
    /// experts on the CPU here and its header says it is a mixture of experts, which does not tell whether its
    /// architecture works with a cache. A stored size never changes the answer.
    @MainActor
    static func offersExpertCache(_ sizing: Model, profile: HardwareProfile) -> Bool {
        guard sizing.format == .gguf, sizing.experts != nil,
              let path = sizing.resolvedFileURL?.path(percentEncoded: false),
              HardwareAnalyzer.assess(sizing.withExpertCache(nil), profile: profile).expertOffload != nil
        else { return false }
        let accepts = cacheableFiles[path] ?? sizing.acceptsExpertCache()
        cacheableFiles[path] = accepts
        return accepts
    }

    /// `local` with its stored expert cache, whether or not it fits: one that does not is refused at load, never
    /// dropped. Unchanged where the control is hidden.
    @MainActor
    static func applyingStoredExpertCache(to local: Model, catalogueID: String?) -> Model {
        guard let stored = ExpertCachePreferences().setting(for: local.id),
              offersExpertCache(sizingModel(for: local, catalogueID: catalogueID), profile: .current())
        else { return local }
        return local.withExpertCache(ExpertCacheOptions(stored))
    }
}
