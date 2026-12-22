import Foundation

/// One generated test: the question sent as it is, the answer the generator expects, and the rule that grades it.
public struct GeneratedTestItem: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let prompt: String
    public let expected: String
    public let rule: GeneratedGradingRule

    public init(id: UUID = UUID(), prompt: String, expected: String, rule: GeneratedGradingRule) {
        self.id = id
        self.prompt = prompt
        self.expected = expected
        self.rule = rule
    }
}

/// The remote engine and model that wrote a set.
public struct GeneratedTestOrigin: Codable, Hashable, Sendable {
    public let engine: String
    public let model: String

    public init(engine: String, model: String) {
        self.engine = engine
        self.model = model
    }
}

/// The last run of a set, kept with the set and never in the battery's reports, expertise or comparison.
public struct GeneratedSetRun: Codable, Hashable, Sendable {
    public let date: Date
    public let modelTitle: String
    public let results: [ProbeResult]

    public init(date: Date, modelTitle: String, results: [ProbeResult]) {
        self.date = date
        self.modelTitle = modelTitle
        self.results = results
    }

    public var passedCount: Int { results.filter(\.countsAsPassed).count }
    public var gradedCount: Int { results.filter(\.state.isGraded).count }

    public func result(for item: GeneratedTestItem, in set: GeneratedTestSet) -> ProbeResult? {
        let probeID = set.probeID(for: item)
        return results.first { $0.probeID == probeID }
    }
}

/// A user's set of generated tests for one area. Stored on the device only; editable and deletable.
public struct GeneratedTestSet: Codable, Identifiable, Hashable, Sendable {
    public static let maximumNameLength = 60

    public let id: UUID
    public private(set) var name: String
    public let area: Capability
    public let createdAt: Date
    public let origin: GeneratedTestOrigin
    public private(set) var items: [GeneratedTestItem]
    public private(set) var lastRun: GeneratedSetRun?

    public init(id: UUID = UUID(), name: String, area: Capability, createdAt: Date, origin: GeneratedTestOrigin,
                items: [GeneratedTestItem], lastRun: GeneratedSetRun? = nil) {
        self.id = id
        self.name = name
        self.area = area
        self.createdAt = createdAt
        self.origin = origin
        self.items = items
        self.lastRun = lastRun
    }

    /// Never a battery id: those have no `generado.` prefix.
    public static let probePrefix = "generado."

    public func probeID(for item: GeneratedTestItem) -> String {
        Self.probePrefix + id.uuidString.lowercased() + "." + item.id.uuidString.lowercased()
    }

    /// The items as probes the battery's per-probe path runs, graded by their rules, with the area's system prompt.
    public var probes: [CapabilityProbe] {
        items.enumerated().map { offset, item in makeProbe(item, number: offset + 1) }
    }

    private func makeProbe(_ item: GeneratedTestItem, number: Int) -> CapabilityProbe {
        var probe = CapabilityProbe(
            id: probeID(for: item), area: area, level: Self.level(of: area),
            title: GeneratedTestText.itemTitle(number: number, prompt: item.prompt), turnPrompt: item.prompt,
            pastedOutputBytes: nil, request: item.prompt,
            expectation: item.expected + "\n" + item.rule.summary, contextGroup: area.contextGroup)
        probe.generatedRule = item.rule
        return probe
    }

    /// Only for display: a generated probe is never saved under a level.
    static func level(of area: Capability) -> CapabilityLevel {
        CapabilityLevel.allCases.first { $0.areas.contains(area) } ?? .basico
    }

    /// Nil when the trimmed name is empty; longer names are cut.
    public func renamed(_ newName: String) -> GeneratedTestSet? {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var copy = self
        copy.name = String(trimmed.prefix(Self.maximumNameLength))
        return copy
    }

    /// The item and its row of the last run go together.
    public func removingItem(_ itemID: UUID) -> GeneratedTestSet {
        guard let item = items.first(where: { $0.id == itemID }) else { return self }
        var copy = self
        copy.items.removeAll { $0.id == itemID }
        if let run = lastRun {
            let probeID = probeID(for: item)
            let kept = run.results.filter { $0.probeID != probeID }
            copy.lastRun = kept.isEmpty ? nil
                : GeneratedSetRun(date: run.date, modelTitle: run.modelTitle, results: kept)
        }
        return copy
    }

    /// Keeps only rows of items still in the set.
    public func recording(_ run: GeneratedSetRun) -> GeneratedTestSet {
        let current = Set(items.map(probeID(for:)))
        var copy = self
        copy.lastRun = GeneratedSetRun(date: run.date, modelTitle: run.modelTitle,
                                       results: run.results.filter { current.contains($0.probeID) })
        return copy
    }
}

/// The saved sets, versioned. A newer format this build cannot read is left untouched: the store refuses to write.
public enum GeneratedTestArchive {
    public static let defaultsKey = "capabilityTests.generatedSets"
    public static let formatVersion = 1

    struct Envelope: Codable {
        let version: Int
        let sets: [GeneratedTestSet]
    }

    struct VersionOnly: Decodable {
        let version: Int
    }

    public enum Unreadable: Equatable, Sendable {
        case newerFormat
        case damaged
    }

    public struct Decoded: Equatable, Sendable {
        public let sets: [GeneratedTestSet]
        /// Set when stored data exists but this build cannot read it.
        public let unreadable: Unreadable?

        public var isWritable: Bool { unreadable == nil }
    }

    public static func encode(_ sets: [GeneratedTestSet]) -> Data? {
        try? encoder.encode(Envelope(version: formatVersion, sets: sets))
    }

    public static func decode(_ data: Data?) -> Decoded {
        guard let data else { return Decoded(sets: [], unreadable: nil) }
        let version = try? decoder.decode(VersionOnly.self, from: data).version
        if let version, version > formatVersion { return Decoded(sets: [], unreadable: .newerFormat) }
        guard version == formatVersion, let envelope = try? decoder.decode(Envelope.self, from: data) else {
            return Decoded(sets: [], unreadable: .damaged)
        }
        return Decoded(sets: envelope.sets, unreadable: nil)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
