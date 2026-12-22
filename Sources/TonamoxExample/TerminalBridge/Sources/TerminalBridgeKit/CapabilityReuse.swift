import Foundation

/// The settings a new battery run would use, compared with a saved report's to decide what it can keep.
public struct CapabilityRunSettings: Hashable, Sendable {
    /// Nil when the engine sends no temperature (``ProviderPreset/honoursTemperature`` false): it never differs.
    public let temperature: Double?
    /// ``BatteryReasoning/labelText``, nil for engines without reasoning control, as ``CapabilityReport/reasoning``.
    public let reasoning: String?
    /// ``BatteryReasoning/legacyDefaults``: lets a pre-per-model `auto:<n>` report match.
    public let legacyReasoningDefaults: ReasoningLabel?
    /// ``ReplyLength/tokens``.
    public let answerLength: Int
    /// ``InferenceEnvironment/fingerprint`` of the new run; nil keeps every saved row whatever produced it.
    public let environmentFingerprint: InferenceFingerprint?

    public init(temperature: Double?, reasoning: String?, legacyReasoningDefaults: ReasoningLabel? = nil,
                answerLength: Int, environmentFingerprint: InferenceFingerprint? = nil) {
        self.temperature = temperature
        self.reasoning = reasoning
        self.legacyReasoningDefaults = legacyReasoningDefaults
        self.answerLength = answerLength
        self.environmentFingerprint = environmentFingerprint
    }
}

/// Which probes of a level a new run keeps from the model's saved report instead of running them again.
public struct CapabilityReusePlan: Hashable, Sendable {
    /// Saved rows to keep, by probe id, each recorded with the temperature it was produced at.
    public let reused: [String: ProbeResult]
    /// The probes to run, in the order given.
    public let toRun: [String]

    /// A saved row is kept only when the report is of the same level and battery version, has the same reply length
    /// and reasoning setting, and the row has an outcome other than a timeout, ran at `settings.temperature` and,
    /// when its run session is known, in an environment with the same fingerprint.
    /// `probeIDs`: the included probes, in run order. `reusingSaved` false («Repetir todas») runs every probe.
    public init(probeIDs: [String], level: CapabilityLevel, saved: CapabilityReport?, settings: CapabilityRunSettings,
                reusingSaved: Bool = true) {
        guard reusingSaved, let saved, Self.settingsMatch(saved, level: level, settings: settings) else {
            reused = [:]
            toRun = probeIDs
            return
        }
        var kept: [String: ProbeResult] = [:]
        var pending: [String] = []
        for probeID in probeIDs {
            if let result = saved.result(for: probeID), Self.isReusable(result, in: saved, settings: settings) {
                kept[probeID] = result.produced(at: saved.temperature(of: result))
            } else {
                pending.append(probeID)
            }
        }
        reused = kept
        toRun = pending
    }

    public var isEmpty: Bool { toRun.isEmpty }

    private static func settingsMatch(_ saved: CapabilityReport, level: CapabilityLevel,
                                      settings: CapabilityRunSettings) -> Bool {
        saved.level == level && saved.isComparable && saved.answerLength == settings.answerLength
            && reasoningMatches(saved.reasoning, settings: settings)
    }

    /// Labels hold resolved values, so a default choice and an explicit one of the same value match; a legacy
    /// label matches only where it parses to the same run.
    static func reasoningMatches(_ saved: String?, settings: CapabilityRunSettings) -> Bool {
        guard let current = settings.reasoning else { return saved == nil }
        if saved == current { return true }
        guard let parsed = ReasoningLabel.parse(current) else { return false }
        return ReasoningLabel.sameRun(saved: saved, current: parsed, legacyDefaults: settings.legacyReasoningDefaults)
    }

    private static func isReusable(_ result: ProbeResult, in saved: CapabilityReport,
                                   settings: CapabilityRunSettings) -> Bool {
        // A timeout says more about that run (heat, a busy server) than about the model.
        guard result.state.isGraded, result.state != .timedOut else { return false }
        // Rows without a readable run (older reports, a run from a newer build) cannot be told apart: they match.
        if let current = settings.environmentFingerprint, let run = saved.run(of: result),
           run.environment.fingerprint != current {
            return false
        }
        guard let temperature = settings.temperature else { return true }
        // Before rows recorded their temperature, «Repetir fallidas» could rerun a non-passed row at another one
        // without a trace: only a passed row is known to have run at the report's.
        if result.temperature == nil, result.state != .passed { return false }
        return CapabilityReport.roundedTemperature(saved.temperature(of: result))
            == CapabilityReport.roundedTemperature(temperature)
    }
}

extension CapabilityReport {
    /// Whether a run in an environment with `fingerprint` can go on with this report, repeating the probes in
    /// `repeated`: every other graded row ran in that environment too. A row whose run is not known matches.
    public func canContinue(in fingerprint: InferenceFingerprint?, repeating repeated: Set<String>) -> Bool {
        guard let fingerprint else { return true }
        return results.allSatisfy { result in
            guard result.state.isGraded, !repeated.contains(result.probeID), let run = run(of: result) else { return true }
            return run.environment.fingerprint == fingerprint
        }
    }
}
