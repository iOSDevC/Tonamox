#if canImport(StableDiffusion)
import CoreGraphics
import CoreML
import Foundation
@preconcurrency import StableDiffusion

/// The real Core ML pipeline behind ``CoreMLDiffusionEngine``. Not thread-safe: the engine only touches it on
/// its serial queue.
final class StableDiffusionRunner: DiffusionPipelineRunning {
    private let pipeline: StableDiffusionPipeline

    init(resources: URL, computeUnits: DiffusionComputeUnits, reduceMemory: Bool) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = Self.mlComputeUnits(computeUnits)
        pipeline = try StableDiffusionPipeline(
            resourcesAt: resources, controlNet: [], configuration: configuration,
            disableSafety: false, reduceMemory: reduceMemory)
    }

    func load() throws {
        try pipeline.loadResources()
    }

    func generate(_ request: DiffusionRequest, seed: UInt32, startingImage: CGImage?,
                  shouldContinue: (Int, Int, Bool) -> Bool) throws -> [CGImage?] {
        let configuration = Self.configuration(for: request, seed: seed, startingImage: startingImage)
        do {
            return try pipeline.generateImages(configuration: configuration) { progress in
                shouldContinue(progress.step + 1, progress.stepCount, Self.areFinite(progress.currentLatentSamples))
            }
        } catch StableDiffusion.Encoder.Error.sampleInputShapeNotCorrect {
            throw OnDeviceImageGenError.generationFailed(
                "The model's image encoder does not take pictures of the size the model makes.")
        }
    }

    static func configuration(for request: DiffusionRequest, seed: UInt32,
                              startingImage: CGImage?) -> StableDiffusionPipeline.Configuration {
        var configuration = StableDiffusionPipeline.Configuration(prompt: request.prompt)
        configuration.negativePrompt = request.negativePrompt
        configuration.stepCount = request.steps
        configuration.guidanceScale = request.guidanceScale
        configuration.seed = seed
        configuration.imageCount = request.imageCount
        configuration.schedulerType = .dpmSolverMultistepScheduler
        if let startingImage {
            configuration.startingImage = startingImage
            configuration.strength = request.strength
        }
        return configuration
    }

    func unload() {
        pipeline.unloadResources()
    }

    static func mlComputeUnits(_ units: DiffusionComputeUnits) -> MLComputeUnits {
        switch units {
        case .neuralEngine: .cpuAndNeuralEngine
        case .gpu: .cpuAndGPU
        }
    }

    static func areFinite(_ latents: [MLShapedArray<Float32>]) -> Bool {
        latents.allSatisfy { $0.scalars.allSatisfy(\.isFinite) }
    }
}
#endif
