#if os(macOS)
import Foundation
import TonamoxImageGen

// MARK: - FluxState

/// The FLUX form and its run. Owned by ImageGenState, so neither ends with a change of segment or a closed
/// window.
@Observable
final class FluxState {
    var inputs = FluxInputs()
    private(set) var isGenerating = false
    private(set) var isStopping = false
    private(set) var phaseText = ""
    var failure: FailureNotice?
    var notice: StudioNotice?

    private(set) var isEngineReady = MFluxEngine().isAvailable
    private(set) var isInstalling = false
    private(set) var installLog = ""

    @ObservationIgnored private let history: ImageHistoryModel
    @ObservationIgnored private let engine = MFluxEngine(removesMetadata: true)
    @ObservationIgnored private var generateTask: Task<Void, Never>?

    init(history: ImageHistoryModel) {
        self.history = history
    }

    var canGenerate: Bool {
        !isGenerating && isEngineReady && !inputs.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Generate

    func generate() {
        guard canGenerate else { return }
        do {
            // UInt32, like mflux's usual seeds, so a picked one stays short enough to copy.
            let seed = try SeedParser.value(inputs.seedText, as: UInt64.self)
                ?? UInt64(UInt32.random(in: 0...UInt32.max))
            start(inputs, seed: seed)
        } catch {
            failure = FailureNotice(error)
        }
    }

    /// `caption` comes from a history image: the form has no field for it.
    private func start(_ asked: FluxInputs, seed: UInt64, caption: String? = nil) {
        failure = nil
        notice = nil
        isGenerating = true
        phaseText = "Generating with seed \(seed)…"
        generateTask = Task {
            let clock = ContinuousClock()
            let began = clock.now
            do {
                let result = try await self.engine.generate(asked.request(seed: seed),
                                                           outputDirectory: ImageRunFiles.newFolder())
                let seconds = (clock.now - began) / .seconds(1)
                let used = result.seed ?? seed
                let record = asked.record(seed: used, createdAt: Date(), elapsedSeconds: seconds,
                                          caption: caption)
                self.failure = await self.history.add([NewImage(record: record, fileURL: result.fileURL)])
                    .map { FailureNotice($0) }
                self.phaseText = "1 image in \(ImageHistoryRecord.durationText(seconds)). Seed \(used)."
            } catch is CancellationError {
                self.phaseText = "Cancelled."
            } catch {
                self.phaseText = ""
                self.failure = FailureNotice(error)
            }
            self.isGenerating = false
            self.isStopping = false
            self.generateTask = nil
        }
    }

    /// mflux gets a moment to end by itself, so this can take a few seconds.
    func cancel() {
        guard let generateTask else { return }
        isStopping = true
        phaseText = "Stopping mflux…"
        generateTask.cancel()
    }

    // MARK: Repeat

    func use(_ record: ImageHistoryRecord) {
        notice = .restored(restore(record) + StudioNotice.fixedSeed(record.seed)
                           + StudioNotice.captionNotKept(record.caption))
    }

    func generateAgain(_ record: ImageHistoryRecord) {
        var missing = restore(record)
        if !isEngineReady { missing.append("Install mflux first.") }
        guard missing.isEmpty else {
            notice = .notStarted(missing)
            return
        }
        if let seed = record.seed, canGenerate {
            // Left in the form, the seed would make every later run the same image.
            inputs.seedText = ""
            start(inputs, seed: seed, caption: record.caption)
        } else {
            generate()
        }
    }

    /// Returns a line for each thing the record can't bring back.
    private func restore(_ record: ImageHistoryRecord) -> [String] {
        failure = nil
        let restored = FluxInputs.restored(from: record, keeping: inputs)
        inputs = restored.inputs
        return restored.missing
    }

    // MARK: Install

    func installMflux() async {
        isInstalling = true
        installLog = "Installing…"
        defer { isInstalling = false }
        let result = await Self.runShell("/usr/bin/env", ["uv", "tool", "install", "mflux"])
        installLog = String(result.suffix(600))
        isEngineReady = engine.isAvailable
    }

    /// Run a command, returning combined stdout+stderr. Non-sandboxed macOS only.
    private static func runShell(_ launch: String, _ args: [String]) async -> String {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: launch)
                process.arguments = args
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    cont.resume(returning: String(decoding: data, as: UTF8.self))
                } catch {
                    cont.resume(returning: "Failed to launch: \(error.localizedDescription)")
                }
            }
        }
    }
}
#endif
