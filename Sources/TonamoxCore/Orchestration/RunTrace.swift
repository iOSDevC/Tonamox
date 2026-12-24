import Foundation

/// The record of one task run, kept in memory with the task and written to disk only by ``RunTraceExporter``.
/// Its lines become `steps.jsonl`, its verdicts `review.json`.
public struct RunTrace: Sendable, Equatable, Codable {
    public let taskID: UUID
    /// Every event in recording order; `n` counts from 1.
    public private(set) var lines: [RunTraceLine]
    /// The user's latest verdict per step, in the order steps were first reviewed.
    public private(set) var verdicts: [StepVerdict]

    public init(taskID: UUID = UUID()) {
        self.taskID = taskID
        self.lines = []
        self.verdicts = []
    }

    /// Records the task's goal.
    public mutating func recordTask(goal: String, at date: Date = Date()) {
        append(.task(TaskEvent(goal: goal)), at: date)
    }

    /// Records an entry a step produced or received (a draft, pasted terminal output, a web result).
    public mutating func recordStep(
        _ stepID: TaskStepID?, origin: Provenance, text: String, entryID: TaskEntryID? = nil, at date: Date = Date()
    ) {
        append(.step(StepEvent(stepID: stepID?.rawValue, entryID: entryID?.rawValue, origin: origin, text: text)), at: date)
    }

    /// Records a store entry as a `step` line.
    public mutating func recordStep(_ entry: TaskEntry, at date: Date = Date()) {
        recordStep(entry.stepID, origin: entry.origin, text: entry.text, entryID: entry.id, at: date)
    }

    /// Records one engine call and returns its new call id. A cache hit gets an id too, but never a ledger id or
    /// usage: nothing was billed, and no `CostLedger.Record` is kept for a hit.
    @discardableResult
    public mutating func recordLLMCall(
        stepID: TaskStepID?, engine: String, systemPrompt: String?, source: LLMCallSource, at date: Date = Date()
    ) -> UUID {
        let callID = UUID()
        let event: LLMEvent
        switch source {
        case .cache:
            event = LLMEvent(stepID: stepID?.rawValue, callID: callID, engine: engine, systemPrompt: systemPrompt,
                             fromCache: true, ledgerRecordID: nil, usage: nil)
        case let .engine(ledgerRecordID, usage):
            event = LLMEvent(stepID: stepID?.rawValue, callID: callID, engine: engine, systemPrompt: systemPrompt,
                             fromCache: false, ledgerRecordID: ledgerRecordID, usage: usage.map(TraceUsage.init))
        }
        append(.llm(event), at: date)
        return callID
    }

    /// Records what an ``EgressPlan`` sent (or would have sent) and the consent result.
    public mutating func recordEgress(
        stepID: TaskStepID?, plan: EgressPlan, consent: EgressConsentResult, at date: Date = Date()
    ) {
        let event = EgressEvent(
            stepID: stepID?.rawValue, destination: plan.destination, consent: consent,
            redactionEnabled: plan.payload.redactionEnabled, manifest: plan.manifest.map(TraceManifestEntry.init))
        append(.egress(event), at: date)
    }

    /// Records the user's verdict on a step; a later verdict on the same step replaces it in ``verdicts``.
    public mutating func recordVerdict(
        stepID: TaskStepID, rating: StepVerdict.Rating, note: String? = nil, at date: Date = Date()
    ) {
        let review = StepVerdict(
            stepID: stepID.rawValue, outcome: rating, note: note, date: RunTraceExporter.exportable(date))
        append(.verdict(review), at: date)
        if let index = verdicts.firstIndex(where: { $0.stepID == review.stepID }) {
            verdicts[index] = review
        } else {
            verdicts.append(review)
        }
    }

    private mutating func append(_ event: RunTraceLine.LineEvent, at date: Date) {
        lines.append(RunTraceLine(n: lines.count + 1, t: RunTraceExporter.exportable(date), event: event))
    }

    /// A copy with every free-text field passed through `mask`; ids, counts and flags are kept.
    func masked(_ mask: (String) -> String) -> RunTrace {
        var copy = self
        copy.lines = lines.map { $0.masked(mask) }
        copy.verdicts = verdicts.map { $0.masked(mask) }
        return copy
    }
}

/// How an engine call was answered.
public enum LLMCallSource: Sendable, Equatable {
    /// Served from `ResponseCache`: no ledger record, no usage.
    case cache
    /// Run by the engine. `ledgerRecordID` is the `CostLedger.Record.id` when one was recorded; `usage` is nil when
    /// the engine reported none and is then left out of the trace, never written as 0.
    case engine(ledgerRecordID: UUID?, usage: TokenUsage?)
}

/// What the consent step decided for an egress.
public enum EgressConsentResult: String, Sendable, Equatable, Codable {
    case approved
    case declined
    /// Sent without a prompt (a policy that allows it, such as an approved task allowance).
    case notRequired
    /// Stopped before asking (open circuit breaker, guard refusal).
    case notAsked
}

/// One `steps.jsonl` line: `{n, t, kind, …}`, the event's fields flattened beside `n`, `t` and `kind`. Step and
/// entry ids are written as plain strings and numbers.
public struct RunTraceLine: Sendable, Equatable, Codable {
    public enum LineKind: String, Sendable, Codable {
        case task, step, llm, egress, verdict
    }

    public enum LineEvent: Sendable, Equatable {
        case task(TaskEvent)
        case step(StepEvent)
        case llm(LLMEvent)
        case egress(EgressEvent)
        case verdict(StepVerdict)
    }

    public let n: Int
    public let t: Date
    public let event: LineEvent

    public var kind: LineKind {
        switch event {
        case .task: .task
        case .step: .step
        case .llm: .llm
        case .egress: .egress
        case .verdict: .verdict
        }
    }

    init(n: Int, t: Date, event: LineEvent) {
        self.n = n
        self.t = t
        self.event = event
    }

    private enum CodingKeys: String, CodingKey {
        case n, t, kind
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        n = try container.decode(Int.self, forKey: .n)
        t = try container.decode(Date.self, forKey: .t)
        switch try container.decode(LineKind.self, forKey: .kind) {
        case .task: event = .task(try TaskEvent(from: decoder))
        case .step: event = .step(try StepEvent(from: decoder))
        case .llm: event = .llm(try LLMEvent(from: decoder))
        case .egress: event = .egress(try EgressEvent(from: decoder))
        case .verdict: event = .verdict(try StepVerdict(from: decoder))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(n, forKey: .n)
        try container.encode(t, forKey: .t)
        try container.encode(kind, forKey: .kind)
        // The event writes its own keys into the same JSON object.
        switch event {
        case let .task(payload): try payload.encode(to: encoder)
        case let .step(payload): try payload.encode(to: encoder)
        case let .llm(payload): try payload.encode(to: encoder)
        case let .egress(payload): try payload.encode(to: encoder)
        case let .verdict(payload): try payload.encode(to: encoder)
        }
    }

    func masked(_ mask: (String) -> String) -> RunTraceLine {
        switch event {
        case let .task(payload):
            return RunTraceLine(n: n, t: t, event: .task(TaskEvent(goal: mask(payload.goal))))
        case let .step(payload):
            return RunTraceLine(n: n, t: t, event: .step(StepEvent(
                stepID: payload.stepID, entryID: payload.entryID, origin: payload.origin.masked(mask),
                text: mask(payload.text))))
        case let .llm(payload):
            return RunTraceLine(n: n, t: t, event: .llm(LLMEvent(
                stepID: payload.stepID, callID: payload.callID, engine: mask(payload.engine),
                systemPrompt: payload.systemPrompt.map(mask), fromCache: payload.fromCache,
                ledgerRecordID: payload.ledgerRecordID, usage: payload.usage)))
        case let .egress(payload):
            return RunTraceLine(n: n, t: t, event: .egress(payload.masked(mask)))
        case let .verdict(payload):
            return RunTraceLine(n: n, t: t, event: .verdict(payload.masked(mask)))
        }
    }
}

public struct TaskEvent: Sendable, Equatable, Codable {
    public let goal: String
}

public struct StepEvent: Sendable, Equatable, Codable {
    public let stepID: String?
    public let entryID: Int?
    public let origin: Provenance
    public let text: String
}

public struct LLMEvent: Sendable, Equatable, Codable {
    public let stepID: String?
    /// New for every call, cache hits included.
    public let callID: UUID
    public let engine: String
    public let systemPrompt: String?
    public let fromCache: Bool
    /// The `CostLedger.Record.id`; nil for a cache hit or a call the ledger did not record.
    public let ledgerRecordID: UUID?
    /// Absent from the JSON when the engine reported none.
    public let usage: TraceUsage?
}

/// The token counts of a ``TokenUsage``, without transport metadata.
public struct TraceUsage: Sendable, Equatable, Codable {
    public let inputTokens: Int
    public let outputTokens: Int
    public let cachedInputTokens: Int?
    public let cacheWriteInputTokens: Int?
    public let reasoningTokens: Int?

    public init(_ usage: TokenUsage) {
        inputTokens = usage.inputTokens
        outputTokens = usage.outputTokens
        cachedInputTokens = usage.cachedInputTokens
        cacheWriteInputTokens = usage.cacheWriteInputTokens
        reasoningTokens = usage.reasoningTokens
    }
}

public struct EgressEvent: Sendable, Equatable, Codable {
    public let stepID: String?
    public let destination: EgressDestination
    public let consent: EgressConsentResult
    public let redactionEnabled: Bool
    public let manifest: [TraceManifestEntry]

    func masked(_ mask: (String) -> String) -> EgressEvent {
        EgressEvent(
            stepID: stepID,
            destination: EgressDestination(
                providerName: mask(destination.providerName), providerIdentity: mask(destination.providerIdentity),
                modelID: mask(destination.modelID), isLocalNetwork: destination.isLocalNetwork),
            consent: consent, redactionEnabled: redactionEnabled,
            manifest: manifest.map { $0.masked(mask) })
    }
}

/// An ``EgressManifestEntry`` as written to the trace.
public struct TraceManifestEntry: Sendable, Equatable, Codable {
    public let entryID: Int
    public let origin: Provenance
    public let labels: EntryLabels
    public let originalTokens: Int
    public let sentTokens: Int
    public let redactedCount: Int
    public let isFramed: Bool
    public let disposition: EgressManifestEntry.Inclusion

    public init(_ line: EgressManifestEntry) {
        self.init(entryID: line.entryID.rawValue, origin: line.origin, labels: line.labels,
                  originalTokens: line.originalTokens, sentTokens: line.sentTokens,
                  redactedCount: line.redactedCount, isFramed: line.isFramed, disposition: line.disposition)
    }

    init(entryID: Int, origin: Provenance, labels: EntryLabels, originalTokens: Int, sentTokens: Int,
         redactedCount: Int, isFramed: Bool, disposition: EgressManifestEntry.Inclusion) {
        self.entryID = entryID
        self.origin = origin
        self.labels = labels
        self.originalTokens = originalTokens
        self.sentTokens = sentTokens
        self.redactedCount = redactedCount
        self.isFramed = isFramed
        self.disposition = disposition
    }

    func masked(_ mask: (String) -> String) -> TraceManifestEntry {
        TraceManifestEntry(entryID: entryID, origin: origin.masked(mask), labels: labels,
                           originalTokens: originalTokens, sentTokens: sentTokens, redactedCount: redactedCount,
                           isFramed: isFramed, disposition: disposition)
    }
}

/// The user's verdict on one step: a `verdict` line and an entry of `review.json`.
public struct StepVerdict: Sendable, Equatable, Codable {
    public enum Rating: String, Sendable, Equatable, Codable {
        case good, partial, bad
    }

    public let stepID: String
    public let outcome: Rating
    public let note: String?
    public let date: Date

    private enum CodingKeys: String, CodingKey {
        case stepID
        case outcome = "verdict"
        case note
        case date = "reviewedAt"
    }

    func masked(_ mask: (String) -> String) -> StepVerdict {
        StepVerdict(stepID: stepID, outcome: outcome, note: note.map(mask), date: date)
    }
}

extension Provenance {
    func masked(_ mask: (String) -> String) -> Provenance {
        switch self {
        case .user: .user
        case let .local(engine): .local(engine: mask(engine))
        case let .remote(provider, model): .remote(provider: mask(provider), model: mask(model))
        case let .tool(name): .tool(name: mask(name))
        case let .web(source): .web(source: mask(source))
        }
    }
}

/// Writes a ``RunTrace`` to a folder as `steps.jsonl` and `review.json`, for the share sheet.
///
/// Masking is best-effort and runs on every free-text field (goal, step text, system prompts, engine and origin
/// names, destination, verdict notes): escape sequences and invisible characters are removed first, then
/// ``PIIRedactor`` (emails; keys and tokens with the known prefixes of common providers, GitHub, Slack, Stripe, AWS
/// and Tonamox; JWTs and `Bearer` tokens; private key blocks, also cut ones; URL passwords; long literals assigned to
/// an upper-case name ending in SECRET, TOKEN, PASSWORD or KEY) plus IPv4 addresses (dotted quads such as a four-part
/// version number are masked too). Times are written to the millisecond; ``RunTrace`` records them at that precision,
/// so a decoded file equals the trace it came from.
/// **Not masked:** usernames, `$HOME` and other paths, hostnames, IPv6 addresses, and keys or tokens in any other
/// form, in pasted output or system prompts alike. Ids, token counts, labels and dates are written as recorded.
public struct RunTraceExporter: Sendable {
    public static let stepsFileName = "steps.jsonl"
    public static let reviewFileName = "review.json"

    /// Where the files went and how many substrings were masked.
    public struct Export: Sendable, Equatable {
        public let folder: URL
        public let stepsFile: URL
        public let reviewFile: URL
        public let maskedCount: Int
    }

    private struct Review: Encodable {
        let taskID: UUID
        let verdicts: [StepVerdict]
    }

    private static let ipv4 = try! NSRegularExpression(
        pattern: #"(?<![\d.])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?!\d|\.\d)"#)
    private static let ipv4Placeholder = "[REDACTED_IPV4]"

    /// Configured once and never mutated, so sharing it across threads is safe.
    nonisolated(unsafe) private static let timestamps: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let lineEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom(encodeTimestamp)
        return encoder
    }()

    private static let reviewEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom(encodeTimestamp)
        return encoder
    }()

    /// `date` at the precision the export writes, so an exported trace decodes back equal.
    static func exportable(_ date: Date) -> Date {
        timestamps.date(from: timestamps.string(from: date)) ?? date
    }

    private static func encodeTimestamp(_ date: Date, to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(timestamps.string(from: date))
    }

    private static func decodeTimestamp(from decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let date = timestamps.date(from: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 time: \(text)")
        }
        return date
    }

    private let redactor = PIIRedactor()

    public init() {}

    /// Writes `trace`, masked, into `folder` (created with its parents if missing), replacing earlier files there.
    @discardableResult
    public func export(_ trace: RunTrace, to folder: URL) throws -> Export {
        var maskedCount = 0
        let masked = trace.masked { text in
            let result = mask(text)
            maskedCount += result.count
            return result.text
        }
        let stepsData = try Self.jsonLines(masked.lines)
        let reviewData = try Self.reviewEncoder.encode(Review(taskID: masked.taskID, verdicts: masked.verdicts))

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stepsFile = folder.appendingPathComponent(Self.stepsFileName, isDirectory: false)
        let reviewFile = folder.appendingPathComponent(Self.reviewFileName, isDirectory: false)
        try stepsData.write(to: stepsFile, options: .atomic)
        try reviewData.write(to: reviewFile, options: .atomic)
        return Export(folder: folder, stepsFile: stepsFile, reviewFile: reviewFile, maskedCount: maskedCount)
    }

    /// `text` with escapes and invisible characters removed and secrets, PII and IPv4 addresses replaced, and how
    /// many were replaced.
    public func mask(_ text: String) -> (text: String, count: Int) {
        // Sanitized first: an escape or invisible character inside a token hides it from the patterns.
        let redacted = redactor.redact(TerminalSanitizer.clean(text).text)
        let range = NSRange(redacted.redacted.startIndex..., in: redacted.redacted)
        let addresses = Self.ipv4.numberOfMatches(in: redacted.redacted, range: range)
        guard addresses > 0 else { return (redacted.redacted, redacted.count) }
        let out = Self.ipv4.stringByReplacingMatches(
            in: redacted.redacted, range: range, withTemplate: Self.ipv4Placeholder)
        return (out, redacted.count + addresses)
    }

    private static let lineDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(decodeTimestamp)
        return decoder
    }()

    static func jsonLines(_ lines: [RunTraceLine]) throws -> Data {
        var data = Data()
        for line in lines {
            data.append(try lineEncoder.encode(line))
            data.append(0x0A)
        }
        return data
    }

    /// Decodes a `steps.jsonl` file written by ``export(_:to:)``.
    public static func decodeLines(_ data: Data) throws -> [RunTraceLine] {
        try data.split(separator: 0x0A).map { try lineDecoder.decode(RunTraceLine.self, from: Data($0)) }
    }
}
