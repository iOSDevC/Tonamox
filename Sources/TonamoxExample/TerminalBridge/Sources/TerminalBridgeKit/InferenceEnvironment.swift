import Foundation

/// The engine, device, model and settings one battery run used, kept for evaluation. Values are verbatim identifiers,
/// never localized; never a path, a URL or the device name.
///
/// Only ``engine`` is required. Every other field decodes leniently: an unknown or ill-typed value from a newer
/// build reads as nil, so the report stays readable.
public struct InferenceEnvironment: Codable, Hashable, Sendable {
    // Engine
    /// The backend's raw name, as ``ProbePerf/backend``: `llamaCpp`, `mlx`, `appleIntelligence`.
    public let engine: String
    public var engineVersion: String?
    public var engineCommit: String?
    /// LocalLLMClient for GGUF, mlx-swift for MLX.
    public var wrapperVersion: String?
    public var versionSource: InferenceVersionSource?
    /// Mach-O UUID of the loaded engine image; identifies the build within one platform only.
    public var engineBinaryUUID: String?
    public var mlxCoreVersion: String?
    public var engineFeatures: String?

    // App
    public var appVersion: String?
    public var appBuild: String?

    // Device
    public var osName: String?
    /// major.minor.patch, never the localized version string.
    public var osVersion: String?
    public var osBuild: String?
    private var storedDeviceModel: String?
    public var chip: String?
    public var physicalMemoryBytes: Int?
    public var appMemoryLimitBytes: Int?
    public var gpuWorkingSetBytes: Int?
    public var lowPowerModeAtStart: Bool?

    // Model
    /// `gguf`, `mlx` or `system`.
    public var modelFormat: String?
    private var storedFileName: String?
    public var fileSizeBytes: Int?
    private var storedRepoID: String?
    public var catalogueID: String?
    public var quantization: String?
    public var parameterCount: Int?
    public var trainedContext: Int?
    public var sha256: String?
    /// `gguf`, `tokenizerConfig` or `fallback`.
    public var chatTemplateSource: String?
    public var chatTemplateSHA256: String?

    // Settings
    public var contextRequested: Int?
    public var contextEffective: Int?
    public var batch: Int?
    public var microBatch: Int?
    public var threads: Int?
    public var gpuLayers: String?
    public var expertsOnCPU: Bool?
    public var flashAttention: String?
    public var kvCacheType: String?
    public var prefillStep: Int?
    public var speculative: String?
    /// Requested through ``requestingExpertCache(bytes:reads:)``; nil when the expert cache is off.
    public private(set) var expertCacheBytes: Int?
    /// `automatic`, `mapped` or `direct`.
    public private(set) var expertCacheReads: String?
    /// From the engine's load log: nil when it did not say, 0 when the load ignored the request.
    public private(set) var expertCacheAllocatedBytes: Int?
    /// A hint from the same log, never proof that the cache was used.
    public private(set) var expertCacheInDecodeGraph: Bool?

    // Sampling
    public var topP: Double?
    public var topK: Int?
    public var minP: Double?
    public var typicalP: Double?
    public var repeatPenalty: Double?
    public var repeatLastN: Int?
    /// `random` when the engine draws one per load.
    public var seed: String?

    // Battery
    /// ``CapabilityBattery/probeBankHash(_:)`` of the level that ran.
    public var probeBankHash: String?

    public init(engine: String) {
        self.engine = engine
    }

    /// The model file's name only: a path is reduced to its last component, so a mapping mistake cannot store a
    /// container UUID or a user name.
    public var fileName: String? {
        get { storedFileName }
        set { storedFileName = Self.bareFileName(newValue) }
    }

    /// Model identifier ("iPhone18,2", "Mac15,8"), never the device name: a value with anything but letters, digits
    /// and `,._-` (a space, an apostrophe) is dropped, since device names usually hold the owner's name.
    public var deviceModel: String? {
        get { storedDeviceModel }
        set { storedDeviceModel = Self.modelIdentifier(newValue) }
    }

    static func modelIdentifier(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value.count <= 64,
              value.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || ",._-".contains($0) }) else {
            return nil
        }
        return value
    }

    /// A public `<org>/<repo>` id; anything else (a path, a URL) is dropped.
    public var repoID: String? {
        get { storedRepoID }
        set { storedRepoID = Self.publicRepoID(newValue) }
    }

    static func bareFileName(_ value: String?) -> String? {
        guard let last = value?.split(separator: "/", omittingEmptySubsequences: true).last else { return nil }
        let name = last.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name == "." || name == ".." ? nil : name
    }

    static func publicRepoID(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        // The SDK files a direct-URL download under the synthetic "url/<host>", which would record the host.
        guard parts.count == 2, parts[0].lowercased() != "url",
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              value.allSatisfy({ $0.isLetter || $0.isNumber || "/._-".contains($0) }) else { return nil }
        return value
    }

    // MARK: Expert cache

    /// This environment asking for an expert cache, or for none without a positive size. Call it before the load:
    /// ``fingerprint`` depends on it.
    public func requestingExpertCache(bytes: Int?, reads: String?) -> InferenceEnvironment {
        let requested = bytes.flatMap { $0 > 0 ? $0 : nil }
        var copy = self
        copy.expertCacheBytes = requested
        copy.expertCacheReads = requested == nil ? nil : reads
        return copy
    }

    /// This environment with what the engine logged about the cache; the request, and so ``fingerprint``, is left
    /// alone.
    public func loggingExpertCache(allocatedBytes: Int?, inDecodeGraph: Bool?) -> InferenceEnvironment {
        var copy = self
        copy.expertCacheAllocatedBytes = allocatedBytes
        copy.expertCacheInDecodeGraph = inDecodeGraph
        return copy
    }

    /// "2147483648:direct"; nil when off.
    private var expertCacheIdentity: String? {
        guard let expertCacheBytes, expertCacheBytes > 0 else { return nil }
        return "\(expertCacheBytes):" + (expertCacheReads ?? "")
    }

    // MARK: Identity

    /// The model as a key: file name and size for GGUF, the repo id otherwise.
    public var modelIdentity: String? {
        if let fileName { return fileName + ":" + (fileSizeBytes.map(String.init) ?? "") }
        return repoID
    }

    /// What decides reuse, known before the model loads. Volatile fields (memory limit, context, low power) and the
    /// OS build are left out: an OS update alone does not rerun a level.
    public var fingerprint: InferenceFingerprint {
        InferenceFingerprint(engine: engine, engineVersion: engineVersion, appBuild: appBuild,
                             deviceModel: deviceModel, model: modelIdentity, expertCache: expertCacheIdentity)
    }

    /// Identity fields that differ from `other`. A field unknown on either side never differs, except the expert
    /// cache, where nil means off; versions and binary UUIDs are compared only for the same engine, binary UUIDs only
    /// on the same OS.
    public func identityDifferences(from other: InferenceEnvironment) -> [InferenceIdentityField] {
        InferenceIdentityField.allCases.filter { field in
            switch field {
            case .engine: engine != other.engine
            case .engineVersion: engine == other.engine && Self.differ(engineVersion, other.engineVersion)
            case .engineBinary:
                engine == other.engine && osName == other.osName
                    && Self.differ(engineBinaryUUID, other.engineBinaryUUID)
            case .osVersion: Self.differ(osVersion, other.osVersion)
            case .osBuild: Self.differ(osBuild, other.osBuild)
            case .deviceModel: Self.differ(deviceModel, other.deviceModel)
            case .appBuild: Self.differ(appBuild, other.appBuild)
            case .model: Self.differ(modelIdentity, other.modelIdentity)
            case .expertCache: expertCacheIdentity != other.expertCacheIdentity
            }
        }
    }

    private static func differ(_ first: String?, _ second: String?) -> Bool {
        guard let first, let second else { return false }
        return first != second
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey {
        case engine, engineVersion, engineCommit, wrapperVersion, versionSource, engineBinaryUUID, mlxCoreVersion
        case engineFeatures, appVersion, appBuild, osName, osVersion, osBuild, deviceModel, chip
        case physicalMemoryBytes, appMemoryLimitBytes, gpuWorkingSetBytes, lowPowerModeAtStart
        case modelFormat, fileName, fileSizeBytes, repoID, catalogueID, quantization, parameterCount, trainedContext
        case sha256, chatTemplateSource, chatTemplateSHA256
        case contextRequested, contextEffective, batch, microBatch, threads, gpuLayers, expertsOnCPU, flashAttention
        case kvCacheType, prefillStep, speculative
        case expertCacheBytes, expertCacheReads, expertCacheAllocatedBytes, expertCacheInDecodeGraph
        case topP, topK, minP, typicalP, repeatPenalty, repeatLastN, seed, probeBankHash
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let engine = try container.decode(String.self, forKey: .engine)
        guard !engine.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .engine, in: container, debugDescription: "Empty engine.")
        }
        self.init(engine: engine)
        let read = LenientFields(container: container)
        engineVersion = read(.engineVersion)
        engineCommit = read(.engineCommit)
        wrapperVersion = read(.wrapperVersion)
        versionSource = read(.versionSource)
        engineBinaryUUID = read(.engineBinaryUUID)
        mlxCoreVersion = read(.mlxCoreVersion)
        engineFeatures = read(.engineFeatures)
        appVersion = read(.appVersion)
        appBuild = read(.appBuild)
        osName = read(.osName)
        osVersion = read(.osVersion)
        osBuild = read(.osBuild)
        deviceModel = read(.deviceModel)
        chip = read(.chip)
        physicalMemoryBytes = read(.physicalMemoryBytes)
        appMemoryLimitBytes = read(.appMemoryLimitBytes)
        gpuWorkingSetBytes = read(.gpuWorkingSetBytes)
        lowPowerModeAtStart = read(.lowPowerModeAtStart)
        modelFormat = read(.modelFormat)
        fileName = read(.fileName)
        fileSizeBytes = read(.fileSizeBytes)
        repoID = read(.repoID)
        catalogueID = read(.catalogueID)
        quantization = read(.quantization)
        parameterCount = read(.parameterCount)
        trainedContext = read(.trainedContext)
        sha256 = read(.sha256)
        chatTemplateSource = read(.chatTemplateSource)
        chatTemplateSHA256 = read(.chatTemplateSHA256)
        contextRequested = read(.contextRequested)
        contextEffective = read(.contextEffective)
        batch = read(.batch)
        microBatch = read(.microBatch)
        threads = read(.threads)
        gpuLayers = read(.gpuLayers)
        expertsOnCPU = read(.expertsOnCPU)
        flashAttention = read(.flashAttention)
        kvCacheType = read(.kvCacheType)
        prefillStep = read(.prefillStep)
        speculative = read(.speculative)
        expertCacheBytes = read(.expertCacheBytes)
        expertCacheReads = read(.expertCacheReads)
        expertCacheAllocatedBytes = read(.expertCacheAllocatedBytes)
        expertCacheInDecodeGraph = read(.expertCacheInDecodeGraph)
        topP = read(.topP)
        topK = read(.topK)
        minP = read(.minP)
        typicalP = read(.typicalP)
        repeatPenalty = read(.repeatPenalty)
        repeatLastN = read(.repeatLastN)
        seed = read(.seed)
        probeBankHash = read(.probeBankHash)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(engine, forKey: .engine)
        try container.encodeIfPresent(engineVersion, forKey: .engineVersion)
        try container.encodeIfPresent(engineCommit, forKey: .engineCommit)
        try container.encodeIfPresent(wrapperVersion, forKey: .wrapperVersion)
        try container.encodeIfPresent(versionSource, forKey: .versionSource)
        try container.encodeIfPresent(engineBinaryUUID, forKey: .engineBinaryUUID)
        try container.encodeIfPresent(mlxCoreVersion, forKey: .mlxCoreVersion)
        try container.encodeIfPresent(engineFeatures, forKey: .engineFeatures)
        try container.encodeIfPresent(appVersion, forKey: .appVersion)
        try container.encodeIfPresent(appBuild, forKey: .appBuild)
        try container.encodeIfPresent(osName, forKey: .osName)
        try container.encodeIfPresent(osVersion, forKey: .osVersion)
        try container.encodeIfPresent(osBuild, forKey: .osBuild)
        try container.encodeIfPresent(deviceModel, forKey: .deviceModel)
        try container.encodeIfPresent(chip, forKey: .chip)
        try container.encodeIfPresent(physicalMemoryBytes, forKey: .physicalMemoryBytes)
        try container.encodeIfPresent(appMemoryLimitBytes, forKey: .appMemoryLimitBytes)
        try container.encodeIfPresent(gpuWorkingSetBytes, forKey: .gpuWorkingSetBytes)
        try container.encodeIfPresent(lowPowerModeAtStart, forKey: .lowPowerModeAtStart)
        try container.encodeIfPresent(modelFormat, forKey: .modelFormat)
        try container.encodeIfPresent(fileName, forKey: .fileName)
        try container.encodeIfPresent(fileSizeBytes, forKey: .fileSizeBytes)
        try container.encodeIfPresent(repoID, forKey: .repoID)
        try container.encodeIfPresent(catalogueID, forKey: .catalogueID)
        try container.encodeIfPresent(quantization, forKey: .quantization)
        try container.encodeIfPresent(parameterCount, forKey: .parameterCount)
        try container.encodeIfPresent(trainedContext, forKey: .trainedContext)
        try container.encodeIfPresent(sha256, forKey: .sha256)
        try container.encodeIfPresent(chatTemplateSource, forKey: .chatTemplateSource)
        try container.encodeIfPresent(chatTemplateSHA256, forKey: .chatTemplateSHA256)
        try container.encodeIfPresent(contextRequested, forKey: .contextRequested)
        try container.encodeIfPresent(contextEffective, forKey: .contextEffective)
        try container.encodeIfPresent(batch, forKey: .batch)
        try container.encodeIfPresent(microBatch, forKey: .microBatch)
        try container.encodeIfPresent(threads, forKey: .threads)
        try container.encodeIfPresent(gpuLayers, forKey: .gpuLayers)
        try container.encodeIfPresent(expertsOnCPU, forKey: .expertsOnCPU)
        try container.encodeIfPresent(flashAttention, forKey: .flashAttention)
        try container.encodeIfPresent(kvCacheType, forKey: .kvCacheType)
        try container.encodeIfPresent(prefillStep, forKey: .prefillStep)
        try container.encodeIfPresent(speculative, forKey: .speculative)
        try container.encodeIfPresent(expertCacheBytes, forKey: .expertCacheBytes)
        try container.encodeIfPresent(expertCacheReads, forKey: .expertCacheReads)
        try container.encodeIfPresent(expertCacheAllocatedBytes, forKey: .expertCacheAllocatedBytes)
        try container.encodeIfPresent(expertCacheInDecodeGraph, forKey: .expertCacheInDecodeGraph)
        try container.encodeIfPresent(topP, forKey: .topP)
        try container.encodeIfPresent(topK, forKey: .topK)
        try container.encodeIfPresent(minP, forKey: .minP)
        try container.encodeIfPresent(typicalP, forKey: .typicalP)
        try container.encodeIfPresent(repeatPenalty, forKey: .repeatPenalty)
        try container.encodeIfPresent(repeatLastN, forKey: .repeatLastN)
        try container.encodeIfPresent(seed, forKey: .seed)
        try container.encodeIfPresent(probeBankHash, forKey: .probeBankHash)
    }
}

/// Where a version string came from.
public enum InferenceVersionSource: String, Codable, Hashable, Sendable, CaseIterable {
    /// A constant kept by hand next to the dependency pin.
    case pinned
    /// Read from the loaded binary.
    case runtime
}

/// The identity fields a mixed-environment check compares; volatile ones are recorded only.
public enum InferenceIdentityField: String, CaseIterable, Hashable, Sendable {
    case engine, engineVersion, engineBinary, osVersion, osBuild, deviceModel, appBuild, model, expertCache
}

/// The part of an environment a saved row must share with a new run to be reused.
public struct InferenceFingerprint: Hashable, Sendable {
    public let engine: String
    public let engineVersion: String?
    public let appBuild: String?
    public let deviceModel: String?
    public let model: String?
    /// Size and read mode asked for, "2147483648:direct"; nil when off, as in rows saved before the setting.
    public let expertCache: String?

    public init(engine: String, engineVersion: String?, appBuild: String?, deviceModel: String?, model: String?,
                expertCache: String? = nil) {
        self.engine = engine
        self.engineVersion = engineVersion
        self.appBuild = appBuild
        self.deviceModel = deviceModel
        self.model = model
        self.expertCache = expertCache
    }
}

/// How a run session ended, from the runner's phase.
public enum BatteryRunEnding: String, Codable, Hashable, Sendable, CaseIterable {
    case finished
    /// Stopped by the owner, or rows left unreached.
    case incomplete
    case stoppedInBackground
    /// A memory event stopped it.
    case stoppedForMemory
    /// The engine failed after a finished probe.
    case stopped
}

/// Busy-server retries, background cuts and thermal pauses: per row, and summed per run.
public struct ProbeAttempts: Codable, Hashable, Sendable {
    public var busyRetries: Int
    public var backgroundCuts: Int
    public var thermalPauses: Int

    public init(busyRetries: Int = 0, backgroundCuts: Int = 0, thermalPauses: Int = 0) {
        self.busyRetries = max(0, busyRetries)
        self.backgroundCuts = max(0, backgroundCuts)
        self.thermalPauses = max(0, thermalPauses)
    }

    public var isEmpty: Bool { busyRetries == 0 && backgroundCuts == 0 && thermalPauses == 0 }

    public static func + (lhs: ProbeAttempts, rhs: ProbeAttempts) -> ProbeAttempts {
        ProbeAttempts(busyRetries: lhs.busyRetries + rhs.busyRetries,
                      backgroundCuts: lhs.backgroundCuts + rhs.backgroundCuts,
                      thermalPauses: lhs.thermalPauses + rhs.thermalPauses)
    }

    private enum CodingKeys: String, CodingKey {
        case busyRetries, backgroundCuts, thermalPauses
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let read = LenientFields(container: container)
        self.init(busyRetries: read(.busyRetries) ?? 0, backgroundCuts: read(.backgroundCuts) ?? 0,
                  thermalPauses: read(.thermalPauses) ?? 0)
    }
}

/// Seconds of one model load and the memory the app could still take around it.
public struct ModelLoadFigures: Codable, Hashable, Sendable {
    public let seconds: Double
    public let availableBeforeBytes: Int?
    public let availableAfterBytes: Int?

    public init(seconds: Double, availableBeforeBytes: Int? = nil, availableAfterBytes: Int? = nil) {
        self.seconds = max(0, seconds)
        self.availableBeforeBytes = availableBeforeBytes
        self.availableAfterBytes = availableAfterBytes
    }
}

/// How a run got its on-disk model. Kept on ``BatteryRun``, not in the environment: a figure per load would split runs
/// that share one.
public enum BatteryModelLoad: Codable, Hashable, Sendable {
    /// The chat, the server or an earlier level had loaded it: there is no figure.
    case alreadyLoaded
    /// Cut before its end: there is no figure, and the next load may read files the system still has cached.
    case unfinished
    case measured(ModelLoadFigures)

    public var figures: ModelLoadFigures? {
        if case .measured(let figures) = self { return figures }
        return nil
    }

    private enum CodingKeys: String, CodingKey {
        case alreadyLoaded, unfinished, measured
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let figures = try container.decodeIfPresent(ModelLoadFigures.self, forKey: .measured) {
            self = .measured(figures)
        } else if try container.decodeIfPresent(Bool.self, forKey: .unfinished) == true {
            self = .unfinished
        } else if try container.decode(Bool.self, forKey: .alreadyLoaded) {
            self = .alreadyLoaded
        } else {
            throw DecodingError.dataCorruptedError(forKey: .alreadyLoaded, in: container,
                                                   debugDescription: "Neither loaded nor measured.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .alreadyLoaded: try container.encode(true, forKey: .alreadyLoaded)
        case .unfinished: try container.encode(true, forKey: .unfinished)
        case .measured(let figures): try container.encode(figures, forKey: .measured)
        }
    }
}

/// One run session of a level: from start (or «Continuar») to the phase it ended in. Rows point at it by ``id``.
public struct BatteryRun: Codable, Hashable, Sendable, Identifiable {
    public static let idLength = 8
    private static let idAlphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")

    public let id: String
    public let startedAt: Date
    public var endedAt: Date?
    public var environment: InferenceEnvironment
    /// Sums over the rows this session ran.
    public var interruptions: ProbeAttempts
    /// Nil while the session is open and for a value this build does not know.
    public var ending: BatteryRunEnding?
    /// Nil for engines that load nothing here and for runs saved before it was recorded.
    public private(set) var firstLoad: BatteryModelLoad?

    public init(id: String = BatteryRun.newID(), startedAt: Date, endedAt: Date? = nil,
                environment: InferenceEnvironment, interruptions: ProbeAttempts = ProbeAttempts(),
                ending: BatteryRunEnding? = nil, firstLoad: BatteryModelLoad? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.environment = environment
        self.interruptions = interruptions
        self.ending = ending
        self.firstLoad = firstLoad
    }

    /// Keeps how the run first got its model: later replies find it loaded, and a reload after a background cut reads
    /// files the system may still have cached, so its time is not a load time.
    public mutating func recordLoad(_ load: BatteryModelLoad?) {
        firstLoad = firstLoad ?? load
    }

    public static func newID() -> String {
        String((0..<idLength).compactMap { _ in idAlphabet.randomElement() })
    }

    /// Wall-clock seconds from start to end; nil while open.
    public var duration: TimeInterval? {
        endedAt.map { max(0, $0.timeIntervalSince(startedAt)) }
    }

    private enum CodingKeys: String, CodingKey {
        case id, startedAt, endedAt, environment, interruptions, ending, firstLoad
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(String.self, forKey: .id)
        guard !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "Empty run id.")
        }
        let read = LenientFields(container: container)
        self.init(id: id, startedAt: try container.decode(Date.self, forKey: .startedAt),
                  endedAt: read(.endedAt),
                  environment: try container.decode(InferenceEnvironment.self, forKey: .environment),
                  interruptions: read(.interruptions) ?? ProbeAttempts(), ending: read(.ending),
                  firstLoad: read(.firstLoad))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encodeIfPresent(endedAt, forKey: .endedAt)
        try container.encode(environment, forKey: .environment)
        if !interruptions.isEmpty { try container.encode(interruptions, forKey: .interruptions) }
        try container.encodeIfPresent(ending, forKey: .ending)
        try container.encodeIfPresent(firstLoad, forKey: .firstLoad)
    }
}

/// Reads an optional field so that a missing, null or ill-typed value gives nil instead of throwing.
struct LenientFields<Key: CodingKey> {
    let container: KeyedDecodingContainer<Key>

    func callAsFunction<Value: Decodable>(_ key: Key) -> Value? {
        (try? container.decodeIfPresent(Value.self, forKey: key)) ?? nil
    }
}

/// An array element that decodes to nil instead of failing the whole array.
struct LenientElement<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: any Decoder) throws {
        value = try? Element(from: decoder)
    }
}

// MARK: - Probe bank

extension CapabilityBattery {
    /// First 16 hex digits of a SHA-256 over what is sent and how it is graded: ids, prompts, system prompts, answer
    /// keys, images and rules. Titles are left out because they follow the app language.
    public static func probeBankHash(_ probes: [CapabilityProbe]) -> String {
        String(BridgeDigest.sha256Hex(probes.map(canonicalText).joined()).prefix(16))
    }

    private static let ruleEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    // Hand-written rather than `String(reflecting:)`, whose output may change with the toolchain while the hash is
    // stored and compared across builds.
    private static func canonicalText(_ probe: CapabilityProbe) -> String {
        let rule = probe.generatedRule.flatMap { try? ruleEncoder.encode($0) }
        return canonical([
            probe.id, probe.level.rawValue, probe.area.rawValue, probe.contextGroup.rawValue, probe.turnPrompt,
            probe.systemPrompt, probe.pastedOutputBytes.map(String.init) ?? "", probe.topic?.rawValue ?? "",
            probe.answerKey.map(canonicalText) ?? "", probe.image.map(canonicalText) ?? "",
            rule.map { String(decoding: $0, as: UTF8.self) } ?? "",
        ]) + "|"
    }

    /// Length-prefixed, so no field boundary can be shifted by the text itself.
    private static func canonical(_ fields: [String]) -> String {
        fields.map { String($0.utf8.count) + ":" + $0 + ";" }.joined()
    }

    private static func canonicalText(_ answer: KnowledgeAnswer) -> String {
        switch answer {
        case .choice(let letter, let option, let optionCount):
            canonical(["choice", letter, option, String(optionCount)])
        case .short(let answer, let accepted, let rejected):
            canonical(["short", answer, canonical(accepted), canonical(rejected)])
        case .extract(let answer, let accepted, let rejected, let wordCap):
            canonical(["extract", answer, canonical(accepted), canonical(rejected), String(wordCap)])
        case .number(let value, let rejected):
            canonical(["number", String(value), canonical(rejected.map(String.init))])
        case .constraints(let rules):
            canonical(["constraints", canonical(rules.map(canonicalText))])
        }
    }

    private static func canonicalText(_ rule: TextConstraint) -> String {
        switch rule {
        case .maxWords(let count): canonical(["maxWords", String(count)])
        case .minWords(let count): canonical(["minWords", String(count)])
        case .includeWords(let words): canonical(["includeWords", canonical(words)])
        case .excludeWords(let words): canonical(["excludeWords", canonical(words)])
        case .lowercase: canonical(["lowercase"])
        case .noCommas: canonical(["noCommas"])
        case .startsWith(let text): canonical(["startsWith", text])
        case .endsWith(let text): canonical(["endsWith", text])
        case .bulletCount(let count): canonical(["bulletCount", String(count)])
        case .sentenceCount(let count): canonical(["sentenceCount", String(count)])
        case .json(let keys): canonical(["json", canonical(keys)])
        }
    }

    private static func canonicalText(_ image: OCRImageSpec) -> String {
        canonical(image.blocks.map(canonicalText))
    }

    private static func canonicalText(_ block: OCRImageSpec.Block) -> String {
        switch block {
        case .line(let line):
            canonical(["line", line.text, line.trailing ?? "", line.style.rawValue, String(line.bold),
                       line.alignment.rawValue])
        case .gap(let points): canonical(["gap", String(points)])
        case .rule: canonical(["rule"])
        case .table(let rows): canonical(["table", canonical(rows.map(canonical))])
        }
    }
}

extension CapabilityLevel {
    /// ``CapabilityBattery/probeBankHash(_:)`` of the whole pool of the level.
    public var probeBankHash: String { CapabilityBattery.probeBankHash(probes) }
}
