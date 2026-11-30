#if DEBUG
import AVFoundation
import BackgroundTasks
import Darwin
import Foundation
@preconcurrency import LocalLLMClientLlamaC
import Network
import os
import TerminalBridgeKit
import TonamoxCore
import UIKit

/// DEBUG measurement spike (-tnxBgAudioSpike): calls llama.cpp directly so TonamoxServer, ModelManager and
/// PauseHandler never gate it.
enum BackgroundAudioSpike {
    static let launchArgument = "-tnxBgAudioSpike"
    static let modelArgument = "-tnxBgAudioSpikeModel"
    static let port: UInt16 = 47831

    private static var running: SpikeController?

    static func startIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains(launchArgument), running == nil else { return }
        let substring = arguments.firstIndex(of: modelArgument)
            .flatMap { index in arguments.indices.contains(index + 1) ? arguments[index + 1] : nil }
        let spike = SpikeController(modelSubstring: substring)
        running = spike
        spike.start()
    }
}

// MARK: - Controller

@MainActor
final class SpikeController {
    private static let prompt = "Count from one to fifty in words, separated by commas."
    private static let maxNewTokens: Int32 = 32

    private let modelSubstring: String?
    private let startedAt = Date.now
    private let audio = SpikeAudio()
    private let llama = SpikeLlama()
    private var server: SpikeHTTPServer?
    private var observers: [NSObjectProtocol] = []
    private var modelFile: URL?
    private var modelMatches: [String] = []
    private var enteredBackgroundAt: Date?
    private var enteredBackgroundCount = 0
    private var memoryWarnings = 0
    private var requestCount = 0
    private var isGenerating = false
    private var generationStartedAt: Date?
    private var lastGeneration: [String: Any]?
    /// Mirrors the llama queue's state after each `/gen` (`true` = GPU), so `/ping` never waits on a running decode.
    private var loadedMode: Bool?

    init(modelSubstring: String?) {
        self.modelSubstring = modelSubstring
    }

    func start() {
        SpikeLog.event("launch", ["pid": Int(getpid()), "modelSubstring": SpikeJSON.nullable(modelSubstring),
                                  "applicationState": applicationStateName()])
        resolveModel()
        observeLifecycle()
        // The process-wide Metal device starts on first registry access; do that here, in the foreground.
        llama.prepare()
        audio.start()
        let listener = SpikeHTTPServer(port: BackgroundAudioSpike.port) { @MainActor [weak self] route in
            guard let self else { return SpikeResponse.json(503, ["ok": false, "error": "spike stopped"]) }
            return await self.respond(to: route)
        }
        server = listener
        listener.start()
    }

    // MARK: Model

    private func resolveModel() {
        guard let modelSubstring, !modelSubstring.isEmpty else {
            SpikeLog.event("model", ["found": false, "error": "no \(BackgroundAudioSpike.modelArgument) given"])
            return
        }
        let roots = [URL.documentsDirectory] + DownloadedModels.modelsDirectories
        let needle = modelSubstring.lowercased()
        let matches = roots.flatMap(SpikeFiles.ggufFiles(under:))
            .filter { $0.lastPathComponent.lowercased().contains(needle) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        modelMatches = matches.map(\.lastPathComponent)
        modelFile = matches.first
        SpikeLog.event("model", [
            "found": modelFile != nil,
            "name": SpikeJSON.nullable(modelFile?.lastPathComponent),
            "matches": modelMatches,
            "roots": roots.map { $0.path(percentEncoded: false) },
        ])
    }

    // MARK: Lifecycle

    private func observeLifecycle() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIApplication.didEnterBackgroundNotification,
            UIApplication.willEnterForegroundNotification,
            UIApplication.didBecomeActiveNotification,
            UIApplication.willResignActiveNotification,
            UIApplication.didReceiveMemoryWarningNotification,
            UIApplication.willTerminateNotification,
            UIApplication.protectedDataWillBecomeUnavailableNotification,
            UIApplication.protectedDataDidBecomeAvailableNotification,
            ProcessInfo.thermalStateDidChangeNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let noteName = note.name
                MainActor.assumeIsolated { self?.lifecycleChanged(noteName) }
            }
        }
    }

    private func lifecycleChanged(_ name: Notification.Name) {
        switch name {
        case UIApplication.didEnterBackgroundNotification:
            enteredBackgroundAt = Date.now
            enteredBackgroundCount += 1
        case UIApplication.willEnterForegroundNotification:
            enteredBackgroundAt = nil
            audio.ensurePlaying(reason: "will-enter-foreground")
        case UIApplication.didBecomeActiveNotification:
            audio.ensurePlaying(reason: "did-become-active")
        case UIApplication.didReceiveMemoryWarningNotification:
            memoryWarnings += 1
        default:
            break
        }
        SpikeLog.event("lifecycle", ["name": name.rawValue, "applicationState": applicationStateName(),
                                     "backgroundTimeRemaining": backgroundTimeRemaining(),
                                     "memory": SpikeMemory.snapshot()])
    }

    // MARK: Routes

    private func respond(to route: SpikeRoute) async -> SpikeResponse {
        requestCount += 1
        SpikeLog.event("request", ["route": route.name, "applicationState": applicationStateName()])
        switch route {
        case .ping:
            return SpikeResponse.json(200, pingBody())
        case .generate(let gpu):
            return await generate(gpu: gpu)
        case .notFound(let target):
            return SpikeResponse.json(404, ["ok": false, "error": "not found", "target": target])
        case .tooLarge:
            return SpikeResponse.json(431, ["ok": false, "error": "request header over 8 KB"])
        }
    }

    private func generate(gpu: Bool) async -> SpikeResponse {
        guard !isGenerating else {
            SpikeLog.event("gen", ["gpu": gpu, "ok": false, "error": "busy"])
            return SpikeResponse.json(409, ["ok": false, "error": "busy"])
        }
        guard let modelFile else {
            let body: [String: Any] = ["ok": false, "error": "no model found", "matches": modelMatches,
                                       "modelSubstring": SpikeJSON.nullable(modelSubstring)]
            SpikeLog.event("gen", body)
            return SpikeResponse.json(503, body)
        }
        isGenerating = true
        generationStartedAt = Date.now
        defer {
            isGenerating = false
            generationStartedAt = nil
        }
        let stateAtStart = applicationStateName()
        SpikeLog.event("gen-start", ["gpu": gpu, "applicationState": stateAtStart, "memory": SpikeMemory.snapshot()])
        let outcome = await llama.generate(model: modelFile, gpu: gpu, prompt: Self.prompt,
                                           maxNewTokens: Self.maxNewTokens)
        loadedMode = outcome.loadedGPU
        var body = outcome.json()
        body["applicationStateAtStart"] = stateAtStart
        body["applicationStateAtEnd"] = applicationStateName()
        body["memory"] = SpikeMemory.snapshot()
        lastGeneration = ["endpoint": "/gen?gpu=\(gpu ? 1 : 0)", "at": SpikeLog.timestamp(), "result": body]
        SpikeLog.event("gen", body)
        return SpikeResponse.json(outcome.ok ? 200 : 500, body)
    }

    private func pingBody() -> [String: Any] {
        let now = Date.now
        let listener = server?.snapshot()
        return [
            "ok": true,
            "pid": Int(getpid()),
            "uptimeSeconds": SpikeJSON.rounded(now.timeIntervalSince(startedAt)),
            "applicationState": applicationStateName(),
            "secondsInBackground": SpikeJSON.nullable(enteredBackgroundAt.map {
                SpikeJSON.rounded(now.timeIntervalSince($0))
            }),
            "enteredBackgroundCount": enteredBackgroundCount,
            "memoryWarnings": memoryWarnings,
            "requests": requestCount,
            "generating": isGenerating,
            "generatingForSeconds": SpikeJSON.nullable(generationStartedAt.map {
                SpikeJSON.rounded(now.timeIntervalSince($0))
            }),
            "audio": audio.status(),
            "supportedResourcesGPU": SpikeJSON.nullable(supportedResourcesGPU()),
            "backgroundTimeRemaining": backgroundTimeRemaining(),
            "thermalState": SpikeJSON.thermalStateName(ProcessInfo.processInfo.thermalState),
            "model": [
                "name": SpikeJSON.nullable(modelFile?.lastPathComponent),
                "matches": modelMatches,
                "mode": SpikeJSON.nullable(loadedMode.map { $0 ? "gpu" : "cpu" }),
                "loaded": loadedMode != nil,
            ] as [String: Any],
            "last": SpikeJSON.nullable(lastGeneration),
            "listenerState": SpikeJSON.nullable(listener?.state),
            "listenerRestarts": listener?.restarts ?? 0,
            "listenerLastError": SpikeJSON.nullable(listener?.lastError),
            "memory": SpikeMemory.snapshot(),
        ]
    }

    private func applicationStateName() -> String {
        switch UIApplication.shared.applicationState {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
    }

    /// `greatestFiniteMagnitude` (no limit: foreground, or an active background mode) is reported as "unlimited".
    private func backgroundTimeRemaining() -> Any {
        let remaining = UIApplication.shared.backgroundTimeRemaining
        return remaining > 1e9 ? "unlimited" : SpikeJSON.rounded(remaining)
    }

    private func supportedResourcesGPU() -> Bool? {
        if #available(iOS 26.0, *) {
            return BGTaskScheduler.supportedResources.contains(.gpu)
        }
        return nil
    }
}

// MARK: - Silent audio

@MainActor
final class SpikeAudio {
    private static let sampleRate: UInt32 = 44_100
    private static let silentSeconds: UInt32 = 1

    private var player: AVAudioPlayer?
    private var observers: [NSObjectProtocol] = []
    private var interruptions = 0
    private var suspensions = 0
    private var restartsAfterStop = 0
    private var resets = 0
    private var lastEvent = "none"
    private var lastInterruptionReason: String?

    func start() {
        observe()
        activateAndPlay(reason: "start")
    }

    func status() -> [String: Any] {
        ["playing": player?.isPlaying ?? false, "interruptions": interruptions, "suspensions": suspensions,
         "restartsAfterStop": restartsAfterStop, "resets": resets, "lastEvent": lastEvent,
         "lastInterruptionReason": SpikeJSON.nullable(lastInterruptionReason),
         "category": AVAudioSession.sharedInstance().category.rawValue]
    }

    /// Restarts the loop when something stopped it without a matching `.ended` interruption.
    func ensurePlaying(reason: String) {
        guard player?.isPlaying != true else { return }
        restartsAfterStop += 1
        activateAndPlay(reason: reason)
    }

    private func activateAndPlay(reason: String) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let silent = try player ?? makePlayer()
            silent.numberOfLoops = -1
            player = silent
            let playing = silent.play()
            record("play", ["reason": reason, "playing": playing])
        } catch {
            record("play-failed", ["reason": reason, "error": String(describing: error)])
        }
    }

    private func makePlayer() throws -> AVAudioPlayer {
        let silent = try AVAudioPlayer(data: Self.silentWAV())
        silent.volume = 0
        silent.prepareToPlay()
        return silent
    }

    private func observe() {
        let center = NotificationCenter.default
        let interruption = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                              queue: .main) { [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            let reasonValue = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
            MainActor.assumeIsolated {
                self?.interrupted(typeValue: typeValue, optionsValue: optionsValue, reasonValue: reasonValue)
            }
        }
        let reset = center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil,
                                       queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mediaServicesReset() }
        }
        let route = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                                       queue: .main) { [weak self] note in
            let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated { self?.routeChanged(reasonValue: reasonValue) }
        }
        observers = [interruption, reset, route]
    }

    private func routeChanged(reasonValue: UInt?) {
        record("route-change", ["reason": SpikeJSON.nullable(reasonValue)])
        // Our own setCategory posts .categoryChange; restarting on it could loop if play keeps failing.
        guard reasonValue != AVAudioSession.RouteChangeReason.categoryChange.rawValue else { return }
        ensurePlaying(reason: "route-change")
    }

    private func interrupted(typeValue: UInt?, optionsValue: UInt?, reasonValue: UInt?) {
        let type = typeValue.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
        switch type {
        case .began?:
            interruptions += 1
            let reason = Self.interruptionReasonName(reasonValue)
            lastInterruptionReason = reason
            record("interruption-began", ["playing": player?.isPlaying ?? false, "reason": reason])
            if reasonValue == Self.appWasSuspendedRawValue {
                suspensions += 1
                activateAndPlay(reason: "resumed-after-suspension")
            }
        case .ended?:
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0).contains(.shouldResume)
            record("interruption-ended", ["shouldResume": shouldResume])
            // Restarted even without shouldResume: the spike measures how long the loop can be kept alive.
            activateAndPlay(reason: "interruption-ended")
        default:
            record("interruption-unknown", ["type": SpikeJSON.nullable(typeValue)])
        }
    }

    private func mediaServicesReset() {
        resets += 1
        // Every AVAudioPlayer is invalid after a reset, so a new one is built.
        player = nil
        record("media-services-reset", [:])
        activateAndPlay(reason: "media-services-reset")
    }

    private func record(_ event: String, _ fields: [String: Any]) {
        lastEvent = event
        var line = fields
        line["event"] = event
        line["playing"] = player?.isPlaying ?? false
        line["interruptions"] = interruptions
        SpikeLog.event("audio", line)
    }

    /// `.appWasSuspended` by value: the case is deprecated and the SDK says iOS 16+ no longer sends it.
    private static let appWasSuspendedRawValue: UInt = 1

    private static func interruptionReasonName(_ value: UInt?) -> String {
        guard let value else { return "absent" }
        switch AVAudioSession.InterruptionReason(rawValue: value) {
        case .default?: return "default"
        case .builtInMicMuted?: return "builtInMicMuted"
        case .routeDisconnected?: return "routeDisconnected"
        default: return value == appWasSuspendedRawValue ? "appWasSuspended" : "raw-\(value)"
        }
    }

    /// One second of 16-bit mono silence as an in-memory WAV file.
    private static func silentWAV() -> Data {
        let dataSize = sampleRate * silentSeconds * 2
        var wav = Data()
        wav.append(contentsOf: Array("RIFF".utf8))
        appendLittleEndian(36 + dataSize, to: &wav)
        wav.append(contentsOf: Array("WAVEfmt ".utf8))
        appendLittleEndian(UInt32(16), to: &wav)
        appendLittleEndian(UInt16(1), to: &wav)
        appendLittleEndian(UInt16(1), to: &wav)
        appendLittleEndian(sampleRate, to: &wav)
        appendLittleEndian(sampleRate * 2, to: &wav)
        appendLittleEndian(UInt16(2), to: &wav)
        appendLittleEndian(UInt16(16), to: &wav)
        wav.append(contentsOf: Array("data".utf8))
        appendLittleEndian(dataSize, to: &wav)
        wav.append(Data(count: Int(dataSize)))
        return wav
    }

    private static func appendLittleEndian<Value: FixedWidthInteger>(_ value: Value, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}

// MARK: - llama.cpp

/// Result of one `/gen`. Built on the llama queue, read on the main actor.
nonisolated struct SpikeGeneration: Sendable {
    var ok = false
    var gpu = false
    var error: String?
    var stage: String?
    var returnCode: Int32?
    var reusedModel = false
    var loadedGPU: Bool?
    var loadSeconds: Double?
    var promptTokens = 0
    var generatedTokens = 0
    var prefillSeconds: Double?
    var decodeSeconds: Double?
    var text = ""
    var unloadedAfterFailure = false
    var llamaLog: [String] = []

    func json() -> [String: Any] {
        let tokensPerSecond = decodeSeconds.flatMap { seconds in
            seconds > 0 ? SpikeJSON.rounded(Double(generatedTokens) / seconds) : nil
        }
        let code: Int? = returnCode.map { Int($0) }
        return [
            "ok": ok,
            "gpu": gpu,
            "error": SpikeJSON.nullable(error),
            "stage": SpikeJSON.nullable(stage),
            "returnCode": SpikeJSON.nullable(code),
            "reusedModel": reusedModel,
            "loadSeconds": SpikeJSON.nullable(loadSeconds.map(SpikeJSON.rounded)),
            "promptTokens": promptTokens,
            "generatedTokens": generatedTokens,
            "prefillSeconds": SpikeJSON.nullable(prefillSeconds.map(SpikeJSON.rounded)),
            "decodeSeconds": SpikeJSON.nullable(decodeSeconds.map(SpikeJSON.rounded)),
            "decodeTokensPerSecond": SpikeJSON.nullable(tokensPerSecond),
            "text": text,
            "unloadedAfterFailure": unloadedAfterFailure,
            "llamaLog": llamaLog,
        ]
    }
}

nonisolated struct SpikeLoggedFailure: Sendable {
    let phase: String
    let line: String
}

/// ggml/llama log lines, captured from any thread. Metal sync failures have no return code; only the log shows them.
nonisolated enum SpikeLlamaLog {
    private struct State: Sendable {
        var phase = "idle"
        var lines: [String] = []
        var failure: SpikeLoggedFailure?
    }

    private static let maxLinesPerGeneration = 20
    private static let forwardedInfoMarkers = ["command buffer", "error state", "using device"]
    private static let state = OSAllocatedUnfairLock(initialState: State())

    /// Installed again on every gen: LocalLLMClient's `setLlamaLog` would replace it if the app initialises the fork.
    static func install() {
        llama_log_set({ level, text, _ in SpikeLlamaLog.handle(level: level, text: text) }, nil)
    }

    static func begin() {
        state.withLock { $0 = State(phase: "start") }
    }

    static func setPhase(_ phase: String) {
        state.withLock { $0.phase = phase }
    }

    static func failure() -> SpikeLoggedFailure? {
        state.withLock { $0.failure }
    }

    static func finish() -> [String] {
        state.withLock { current in
            let lines = current.lines
            current = State()
            return lines
        }
    }

    private static func handle(level: ggml_log_level, text: UnsafePointer<CChar>?) {
        guard let text else { return }
        let line = String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = line.lowercased()
        let severe = level == GGML_LOG_LEVEL_WARN || level == GGML_LOG_LEVEL_ERROR
        guard !line.isEmpty, severe || forwardedInfoMarkers.contains(where: { lowered.contains($0) }) else { return }
        let marksFailure = (lowered.contains("command buffer") && lowered.contains("failed"))
            || lowered.contains("error state")
        let phase = state.withLock { current in
            if current.lines.count < maxLinesPerGeneration {
                current.lines.append("[\(current.phase)] \(line)")
            }
            if marksFailure, current.failure == nil {
                current.failure = SpikeLoggedFailure(phase: current.phase, line: line)
            }
            return current.phase
        }
        SpikeLog.event("llama-log", ["level": Int(level.rawValue), "phase": phase, "text": line])
    }
}

/// One model and one context at a time, touched only on `queue`.
nonisolated final class SpikeLlama: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.iosdevc.tonamox.bgspike.llama", qos: .userInitiated)
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var loadedGPU: Bool?
    private var backendReady = false

    func prepare() {
        queue.async { self.ensureBackend() }
    }

    func generate(model file: URL, gpu: Bool, prompt: String, maxNewTokens: Int32) async -> SpikeGeneration {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.run(file: file, gpu: gpu, prompt: prompt,
                                                        maxNewTokens: maxNewTokens))
            }
        }
    }

    private func ensureBackend() {
        SpikeLlamaLog.install()
        guard !backendReady else { return }
        llama_backend_init()
        backendReady = true
        SpikeLog.event("llama-backend", ["state": "initialised"])
    }

    private func run(file: URL, gpu: Bool, prompt: String, maxNewTokens: Int32) -> SpikeGeneration {
        ensureBackend()
        SpikeLlamaLog.begin()
        var outcome = attempt(file: file, gpu: gpu, prompt: prompt, maxNewTokens: maxNewTokens)
        // A failed Metal command buffer leaves the backend in an error state until it is recreated.
        if !outcome.ok, context != nil {
            unload()
            outcome.loadedGPU = nil
            outcome.unloadedAfterFailure = true
        }
        outcome.llamaLog = SpikeLlamaLog.finish()
        return outcome
    }

    private func attempt(file: URL, gpu: Bool, prompt: String, maxNewTokens: Int32) -> SpikeGeneration {
        var outcome = SpikeGeneration()
        outcome.gpu = gpu
        if loadedGPU == gpu, context != nil {
            outcome.reusedModel = true
        } else {
            unload()
            SpikeLlamaLog.setPhase("load")
            let started = ProcessInfo.processInfo.systemUptime
            if let failure = load(file: file, gpu: gpu) {
                outcome.stage = "load"
                outcome.error = failure
                outcome.loadedGPU = nil
                return outcome
            }
            outcome.loadSeconds = ProcessInfo.processInfo.systemUptime - started
        }
        guard let model, let context else {
            outcome.stage = "load"
            outcome.error = "no model loaded"
            return outcome
        }
        outcome.loadedGPU = loadedGPU
        decode(model: model, context: context, prompt: prompt, maxNewTokens: maxNewTokens, into: &outcome)
        return outcome
    }

    private func load(file: URL, gpu: Bool) -> String? {
        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = gpu ? 999 : 0
        modelParams.load_mode = LLAMA_LOAD_MODE_MMAP
        if !gpu {
            // main_gpu < 0 with split mode NONE clears the model's devices, so no Metal backend joins the context.
            modelParams.split_mode = LLAMA_SPLIT_MODE_NONE
            modelParams.main_gpu = -1
        }
        guard let loaded = llama_model_load_from_file(file.path(percentEncoded: false), modelParams) else {
            return "llama_model_load_from_file returned NULL"
        }
        let threads = Int32(max(1, min(8, ProcessInfo.processInfo.processorCount - 2)))
        var contextParams = llama_context_default_params()
        contextParams.n_ctx = 512
        contextParams.n_batch = 512
        contextParams.n_threads = threads
        contextParams.n_threads_batch = threads
        contextParams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO
        if !gpu {
            // Without these the KV cache and host-side ops still go to Metal with zero offloaded layers.
            contextParams.offload_kqv = false
            contextParams.op_offload = false
        }
        guard let created = llama_init_from_model(loaded, contextParams) else {
            llama_model_free(loaded)
            return "llama_init_from_model returned NULL"
        }
        model = loaded
        context = created
        loadedGPU = gpu
        return nil
    }

    private func unload() {
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        context = nil
        model = nil
        loadedGPU = nil
    }

    private func decode(model: OpaquePointer, context: OpaquePointer, prompt: String, maxNewTokens: Int32,
                        into outcome: inout SpikeGeneration) {
        guard let vocab = llama_model_get_vocab(model) else {
            outcome.stage = "vocab"
            outcome.error = "llama_model_get_vocab returned NULL"
            return
        }
        if let memory = llama_get_memory(context) {
            llama_memory_clear(memory, true)
        }
        var tokens = tokenize(vocab: vocab, text: prompt)
        guard !tokens.isEmpty else {
            outcome.stage = "tokenize"
            outcome.error = "llama_tokenize failed"
            return
        }
        outcome.promptTokens = tokens.count
        SpikeLlamaLog.setPhase("prefill")
        let prefillStart = ProcessInfo.processInfo.systemUptime
        let prefill = tokens.withUnsafeMutableBufferPointer { buffer in
            llama_decode(context, llama_batch_get_one(buffer.baseAddress, Int32(buffer.count)))
        }
        guard prefill == 0 else {
            outcome.stage = "prefill"
            outcome.returnCode = prefill
            outcome.error = "llama_decode returned \(prefill) on the prompt"
            return
        }
        // Metal's llama_decode only queues the work; without this the prompt's GPU time lands in decodeSeconds.
        llama_synchronize(context)
        outcome.prefillSeconds = ProcessInfo.processInfo.systemUptime - prefillStart
        if let logged = SpikeLlamaLog.failure() {
            Self.fail(&outcome, with: logged)
            return
        }

        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
            outcome.stage = "sampler"
            outcome.error = "llama_sampler_chain_init returned NULL"
            return
        }
        defer { llama_sampler_free(sampler) }
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())

        var piece = [CChar](repeating: 0, count: 256)
        var bytes: [UInt8] = []
        var generated: Int32 = 0
        var failure: Int32 = 0
        SpikeLlamaLog.setPhase("decode")
        let decodeStart = ProcessInfo.processInfo.systemUptime
        while generated < maxNewTokens {
            let token = llama_sampler_sample(sampler, context, -1)
            // Sampling synchronises the previous decode; after a logged failure its logits are stale.
            if SpikeLlamaLog.failure() != nil || llama_vocab_is_eog(vocab, token) { break }
            appendPiece(of: token, vocab: vocab, buffer: &piece, to: &bytes)
            generated += 1
            failure = decodeOne(token, context: context)
            if failure != 0 { break }
        }
        llama_synchronize(context)
        outcome.decodeSeconds = ProcessInfo.processInfo.systemUptime - decodeStart
        outcome.generatedTokens = Int(generated)
        outcome.text = String(decoding: bytes, as: UTF8.self)
        guard failure == 0 else {
            outcome.stage = "decode"
            outcome.returnCode = failure
            outcome.error = "llama_decode returned \(failure) on generated token \(generated)"
            return
        }
        if let logged = SpikeLlamaLog.failure() {
            Self.fail(&outcome, with: logged)
            return
        }
        outcome.ok = true
    }

    private static func fail(_ outcome: inout SpikeGeneration, with logged: SpikeLoggedFailure) {
        outcome.stage = logged.phase
        outcome.error = "ggml logged a failure without a return code: \(logged.line)"
    }

    private func tokenize(vocab: OpaquePointer, text: String) -> [llama_token] {
        let capacity = text.utf8.count + 16
        var tokens = [llama_token](repeating: 0, count: capacity)
        let count = llama_tokenize(vocab, text, Int32(text.utf8.count), &tokens, Int32(capacity), true, false)
        guard count > 0 else { return [] }
        return Array(tokens.prefix(Int(count)))
    }

    private func decodeOne(_ token: llama_token, context: OpaquePointer) -> Int32 {
        var single = token
        return withUnsafeMutablePointer(to: &single) { pointer in
            llama_decode(context, llama_batch_get_one(pointer, 1))
        }
    }

    private func appendPiece(of token: llama_token, vocab: OpaquePointer, buffer: inout [CChar],
                             to bytes: inout [UInt8]) {
        let length = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        guard length > 0 else { return }
        bytes.append(contentsOf: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) })
    }
}

// MARK: - HTTP over loopback

nonisolated enum SpikeRoute: Sendable {
    case ping
    case generate(gpu: Bool)
    case notFound(String)
    case tooLarge

    var name: String {
        switch self {
        case .ping: "/ping"
        case .generate(let gpu): "/gen?gpu=\(gpu ? 1 : 0)"
        case .notFound(let target): "404 " + target
        case .tooLarge: "431"
        }
    }

    /// Routes on the request line only; anything but the fixed endpoints is a 404.
    static func parse(requestLine: String) -> SpikeRoute {
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "GET", parts[2].hasPrefix("HTTP/1.") else {
            return .notFound(String(requestLine.prefix(120)))
        }
        switch parts[1] {
        case "/ping": return .ping
        case "/gen?gpu=0": return .generate(gpu: false)
        case "/gen?gpu=1": return .generate(gpu: true)
        default: return .notFound(String(parts[1].prefix(120)))
        }
    }
}

nonisolated struct SpikeResponse: Sendable {
    let status: Int
    let body: Data

    static func json(_ status: Int, _ object: [String: Any]) -> SpikeResponse {
        let body = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            ?? Data(#"{"ok":false,"error":"json encoding failed"}"#.utf8)
        return SpikeResponse(status: status, body: body)
    }

    func encoded() -> Data {
        let reason = switch status {
        case 200: "OK"
        case 404: "Not Found"
        case 409: "Conflict"
        case 431: "Request Header Fields Too Large"
        case 503: "Service Unavailable"
        default: "Internal Server Error"
        }
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\n"
            + "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + body
    }
}

nonisolated struct SpikeListenerSnapshot: Sendable {
    let state: String
    let restarts: Int
    let lastError: String?
}

/// `NWListener` bound to 127.0.0.1 only. State, listener and connections are touched only on `queue`.
nonisolated final class SpikeHTTPServer: @unchecked Sendable {
    typealias RouteResponder = @MainActor @Sendable (SpikeRoute) async -> SpikeResponse

    private static let maxRestarts = 1
    private let queue = DispatchQueue(label: "io.iosdevc.tonamox.bgspike.http")
    private let port: UInt16
    private let responder: RouteResponder
    private var listener: NWListener?
    private var state = "idle"
    private var restarts = 0
    private var lastError: String?

    init(port: UInt16, responder: @escaping RouteResponder) {
        self.port = port
        self.responder = responder
    }

    func start() {
        queue.async { self.listen() }
    }

    func snapshot() -> SpikeListenerSnapshot {
        queue.sync { SpikeListenerSnapshot(state: state, restarts: restarts, lastError: lastError) }
    }

    private func listen() {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let parameters = NWParameters.tcp
        // Same binding as TerminalBridgeKit's LoopbackListener; NWListener(using:on:) with this endpoint fails EINVAL.
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        parameters.allowLocalEndpointReuse = false
        parameters.includePeerToPeer = false
        do {
            let created = try NWListener(using: parameters)
            created.stateUpdateHandler = { [weak self] newState in self?.listenerChanged(newState) }
            created.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener = created
            created.start(queue: queue)
        } catch {
            lastError = String(describing: error)
            state = "create-failed"
            SpikeLog.event("listener", ["state": state, "error": SpikeJSON.nullable(lastError)])
            restartIfAllowed()
        }
    }

    private func listenerChanged(_ newState: NWListener.State) {
        switch newState {
        case .setup: state = "setup"
        case .waiting(let error):
            state = "waiting"
            lastError = String(describing: error)
        case .ready: state = "ready"
        case .failed(let error):
            state = "failed"
            lastError = String(describing: error)
        case .cancelled: state = "cancelled"
        @unknown default: state = "unknown"
        }
        SpikeLog.event("listener", ["state": state, "port": Int(port),
                                    "boundTo": SpikeJSON.nullable(listener?.parameters.requiredLocalEndpoint
                                        .map { String(describing: $0) }),
                                    "error": SpikeJSON.nullable(lastError)])
        if case .failed = newState {
            listener?.cancel()
            listener = nil
            restartIfAllowed()
        } else if case .cancelled = newState {
            listener = nil
            restartIfAllowed()
        }
    }

    private func restartIfAllowed() {
        guard restarts < Self.maxRestarts else { return }
        restarts += 1
        SpikeLog.event("listener", ["state": "restart-scheduled", "restarts": restarts])
        queue.asyncAfter(deadline: .now() + 1) { self.listen() }
    }

    private func accept(_ connection: NWConnection) {
        let exchange = SpikeHTTPExchange(connection: connection, queue: queue, responder: responder)
        exchange.begin()
    }
}

/// One request on one connection: read until CRLFCRLF (8 KB cap), answer, close. Touched only on `queue`.
nonisolated final class SpikeHTTPExchange: @unchecked Sendable {
    private static let headerLimit = 8 * 1024
    private static let terminator = Data("\r\n\r\n".utf8)
    private static let lineEnd = Data("\r\n".utf8)
    private static let idleTimeout: TimeInterval = 10

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let responder: SpikeHTTPServer.RouteResponder
    private var received = Data()
    private var answered = false

    init(connection: NWConnection, queue: DispatchQueue, responder: @escaping SpikeHTTPServer.RouteResponder) {
        self.connection = connection
        self.queue = queue
        self.responder = responder
    }

    func begin() {
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.idleTimeout) {
            if !self.answered { self.connection.cancel() }
        }
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.headerLimit) { data, _, isComplete, error in
            if let data { self.received.append(data) }
            let window = self.received.prefix(Self.headerLimit + Self.terminator.count)
            if let headerEnd = window.range(of: Self.terminator) {
                self.answered = true
                self.route(header: window[..<headerEnd.lowerBound])
            } else if self.received.count > Self.headerLimit {
                self.answered = true
                self.send(SpikeResponse.json(431, ["ok": false, "error": "request header over 8 KB"]))
            } else if isComplete || error != nil {
                self.connection.cancel()
            } else {
                self.receive()
            }
        }
    }

    private func route(header: Data) {
        let lineData = header.range(of: Self.lineEnd).map { header[..<$0.lowerBound] } ?? header
        let parsed = SpikeRoute.parse(requestLine: String(decoding: lineData, as: UTF8.self))
        let responder = responder
        Task {
            let response = await responder(parsed)
            self.queue.async { self.send(response) }
        }
    }

    private func send(_ response: SpikeResponse) {
        connection.send(content: response.encoded(), completion: .contentProcessed { _ in
            self.connection.cancel()
        })
    }
}

// MARK: - Support

nonisolated enum SpikeFiles {
    private static let keys: [URLResourceKey] = [.isRegularFileKey]

    /// Every model `.gguf` under `root`, recursively; vision projectors (`mmproj`) are skipped.
    static func ggufFiles(under root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles]) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator where LocalGGUFFiles.isModelFile(url) {
            files.append(url)
        }
        return files
    }
}

nonisolated enum SpikeMemory {
    static func snapshot() -> [String: Any] {
        ["physFootprintBytes": SpikeJSON.nullable(physicalFootprint()),
         "availableBytes": Int(os_proc_available_memory())]
    }

    private static func physicalFootprint() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : nil
    }
}

nonisolated enum SpikeJSON {
    static func nullable(_ value: Any?) -> Any {
        value ?? NSNull()
    }

    static func rounded(_ value: Double) -> Double {
        (value * 1000).rounded() / 1000
    }

    static func thermalStateName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

/// JSON lines in `tmp/bgspike.log`, written synchronously so a crash keeps every line before it.
nonisolated final class SpikeLog: @unchecked Sendable {
    private static let shared = SpikeLog()
    // Configured once and never mutated; ISO8601DateFormatter is thread-safe but not marked Sendable.
    nonisolated(unsafe) private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private let queue = DispatchQueue(label: "io.iosdevc.tonamox.bgspike.log")
    private let handle: FileHandle?

    private init() {
        let file = FileManager.default.temporaryDirectory.appending(path: "bgspike.log")
        let path = file.path(percentEncoded: false)
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: file)
        _ = try? handle?.seekToEnd()
    }

    static func timestamp() -> String {
        timestampFormatter.string(from: Date.now)
    }

    static func event(_ name: String, _ fields: [String: Any]) {
        var line = fields
        line["ts"] = timestamp()
        line["kind"] = name
        let data = (try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]))
            ?? Data(#"{"kind":"log-encoding-failed"}"#.utf8)
        shared.queue.sync {
            try? shared.handle?.write(contentsOf: data + Self.newline)
        }
        let detail = ["state", "name", "route", "event", "error"].lazy.compactMap { fields[$0] as? String }.first
        NSLog("BGSPIKE %@ %@", name, detail ?? "")
    }

    private static let newline = Data("\n".utf8)
}
#endif
