import Foundation

/// A Hugging Face image model worth showing before anything is searched. Static data, read from the repos' listings and
/// model cards on ``checkedOn``: none was run, and ``CoreMLDiffusionInspector`` still decides whether one runs here.
public struct ImageModelSuggestion: Sendable, Hashable, Identifiable {
    public enum EngineSupport: Sendable, Hashable {
        /// Runs on ``CoreMLDiffusionEngine``. `acceptsPicture` is `true` when the repo has an image encoder.
        case coreML(downloadBytes: Int64, acceptsPicture: Bool)
        /// Needs an engine Tonamox does not have. `statedMemoryGB` is the model card's lowest figure, if it gives one.
        case missing(reason: String, filesBytes: Int64, statedMemoryGB: Double?)
    }

    /// The Hugging Face repo id.
    public let id: String
    public let displayName: String
    /// One line on what it is for.
    public let purpose: String
    /// As the model card names it.
    public let licenseName: String
    /// What the card adds to `licenseName`: extra terms, or parts of the download under another license.
    public let licenseNote: String?
    public let availability: EngineSupport

    public var licenseSummary: String {
        guard let licenseNote else { return "License: \(licenseName)" }
        return "License: \(licenseName). \(licenseNote)"
    }

    /// The repo to pass to ``CoreMLDiffusionInspector/inspect(_:on:)``; `nil` when no engine can run it, so there is
    /// nothing to inspect, download or use.
    public var inspectableRepoID: String? {
        guard case .coreML = availability else { return nil }
        return id
    }

    public var cardURL: URL {
        URL(string: "https://huggingface.co/\(id)") ?? URL(fileURLWithPath: "/")
    }

    /// Says that the model card's memory figure is over `budgetGB`; `nil` when it is not, or the card gives none.
    public func memoryProblem(budgetGB: Double) -> String? {
        guard case .missing(_, _, let stated?) = availability, stated > budgetGB else { return nil }
        return String(format: "Its card says about %.0f GB in memory; the budget here is %.1f GB.", stated, budgetGB)
    }
}

public extension ImageModelSuggestion {
    static let checkedOn = "25 December 2026"

    /// Judged to run on an iPhone 17 Pro Max with a 6.0 GB budget, from metadata alone.
    static let runnable: [ImageModelSuggestion] = [
        ImageModelSuggestion(
            id: "darkmaniac7/TokForge-DreamShaper-8-CoreML-6bit", displayName: "DreamShaper 8",
            purpose: "General use: realistic and artistic pictures.", licenseName: "creativeml-openrail-m",
            licenseNote: "Its author adds: no selling the model or merges of it.",
            availability: .coreML(downloadBytes: 889_146_974, acceptsPicture: true)),
        ImageModelSuggestion(
            id: "darkmaniac7/TokForge-RealisticVision-5.1-CoreML-6bit", displayName: "Realistic Vision 5.1",
            purpose: "Photographs. Its publisher marks it as a mature model.", licenseName: "creativeml-openrail-m",
            licenseNote: "Its author adds: credit required, no selling the model or merges of it.",
            availability: .coreML(downloadBytes: 889_147_228, acceptsPicture: true)),
        ImageModelSuggestion(
            id: "CommuniDev/sd-turbo-coreml", displayName: "SD-Turbo",
            purpose: "Few steps: 1 to 4 instead of about 20, with less detail.",
            licenseName: "stability-ai-community", licenseNote: "Commercial use needs registration.",
            availability: .coreML(downloadBytes: 1_072_941_442, acceptsPicture: true)),
        ImageModelSuggestion(
            id: "Vishnou/coreml-stable-diffusion-2-1-base-4-bit", displayName: "Stable Diffusion 2.1 base, 4-bit",
            purpose: "The built-in model at 4-bit instead of 6-bit: the smallest download here.",
            licenseName: "openrail++", licenseNote: nil,
            availability: .coreML(downloadBytes: 784_058_965, acceptsPicture: false)),
        ImageModelSuggestion(
            id: "kessenma/coreml-bk-sdm-tiny", displayName: "BK-SDM Tiny",
            purpose: "A reduced Stable Diffusion, converted for story illustrations. "
                + "Runs on the GPU, not the Neural Engine.",
            licenseName: "creativeml-openrail-m", licenseNote: nil,
            availability: .coreML(downloadBytes: 994_162_563, acceptsPicture: false)),
    ]

    /// Newer models that ``CoreMLDiffusionEngine`` cannot run: shown for information only. By their cards, only ERNIE's
    /// writes readable text in pictures and only FLUX.2 klein is for editing.
    static let awaitingEngine: [ImageModelSuggestion] = [
        ImageModelSuggestion(
            id: "jc-builds/ERNIE-Image-Turbo-iOS", displayName: "ERNIE-Image-Turbo",
            purpose: "Text to image. Its card says it is the strongest open model at text inside images.",
            licenseName: "apache-2.0", licenseNote: nil,
            availability: .missing(reason: ggufReason, filesBytes: 6_224_268_971, statedMemoryGB: 7)),
        ImageModelSuggestion(
            id: "prism-ml/bonsai-image-ternary-4B-mlx-2bit", displayName: "Ternary Bonsai Image 4B",
            purpose: "Text to image only. Its card reports runs on an iPhone 17 Pro Max and asks to check small text.",
            licenseName: "apache-2.0", licenseNote: nil,
            availability: .missing(reason: flux2Reason, filesBytes: 3_888_281_402, statedMemoryGB: nil)),
        ImageModelSuggestion(
            id: "mflux-community/flux2-klein-4b-mflux-q4", displayName: "FLUX.2 klein 4B, 4-bit",
            purpose: "Edits pictures. Its card covers the Mac only and gives no memory figure.",
            licenseName: "apache-2.0", licenseNote: nil,
            availability: .missing(reason: flux2Reason, filesBytes: 4_619_704_206, statedMemoryGB: nil)),
        ImageModelSuggestion(
            id: "jc-builds/Z-Image-Turbo-iOS", displayName: "Z-Image-Turbo",
            purpose: "Text to image. Its card says long prompts in plain language work best.",
            licenseName: "apache-2.0",
            licenseNote: "Its VAE is FLUX.1-dev, non-commercial use only; its text encoder is under Tongyi-Qianwen.",
            availability: .missing(reason: ggufReason, filesBytes: 7_028_613_378, statedMemoryGB: 7)),
    ]

    /// `hits` without the repos of ``runnable``, for a list shown below them.
    static func removingSuggested(from hits: [CoreMLDiffusionSearchHit]) -> [CoreMLDiffusionSearchHit] {
        let suggested = Set(runnable.map { $0.id.lowercased() })
        return hits.filter { !suggested.contains($0.id.lowercased()) }
    }

    private static let ggufReason = "It needs an engine for GGUF image models; Stable Diffusion (Core ML) can't run it."
    private static let flux2Reason = "It needs a FLUX.2 engine for MLX; Stable Diffusion (Core ML) can't run it."
}
