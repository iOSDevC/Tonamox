import Foundation
import TerminalBridgeKit
import TonamoxCore

/// Builds the battery's ``InferenceEnvironment`` from the chosen model, ``DeviceIdentity`` and, once the model has
/// loaded, the engine's ``BackendRuntimeReport``. Only file names reach the Kit value, never paths.
enum InferenceEnvironmentMapping {
    /// The part known before the model loads, which the reuse fingerprint is built from. Nil for engines whose
    /// runs are never saved (remote, echo). Cheap enough for a view body: the device identity is read once.
    static func environment(for choice: ModelChoice, device: DeviceIdentity = .current) -> InferenceEnvironment? {
        var environment: InferenceEnvironment
        switch choice.kind {
        case .onDisk(let weights):
            switch weights.format {
            case .gguf:
                environment = InferenceEnvironment(engine: BackendKind.llamaCpp.rawValue)
                environment.engineVersion = PinnedRuntimes.llamaCppBuild
                environment.engineCommit = PinnedRuntimes.llamaCppCommit
                environment.wrapperVersion = PinnedRuntimes.localLLMClientVersion
                environment.modelFormat = "gguf"
                if let file = weights.resolvedFileURL {
                    environment.fileName = file.lastPathComponent
                    environment.fileSizeBytes = fileSize(file)
                }
                // A file model's own `repoID` is synthetic ("local"); a shared-storage folder can still be
                // "url/<host>", which the Kit refuses.
                environment.repoID = choice.repoID
                environment = environment.requestingExpertCache(bytes: weights.expertCache?.bytes,
                                                                reads: weights.expertCache?.reads.rawValue)
            case .mlx:
                environment = InferenceEnvironment(engine: BackendKind.mlx.rawValue)
                environment.engineVersion = PinnedRuntimes.mlxSwiftLMVersion
                environment.wrapperVersion = "mlx-swift " + PinnedRuntimes.mlxSwiftVersion
                environment.modelFormat = "mlx"
                environment.repoID = choice.repoID ?? weights.repoID
            }
            environment.versionSource = .pinned
            environment.catalogueID = choice.catalogueID
            environment.quantization = choice.weights?.quantization
            environment.gpuWorkingSetBytes = device.gpuWorkingSetBytes
        case .appleIntelligence:
            environment = InferenceEnvironment(engine: "appleIntelligence")
            environment.engineVersion = device.osVersion
            environment.versionSource = .runtime
            environment.modelFormat = "system"
        case .remote:
            return nil
        #if DEBUG
        case .echo:
            return nil
        #endif
        }
        environment.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        environment.appBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        environment.osName = device.osName
        environment.osVersion = device.osVersion
        environment.osBuild = device.osBuild
        environment.deviceModel = device.modelIdentifier
        environment.chip = device.chip
        environment.physicalMemoryBytes = device.physicalMemoryBytes
        return environment
    }

    /// The environment as a run of `level` opens: the static part plus what changes from run to run.
    static func opening(for choice: ModelChoice, level: CapabilityLevel) -> InferenceEnvironment? {
        guard var environment = environment(for: choice) else { return nil }
        environment.appMemoryLimitBytes = HardwareProfile.memoryLimitBytes()
        environment.lowPowerModeAtStart = ProcessInfo.processInfo.isLowPowerModeEnabled
        environment.probeBankHash = level.probeBankHash
        // An extended-attribute read, kept out of the static part a view body asks for.
        if case .onDisk(let weights) = choice.kind, weights.format == .gguf, let file = weights.resolvedFileURL {
            environment.sha256 = ModelDownloads.verifiedSHA256(of: file)
        }
        return environment
    }

    private static func fileSize(_ file: URL) -> Int? {
        // `path(percentEncoded: false)`: the shared storage root contains a space.
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        return (attributes?[.size] as? NSNumber)?.intValue
    }
}

extension InferenceEnvironment {
    /// This environment with what the loaded engine reported; fields of the fingerprint are left alone.
    func applying(_ runtime: BackendRuntimeReport) -> InferenceEnvironment {
        var copy = self
        copy.contextRequested = runtime.contextWindow
        copy.batch = runtime.batch
        copy.microBatch = runtime.microBatch
        copy.threads = runtime.threads
        copy.gpuLayers = runtime.gpuLayers
        copy.expertsOnCPU = runtime.expertsOnCPU
        copy.flashAttention = runtime.flashAttention
        copy.kvCacheType = runtime.kvCacheType
        copy.prefillStep = runtime.prefillStep
        copy.speculative = runtime.speculative
        copy.topP = runtime.topP
        copy.topK = runtime.topK
        copy.minP = runtime.minP
        copy.typicalP = runtime.typicalP
        copy.repeatPenalty = runtime.repeatPenalty
        copy.repeatLastN = runtime.repeatLastN
        copy.seed = runtime.seed
        copy.chatTemplateSource = runtime.chatTemplateSource
        copy.chatTemplateSHA256 = runtime.chatTemplateSHA256
        copy.engineFeatures = runtime.engineFeatures
        copy.engineBinaryUUID = runtime.engineBinaryUUID
        return copy.loggingExpertCache(allocatedBytes: runtime.expertCacheAllocatedBytes,
                                       inDecodeGraph: runtime.expertCacheInDecodeGraph)
    }
}
