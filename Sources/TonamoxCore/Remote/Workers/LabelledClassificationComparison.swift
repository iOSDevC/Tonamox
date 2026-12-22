import Foundation

/// The name a side's log is filed under: `g1-<name>.jsonl`. The reference side is always `mac`.
public enum ClassificationSideName {
    public static let reference = "mac"
    public static let fallback = "iphone"
    public static let maxLength = 40
    static let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-".unicodeScalars)

    /// `nil` when `name` can be a file name next to the reference's; otherwise the reason, for the UI.
    public static func problem(_ name: String) -> String? {
        if name.isEmpty || name.count > maxLength {
            return "La etiqueta del lado necesita de 1 a \(maxLength) caracteres."
        }
        if !name.unicodeScalars.allSatisfy(allowed.contains) {
            return "La etiqueta del lado solo admite letras sin acento, cifras, punto, guion y guion bajo."
        }
        if name.hasPrefix(".") {
            return "La etiqueta del lado no puede empezar por punto."
        }
        // APFS is case-insensitive by default: g1-Mac.jsonl would overwrite the reference's file.
        if name.lowercased() == reference {
            return "«\(reference)» es el nombre del lado de referencia: elige otra etiqueta."
        }
        return nil
    }

    /// A saved tag that no longer passes (one stored before the check existed) falls back to `iphone`.
    public static func usable(_ saved: String?) -> String {
        guard let saved, problem(saved) == nil else { return fallback }
        return saved
    }
}

/// One side's finished log with its summary.
public struct ClassificationSideResult: Sendable, Equatable {
    public let name: String
    public let log: ClassificationSideLog
    public let summary: ClassificationSideSummary

    public init(name: String, log: ClassificationSideLog) throws(ClassificationReportError) {
        self.name = name
        self.log = log
        summary = try ClassificationSideSummary(log)
    }
}

/// A finished comparison: the measured side, and the reference when it ran.
public struct ClassificationOutcome: Sendable, Equatable {
    public let label: ClassificationRunLabel
    public let setSHA: String
    public let measured: ClassificationSideResult
    public let reference: ClassificationSideResult?
    public let comparison: ClassificationComparison?
    /// Why the reference has no result although it was asked for; the measured side is kept.
    public let referenceProblem: String?

    public init(label: ClassificationRunLabel, setSHA: String, measured: ClassificationSideResult,
                reference: ClassificationSideResult? = nil, comparison: ClassificationComparison? = nil,
                referenceProblem: String? = nil) {
        self.label = label
        self.setSHA = setSHA
        self.measured = measured
        self.reference = reference
        self.comparison = comparison
        self.referenceProblem = referenceProblem
    }

    public var title: String {
        Self.title(label: label, setSHA: setSHA, hasReference: reference != nil)
    }

    /// «G1» only for a G1-labelled run on the registered set, measured against a reference side, once the runner
    /// passed its parity check with `g1.py`; anything else is a quick check.
    static func title(label: ClassificationRunLabel, setSHA: String, hasReference: Bool,
                      parity: String? = ClassificationSpec.parityEvidence) -> String {
        let isG1 = label == .g1 && setSHA == ClassificationSet.registeredG1SHA && hasReference && parity != nil
        return isG1 ? ClassificationRunLabel.g1.title : ClassificationRunLabel.quickCheckTitle
    }
}

/// The reference could not be set up, so the measured side never started.
public struct ClassificationReferenceError: Error, Sendable, Equatable {
    public let message: String
}

/// The measured side, then the reference, one request at a time. The reference is checked before the measured side
/// starts; if it fails after that, the measured side's finished log is kept with the reason.
public enum ClassificationComparisonRun {
    public struct Target: Sendable {
        public let name: String
        public let model: String
        public let runner: ClassificationRunner

        public init(name: String, model: String, runner: ClassificationRunner) {
            self.name = name
            self.model = model
            self.runner = runner
        }
    }

    public typealias Progress = @Sendable (_ side: String, ClassificationProgress?) async -> Void

    public static func run(_ set: ClassificationSet, label: ClassificationRunLabel, runs: Int, measured: Target,
                           reference: (@Sendable () async throws -> Target)?,
                           progress: @escaping Progress = { _, _ in }) async throws -> ClassificationOutcome {
        try ClassificationRunner.check(set, label: label, runs: runs)
        var resolved: Target?
        if let reference {
            do {
                resolved = try await reference()
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                throw ClassificationReferenceError(message: describeReference(error))
            }
        }
        let side = try await result(measured, set: set, label: label, runs: runs, progress: progress)
        guard let resolved else { return ClassificationOutcome(label: label, setSHA: set.sha, measured: side) }
        do {
            let referenceSide = try await result(resolved, set: set, label: label, runs: runs, progress: progress)
            let compared = try ClassificationReport.compare(side: side.summary, reference: referenceSide.summary)
            return ClassificationOutcome(label: label, setSHA: set.sha, measured: side, reference: referenceSide,
                                         comparison: compared)
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            return ClassificationOutcome(label: label, setSHA: set.sha, measured: side,
                                         referenceProblem: describeReference(error))
        }
    }

    private static func result(_ target: Target, set: ClassificationSet, label: ClassificationRunLabel, runs: Int,
                               progress: @escaping Progress) async throws -> ClassificationSideResult {
        let name = target.name
        await progress(name, nil)
        let log = try await target.runner.run(set, model: target.model, side: name, label: label, runs: runs) {
            await progress(name, $0)
        }
        return try ClassificationSideResult(name: name, log: log)
    }

    /// The reference is the Mac's `tonamox serve`, so its transport errors are worded for it, not for the iPhone.
    static func describeReference(_ error: any Error) -> String {
        if let error = error as? ClassificationReportError { return error.message }
        if let error = error as? ClassificationRunError { return error.message }
        return LocalServe.message(for: error)
    }
}

/// Writes `g1-<side>.jsonl` per side (readable by `g1.py report`) and, with a reference, `report.json`. Nothing is
/// written unless every name is distinct and none exists yet, so G1's own files stay as they are.
public enum ClassificationExport {
    public enum Failure: Error, Equatable, LocalizedError {
        case exists(String)
        case duplicate(String)
        case badSideName(String)

        public var errorDescription: String? {
            switch self {
            case .exists(let name): "Ya existe «\(name)» en esa carpeta: no se sobrescribe. Elige otra."
            case .duplicate(let name): "Dos lados se exportarían como «\(name)»: cambia la etiqueta del lado."
            case .badSideName(let reason): reason
            }
        }
    }

    public static let reportName = "report.json"

    public static func files(for outcome: ClassificationOutcome) throws -> [(name: String, data: Data)] {
        let sides = [outcome.measured] + (outcome.reference.map { [$0] } ?? [])
        if let bad = ClassificationSideName.problem(outcome.measured.name) { throw Failure.badSideName(bad) }
        var files = try sides.map { ("g1-\($0.name).jsonl", Data(try $0.log.jsonLines().utf8)) }
        if let reference = outcome.reference, let comparison = outcome.comparison {
            files.append((reportName, try ClassificationReport.json(reference: reference.summary,
                                                                    comparisons: [comparison])))
        }
        var seen = Set<String>()
        for (name, _) in files where !seen.insert(name.lowercased()).inserted {
            throw Failure.duplicate(name)
        }
        return files.map { (name: $0.0, data: $0.1) }
    }

    public static func write(_ outcome: ClassificationOutcome, to directory: URL) throws {
        let files = try files(for: outcome)
        let manager = FileManager.default
        if let taken = files.first(where: { manager.fileExists(atPath: target($0.name, directory).path) }) {
            throw Failure.exists(taken.name)
        }
        for file in files {
            try file.data.write(to: target(file.name, directory), options: .withoutOverwriting)
        }
    }

    private static func target(_ name: String, _ directory: URL) -> URL {
        directory.appending(path: name, directoryHint: .notDirectory)
    }
}
