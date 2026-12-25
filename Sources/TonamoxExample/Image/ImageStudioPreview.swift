#if DEBUG && targetEnvironment(simulator)
import CoreGraphics
import Foundation
import ImageIO
import TonamoxImageGen
import UniformTypeIdentifiers

/// `-tnxImageStudioPreview [scene]` shows the on-device sections that the Simulator hides, with sample data. The model
/// is only shown as downloaded, the history is a temporary folder, and Generate still says the Simulator can't run it.
enum ImageStudioPreview {
    enum Scene: String {
        /// Start picture, helpers, a text that is too long, guidance 1.0 and a full history.
        case ready
        /// The image encoder is missing.
        case encoder
        case running
        case preparing
        case interrupted
    }

    nonisolated static let launchArgument = "-tnxImageStudioPreview"
    nonisolated static let isOn = ProcessInfo.processInfo.arguments.contains(launchArgument)

    static let shown: Scene = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: launchArgument), index + 1 < arguments.count else { return .ready }
        return Scene(rawValue: arguments[index + 1]) ?? .ready
    }()

    static let store = ImageHistoryStore(directory: folder.appending(path: "ImageHistory", directoryHint: .isDirectory))
    private nonisolated static let folder = FileManager.default.temporaryDirectory
        .appending(path: "image-studio-preview-\(UUID().uuidString)", directoryHint: .isDirectory)
    private static let sampleCount = 14
    private static var isFilled = false

    /// A made-up count: the real one needs the model's vocabulary.
    nonisolated static func promptLength(of text: String) -> DiffusionPromptLength {
        DiffusionPromptLength(tokens: 2 + text.split(separator: " ").count * 3, limit: 77)
    }

    static func fillOnce(_ state: ImageGenState) async {
        guard isOn, !isFilled else { return }
        isFilled = true
        state.inputs.text = PromptText(typed: "a lighthouse on a cliff at sunset, dramatic sky, waves on the rocks",
                                       style: .photo, chips: [.lowSun, .wholeScene, .blurredBackground])
        state.inputs.negativePrompt = "people, text"
        state.inputs.caption = "Málaga, verano de 2026"
        state.inputs.guidance = shown == .ready ? 1 : 7.5
        do {
            let picture = try await StartPicture.load(png(hue: 0.08))
            if shown != .running, shown != .preparing { state.start.set(picture) }
            try await fillHistory(startPicture: picture)
        } catch {
            state.show(error)
        }
        showRun(in: state)
        await state.history.reload()
    }

    private static func showRun(in state: ImageGenState) {
        switch shown {
        case .ready, .encoder:
            return
        case .running:
            state.isGenerating = true
            state.phaseText = "Step 7 of 20"
            state.stepFraction = 0.35
        case .preparing:
            state.isGenerating = true
            state.phaseText = ImageGenState.preparingText
            state.preparingSince = Date()
        case .interrupted:
            state.notice = .interrupted(ImageRun(model: state.selectedModel, computeUnits: state.computeUnits,
                                                 inputs: state.inputs, seed: 1234, source: nil))
        }
    }

    private static func fillHistory(startPicture: StartPicture) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let now = Date()
        for index in 0..<sampleCount {
            let file = try sampleFile(index)
            try await store.save(record(index, listedAt: now), imageAt: file,
                                 startImagePNG: index < 4 ? startPicture.png : nil)
        }
    }

    private static func sampleFile(_ index: Int) throws -> URL {
        let file = folder.appending(path: "sample-\(index).png")
        try png(hue: Double(index) / Double(sampleCount)).write(to: file)
        return file
    }

    /// Runs of four, an hour apart; the last run used a model that is not in the list.
    private static func record(_ index: Int, listedAt now: Date) -> ImageHistoryRecord {
        let model = CoreMLDiffusionModel.stableDiffusion21Base
        let isListed = index < 12
        let text = PromptText(typed: "a lighthouse on a cliff at sunset", style: .photo, chips: [.lowSun, .calm])
        return ImageHistoryRecord(
            createdAt: now.addingTimeInterval(Double(-3600 * (index / 4))), engine: .coreML,
            modelID: isListed ? model.id : "hf:sample/removed",
            modelName: isListed ? model.displayName : "Sample model no longer listed", modelRevision: model.revision,
            prompt: text.typed, finalPrompt: text.final, styleID: text.style.rawValue, negativePrompt: "people, text",
            steps: 20, guidance: 7.5, seed: 3_141_592_653, imageIndex: index % 4, imageCount: 4,
            computeUnits: DiffusionComputeUnits.neuralEngine.rawValue, width: 512, height: 512, elapsedSeconds: 42.5,
            strength: index < 4 ? 0.6 : nil, caption: index % 2 == 0 ? "Málaga, verano de 2026" : nil)
    }

    /// A drawn gradient: the preview ships no picture.
    private static func png(hue: Double) throws -> Data {
        let side = 512
        let space = CGColorSpaceCreateDeviceRGB()
        let colors = [CGColor(red: hue, green: 0.55, blue: 1 - hue, alpha: 1),
                      CGColor(red: 1 - hue, green: 0.35, blue: 0.4, alpha: 1)] as CFArray
        let data = NSMutableData()
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let gradient = CGGradient(colorsSpace: space, colors: colors, locations: nil),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: side, y: side), options: [])
        guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
}
#endif
