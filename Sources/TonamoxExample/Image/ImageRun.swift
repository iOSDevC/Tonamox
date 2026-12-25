import Foundation
import TonamoxImageGen

/// One generation as it was asked for, so it can be repeated and recorded whatever the form shows later.
struct ImageRun: Identifiable {
    let id = UUID()
    let model: CoreMLDiffusionModel
    let computeUnits: DiffusionComputeUnits
    let inputs: ImageRunInputs
    /// Chosen here and not by the engine, so a run that is interrupted can start over with it.
    let seed: UInt32
    let source: StartPicture?

    var request: DiffusionRequest {
        inputs.request(seed: seed, startImage: source?.image)
    }

    func images(from output: DiffusionOutput) -> [NewImage] {
        let finishedAt = Date()
        return output.images.enumerated().map { offset, image in
            let index = Self.indexInRun(of: image.fileURL) ?? offset
            return NewImage(record: record(imageIndex: index, createdAt: finishedAt, elapsed: output.elapsed),
                            fileURL: image.fileURL)
        }
    }

    /// The engine names each file by its place in the run; the safety checker can leave gaps.
    nonisolated static func indexInRun(of file: URL) -> Int? {
        let parts = file.deletingPathExtension().lastPathComponent.split(separator: "-")
        return parts.count > 1 ? Int(parts[1]) : nil
    }

    private func record(imageIndex: Int, createdAt: Date, elapsed: Duration) -> ImageHistoryRecord {
        ImageHistoryRecord(createdAt: createdAt, engine: .coreML, modelID: model.id, modelName: model.displayName,
                           modelRevision: model.revision, prompt: inputs.text.typed, finalPrompt: inputs.text.final,
                           styleID: inputs.text.style == .plain ? nil : inputs.text.style.rawValue,
                           negativePrompt: inputs.negativePrompt, steps: inputs.steps, guidance: inputs.guidance,
                           seed: UInt64(seed), imageIndex: imageIndex, imageCount: inputs.imageCount,
                           computeUnits: computeUnits.rawValue, width: model.imageSide, height: model.imageSide,
                           elapsedSeconds: elapsed / .seconds(1),
                           strength: source == nil ? nil : inputs.strength, hasStartImage: source != nil,
                           caption: inputs.caption)
    }
}
