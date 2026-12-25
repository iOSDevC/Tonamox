import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers
import TonamoxCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The pipeline the engine drives; the seam that lets tests run without model weights.
protocol DiffusionPipelineRunning: AnyObject {
    func load() throws
    /// `startingImage` is `request.startImage` at the model's size. `shouldContinue(step, total, latentsAreFinite)`
    /// runs after each 1-based step of `request.effectiveSteps`; returning `false` stops with `[]`.
    func generate(_ request: DiffusionRequest, seed: UInt32, startingImage: CGImage?,
                  shouldContinue: (Int, Int, Bool) -> Bool) throws -> [CGImage?]
    func unload()
}

/// Text-to-image, and image-to-image from a ``DiffusionRequest/startImage``, on this device with Apple's Core ML Stable
/// Diffusion (`ml-stable-diffusion`). Nothing leaves the device: the model is downloaded once
/// (``CoreMLDiffusionModel/download(progress:)``), then prompts and images stay local.
///
/// One generation runs at a time; a second concurrent call throws ``OnDeviceImageGenError/busy``. Cancelling the
/// calling task stops between denoising steps; model preparation and the final decode cannot be interrupted.
/// Moving the app to the background, or an optional ``DeviceConditions`` guard at its block level, stops it the
/// same way and throws `GenerationInterrupted`. The Simulator cannot run it
/// (``OnDeviceImageGenError/simulatorUnsupported``).
public final class CoreMLDiffusionEngine: Sendable {
    typealias RunnerFactory = @Sendable (_ resources: URL, _ computeUnits: DiffusionComputeUnits,
                                         _ reduceMemory: Bool) throws -> any DiffusionPipelineRunning

    private let model: CoreMLDiffusionModel
    private let computeUnits: DiffusionComputeUnits
    private let memoryMode: DiffusionMemoryMode
    private let resourcesOverride: URL?
    private let makeRunner: RunnerFactory?
    private let availableMemory: @Sendable () -> Int?
    private let runsInSimulator: Bool
    private let unknownMemoryMeansExhausted: Bool
    private let deviceGuard: DeviceConditions?
    /// `nil` uses `BackgroundLifecycle.shared`, which can only be read on the main actor.
    private let appLifecycle: BackgroundLifecycle?
    // `generateImages` blocks for seconds to minutes; it must not occupy the cooperative pool.
    private let queue = DispatchQueue(label: "dev.auralocal.imagegen.coreml", qos: .userInitiated)
    private let slot = RunnerSlot()
    private let isBusy = Mutex(false)

    /// `deviceGuard` is checked before the run and every ``DeviceConditions/checkInterval`` denoising steps; `nil`
    /// (the default) is off.
    public convenience init(model: CoreMLDiffusionModel = .stableDiffusion21Base,
                            computeUnits: DiffusionComputeUnits = .neuralEngine,
                            memoryMode: DiffusionMemoryMode = .automatic,
                            deviceGuard: DeviceConditions? = nil) {
        self.init(model: model, computeUnits: computeUnits, memoryMode: memoryMode, resourcesDirectory: nil,
                  makeRunner: Self.platformRunnerFactory,
                  availableMemory: { HardwareProfile.availableMemoryBytes() }, deviceGuard: deviceGuard)
    }

    init(model: CoreMLDiffusionModel, computeUnits: DiffusionComputeUnits, memoryMode: DiffusionMemoryMode,
         resourcesDirectory: URL?, makeRunner: RunnerFactory?, availableMemory: @escaping @Sendable () -> Int?,
         runsInSimulator: Bool = CoreMLDiffusionEngine.isSimulatorBuild,
         unknownMemoryMeansExhausted: Bool = CoreMLDiffusionEngine.unknownMemoryIsJetsamLimit,
         deviceGuard: DeviceConditions? = nil, lifecycle: BackgroundLifecycle? = nil) {
        self.model = model
        self.computeUnits = computeUnits
        self.memoryMode = memoryMode
        self.resourcesOverride = resourcesDirectory
        self.makeRunner = makeRunner
        self.availableMemory = availableMemory
        self.runsInSimulator = runsInSimulator
        self.unknownMemoryMeansExhausted = unknownMemoryMeansExhausted
        self.deviceGuard = deviceGuard
        self.appLifecycle = lifecycle
    }

    /// Why this engine cannot run here whatever is downloaded: ``OnDeviceImageGenError/unsupportedPlatform``
    /// (visionOS) or ``OnDeviceImageGenError/simulatorUnsupported``; `nil` on an iPhone, iPad or Mac.
    public var unavailability: OnDeviceImageGenError? {
        if makeRunner == nil { return .unsupportedPlatform }
        if runsInSimulator { return .simulatorUnsupported }
        return nil
    }

    /// `false` where ``unavailability`` is set or when the model is not downloaded.
    public var isReady: Bool {
        unavailability == nil && model.isDownloaded(at: resources)
    }

    /// Generates `request.imageCount` images and writes each as `image-<index>.png` into `outputDirectory`
    /// (default: a new temporary folder). A file already there is never overwritten: a later run into the same folder
    /// writes `image-<index>-2.png`, then `-3`. `onEvent` is called on a background queue.
    public func generate(_ request: DiffusionRequest, outputDirectory: URL? = nil,
                         onEvent: @escaping @Sendable (DiffusionEvent) -> Void = { _ in }) async throws
        -> DiffusionOutput {
        try request.validate()
        if let unavailability { throw unavailability }
        guard let makeRunner else { throw OnDeviceImageGenError.unsupportedPlatform }
        let resources = resources
        // Re-checked every call: the files can be deleted between runs.
        guard model.isDownloaded(at: resources) else {
            throw OnDeviceImageGenError.modelNotDownloaded(sizeBytes: model.approximateDownloadBytes)
        }
        try checkStartImage(of: request, at: resources)
        let acquired = isBusy.withLock { busy -> Bool in
            guard !busy else { return false }
            busy = true
            return true
        }
        guard acquired else { throw OnDeviceImageGenError.busy }
        defer { isBusy.withLock { $0 = false } }

        let seed = request.seed ?? UInt32.random(in: 0...UInt32.max)
        let directory = outputDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("auraimagegen-\(UUID().uuidString)", isDirectory: true)
        let cancelled = CancellationFlag()
        let runGuard = try await guardRun(cancelled)
        defer { Task { @MainActor in runGuard.appLifecycle.unregister(runGuard.registration) } }
        let job = Job(request: request, seed: seed, resources: resources, directory: directory,
                      startReading: runGuard.startReading, guardState: runGuard.guardState)
        let clock = ContinuousClock()
        let start = clock.now
        let images = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<[ImageGenResult], any Error>) in
                queue.async { [self] in
                    continuation.resume(with: Result {
                        try run(job, makeRunner: makeRunner, cancelled: cancelled, onEvent: onEvent)
                    })
                }
            }
        } onCancel: {
            cancelled.set()
        }
        return DiffusionOutput(images: images, seed: seed, steps: request.steps, elapsed: clock.now - start)
    }

    private func checkStartImage(of request: DiffusionRequest, at resources: URL) throws {
        guard request.startImage != nil else { return }
        guard let encoderBytes = model.imageEncoderBytes else { throw OnDeviceImageGenError.startImageUnsupported }
        guard model.isImageEncoderDownloaded(at: resources) else {
            throw OnDeviceImageGenError.imageEncoderNotDownloaded(sizeBytes: encoderBytes)
        }
    }

    /// Frees the pipeline. Waits for a running generation; the next call reloads (seconds once compiled).
    public func unload() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [slot] in
                slot.runner?.unload()
                slot.runner = nil
                continuation.resume()
            }
        }
    }

    // MARK: Queue work

    private struct Job: Sendable {
        let request: DiffusionRequest
        let seed: UInt32
        let resources: URL
        let directory: URL
        /// The device-guard reading taken on the main actor when the run began; its battery is reused per step.
        let startReading: DeviceConditions.Reading?
        let guardState: DeviceConditionsCheck?
    }

    private struct RunGuard: Sendable {
        let appLifecycle: BackgroundLifecycle
        let registration: UUID
        let startReading: DeviceConditions.Reading?
        let guardState: DeviceConditionsCheck?
    }

    /// On the main actor: refuses to start in the background or on a blocked device, and registers the run so
    /// backgrounding stops it.
    private func guardRun(_ cancelled: CancellationFlag) async throws -> RunGuard {
        try await MainActor.run { [appLifecycle, deviceGuard] in
            let lifecycle = appLifecycle ?? .shared
            lifecycle.startObserving()
            if lifecycle.isPaused {
                throw GenerationInterrupted(reason: .appBackgrounded, partialText: "")
            }
            var state = deviceGuard.map(DeviceConditionsCheck.init)
            let reading = deviceGuard?.currentReading()
            if let reading, let blocked = state?.evaluate(reading) {
                throw GenerationInterrupted(reason: .deviceConditions(blocked), partialText: "")
            }
            let registration = lifecycle.register { cancelled.set($0) }
            return RunGuard(appLifecycle: lifecycle, registration: registration, startReading: reading,
                            guardState: state)
        }
    }

    /// Runs on `queue` only.
    private func run(_ job: Job, makeRunner: RunnerFactory, cancelled: CancellationFlag,
                     onEvent: @Sendable (DiffusionEvent) -> Void) throws -> [ImageGenResult] {
        try cancelled.throwIfSet()
        let startingImage = try job.request.startImage?.prepared(side: model.imageSide)
        let runner = try loadedRunner(job, makeRunner: makeRunner, onEvent: onEvent)
        // Loading can take minutes; do not start encoding the prompt for a run that was stopped meanwhile.
        try cancelled.throwIfSet()
        let request = job.request
        var nonFiniteStep: Int?
        var guardState = job.guardState
        let images: [CGImage?]
        do {
            images = try runner.generate(
                request, seed: job.seed, startingImage: startingImage
            ) { step, total, latentsAreFinite in
                guard !cancelled.isSet else { return false }
                // NaN latents only ever decode to a black image; stop instead of finishing the run.
                guard latentsAreFinite else {
                    nonFiniteStep = step
                    return false
                }
                if let policy = deviceGuard, let start = job.startReading,
                   let blocked = guardState?.tick({ policy.reading(batteryFrom: start) }) {
                    cancelled.set(.deviceConditions(blocked))
                    return false
                }
                onEvent(.step(step, of: total))
                if step == total { onEvent(.decoding) }
                return true
            }
        } catch let error as OnDeviceImageGenError {
            releaseStages(of: runner)
            throw error
        } catch {
            releaseStages(of: runner)
            throw OnDeviceImageGenError.generationFailed(error.localizedDescription)
        }
        if images.isEmpty {
            releaseStages(of: runner)
            if let nonFiniteStep {
                let hardware = computeUnits.hardwareName
                throw OnDeviceImageGenError.generationFailed(
                    "The model produced invalid values (NaN) at step \(nonFiniteStep) on \(hardware).")
            }
            try cancelled.throwIfSet()
            throw OnDeviceImageGenError.generationFailed("The pipeline returned no images.")
        }
        let results = try Self.writeImages(images, seed: job.seed, in: job.directory)
        if results.isEmpty { throw OnDeviceImageGenError.filteredBySafetyChecker }
        return results
    }

    /// The loaded runner, creating and loading it under the memory gate on first use or after ``unload()``. One created
    /// before the image encoder was downloaded has none, so a start image replaces it; one that only made room for text
    /// is checked again before its first start image.
    private func loadedRunner(_ job: Job, makeRunner: RunnerFactory,
                              onEvent: @Sendable (DiffusionEvent) -> Void) throws -> any DiffusionPipelineRunning {
        let hasStartImage = job.request.startImage != nil
        if let runner = slot.runner {
            if !hasStartImage || slot.hasRoomForImageEncoder { return runner }
            if slot.hasImageEncoder {
                try Self.checkMemory(availableBytes: availableMemory(),
                                     requiredBytes: Self.requiredMemoryBytes(for: model, withImageEncoder: true),
                                     unknownMeansExhausted: unknownMemoryMeansExhausted)
                slot.hasRoomForImageEncoder = true
                return runner
            }
            runner.unload()
            slot.runner = nil
        }
        let hasImageEncoder = model.isImageEncoderDownloaded(at: job.resources)
        let available = availableMemory()
        // Resident mode holds every stage on disk, whatever the first run asks for.
        let mode = Self.resolvedMemoryMode(
            memoryMode, availableBytes: available,
            requiredBytes: Self.requiredMemoryBytes(for: model, withImageEncoder: hasImageEncoder))
        let countsImageEncoder = hasImageEncoder && (mode == .resident || hasStartImage)
        try Self.checkMemory(availableBytes: available,
                             requiredBytes: Self.requiredMemoryBytes(for: model, withImageEncoder: countsImageEncoder),
                             unknownMeansExhausted: unknownMemoryMeansExhausted)
        onEvent(.preparingModel)
        do {
            let runner = try makeRunner(job.resources, computeUnits, mode == .lowMemory)
            try runner.load()
            slot.runner = runner
            slot.reducesMemory = mode == .lowMemory
            slot.hasImageEncoder = hasImageEncoder
            slot.hasRoomForImageEncoder = countsImageEncoder
            return runner
        } catch let error as OnDeviceImageGenError {
            throw error
        } catch {
            throw OnDeviceImageGenError.modelLoadFailed(error.localizedDescription)
        }
    }

    /// A stopped or failed low-memory run can leave a stage (often the Unet) loaded; the pipeline only frees it
    /// after a completed run.
    private func releaseStages(of runner: any DiffusionPipelineRunning) {
        if slot.reducesMemory { runner.unload() }
    }

    // MARK: Policy (pure)

    private var resources: URL {
        resourcesOverride ?? model.resourcesDirectory
    }

    /// Estimated peak: weights × ``ModelKind/diffusion`` multiplier. Low-memory mode never holds the image encoder
    /// during text-to-image.
    static func requiredMemoryBytes(for model: CoreMLDiffusionModel, withImageEncoder: Bool = false) -> Int {
        let weights = model.approximateDownloadBytes + (withImageEncoder ? model.imageEncoderBytes ?? 0 : 0)
        let gigabytes = HardwareAnalyzer.peakMemoryGB(forWeightsBytes: Int(weights), kind: .diffusion)
        return Int(gigabytes * 1_073_741_824)
    }

    /// Throws when the estimated peak does not fit. `availableBytes == nil` throws too when
    /// `unknownMeansExhausted`: iOS reports unknown when the app is already at its jetsam limit.
    static func checkMemory(availableBytes: Int?, requiredBytes: Int, unknownMeansExhausted: Bool) throws {
        switch availableBytes {
        case .some(let available) where available < requiredBytes:
            throw OnDeviceImageGenError.insufficientMemory(requiredBytes: Int64(requiredBytes),
                                                           availableBytes: Int64(available))
        case .none where unknownMeansExhausted:
            throw OnDeviceImageGenError.insufficientMemory(requiredBytes: Int64(requiredBytes), availableBytes: 0)
        default:
            return
        }
    }

    /// `.automatic` keeps the models resident only with twice the estimated peak free; unknown memory is treated
    /// as tight.
    static func resolvedMemoryMode(_ mode: DiffusionMemoryMode, availableBytes: Int?,
                                   requiredBytes: Int) -> DiffusionMemoryMode {
        switch mode {
        case .resident, .lowMemory:
            return mode
        case .automatic:
            guard let availableBytes else { return .lowMemory }
            return availableBytes >= 2 * requiredBytes ? .resident : .lowMemory
        }
    }

    /// The Simulator has no Neural Engine, and on the CPU this model's latents are NaN from the first step.
    static var isSimulatorBuild: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    /// On a Mac (Catalyst included) `nil` is not a jetsam signal; on iPhone and iPad it means the app is at its limit.
    static var unknownMemoryIsJetsamLimit: Bool {
        #if os(macOS) || targetEnvironment(macCatalyst)
        false
        #else
        true
        #endif
    }

    private static var platformRunnerFactory: RunnerFactory? {
        #if canImport(StableDiffusion)
        return { resources, computeUnits, reduceMemory in
            try StableDiffusionRunner(resources: resources, computeUnits: computeUnits, reduceMemory: reduceMemory)
        }
        #else
        return nil
        #endif
    }

    // MARK: Output

    /// Writes `images` (`nil` where the safety checker removed one) under one tag, the first the folder has free.
    static func writeImages(_ images: [CGImage?], seed: UInt32, in directory: URL) throws -> [ImageGenResult] {
        let encoded = try images.map { image in try image.map { try pngData(of: $0) } }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var run = 1
        var files = try writeFiles(encoded, tag: "", in: directory)
        while files == nil {
            run += 1
            files = try writeFiles(encoded, tag: "-\(run)", in: directory)
        }
        return zip(images, files ?? []).compactMap { image, file in
            guard let image, let file else { return nil }
            return ImageGenResult(image: makePlatformImage(image), fileURL: file, seed: UInt64(seed))
        }
    }

    /// `nil`, with nothing left behind, when one of the names is taken. The exclusive create covers other writers too.
    private static func writeFiles(_ encoded: [Data?], tag: String, in directory: URL) throws -> [URL?]? {
        var written: [URL] = []
        do {
            return try encoded.enumerated().map { index, data in
                guard let data else { return nil }
                let file = directory.appendingPathComponent("image-\(index)\(tag).png")
                written.append(file)
                try data.write(to: file, options: .withoutOverwriting)
                return file
            }
        } catch {
            let isTaken = (error as? CocoaError)?.code == .fileWriteFileExists
            // The last name is the one that failed: another file when it was taken, else what is left of ours.
            let ours = isTaken ? Array(written.dropLast()) : written
            ours.forEach { try? FileManager.default.removeItem(at: $0) }
            if isTaken { return nil }
            throw OnDeviceImageGenError.generationFailed("Could not write the images: \(error.localizedDescription)")
        }
    }

    static func pngData(of image: CGImage, metadata: CGImageMetadata? = nil) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw OnDeviceImageGenError.generationFailed("Could not create a PNG.")
        }
        CGImageDestinationAddImageAndMetadata(destination, image, metadata, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw OnDeviceImageGenError.generationFailed("Could not encode a PNG.")
        }
        return data as Data
    }

    static func makePlatformImage(_ image: CGImage) -> PlatformImage {
        #if canImport(UIKit)
        UIImage(cgImage: image)
        #else
        NSImage(cgImage: image, size: .zero)
        #endif
    }
}

// MARK: - Confinement helpers

/// The loaded pipeline. Unchecked because it is confined to the engine's serial `queue`.
private final class RunnerSlot: @unchecked Sendable {
    var runner: (any DiffusionPipelineRunning)?
    var reducesMemory = false
    /// `VAEEncoder.mlmodelc` was on disk when the runner was created.
    var hasImageEncoder = false
    /// The memory check that admitted the runner counted the image encoder.
    var hasRoomForImageEncoder = false
}

/// Set by the task's cancellation handler, the background lifecycle or the device guard; read by the pipeline's
/// step callback on the queue. The first stop wins.
private final class CancellationFlag: Sendable {
    private struct Status {
        var isSet = false
        var reason: GenerationInterrupted.Trigger?
    }

    private let stop = Mutex(Status())

    /// `reason == nil` is the caller cancelling.
    func set(_ reason: GenerationInterrupted.Trigger? = nil) {
        stop.withLock {
            guard !$0.isSet else { return }
            $0 = Status(isSet: true, reason: reason)
        }
    }

    var isSet: Bool {
        stop.withLock { $0.isSet }
    }

    /// `GenerationInterrupted` when the lifecycle or the guard stopped the run, `CancellationError` when the caller did.
    func throwIfSet() throws {
        let current = stop.withLock { $0 }
        guard current.isSet else { return }
        if let reason = current.reason {
            throw GenerationInterrupted(reason: reason, partialText: "")
        }
        throw CancellationError()
    }
}
