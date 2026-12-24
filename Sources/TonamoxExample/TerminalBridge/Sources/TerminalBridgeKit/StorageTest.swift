import Foundation

/// Which pieces of a model file the storage test reads, and how. No piece is read twice in the whole test, so none is
/// in memory because of an earlier pass.
public struct StorageTestPlan: Sendable, Equatable {
    /// About one expert of Qwen4-35B-A3B at 2 bits.
    public static let pieceBytes = 320 << 10
    public static let rounds = 3
    /// 320 MiB a pass, 4.7 GiB in all.
    public static let maximumPieces = 1_024
    private static let minimumPieces = 64

    public enum ReadKind: String, Codable, CaseIterable, Sendable {
        case fault1, fault4, readAhead4, uncached4, uncached8

        public var threads: Int {
            switch self {
            case .fault1: 1
            case .fault4, .readAhead4, .uncached4: 4
            case .uncached8: 8
            }
        }
    }

    public struct Pass: Sendable, Equatable {
        public let round: Int
        public let kind: ReadKind
        public let offsets: [Int]
    }

    public let passes: [Pass]

    /// Nil when the file is too small to give every pass its own pieces.
    public init?(fileBytes: Int, seed: UInt64) {
        let pieces = fileBytes / Self.pieceBytes
        let kinds = ReadKind.allCases
        let share = min(Self.maximumPieces, pieces / (Self.rounds * kinds.count))
        guard share >= Self.minimumPieces else { return nil }
        var generator = SplitMix64(seed: seed)
        let order = (0..<pieces).shuffled(using: &generator)
        // The first kind changes each round, so a drift of the phone does not always fall on the same one.
        passes = (0..<Self.rounds * kinds.count).map { index in
            let round = index / kinds.count
            return Pass(round: round, kind: kinds[(index + round) % kinds.count],
                        offsets: order[index * share..<(index + 1) * share].map { $0 * Self.pieceBytes })
        }
    }
}

/// Same seed, same numbers: a test can be repeated with the same pieces.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// One pass as measured.
public struct StoragePassResult: Codable, Hashable, Sendable {
    public enum Quality: String, Sendable {
        case cold, inMemory
        /// The system did not say how much was in memory.
        case unchecked
        case failed
    }

    /// Above this share of the pass already in memory, it does not measure storage.
    private static let coldLimit = 0.02

    public let round: Int
    public let kind: StorageTestPlan.ReadKind
    public let bytes: Int
    public let seconds: Double
    public let cpuSeconds: Double?
    /// Nil when iOS had counted none.
    public let pageInsCounted: Int?
    public let residentBytesBefore: Int?
    public let failedPieces: Int
    public let thermal: ProbeThermalState?

    public init(round: Int, kind: StorageTestPlan.ReadKind, bytes: Int, seconds: Double, cpuSeconds: Double?,
                pageInsCounted: Int?, residentBytesBefore: Int?, failedPieces: Int, thermal: ProbeThermalState?) {
        self.round = round
        self.kind = kind
        self.bytes = bytes
        self.seconds = seconds
        self.cpuSeconds = cpuSeconds
        self.pageInsCounted = pageInsCounted
        self.residentBytesBefore = residentBytesBefore
        self.failedPieces = failedPieces
        self.thermal = thermal
    }

    public var quality: Quality {
        guard failedPieces == 0, bytes > 0, seconds > 0 else { return .failed }
        guard let residentBytesBefore else { return .unchecked }
        return Double(residentBytesBefore) <= Self.coldLimit * Double(bytes) ? .cold : .inMemory
    }

    public var gigabytesPerSecond: Double? {
        seconds > 0 ? Double(bytes) / seconds / 1_000_000_000 : nil
    }
}

/// A finished storage test. Only cold passes give figures; the others are kept as they were measured.
public struct StorageTestResult: Codable, Hashable, Sendable {
    private static let countedShare = 0.9

    public let date: Date
    public let seed: UInt64
    /// The name only.
    public let fileName: String?
    public let fileBytes: Int
    public let pageBytes: Int
    public let osVersion: String?
    public let deviceModel: String?
    public let appVersion: String?
    public let appBuild: String?
    public let passes: [StoragePassResult]

    /// `environment` gives the names of the phone, its system and the app's build, and the rule that drops a path.
    public init(date: Date, seed: UInt64, fileBytes: Int, pageBytes: Int, environment: InferenceEnvironment,
                passes: [StoragePassResult]) {
        self.date = date
        self.seed = seed
        self.fileBytes = fileBytes
        self.pageBytes = pageBytes
        self.passes = passes
        fileName = environment.fileName
        osVersion = environment.osVersion
        deviceModel = environment.deviceModel
        appVersion = environment.appVersion
        appBuild = environment.appBuild
    }

    private var coldPasses: [StoragePassResult] { passes.filter { $0.quality == .cold } }

    public func medianGBs(_ kind: StorageTestPlan.ReadKind) -> Double? {
        CapabilityPerfSummary.median(coldPasses.filter { $0.kind == kind }.compactMap(\.gigabytesPerSecond))
    }

    /// Of the passes iOS did not say were cold: a file still in memory gives figures as good as these.
    public func uncheckedMedianGBs(_ kind: StorageTestPlan.ReadKind) -> Double? {
        let unchecked = passes.filter { $0.quality == .unchecked && $0.kind == kind }
        return CapabilityPerfSummary.median(unchecked.compactMap(\.gigabytesPerSecond))
    }

    public enum Problem: Sendable, CaseIterable {
        case readFailed, stillInMemory, unchecked
    }

    /// Why no pass gives a figure; nil when one does.
    public var problem: Problem? {
        let qualities = Set(passes.map(\.quality))
        if qualities.contains(.cold) { return nil }
        if qualities.contains(.inMemory) { return .stillInMemory }
        return qualities.contains(.unchecked) ? .unchecked : .readFailed
    }

    /// Read-ahead against page faults, both with 4 threads.
    public var readAheadGain: Double? {
        guard let faults = medianGBs(.fault4), faults > 0 else { return nil }
        return medianGBs(.readAhead4).map { $0 / faults }
    }

    /// Whether iOS counted the pages the cold fault passes touched; nil without such a pass, because a file still in
    /// memory also counts none.
    public var countsMappedPages: Bool? {
        let faults = coldPasses.filter { $0.kind == .fault1 || $0.kind == .fault4 }
        guard !faults.isEmpty, pageBytes > 0 else { return nil }
        let touched = faults.reduce(0) { $0 + $1.bytes / pageBytes }
        let counted = faults.reduce(0) { $0 + ($1.pageInsCounted ?? 0) }
        return Double(counted) >= Self.countedShare * Double(touched)
    }
}
