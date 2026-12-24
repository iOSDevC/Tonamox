import Foundation
import OSLog
import TonamoxCore
import TonamoxImageGen
import TonamoxUI

/// Never the prompt: these lines can be read from a connected Mac.
private let runLog = Logger(subsystem: "io.iosdevc.Tonamox", category: "imageRun")

// MARK: - Generate

extension ImageGenState {
    static let preparingText = "The first run with each Compute option can take a minute or more. "
        + "Keep the app open: leaving it stops the run."

    /// The steps that would run now: with a start picture, only a share of them.
    var effectiveSteps: Int {
        inputs.request(seed: 0, startImage: start.chosen?.image).effectiveSteps
    }

    /// What has to change before a run with the chosen start picture can begin.
    var startPictureProblem: String? {
        guard start.chosen != nil else { return nil }
        guard selectedModel.supportsStartImage else {
            return "This model can't start from a picture. Remove the start picture or choose another model."
        }
        guard isImageEncoderDownloaded else {
            return "Download the image encoder, or remove the start picture."
        }
        return effectiveSteps > 0 ? nil
            : "With so few steps and so little change nothing would run. Raise the steps or \"How much to change\"."
    }

    var canGenerate: Bool {
        !isGenerating && !inputs.text.final.isEmpty && !start.isLoading && startPictureProblem == nil
    }

    func generate() {
        guard canGenerate else { return }
        do {
            launchForm(seed: try SeedParser.value(inputs.seedText, as: UInt32.self) ?? .random(in: 0...UInt32.max))
        } catch {
            show(error)
        }
    }

    private func launchForm(seed: UInt32) {
        launch(ImageRun(model: selectedModel, computeUnits: computeUnits, inputs: inputs, seed: seed,
                       source: start.chosen))
    }

    private func launch(_ run: ImageRun) {
        failure = nil
        notice = nil
        stopCause = nil
        currentRunID = run.id
        isGenerating = true
        phaseText = "Starting…"
        stepFraction = 0
        preparingSince = nil
        runLog.notice("""
            start: \(run.computeUnits.rawValue, privacy: .public), \(run.request.effectiveSteps) steps, \
            start picture \(run.source != nil), memory \(String(describing: self.memoryMode), privacy: .public)
            """)
        // Auto-Lock would send the app to the background, which ends the run.
        ScreenAwakeCoordinator.shared.setHeld(true, for: .imageRun)
        let engine = engine
        generateTask = Task {
            do {
                // A loaded chat model would compete with the pipeline, and the engine measures free memory once.
                await ModelManager.shared.evictAllAndWait()
                try Task.checkCancellation()
                let output = try await engine.generate(run.request,
                                                       outputDirectory: ImageRunFiles.newFolder()) { event in
                    Task { @MainActor in self.apply(event, of: run.id) }
                }
                await self.finish(output, of: run)
            } catch {
                self.end(run, with: error)
            }
            ScreenAwakeCoordinator.shared.setHeld(false, for: .imageRun)
            self.isGenerating = false
            self.preparingSince = nil
            self.generateTask = nil
            self.refreshDisk()
        }
    }

    func cancelGeneration() {
        stop(because: .person)
    }

    /// Background apps cannot use the GPU and are first in line for jetsam: stop at the next step and free the
    /// pipeline. A Mac can generate without a window, so there only an idle pipeline is freed.
    func enterBackground() {
        #if os(macOS)
        guard !isGenerating else { return }
        #else
        stop(because: .leftApp)
        #endif
        let engine = engine
        Task { await engine.unload() }
    }

    private func stop(because cause: ImageRunStop) {
        guard isGenerating else { return }
        stopCause = stopCause ?? cause
        generateTask?.cancel()
        // Loading can't be interrupted.
        if stopCause == .person {
            phaseText = preparingSince == nil ? "Stopping…" : "Stopping once the model is ready…"
        }
    }

    private func apply(_ event: DiffusionEvent, of runID: ImageRun.ID) {
        guard isGenerating, currentRunID == runID, stopCause == nil else { return }
        switch event {
        case .preparingModel:
            phaseText = Self.preparingText
            stepFraction = 0
            preparingSince = Date()
        case .step(let step, let total):
            endPreparing()
            phaseText = "Step \(step) of \(total)"
            stepFraction = Double(step) / Double(max(total, 1))
        case .decoding:
            phaseText = "Decoding"
            stepFraction = 1
        }
    }

    private func endPreparing() {
        guard let since = preparingSince else { return }
        preparingSince = nil
        let seconds = Date().timeIntervalSince(since)
        runLog.notice("first step \(seconds, format: .fixed(precision: 1)) s after loading began")
    }

    private func finish(_ output: DiffusionOutput, of run: ImageRun) async {
        let images = run.images(from: output)
        let elapsed = ImageHistoryRecord.durationText(output.elapsed / .seconds(1))
        runLog.notice("finished: \(images.count) images in \(elapsed, privacy: .public)")
        if let unsaved = await history.add(images, startPicturePNG: run.source?.png) { show(unsaved) }
        phaseText = "\(images.count) image\(images.count == 1 ? "" : "s") in \(elapsed). Seed \(run.seed)."
    }

    private func end(_ run: ImageRun, with error: any Error) {
        let outcome = ImageRunOutcome(error, stop: stopCause)
        runLog.notice("""
            ended: \(String(describing: outcome), privacy: .public), \(error.localizedDescription, privacy: .public)
            """)
        switch outcome {
        case .cancelled:
            phaseText = "Cancelled."
        case .interrupted:
            phaseText = ""
            notice = .interrupted(run)
        case .failed:
            phaseText = ""
            show(error)
        }
    }
}

// MARK: - Repeat

extension ImageGenState {
    /// Starts the run that leaving the app stopped, with its own inputs and seed whatever the form shows now.
    func repeatInterruptedRun() {
        guard !isGenerating, let run = notice?.interruptedRun else { return }
        guard let listed = availableModels.first(where: { $0.id == run.model.id }) else {
            failure = FailureNotice(message: "\(run.model.displayName) is no longer in the model list.",
                                    recovery: "Add it again from Find on Hugging Face, or choose another model.")
            return
        }
        if listed.id != selectedModel.id {
            guard canChangeModel else {
                failure = FailureNotice(message: "A download is running.",
                                        recovery: "Wait for it to finish, or cancel it, and generate again.")
                return
            }
            select(listed)
        }
        inputs = run.inputs
        computeUnits = run.computeUnits
        start.set(run.source)
        launch(ImageRun(model: selectedModel, computeUnits: run.computeUnits, inputs: run.inputs, seed: run.seed,
                       source: run.source))
    }

    /// Puts a history image's settings back in the form and says what could not be restored.
    func use(_ item: ImageItem) async {
        guard let outcome = await restore(item) else { return }
        notice = .restored(outcome.details + StudioNotice.fixedSeed(item.record.seed))
    }

    /// The run of a history image again, unless something it needs is gone. Its seed stays out of the form, or every
    /// later run would make the same image.
    func generateAgain(_ item: ImageItem) async {
        guard let outcome = await restore(item) else { return }
        guard outcome.canRepeat else {
            notice = .notStarted(outcome.details)
            return
        }
        if let seed = item.record.seed.flatMap(UInt32.init(exactly:)), canGenerate {
            inputs.seedText = ""
            launchForm(seed: seed)
        } else {
            generate()
        }
        // Set after the start, which clears the notice of an earlier run.
        if isGenerating, !outcome.details.isEmpty { notice = .restored(outcome.details) }
    }

    private func restore(_ item: ImageItem) async -> ImageRestoreOutcome? {
        guard canChangeModel else { return nil }
        failure = nil
        let record = item.record
        let match = selectModel(of: record)
        let restored = ImageRunInputs.restored(from: record, keeping: inputs)
        inputs = restored.inputs
        // Another model may not run on the recorded unit.
        if match == .ready || match == .notDownloaded,
           let units = record.computeUnits.flatMap(DiffusionComputeUnits.init(rawValue:)) {
            computeUnits = units
        }
        let hasStartPicture = await restoreStartPicture(of: item)
        return ImageRestoreOutcome(modelName: record.modelName, match: match,
                                   hasSameRevision: [nil, selectedModel.revision].contains(record.modelRevision),
                                   keepsHelpers: restored.keepsHelpers,
                                   lostStartPicture: record.hasStartImage && !hasStartPicture,
                                   needsImageEncoder: match == .ready && hasStartPicture && !isImageEncoderDownloaded)
    }

    private func selectModel(of record: ImageHistoryRecord) -> ImageRestoreOutcome.ModelMatch {
        guard let listed = availableModels.first(where: { $0.id == record.modelID }) else {
            return .notListed(current: title(for: selectedModel))
        }
        select(listed)
        return isDownloaded ? .ready : .notDownloaded
    }

    private func restoreStartPicture(of item: ImageItem) async -> Bool {
        guard let url = item.startImageURL else {
            start.set(nil)
            return false
        }
        return await start.load { try await StartPicture.load(contentsOf: url) }
    }
}

private extension ScreenAwakeReason {
    /// An image is being generated.
    static let imageRun = ScreenAwakeReason("imageRun")
}
