import CryptoKit
import Foundation

// G1 is a reference classification run: a frozen Python script (`g1.py`, sha 5b908969567ee892) over a fixed labelled
// set, neither of them in this repository. This is a Swift copy of that script: every rule here
// mirrors one line of it, and where Swift cannot do the same thing the difference is named.

/// One task of a labelled set: its definition and the labels an answer may take.
public struct ClassificationTask: Codable, Sendable, Equatable {
    public let definition: String
    public let labels: [String]

    public init(definition: String, labels: [String]) {
        self.definition = definition
        self.labels = labels
    }
}

public struct ClassificationItem: Codable, Sendable, Equatable {
    public let task: String
    public let text: String
    public let gold: String

    public init(task: String, text: String, gold: String) {
        self.task = task
        self.text = text
        self.gold = gold
    }
}

public enum ClassificationSetError: Error, Sendable, Equatable {
    case unreadable
    case malformed
    case empty
    /// An item names a task the set does not define, or the warm-up task is missing.
    case unknownTask(String)

    public var message: String {
        switch self {
        case .unreadable: "No se pudo leer el archivo del conjunto."
        case .malformed: "El conjunto no tiene la forma de g1-set.json (tasks, items)."
        case .empty: "El conjunto no tiene ningún elemento."
        case .unknownTask(let name): "El conjunto no define la tarea «\(String(name.prefix(40)))»."
        }
    }
}

/// A labelled set loaded from a file the user picked. It is never bundled: the G1 gold set stays outside the tree.
public struct ClassificationSet: Sendable, Equatable {
    /// The first 16 hex digits of the frozen G1 set's SHA-256.
    public static let registeredG1SHA = "1cb869d346d9d3b8"
    public static let maxFileBytes = 4 << 20

    public let tasks: [String: ClassificationTask]
    public let items: [ClassificationItem]
    /// The first 16 hex digits of the file's SHA-256, as `g1.py` records it.
    public let sha: String

    public var isRegisteredG1: Bool { sha == Self.registeredG1SHA }

    public init(data: Data) throws(ClassificationSetError) {
        struct File: Decodable {
            let tasks: [String: ClassificationTask]
            let items: [ClassificationItem]
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw .malformed }
        guard !file.items.isEmpty else { throw .empty }
        if let missing = file.items.first(where: { file.tasks[$0.task] == nil }) { throw .unknownTask(missing.task) }
        let warmUpTask = ClassificationSpec.warmUp.task
        guard file.tasks[warmUpTask] != nil else { throw .unknownTask(warmUpTask) }
        tasks = file.tasks
        items = file.items
        sha = Self.shortSHA(data)
    }

    public static func load(from url: URL) throws(ClassificationSetError) -> ClassificationSet {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= maxFileBytes else {
            throw .unreadable
        }
        return try ClassificationSet(data: data)
    }

    static func shortSHA(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined().prefix(16).lowercased()
    }
}

/// How a run is labelled. Only `.g1` may claim to be comparable with G1, and only with the registered set.
public enum ClassificationRunLabel: String, Codable, Sendable, CaseIterable {
    case g1
    case quickCheck = "quick_check"

    public static let quickCheckTitle = "comprobación rápida (no es G1)"

    public var title: String {
        switch self {
        case .g1: "G1"
        case .quickCheck: Self.quickCheckTitle
        }
    }
}

/// The fixed request and scoring rules of `g1.py`.
public enum ClassificationSpec {
    /// `g1.py` this runner reproduces (first 16 hex digits of its SHA-256).
    public static let reproducedScriptSHA = "5b908969567ee892"
    /// The evidence id of a passed parity check against `g1.py`; `nil` keeps every result labelled a quick check.
    public static let parityEvidence: String? = "g1-parity-2026-12-03"

    public static let system = "You are a text classifier. Reply with exactly one label from the given list, in "
        + "lowercase, and nothing else."
    public static let warmUp = ClassificationItem(task: "sentiment", text: "The weather is mild today.",
                                                  gold: "neutral")
    public static let timeout: Duration = .seconds(60)
    public static let maxTokens = 16
    /// One request plus up to three repeats after `429 rate_limited`.
    public static let attempts = 4
    public static let defaultRetryAfter = 60.0
    /// `g1.py` sleeps whatever `Retry-After` says; an hour is the cap here, so a huge value cannot trap the clock.
    public static let maxRetryAfter = 3600.0

    public static func prompt(for item: ClassificationItem, task: ClassificationTask) -> String {
        "Task: \(task.definition)\nLabels: \(task.labels.joined(separator: ", "))\nText: \(item.text)\nLabel:"
    }

    public static func body(model: String, item: ClassificationItem, task: ClassificationTask) throws -> Data {
        let payload: [String: Any] = [
            "model": model, "stream": false, "max_tokens": maxTokens, "reasoning_effort": "none", "temperature": 0,
            "messages": [["role": "system", "content": system],
                         ["role": "user", "content": prompt(for: item, task: task)]],
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }

    /// Python's `str.isspace` set, which `str.strip()` removes; Foundation's whitespace set differs at the edges.
    static let pythonWhitespace: Set<Unicode.Scalar> = {
        let values: [UInt32] = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x1C, 0x1D, 0x1E, 0x1F, 0x20, 0x85, 0xA0, 0x1680,
                                0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009,
                                0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
        return Set(values.compactMap(Unicode.Scalar.init))
    }()

    /// The characters `normalise` deletes anywhere in the answer.
    static let removed: Set<Unicode.Scalar> = Set("*_`#>\"'“”‘’.,;:!?()[]{}".unicodeScalars)

    /// `g1.py` `normalise`: strip, lowercase, delete punctuation and quotes anywhere, strip again.
    public static func normalise(_ answer: String) -> String {
        let lowered = strip(answer).lowercased()
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: lowered.unicodeScalars.filter { !removed.contains($0) })
        return strip(String(kept))
    }

    static func strip(_ text: String) -> String {
        let scalars = text.unicodeScalars
        guard let first = scalars.firstIndex(where: { !pythonWhitespace.contains($0) }),
              let last = scalars.lastIndex(where: { !pythonWhitespace.contains($0) }) else { return "" }
        return String(scalars[first...last])
    }

    /// Valid only with no reasoning text (an empty one counts as none), `finish_reason` exactly `stop` and a label
    /// from the task's list.
    public static func isValid(reasoning: String?, finishReason: String?, label: String, labels: [String]) -> Bool {
        isValid(hasReasoning: !(reasoning ?? "").isEmpty, finishReason: finishReason, label: label, labels: labels)
    }

    public static func isValid(hasReasoning: Bool, finishReason: String?, label: String, labels: [String]) -> Bool {
        !hasReasoning && finishReason == "stop" && labels.contains(label)
    }

    /// Python truthiness of a decoded JSON value, as `g1.py` tests `reasoning_content`: null, `""`, `0`, `false`,
    /// `[]` and `{}` are false.
    static func isTruthy(_ value: Any?) -> Bool {
        switch value {
        case nil, is NSNull: false
        case let text as String: !text.isEmpty
        // JSONSerialization decodes JSON booleans as NSNumber too; `false` and `0` both compare equal to zero.
        case let number as NSNumber: number != 0
        case let list as [Any]: !list.isEmpty
        case let object as [String: Any]: !object.isEmpty
        default: true
        }
    }

    /// Python's `round(x, digits)`: correctly rounded, ties to even on the exact binary value, as `%.*f` does.
    public static func round(_ value: Double, _ digits: Int) -> Double {
        Double(String(format: "%.*f", digits, value)) ?? value
    }

    static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

/// One job as `g1.py` writes it: the same keys, so its `report` reads these lines too.
public struct ClassificationJob: Codable, Sendable, Equatable {
    public var task: String
    public var gold: String
    /// Seconds spent waiting after `429 rate_limited`; never part of `seconds`.
    public var waited: Double
    public var status: Int?
    public var failed: Bool
    public var error: String?
    /// The last attempt only.
    public var seconds: Double?
    public var ignored: String?
    public var answer: String?
    public var label: String?
    public var valid: Bool?
    public var correct: Bool?
    public var finish: String?
    public var reasoning: Bool?
    public var promptTokens: Int?
    public var completionTokens: Int?
    public var run: Int?
    public var index: Int?

    enum CodingKeys: String, CodingKey {
        case task, gold, waited, status, failed, error, seconds, ignored, answer, label, valid, correct, finish,
             reasoning, run
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case index = "i"
    }

    public init(task: String, gold: String) {
        self.task = task
        self.gold = gold
        waited = 0
        failed = true
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        task = try container.decodeIfPresent(String.self, forKey: .task) ?? ""
        gold = try container.decodeIfPresent(String.self, forKey: .gold) ?? ""
        waited = try container.decodeIfPresent(Double.self, forKey: .waited) ?? 0
        status = try container.decodeIfPresent(Int.self, forKey: .status)
        failed = try container.decodeIfPresent(Bool.self, forKey: .failed) ?? false
        error = try container.decodeIfPresent(String.self, forKey: .error)
        seconds = try container.decodeIfPresent(Double.self, forKey: .seconds)
        ignored = try container.decodeIfPresent(String.self, forKey: .ignored)
        answer = try container.decodeIfPresent(String.self, forKey: .answer)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        valid = try container.decodeIfPresent(Bool.self, forKey: .valid)
        correct = try container.decodeIfPresent(Bool.self, forKey: .correct)
        finish = try container.decodeIfPresent(String.self, forKey: .finish)
        reasoning = try container.decodeIfPresent(Bool.self, forKey: .reasoning)
        promptTokens = try container.decodeIfPresent(Int.self, forKey: .promptTokens)
        completionTokens = try container.decodeIfPresent(Int.self, forKey: .completionTokens)
        run = try container.decodeIfPresent(Int.self, forKey: .run)
        index = try container.decodeIfPresent(Int.self, forKey: .index)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(task, forKey: .task)
        try container.encode(gold, forKey: .gold)
        try container.encode(waited, forKey: .waited)
        try container.encode(status, forKey: .status)
        try container.encode(failed, forKey: .failed)
        try container.encodeIfPresent(error, forKey: .error)
        try container.encodeIfPresent(seconds, forKey: .seconds)
        if !failed || status != nil { try container.encode(ignored, forKey: .ignored) }
        try container.encodeIfPresent(answer, forKey: .answer)
        try container.encodeIfPresent(label, forKey: .label)
        try container.encodeIfPresent(valid, forKey: .valid)
        try container.encodeIfPresent(correct, forKey: .correct)
        try container.encodeIfPresent(finish, forKey: .finish)
        try container.encodeIfPresent(reasoning, forKey: .reasoning)
        if !failed {
            try container.encode(promptTokens, forKey: .promptTokens)
            try container.encode(completionTokens, forKey: .completionTokens)
        }
        try container.encodeIfPresent(run, forKey: .run)
        try container.encodeIfPresent(index, forKey: .index)
    }
}

/// The `run_end` line: `wall` sums the jobs' own seconds, `elapsed` includes the rate-limit waits.
public struct ClassificationRunEnd: Codable, Sendable, Equatable {
    public let run: Int
    public let wall: Double
    public let elapsed: Double
    public let rateLimitWait: Double

    enum CodingKeys: String, CodingKey {
        case run = "run_end"
        case wall, elapsed
        case rateLimitWait = "rate_limit_wait"
    }

    public init(run: Int, wall: Double, elapsed: Double, rateLimitWait: Double) {
        self.run = run
        self.wall = wall
        self.elapsed = elapsed
        self.rateLimitWait = rateLimitWait
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        run = try container.decode(Int.self, forKey: .run)
        wall = try container.decode(Double.self, forKey: .wall)
        elapsed = try container.decodeIfPresent(Double.self, forKey: .elapsed) ?? 0
        rateLimitWait = try container.decodeIfPresent(Double.self, forKey: .rateLimitWait) ?? 0
    }
}

/// The `meta` line. `runner` and `label` tell this runner's files apart from `g1.py`'s, which carry `script_sha`.
public struct ClassificationMeta: Codable, Sendable, Equatable {
    public let side: String
    public let model: String
    public let setSHA: String
    public let runs: Int
    public let items: Int
    public let runner: String?
    public let label: ClassificationRunLabel?
    public let reproduces: String?

    enum CodingKeys: String, CodingKey {
        case side, model, runs, items, runner, label, reproduces
        case setSHA = "set_sha"
    }

    public init(side: String, model: String, setSHA: String, runs: Int, items: Int, label: ClassificationRunLabel) {
        self.side = side
        self.model = model
        self.setSHA = setSHA
        self.runs = runs
        self.items = items
        runner = "tonamox-swift"
        self.label = label
        reproduces = ClassificationSpec.reproducedScriptSHA
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        side = try container.decodeIfPresent(String.self, forKey: .side) ?? ""
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? ""
        setSHA = try container.decodeIfPresent(String.self, forKey: .setSHA) ?? ""
        runs = try container.decodeIfPresent(Int.self, forKey: .runs) ?? 0
        items = try container.decodeIfPresent(Int.self, forKey: .items) ?? 0
        runner = try container.decodeIfPresent(String.self, forKey: .runner)
        label = try? container.decodeIfPresent(ClassificationRunLabel.self, forKey: .label)
        reproduces = try container.decodeIfPresent(String.self, forKey: .reproduces)
    }
}

/// Everything one side wrote, in `g1.py`'s JSONL shape. Reading keeps `g1.py`'s `load` rules: the last `meta` wins,
/// jobs are grouped by `run` in file order and a run counts only with its `run_end` line.
public struct ClassificationSideLog: Sendable, Equatable {
    public var meta: ClassificationMeta?
    public var warmUp: ClassificationJob?
    public var jobs: [ClassificationJob] = []
    public var runEnds: [ClassificationRunEnd] = []

    public init(meta: ClassificationMeta? = nil) {
        self.meta = meta
    }

    public func jsonLines() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var lines: [String] = []
        if let meta {
            lines.append(try Self.line(["meta": meta], encoder))
        }
        if let warmUp {
            lines.append(try Self.line(["warmup": warmUp], encoder))
        }
        for runEnd in runEnds {
            lines += try jobs.filter { $0.run == runEnd.run }.map { try Self.line($0, encoder) }
            lines.append(try Self.line(runEnd, encoder))
        }
        let ended = Set(runEnds.map(\.run))
        lines += try jobs.filter { !ended.contains($0.run ?? -1) }.map { try Self.line($0, encoder) }
        return lines.map { $0 + "\n" }.joined()
    }

    private static func line(_ value: some Encodable, _ encoder: JSONEncoder) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    /// Parses `g1.py` or runner output. A line that is not JSON is refused, as `json.loads` would.
    public static func parse(_ text: String) throws -> ClassificationSideLog {
        var log = ClassificationSideLog()
        let decoder = JSONDecoder()
        for line in lines(text) where !line.allSatisfy(\.isWhitespace) {
            try log.take(line, decoder)
        }
        return log
    }

    /// Python's universal newlines: `\n`, `\r` and `\r\n` only. `g1.py` leaves U+0085, U+2028 and U+2029 raw inside
    /// JSON strings, so they must not end a line here. Split on scalars: `"\r\n"` is a single Character.
    static func lines(_ text: String) -> [String] {
        text.unicodeScalars.split(omittingEmptySubsequences: true) { $0 == "\n" || $0 == "\r" }
            .map { String(String.UnicodeScalarView($0)) }
    }

    private mutating func take(_ line: String, _ decoder: JSONDecoder) throws {
        let data = Data(line.utf8)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClassificationReportError.malformedLog
        }
        if let meta = object["meta"], let encoded = try? JSONSerialization.data(withJSONObject: meta) {
            self.meta = try decoder.decode(ClassificationMeta.self, from: encoded)
        } else if object["run_end"] != nil {
            runEnds.append(try decoder.decode(ClassificationRunEnd.self, from: data))
        } else if object["run"] != nil {
            jobs.append(try decoder.decode(ClassificationJob.self, from: data))
        } else if let warm = object["warmup"], let encoded = try? JSONSerialization.data(withJSONObject: warm) {
            warmUp = try decoder.decode(ClassificationJob.self, from: encoded)
        }
    }
}

/// Where a run is, for a progress display.
public struct ClassificationProgress: Sendable, Equatable {
    public let run: Int
    public let runs: Int
    public let done: Int
    public let items: Int
    /// Seconds of the `429 rate_limited` wait in progress, if any.
    public let waiting: Double?
}

public enum ClassificationRunError: Error, Sendable, Equatable {
    /// A run labelled G1 with a set whose sha is not the registered one.
    case notRegisteredSet(String)
    case noRuns

    public var message: String {
        switch self {
        case .notRegisteredSet(let sha):
            "El conjunto (sha \(sha)) no es el registrado para la clasificación de referencia (\(ClassificationSet.registeredG1SHA)): una "
                + "ejecución etiquetada G1 se rechaza. Usa «\(ClassificationRunLabel.quickCheckTitle)»."
        case .noRuns: "Indica al menos una vuelta."
        }
    }
}

/// Runs a labelled set against one served model, one request at a time, as `g1.py run` does. `send` posts a
/// prepared chat body and returns the answer whatever its status: a usbmux tunnel to an iPhone, the Mac's
/// `tonamox serve`, or a test server. The key stays inside `send`.
public struct ClassificationRunner: Sendable {
    public typealias Send = @Sendable (Data) async throws -> WorkerHTTPResponse
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    private let send: Send
    private let sleep: Sleep

    public init(send: @escaping Send, sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.send = send
        self.sleep = sleep
    }

    /// The label is checked before any request: a G1 run with another set never starts.
    public static func check(_ set: ClassificationSet, label: ClassificationRunLabel, runs: Int)
        throws(ClassificationRunError) {
        guard runs >= 1 else { throw .noRuns }
        if label == .g1, !set.isRegisteredG1 { throw .notRegisteredSet(set.sha) }
    }

    /// Warm-up, then `runs` passes over every item in order. Throws `CancellationError` when cancelled, with no
    /// partial run recorded as failed.
    public func run(_ set: ClassificationSet, model: String, side: String, label: ClassificationRunLabel,
                    runs: Int, progress: @Sendable (ClassificationProgress) async -> Void = { _ in })
        async throws -> ClassificationSideLog {
        try Self.check(set, label: label, runs: runs)
        var log = ClassificationSideLog(meta: ClassificationMeta(side: side, model: model, setSHA: set.sha, runs: runs,
                                                                 items: set.items.count, label: label))
        log.warmUp = try await job(ClassificationSpec.warmUp, model: model, set: set) { _ in }
        for number in 1...runs {
            let started = ContinuousClock.now
            var work = 0.0
            var waited = 0.0
            for (index, item) in set.items.enumerated() {
                let at = Self.position(run: number, runs: runs, done: index, items: set.items.count)
                await progress(at(nil))
                var result = try await job(item, model: model, set: set) { await progress(at($0)) }
                result.run = number
                result.index = index
                work += result.seconds ?? 0
                waited += result.waited
                log.jobs.append(result)
            }
            log.runEnds.append(Self.runEnd(number, work: work, waited: waited,
                                           elapsed: ContinuousClock.now - started))
        }
        await progress(Self.position(run: runs, runs: runs, done: set.items.count, items: set.items.count)(nil))
        return log
    }

    private static func position(run: Int, runs: Int, done: Int, items: Int) -> @Sendable (Double?)
        -> ClassificationProgress {
        { ClassificationProgress(run: run, runs: runs, done: done, items: items, waiting: $0) }
    }

    /// `wall` is the summed job seconds; `elapsed` includes the rate-limit waits.
    private static func runEnd(_ run: Int, work: Double, waited: Double, elapsed: Duration) -> ClassificationRunEnd {
        ClassificationRunEnd(run: run, wall: ClassificationSpec.round(work, 2),
                             elapsed: ClassificationSpec.round(ClassificationSpec.seconds(elapsed), 2),
                             rateLimitWait: ClassificationSpec.round(waited, 1))
    }

    /// `g1.py` `one`: up to four attempts; after each `429 rate_limited` it waits `Retry-After` (default 60 s),
    /// counted in `waited`, even after the last attempt. `seconds` is the last attempt alone.
    func job(_ item: ClassificationItem, model: String, set: ClassificationSet,
             waiting: @Sendable (Double) async -> Void) async throws -> ClassificationJob {
        try Task.checkCancellation()
        var out = ClassificationJob(task: item.task, gold: item.gold)
        guard let task = set.tasks[item.task] else {
            out.error = ClassificationSetError.unknownTask(item.task).message
            return out
        }
        let body = try ClassificationSpec.body(model: model, item: item, task: task)
        var response: WorkerHTTPResponse?
        for _ in 0..<ClassificationSpec.attempts {
            let started = ContinuousClock.now
            do {
                response = try await send(body)
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                out.seconds = Self.secondsSince(started)
                out.error = Self.describe(error)
                return out
            }
            out.seconds = Self.secondsSince(started)
            guard let answered = response, Self.isRateLimited(answered) else { break }
            let pause = Self.retryAfter(answered)
            out.waited = ClassificationSpec.round(out.waited + pause, 1)
            await waiting(pause)
            try await sleep(Self.duration(pause))
        }
        guard let response else { return out }
        out.status = response.status
        out.ignored = response.headers["x-tonamox-ignored-params"]
        guard response.status == 200 else {
            out.error = String(String(decoding: response.body.prefix(200), as: UTF8.self))
            return out
        }
        guard let reply = Self.reply(response.body) else {
            out.error = "malformed body"
            return out
        }
        let label = ClassificationSpec.normalise(reply.content)
        let valid = ClassificationSpec.isValid(hasReasoning: reply.hasReasoning, finishReason: reply.finish,
                                               label: label, labels: task.labels)
        out.failed = false
        out.answer = String(String.UnicodeScalarView(reply.content.unicodeScalars.prefix(80)))
        out.label = label
        out.valid = valid
        out.correct = valid && label == item.gold
        out.finish = reply.finish
        out.reasoning = reply.hasReasoning
        out.promptTokens = reply.promptTokens
        out.completionTokens = reply.completionTokens
        return out
    }

    private static func secondsSince(_ start: ContinuousClock.Instant) -> Double {
        ClassificationSpec.round(ClassificationSpec.seconds(ContinuousClock.now - start), 3)
    }

    private static func duration(_ seconds: Double) -> Duration {
        .milliseconds(Int64((seconds * 1000).rounded()))
    }

    /// `g1.py` looks for the quoted code anywhere in the body, not in a parsed field.
    static func isRateLimited(_ response: WorkerHTTPResponse) -> Bool {
        response.status == 429 && response.body.range(of: Data(#""rate_limited""#.utf8)) != nil
    }

    /// `float(Retry-After or 60)`; a value Python could not parse, or a negative one, falls back to 60 s, and a
    /// larger one is capped at `maxRetryAfter`.
    static func retryAfter(_ response: WorkerHTTPResponse) -> Double {
        guard let text = response.headers["retry-after"], !text.isEmpty else {
            return ClassificationSpec.defaultRetryAfter
        }
        guard let value = Double(ClassificationSpec.strip(text)), value.isFinite, value >= 0 else {
            return ClassificationSpec.defaultRetryAfter
        }
        return min(value, ClassificationSpec.maxRetryAfter)
    }

    struct Reply {
        let content: String
        let hasReasoning: Bool
        let finish: String?
        let promptTokens: Int?
        let completionTokens: Int?
    }

    static func reply(_ body: Data) -> Reply? {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let choice = (object["choices"] as? [[String: Any]])?.first else { return nil }
        let message = choice["message"] as? [String: Any] ?? [:]
        let usage = object["usage"] as? [String: Any]
        return Reply(content: message["content"] as? String ?? "",
                     hasReasoning: ClassificationSpec.isTruthy(message["reasoning_content"]),
                     finish: choice["finish_reason"] as? String, promptTokens: usage?["prompt_tokens"] as? Int,
                     completionTokens: usage?["completion_tokens"] as? Int)
    }

    /// The text of a transport failure, capped as `g1.py` caps `repr(e)`; never the request, so never the key.
    static func describe(_ error: any Error) -> String {
        let text = switch error {
        case let error as WorkerHTTPError: error.message
        case let error as WorkerFailure: error.message
        case let error as LocalServeError: error.message
        default: String(describing: type(of: error))
        }
        return String(text.prefix(200))
    }
}
