import Foundation
import TonamoxImageGen

// MARK: - ImageRunInputs

/// What the on-device form asks for, apart from the model, its compute unit and the start picture.
nonisolated struct ImageRunInputs: Equatable, Sendable {
    var text = PromptText(typed: "a lighthouse on a cliff at sunset, dramatic sky")
    var negativePrompt = ""
    var steps = 20
    var guidance = 7.5
    var seedText = ""
    var imageCount = 1
    /// How much a start picture changes.
    var strength: Float = 0.6
    /// Drawn by the app over the finished image; the model never gets it.
    var caption = ""

    /// The typed seed, when it is a valid one: every run then makes the same image.
    var fixedSeed: UInt32? {
        (try? SeedParser.value(seedText, as: UInt32.self)) ?? nil
    }

    /// At guidance 1.0 the pipeline's formula cancels the negative prompt out.
    var ignoresNegativePrompt: Bool {
        guidance <= 1
    }

    func request(seed: UInt32, startImage: DiffusionStartImage?) -> DiffusionRequest {
        DiffusionRequest(prompt: text.final, negativePrompt: negativePrompt, steps: steps,
                         guidanceScale: Float(guidance), seed: seed, imageCount: imageCount, startImage: startImage,
                         strength: strength)
    }
}

extension ImageRunInputs {
    /// The inputs that repeat `record`'s run; `current` fills what the record does not hold. When the helpers can't be
    /// read back, the text that was sent becomes the prompt, so the run stays the same.
    nonisolated static func restored(from record: ImageHistoryRecord,
                                     keeping current: ImageRunInputs) -> (inputs: ImageRunInputs, keepsHelpers: Bool) {
        let text = PromptText(typed: record.prompt, styleID: record.styleID, final: record.finalPrompt)
        var inputs = current
        inputs.text = text ?? PromptText(typed: record.finalPrompt)
        inputs.negativePrompt = record.negativePrompt
        inputs.steps = record.steps ?? current.steps
        inputs.guidance = record.guidance ?? current.guidance
        inputs.seedText = record.seed.map { String($0) } ?? ""
        inputs.imageCount = record.imageCount
        inputs.strength = record.strength ?? current.strength
        inputs.caption = record.caption ?? ""
        return (inputs, text != nil)
    }
}

// MARK: - Seed

/// A typed seed. Blank means "pick one".
nonisolated enum SeedParser {
    struct Invalid: LocalizedError, Equatable {
        let largest: String
        var errorDescription: String? { "The seed must be a whole number from 0 to \(largest)." }
        var recoverySuggestion: String? { "Leave it blank for a random seed." }
    }

    static func value<Number: FixedWidthInteger>(_ text: String, as type: Number.Type) throws -> Number? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        guard let seed = Number(trimmed) else { throw Invalid(largest: String(Number.max)) }
        return seed
    }
}

// MARK: - Restoring

/// What putting a history image's settings back led to.
nonisolated struct ImageRestoreOutcome: Equatable, Sendable {
    enum ModelMatch: Equatable, Sendable {
        case ready
        case notDownloaded
        /// The settings went to the model selected now.
        case notListed(current: String)
    }

    var modelName: String
    var match: ModelMatch
    var hasSameRevision = true
    var keepsHelpers = true
    var lostStartPicture = false
    var needsImageEncoder = false

    /// The run would use the same model and the same inputs.
    var canRepeat: Bool {
        match == .ready && !lostStartPicture && !needsImageEncoder
    }

    var details: [String] {
        var lines: [String] = []
        switch match {
        case .ready:
            if !hasSameRevision {
                lines.append("\(modelName) was updated since this image was made, so the result can differ.")
            }
        case .notDownloaded:
            lines.append("\(modelName) is not downloaded. Download it to generate with it.")
        case .notListed(let current):
            lines.append("\(modelName) is no longer in the model list. The settings are applied to \(current), which "
                         + "makes a different image.")
        }
        if lostStartPicture { lines.append("The start picture could not be read. Choose it again.") }
        if needsImageEncoder { lines.append("Download the image encoder to use the start picture.") }
        if !keepsHelpers {
            lines.append("The style and prompt helpers could not be told apart, so the full text is in the prompt.")
        }
        return lines
    }
}
