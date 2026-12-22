import Foundation

/// How fast one probe ran, as the engine reported it: a plain mirror of TonamoxCore's `GenerationStats` (the Kit
/// cannot import it) plus the device's thermal state and memory footprint around the attempt.
public struct ProbePerf: Codable, Hashable, Sendable {
    public let source: ProbePerfSource
    /// The backend's raw name (`mlx`, `llamaCpp`…), for the export.
    public let backend: String
    public let timeToFirstToken: Double
    public let prefillTokensPerSecond: Double?
    public let decodeTokensPerSecond: Double?
    public let promptTokens: Int
    public let generatedTokens: Int
    public let thermalAtStart: ProbeThermalState?
    public let thermalAtEnd: ProbeThermalState?
    /// The worst state seen from start to end, never cooler than either end; nil in reports saved before it was kept.
    public let thermalPeak: ProbeThermalState?
    public let footprintBytesAtStart: Int?
    public let footprintBytesAtEnd: Int?
    /// Inter-token intervals; nil for estimated numbers and engines that do not time each token.
    public let intervals: ProbeDecodeIntervals?

    public init(source: ProbePerfSource, backend: String, timeToFirstToken: Double, prefillTokensPerSecond: Double?,
                decodeTokensPerSecond: Double?, promptTokens: Int, generatedTokens: Int,
                thermalAtStart: ProbeThermalState? = nil, thermalAtEnd: ProbeThermalState? = nil,
                footprintBytesAtStart: Int? = nil, footprintBytesAtEnd: Int? = nil,
                intervals: ProbeDecodeIntervals? = nil, thermalPeak: ProbeThermalState? = nil) {
        self.source = source
        self.backend = backend
        self.timeToFirstToken = timeToFirstToken
        self.prefillTokensPerSecond = prefillTokensPerSecond
        self.decodeTokensPerSecond = decodeTokensPerSecond
        self.promptTokens = promptTokens
        self.generatedTokens = generatedTokens
        self.thermalAtStart = thermalAtStart
        self.thermalAtEnd = thermalAtEnd
        var peak = ThermalPeakTracker(thermalAtStart)
        peak.record(thermalAtEnd)
        peak.record(thermalPeak)
        self.thermalPeak = thermalPeak == nil ? nil : peak.worst
        self.footprintBytesAtStart = footprintBytesAtStart
        self.footprintBytesAtEnd = footprintBytesAtEnd
        self.intervals = source == .estimated ? nil : intervals
    }

    /// Only runtime counters give an exact prompt count; llama.cpp's is estimated from the text.
    public var isPrefillApproximate: Bool { source != .runtime }

    private enum CodingKeys: String, CodingKey {
        case source, backend, timeToFirstToken, prefillTokensPerSecond, decodeTokensPerSecond, promptTokens
        case generatedTokens, thermalAtStart, thermalAtEnd, footprintBytesAtStart, footprintBytesAtEnd, intervals
        case thermalPeak
    }

    /// A value written by a newer build must not make the whole report unreadable: an unknown thermal state reads as
    /// nil, an unknown provenance as estimated, the least trusted.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let source = (try? container.decode(ProbePerfSource.self, forKey: .source)) ?? .estimated
        self.init(
            source: source,
            backend: try container.decode(String.self, forKey: .backend),
            timeToFirstToken: try container.decode(Double.self, forKey: .timeToFirstToken),
            prefillTokensPerSecond: try container.decodeIfPresent(Double.self, forKey: .prefillTokensPerSecond),
            decodeTokensPerSecond: try container.decodeIfPresent(Double.self, forKey: .decodeTokensPerSecond),
            promptTokens: try container.decode(Int.self, forKey: .promptTokens),
            generatedTokens: try container.decode(Int.self, forKey: .generatedTokens),
            thermalAtStart: (try? container.decodeIfPresent(ProbeThermalState.self, forKey: .thermalAtStart)) ?? nil,
            thermalAtEnd: (try? container.decodeIfPresent(ProbeThermalState.self, forKey: .thermalAtEnd)) ?? nil,
            footprintBytesAtStart: try container.decodeIfPresent(Int.self, forKey: .footprintBytesAtStart),
            footprintBytesAtEnd: try container.decodeIfPresent(Int.self, forKey: .footprintBytesAtEnd),
            intervals: try container.decodeIfPresent(ProbeDecodeIntervals.self, forKey: .intervals),
            thermalPeak: (try? container.decodeIfPresent(ProbeThermalState.self, forKey: .thermalPeak)) ?? nil)
    }
}

/// Raw values equal TonamoxCore's `GenerationStats.Provenance`.
public enum ProbePerfSource: String, Codable, Hashable, Sendable, CaseIterable {
    /// MLX's exact counters.
    case runtime
    /// Timed stream, prompt tokens estimated (llama.cpp).
    case measured
    /// Counts estimated from text length.
    case estimated
}

/// Mirror of `ProcessInfo.ThermalState`.
public enum ProbeThermalState: String, Codable, Hashable, Sendable, CaseIterable {
    case nominal, fair, serious, critical
}

/// Mirror of TonamoxCore's `DecodeIntervalStats`.
public struct ProbeDecodeIntervals: Codable, Hashable, Sendable {
    public let sampleCount: Int
    public let p50Seconds: Double
    public let p95Seconds: Double
    public let peakTokensPerSecond: Double?
    public let sustainedTokensPerSecond: Double?
    public let isTruncated: Bool

    public init(sampleCount: Int, p50Seconds: Double, p95Seconds: Double, peakTokensPerSecond: Double?,
                sustainedTokensPerSecond: Double?, isTruncated: Bool) {
        self.sampleCount = sampleCount
        self.p50Seconds = p50Seconds
        self.p95Seconds = p95Seconds
        self.peakTokensPerSecond = peakTokensPerSecond
        self.sustainedTokensPerSecond = sustainedTokensPerSecond
        self.isTruncated = isTruncated
    }
}

// MARK: - Text

/// The probe detail's perf lines. No formatter: integer arithmetic like ``CapabilityText/secondsText(_:)``.
public enum ProbePerfText {
    public static let identifier = "probes.detail.perf"

    /// «Primer token 0,8 s · prefill ≈ 210 tok/s · decode 18,4 tok/s · 412 → 96 tokens», then the intervals and the
    /// thermal/memory lines when there is something to say.
    public static func lines(_ perf: ProbePerf) -> [String] {
        [mainLine(perf), intervalsLine(perf), deviceLine(perf)].compactMap { $0 }
    }

    public static func mainLine(_ perf: ProbePerf) -> String {
        let language = AppLanguage.current
        let approx = perf.isPrefillApproximate ? "≈ " : ""
        var parts = [language.pick(es: "Primer token ", en: "First token ")
            + (CapabilityText.secondsText(perf.timeToFirstToken) ?? "—")]
        if let prefill = perf.prefillTokensPerSecond {
            parts.append("prefill " + approx + rate(prefill) + " tok/s")
        }
        if let decode = perf.decodeTokensPerSecond {
            parts.append("decode " + (perf.source == .estimated ? "≈ " : "") + rate(decode) + " tok/s")
        }
        parts.append("\(perf.promptTokens) → \(perf.generatedTokens) tokens")
        switch perf.source {
        case .runtime: break
        case .measured: parts.append(language.pick(es: "prefill aprox.", en: "prefill approx."))
        case .estimated: parts.append(language.pick(es: "estimado", en: "estimated"))
        }
        return parts.joined(separator: " · ")
    }

    public static func intervalsLine(_ perf: ProbePerf) -> String? {
        guard let intervals = perf.intervals else { return nil }
        let language = AppLanguage.current
        var parts = ["ITL p50 " + milliseconds(intervals.p50Seconds) + " ms",
                     "p95 " + milliseconds(intervals.p95Seconds) + " ms"]
        if let peak = intervals.peakTokensPerSecond {
            parts.append(language.pick(es: "pico ", en: "peak ") + oneDecimal(peak))
        }
        if let sustained = intervals.sustainedTokensPerSecond {
            parts.append(language.pick(es: "sostenido ", en: "sustained ") + oneDecimal(sustained) + " tok/s")
        }
        if intervals.isTruncated { parts.append(language.pick(es: "parcial", en: "partial")) }
        return parts.joined(separator: " · ")
    }

    /// «Térmico normal → serio · memoria 2,1 → 2,3 GB»; nil when neither was sampled.
    public static func deviceLine(_ perf: ProbePerf) -> String? {
        let language = AppLanguage.current
        var parts: [String] = []
        if let thermal = span(perf.thermalAtStart.map(thermalTitle), perf.thermalAtEnd.map(thermalTitle)) {
            parts.append(language.pick(es: "Térmico ", en: "Thermal ") + thermal
                + (peakBetweenEnds(perf).map { language.pick(es: " (pico \($0))", en: " (peak \($0))") } ?? ""))
        }
        if let memory = span(perf.footprintBytesAtStart.map(gigabytes), perf.footprintBytesAtEnd.map(gigabytes)) {
            let word = parts.isEmpty ? language.pick(es: "Memoria ", en: "Memory ")
                : language.pick(es: "memoria ", en: "memory ")
            parts.append(word + memory + " GB")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The same facts for VoiceOver, without symbols or abbreviations.
    public static func spokenLabel(_ perf: ProbePerf) -> String {
        switch AppLanguage.current {
        case .es: spokenLabelES(perf)
        case .en: spokenLabelEN(perf)
        }
    }

    private static func spokenLabelES(_ perf: ProbePerf) -> String {
        let approx = perf.isPrefillApproximate ? "aproximadamente " : ""
        var parts = ["Rendimiento: primer token en " + oneDecimal(perf.timeToFirstToken) + " segundos"]
        if let prefill = perf.prefillTokensPerSecond {
            parts.append("prefill " + approx + rate(prefill) + " tokens por segundo")
        }
        if let decode = perf.decodeTokensPerSecond {
            parts.append("decode " + (perf.source == .estimated ? "aproximadamente " : "") + rate(decode)
                         + " tokens por segundo")
        }
        parts.append("\(perf.promptTokens) tokens de entrada y \(perf.generatedTokens) generados")
        if perf.source == .estimated { parts.append("cifras estimadas por longitud del texto") }
        var sentences = [parts.joined(separator: ", ")]
        if let intervals = perf.intervals {
            var spoken = ["Intervalo entre tokens: mediana " + milliseconds(intervals.p50Seconds) + " milisegundos",
                          "percentil 95 " + milliseconds(intervals.p95Seconds) + " milisegundos"]
            if let peak = intervals.peakTokensPerSecond {
                spoken.append("pico " + oneDecimal(peak) + " tokens por segundo")
            }
            if let sustained = intervals.sustainedTokensPerSecond {
                spoken.append("sostenido " + oneDecimal(sustained) + " tokens por segundo")
            }
            sentences.append(spoken.joined(separator: ", "))
        }
        if let thermal = span(perf.thermalAtStart.map(thermalTitle), perf.thermalAtEnd.map(thermalTitle),
                              arrow: " a ") {
            sentences.append("Estado térmico " + thermal
                             + (peakBetweenEnds(perf).map { ", con pico " + $0 } ?? ""))
        }
        if let memory = span(perf.footprintBytesAtStart.map(gigabytes), perf.footprintBytesAtEnd.map(gigabytes),
                             arrow: " a ") {
            sentences.append("Memoria " + memory + " gigabytes")
        }
        return sentences.joined(separator: ". ")
    }

    private static func spokenLabelEN(_ perf: ProbePerf) -> String {
        let approx = perf.isPrefillApproximate ? "approximately " : ""
        var parts = ["Performance: first token in " + oneDecimal(perf.timeToFirstToken) + " seconds"]
        if let prefill = perf.prefillTokensPerSecond {
            parts.append("prefill " + approx + rate(prefill) + " tokens per second")
        }
        if let decode = perf.decodeTokensPerSecond {
            parts.append("decode " + (perf.source == .estimated ? "approximately " : "") + rate(decode)
                         + " tokens per second")
        }
        parts.append("\(perf.promptTokens) input tokens and \(perf.generatedTokens) generated")
        if perf.source == .estimated { parts.append("figures estimated from the text's length") }
        var sentences = [parts.joined(separator: ", ")]
        if let intervals = perf.intervals {
            var spoken = ["Interval between tokens: median " + milliseconds(intervals.p50Seconds) + " milliseconds",
                          "95th percentile " + milliseconds(intervals.p95Seconds) + " milliseconds"]
            if let peak = intervals.peakTokensPerSecond {
                spoken.append("peak " + oneDecimal(peak) + " tokens per second")
            }
            if let sustained = intervals.sustainedTokensPerSecond {
                spoken.append("sustained " + oneDecimal(sustained) + " tokens per second")
            }
            sentences.append(spoken.joined(separator: ", "))
        }
        if let thermal = span(perf.thermalAtStart.map(thermalTitle), perf.thermalAtEnd.map(thermalTitle),
                              arrow: " to ") {
            sentences.append("Thermal state " + thermal + (peakBetweenEnds(perf).map { ", peaking at " + $0 } ?? ""))
        }
        if let memory = span(perf.footprintBytesAtStart.map(gigabytes), perf.footprintBytesAtEnd.map(gigabytes),
                             arrow: " to ") {
            sentences.append("Memory " + memory + " gigabytes")
        }
        return sentences.joined(separator: ". ")
    }

    public static func thermalTitle(_ state: ProbeThermalState) -> String {
        let language = AppLanguage.current
        return switch state {
        case .nominal: language.pick(es: "normal", en: "normal")
        case .fair: language.pick(es: "moderado", en: "fair")
        case .serious: language.pick(es: "serio", en: "serious")
        case .critical: language.pick(es: "crítico", en: "critical")
        }
    }

    /// The peak's title, only when it was hotter than both samples the line already shows.
    static func peakBetweenEnds(_ perf: ProbePerf) -> String? {
        guard let peak = perf.thermalPeak else { return nil }
        let hotter = [perf.thermalAtStart, perf.thermalAtEnd].compactMap { $0 }
            .allSatisfy { ThermalIndicator.isCooler($0, than: peak) }
        return hotter ? thermalTitle(peak) : nil
    }

    private static func span(_ start: String?, _ end: String?, arrow: String = " → ") -> String? {
        switch (start, end) {
        case let (start?, end?): start + arrow + end
        case let (only?, nil), let (nil, only?): only
        case (nil, nil): nil
        }
    }

    /// Whole numbers from 100 up, one decimal below.
    static func rate(_ value: Double) -> String {
        value >= 100 ? "\(Int(value.rounded()))" : oneDecimal(value)
    }

    static func oneDecimal(_ value: Double) -> String {
        let tenths = Int((max(0, value) * 10).rounded())
        return "\(tenths / 10)" + AppLanguage.current.decimalMark + "\(tenths % 10)"
    }

    static func milliseconds(_ seconds: Double) -> String {
        "\(Int((max(0, seconds) * 1000).rounded()))"
    }

    /// Decimal gigabytes, as iOS shows storage and memory.
    static func gigabytes(_ bytes: Int) -> String {
        oneDecimal(Double(bytes) / 1_000_000_000)
    }
}
