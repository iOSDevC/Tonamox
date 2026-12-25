import Foundation
import TonamoxImageGen

/// What the FLUX form asks for. An ungated, pre-quantized schnell by default, so a first run needs no Hugging Face
/// login.
nonisolated struct FluxInputs: Equatable, Sendable {
    /// FLUX works in 16 px steps; the limits are this screen's own.
    static let sideRange = 256...2048
    static let sideStep = 64
    private static let sideUnit = 16

    var prompt = "a red fox in snow, cinematic lighting, highly detailed"
    var model = "dhairyashil/FLUX.1-schnell-mflux-4bit"
    var baseModel = "schnell"
    var steps = 4
    var width = 1024
    var height = 1024
    var seedText = ""
    var lowRAM = false
    var loras: [LoRA] = []

    func request(seed: UInt64) -> ImageGenRequest {
        ImageGenRequest(prompt: prompt, model: model, baseModel: baseModel.isEmpty ? nil : baseModel, steps: steps,
                        seed: seed, width: width, height: height,
                        quantize: nil,   // the default repo is already quantized
                        lowRAM: lowRAM, loras: loras)
    }

    func record(seed: UInt64, createdAt: Date, elapsedSeconds: Double,
                caption: String? = nil) -> ImageHistoryRecord {
        ImageHistoryRecord(createdAt: createdAt, engine: .flux, modelID: model, modelName: modelLabel, prompt: prompt,
                           finalPrompt: prompt, steps: steps, seed: seed, width: width, height: height,
                           elapsedSeconds: elapsedSeconds, caption: caption)
    }

    /// The history has no field for the architecture or the adapters, so its model name carries them.
    var modelLabel: String {
        let base = baseModel.isEmpty ? "" : " (\(baseModel))"
        return model + base + (loras.isEmpty ? "" : Self.loraMark + String(loras.count))
    }

    private static let loraMark = " + LoRA × "

    /// The inputs of `record`, with a line for each thing it can't bring back.
    static func restored(from record: ImageHistoryRecord,
                         keeping current: FluxInputs) -> (inputs: FluxInputs, missing: [String]) {
        var inputs = current
        var missing: [String] = []
        inputs.prompt = record.finalPrompt
        inputs.model = record.modelID
        inputs.steps = record.steps ?? current.steps
        inputs.seedText = record.seed.map { String($0) } ?? ""
        if isValid(side: record.width), isValid(side: record.height) {
            inputs.width = record.width
            inputs.height = record.height
        } else {
            missing.append("The size \(record.width)×\(record.height) is not one this screen offers.")
        }
        inputs.loras = []
        if record.modelName.contains(loraMark) {
            missing.append("LoRA files are not kept in the history. Add them again to get the same image.")
        }
        if let base = ["schnell", "dev"].first(where: { record.modelName.contains(" (\($0))") }) {
            inputs.baseModel = base
        } else {
            missing.append("The architecture was not recorded. Check it before generating.")
        }
        return (inputs, missing)
    }

    private static func isValid(side: Int) -> Bool {
        sideRange.contains(side) && side.isMultiple(of: sideUnit)
    }
}
