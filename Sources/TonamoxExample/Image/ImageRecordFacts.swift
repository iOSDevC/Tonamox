import Foundation
import TonamoxImageGen

/// One line of the image details.
nonisolated struct ImageFact: Identifiable, Equatable {
    let label: String
    let value: String
    var id: String { label }
}

extension ImageHistoryRecord {
    /// `computeUnits` of an Image Playground record: where Apple ran it.
    nonisolated static let appleServers = "privateCloudCompute"
    nonisolated static let appleOnDevice = "onDevice"

    nonisolated var leftDevice: Bool {
        engine == .imagePlayground && computeUnits == Self.appleServers
    }

    nonisolated var provenance: String {
        switch engine {
        case .coreML: "Generated on this device"
        case .flux: "Generated on this Mac with mflux"
        case .imagePlayground:
            leftDevice ? "Apple Image Playground (Private Cloud Compute)" : "Apple Image Playground (on device)"
        case .unknown(let name): "Made by another version of the app (\(name))"
        }
    }

    /// The person can change the prompt and the style inside Apple's sheet, which reports back only the picture.
    nonisolated var hasOnlyStartingInputs: Bool {
        engine == .imagePlayground
    }

    /// The prompt as VoiceOver's name for the picture.
    nonisolated var spokenPrompt: String {
        hasOnlyStartingInputs ? "Image from Apple's sheet, starting prompt: \(prompt)" : prompt
    }

    /// ``spokenPrompt`` and the text drawn over the picture.
    nonisolated func spokenPicture(caption: PictureCaption?) -> String {
        caption.map { "\(spokenPrompt). Text on the picture: \($0.text)" } ?? spokenPrompt
    }

    /// "Image 2 of 4"; `nil` for a run of one.
    nonisolated var positionInRun: String? {
        imageCount > 1 ? "Image \(imageIndex + 1) of \(imageCount)" : nil
    }

    /// Every setting the record holds, apart from the prompts.
    nonisolated var facts: [ImageFact] {
        let lines: [(String, String?)] = [
            ("Model", modelName),
            ("Model version", modelRevision.map { String($0.prefix(12)) }),
            (hasOnlyStartingInputs ? "Starting style" : "Style",
             styleID.map { StylePreset(rawValue: $0)?.title ?? $0.capitalized }),
            ("Negative prompt", negativePromptFact),
            ("Steps", steps.map { String($0) }),
            ("Guidance", guidance.map(Self.guidanceText)),
            ("Seed", seed.map { String($0) }),
            ("Position in the run", positionInRun),
            ("How much to change", strength.map(Self.strengthText)),
            ("Compute", computeText),
            ("Size", width > 0 && height > 0 ? "\(width)×\(height)" : nil),
            ("Time for the run", elapsedSeconds.map(Self.durationText)),
            ("Made on", createdAt.formatted(date: .abbreviated, time: .shortened))
        ]
        return lines.compactMap { label, value in value.map { ImageFact(label: label, value: $0) } }
    }

    private nonisolated var negativePromptFact: String? {
        guard !negativePrompt.isEmpty else { return nil }
        return (guidance ?? 7.5) <= 1 ? "\(negativePrompt) (no effect at guidance 1.0)" : negativePrompt
    }

    private nonisolated var computeText: String? {
        switch computeUnits.flatMap(DiffusionComputeUnits.init(rawValue:)) {
        case .neuralEngine: "Neural Engine"
        case .gpu: "GPU"
        case nil: nil
        }
    }

    nonisolated static func guidanceText(_ guidance: Double) -> String {
        guidance.formatted(.number.precision(.fractionLength(1)))
    }

    nonisolated static func strengthText(_ strength: Float) -> String {
        Double(strength).formatted(.percent.precision(.fractionLength(0)))
    }

    nonisolated static func durationText(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated,
                                                   fractionalPart: .show(length: 1)))
    }
}
