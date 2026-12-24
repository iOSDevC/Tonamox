import Foundation

/// The messages every measurement sends. They are data, in Spanish and never translated: another text is another
/// measurement.
public enum FixedPrompt: String, Codable, CaseIterable, Sendable {
    case short, medium
    /// The same text again: shows what the engine reuses. Its speed is not in the verdict.
    case mediumAgain
    case long

    public var text: String {
        switch self {
        case .short: "Explica en un párrafo largo qué hace el comando ls y tres de sus opciones."
        case .medium, .mediumAgain:
            "Un script de copia de seguridad tarda el doble que la semana pasada. El disco tiene un 40 % libre, la red "
                + "no ha cambiado y el número de archivos es parecido. Escribe una lista numerada de diez "
                + "comprobaciones, de la más rápida a la más lenta, con una frase para cada una."
        case .long: Self.longText
        }
    }

    private static let longText = (0..<24).map(logLine).joined(separator: "\n")
        + "\n\nResume el registro en diez puntos numerados. Di en qué cola suben más las esperas y qué revisarías "
        + "primero."

    private static func logLine(_ index: Int) -> String {
        let minute = (index < 10 ? "0" : "") + "\(index)"
        let level = index.isMultiple(of: 5) ? "aviso" : "info"
        return "09:\(minute):07 cola-\(index % 4 + 1) \(level): \(180 + 7 * index) trabajos en espera, "
            + "\(3 * index % 11) reintentos, latencia \(40 + 13 * index) ms"
    }

    /// Identifies the set in an export, so results of different sets are not compared.
    public static let setHash = String(
        BridgeDigest.sha256Hex(allCases.map(\.text).joined(separator: "\u{0}")).prefix(16))
}

/// How each load starts without the file in memory.
public enum DropMethod: String, Codable, CaseIterable, Sendable {
    case pageDrop, restart
}

/// What is compared: one model without an expert cache and with this one.
public struct ComparisonPlan: Codable, Hashable, Sendable {
    /// The app's id for the model; for a file it holds its path, so it never leaves in an export.
    public private(set) var modelID: String
    public let modelTitle: String
    /// ``ExpertCacheSetting/rawValue``.
    private let cacheRaw: String
    public let preparation: DropMethod

    /// Nil when `setting` is off: there would be nothing to compare.
    public init?(modelID: String, modelTitle: String, setting: ExpertCacheSetting, preparation: DropMethod) {
        guard setting != .off else { return nil }
        self.modelID = modelID
        self.modelTitle = modelTitle
        self.preparation = preparation
        cacheRaw = setting.rawValue
    }

    public var setting: ExpertCacheSetting { ExpertCacheSetting(rawValue: cacheRaw) ?? .off }

    fileprivate mutating func removePath() {
        modelID = InferenceEnvironment.bareFileName(modelID) ?? ""
    }
}

/// What the engine said about one load: the proof that the option ran, never the setting that was asked for.
public struct ArmEngineState: Codable, Hashable, Sendable {
    /// The last use of the cache by this model, as TonamoxCore's `ExpertCacheUse` keeps it.
    public struct CacheUse: Codable, Hashable, Sendable {
        public let recordedAt: Date
        /// The engine used the cache while it generated.
        public let wasUsed: Bool
        public let hits: Int?
        public let misses: Int?
        public let uploadedBytes: Int?
        public let directReadBytes: Int?
        public let directReadsFailed: Bool

        public init(recordedAt: Date, wasUsed: Bool, hits: Int? = nil, misses: Int? = nil, uploadedBytes: Int? = nil,
                    directReadBytes: Int? = nil, directReadsFailed: Bool = false) {
            self.recordedAt = recordedAt
            self.wasUsed = wasUsed
            self.hits = hits
            self.misses = misses
            self.uploadedBytes = uploadedBytes
            self.directReadBytes = directReadBytes
            self.directReadsFailed = directReadsFailed
        }
    }

    /// Nil when the load asked for no cache.
    public let requestedBytes: Int?
    public let reads: String?
    /// 0 when the engine ignored the request.
    public let allocatedBytes: Int?
    /// In tokens, as the engine reserved it.
    public let contextWindow: Int?
    public let lastUse: CacheUse?

    public init(requestedBytes: Int?, reads: String?, allocatedBytes: Int?, contextWindow: Int?, lastUse: CacheUse?) {
        self.requestedBytes = requestedBytes
        self.contextWindow = contextWindow
        self.reads = reads
        self.allocatedBytes = allocatedBytes
        self.lastUse = lastUse
    }
}

public struct ComparisonReply: Codable, Hashable, Sendable {
    /// Below this many tokens the speed is mostly noise.
    static let minimumTokens = 32

    public let prompt: FixedPrompt
    public let text: String
    public let perf: ProbePerf?

    public init(prompt: FixedPrompt, text: String, perf: ProbePerf?) {
        self.prompt = prompt
        self.text = text
        self.perf = perf
    }

    public var isLongEnough: Bool { (perf?.generatedTokens ?? 0) >= Self.minimumTokens }
}

/// Why a load does not count.
public enum ArmVoid: String, Codable, CaseIterable, Sendable {
    case noProof, wrongOption, otherWindow, alreadyLoaded, pagesStayed, leftApp, hot, lowPower, charging, memoryReaction
    case replyFailed, replyTooShort, tooSlow, stopped, appClosed
}

public enum ComparisonEnding: String, Codable, CaseIterable, Sendable {
    /// Four loads that count.
    case finished
    case stopped, closedWithOption, memory, tooHot, tooSlow, tooShort
    /// The same load did not count twice.
    case repeatedVoid
}

/// One load and its four replies.
public struct ComparisonArm: Codable, Hashable, Sendable {
    /// 0 to 3, in ``ComparisonSession/order``.
    public let position: Int
    public let isOn: Bool
    public let attempt: Int
    public let launchID: UUID
    public let startedAt: Date
    public private(set) var endedAt: Date?
    public private(set) var void: ArmVoid?
    public private(set) var engine: ArmEngineState?
    public var load: ModelLoadFigures?
    public var residentBeforeDrop: Int?
    /// Nil when iOS did not say; the load then goes on.
    public var residentAfterDrop: Int?
    public fileprivate(set) var replies: [ComparisonReply] = []
    public var memoryEvents = 0

    init(position: Int, isOn: Bool, attempt: Int, launchID: UUID, startedAt: Date) {
        self.position = position
        self.isOn = isOn
        self.attempt = attempt
        self.launchID = launchID
        self.startedAt = startedAt
    }

    public var isOpen: Bool { endedAt == nil }
    public var counts: Bool { endedAt != nil && void == nil }

    public func reply(to prompt: FixedPrompt) -> ComparisonReply? {
        replies.first { $0.prompt == prompt }
    }

    fileprivate mutating func close(_ why: ArmVoid?, engine: ArmEngineState? = nil, at date: Date) {
        endedAt = date
        void = why
        if let engine { self.engine = engine }
    }

    /// Nil when `state` proves that this load ran with what `plan` asks for.
    func problem(with state: ArmEngineState?, plan: ComparisonPlan) -> ArmVoid? {
        guard let state else { return .noProof }
        let newUse = state.lastUse.flatMap { $0.recordedAt >= startedAt ? $0 : nil }
        guard isOn else {
            return state.requestedBytes == nil && newUse == nil ? nil : .wrongOption
        }
        guard let requested = state.requestedBytes, let reads = state.reads else { return .noProof }
        guard requested == plan.setting.bytes, reads == plan.setting.reads?.rawValue else { return .wrongOption }
        guard let allocated = state.allocatedBytes, allocated > 0, let newUse, newUse.wasUsed else { return .noProof }
        let directBytes = newUse.directReadBytes ?? 0
        return switch plan.setting.reads {
        case .direct: directBytes > 0 && !newUse.directReadsFailed ? nil : .noProof
        case .mapped: directBytes == 0 ? nil : .wrongOption
        case .automatic, nil: nil
        }
    }
}

/// The journal and the order of a comparison. It decides nothing about the phone: the app tells it what happened and
/// saves it before each load and after each reply.
public struct ComparisonSession: Codable, Hashable, Sendable {
    /// Without, with, with, without: a phone that slows down steadily costs both the same.
    public static let order = [false, true, true, false]
    private static let attempts = 2

    public enum NextAction: Equatable, Sendable {
        case prepare(position: Int, isOn: Bool)
        case over(ComparisonEnding)
    }

    public private(set) var plan: ComparisonPlan
    public let createdAt: Date
    private let createdIn: UUID
    public private(set) var arms: [ComparisonArm] = []
    public private(set) var ending: ComparisonEnding?
    public var environment: InferenceEnvironment?
    /// The tokens every load asks for: one with the cache would reserve fewer by itself, and speed depends on them.
    public private(set) var contextWindow: Int?
    /// The critical warning run by the app at the end of the second load with the cache; nil when it was not.
    public var cacheMemoryEvent: MemoryEventEntry?

    public init(plan: ComparisonPlan, launchID: UUID, createdAt: Date) {
        self.plan = plan
        self.createdAt = createdAt
        createdIn = launchID
    }

    /// A copy that can leave the phone.
    func withoutPath() -> ComparisonSession {
        var copy = self
        copy.plan.removePath()
        return copy
    }

    public var countingArms: [ComparisonArm] { arms.filter(\.counts) }

    public var next: NextAction {
        if let ending { return .over(ending) }
        let position = min(countingArms.count, Self.order.count - 1)
        return .prepare(position: position, isOn: Self.order[position])
    }

    /// Keeps the first one, so every load asks for the same.
    public mutating func fixContextWindow(_ tokens: Int) {
        contextWindow = contextWindow ?? tokens
    }

    /// Whether the phone has to be restarted before the next load. Only another launch of the app can be checked.
    public func needsRestart(launchID: UUID) -> Bool {
        plan.preparation == .restart && ending == nil && (arms.last?.launchID ?? createdIn) == launchID
    }

    /// Call it just before the load.
    public mutating func begin(launchID: UUID, at date: Date) {
        guard case .prepare(let position, let isOn) = next, arms.last?.isOpen != true else { return }
        let attempt = arms.count { $0.position == position } + 1
        arms.append(ComparisonArm(position: position, isOn: isOn, attempt: attempt, launchID: launchID,
                                  startedAt: date))
    }

    /// Changes the figures of the load in progress; nothing without one.
    public mutating func updateOpenArm(_ change: (inout ComparisonArm) -> Void) {
        guard let index = arms.indices.last, arms[index].isOpen else { return }
        change(&arms[index])
    }

    /// A short reply ends the comparison: at temperature 0 it would be short again.
    public mutating func record(_ reply: ComparisonReply, at date: Date) {
        updateOpenArm { $0.replies.append(reply) }
        if !reply.isLongEnough { voidArm(.replyTooShort, at: date) }
    }

    /// Without `proof` that the option ran the load is void, however good its figures look.
    public mutating func finishArm(_ proof: ArmEngineState?, at date: Date) {
        guard let arm = arms.last, arm.isOpen else { return }
        let missing = FixedPrompt.allCases.contains { arm.reply(to: $0) == nil }
        let problem = missing ? .replyFailed : arm.problem(with: proof, plan: plan) ?? windowProblem(with: proof)
        updateOpenArm { $0.close(problem, engine: proof, at: date) }
        settle(after: problem, isOn: arm.isOn)
    }

    private func windowProblem(with state: ArmEngineState?) -> ArmVoid? {
        guard let window = state?.contextWindow else { return .noProof }
        guard let first = countingArms.first?.engine?.contextWindow else { return nil }
        return window == first ? nil : .otherWindow
    }

    public mutating func voidArm(_ why: ArmVoid, at date: Date) {
        guard let arm = arms.last, arm.isOpen else { return }
        updateOpenArm { $0.close(why, at: date) }
        settle(after: why, isOn: arm.isOn)
    }

    /// Ends the comparison now; a load in progress does not count.
    public mutating func end(_ why: ComparisonEnding, at date: Date) {
        guard ending == nil else { return }
        updateOpenArm { $0.close(Self.void(for: why), at: date) }
        ending = why
    }

    /// Call it at launch: a load another launch left open was cut by the app closing.
    public mutating func recover(launchID: UUID, at date: Date) {
        guard let arm = arms.last, arm.isOpen, arm.launchID != launchID else { return }
        voidArm(.appClosed, at: date)
    }

    private mutating func settle(after why: ArmVoid?, isOn: Bool) {
        guard ending == nil else { return }
        switch why {
        case nil: ending = countingArms.count == Self.order.count ? .finished : nil
        case .memoryReaction: ending = .memory
        case .replyTooShort: ending = .tooShort
        case .tooSlow: ending = .tooSlow
        case .stopped: ending = .stopped
        case .appClosed where isOn: ending = .closedWithOption
        case .noProof, .wrongOption, .otherWindow, .alreadyLoaded, .pagesStayed, .leftApp, .hot, .lowPower,
             .charging, .replyFailed, .appClosed:
            let position = arms.last?.position
            if arms.count(where: { $0.position == position }) >= Self.attempts { ending = .repeatedVoid }
        }
    }

    private static func void(for ending: ComparisonEnding) -> ArmVoid {
        switch ending {
        case .finished, .stopped, .repeatedVoid: .stopped
        case .closedWithOption: .appClosed
        case .memory: .memoryReaction
        case .tooHot: .hot
        case .tooSlow: .tooSlow
        case .tooShort: .replyTooShort
        }
    }
}

/// What iOS sent while a load of a comparison ran, read from the app's log.
public struct LoadMemoryEvents: Sendable {
    public let entries: [MemoryEventEntry]

    /// The warning the comparison runs by hand is not one, unless iOS sent a signal that joined it.
    public init(_ log: [MemoryEventEntry], launchID: UUID, since start: Date) {
        entries = log.filter {
            $0.launchID == launchID && $0.startedAt >= start && !($0.origin == .manual && $0.signalCount == 1)
        }
    }

    /// The app stopped a reply or unloaded the model, or will once the reply ends.
    public var madeTheAppReact: Bool { entries.contains { $0.reaction != .none } }

    /// Why the load does not count. A reaction cancels loads and replies, which then only say that they failed.
    public func reason(for failure: ArmVoid) -> ArmVoid {
        madeTheAppReact ? .memoryReaction : failure
    }
}
