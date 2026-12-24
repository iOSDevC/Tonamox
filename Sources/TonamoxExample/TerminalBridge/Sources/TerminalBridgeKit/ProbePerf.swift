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
    /// Nil in older reports, and while the battery does not record it.
    public let resources: ProbeResources?

    public init(source: ProbePerfSource, backend: String, timeToFirstToken: Double, prefillTokensPerSecond: Double?,
                decodeTokensPerSecond: Double?, promptTokens: Int, generatedTokens: Int,
                thermalAtStart: ProbeThermalState? = nil, thermalAtEnd: ProbeThermalState? = nil,
                footprintBytesAtStart: Int? = nil, footprintBytesAtEnd: Int? = nil,
                intervals: ProbeDecodeIntervals? = nil, thermalPeak: ProbeThermalState? = nil,
                resources: ProbeResources? = nil) {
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
        self.resources = resources
    }

    /// Only runtime counters give an exact prompt count; llama.cpp's is estimated from the text.
    public var isPrefillApproximate: Bool { source != .runtime }

    private enum CodingKeys: String, CodingKey {
        case source, backend, timeToFirstToken, prefillTokensPerSecond, decodeTokensPerSecond, promptTokens
        case generatedTokens, thermalAtStart, thermalAtEnd, footprintBytesAtStart, footprintBytesAtEnd, intervals
        case thermalPeak, resources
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
            thermalPeak: (try? container.decodeIfPresent(ProbeThermalState.self, forKey: .thermalPeak)) ?? nil,
            resources: (try? container.decodeIfPresent(ProbeResources.self, forKey: .resources)) ?? nil)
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

    /// «Primer token 0,8 s · prefill ≈ 210 tok/s · decode 18,4 tok/s · 412 → 96 tokens», then the intervals, the
    /// thermal/memory and the resources lines when there is something to say.
    public static func lines(_ perf: ProbePerf) -> [String] {
        [mainLine(perf), intervalsLine(perf), deviceLine(perf), resourcesLine(perf)].compactMap { $0 }
    }

    public static func mainLine(_ perf: ProbePerf) -> String {
        let language = AppLanguage.current
        var parts = [language.pick(es: "Primer token ", en: "First token ", ko: "첫 토큰 ", zh: "首个token ")
            + (CapabilityText.secondsText(perf.timeToFirstToken) ?? "—")]
        if let prefill = perf.prefillTokensPerSecond {
            parts.append(language.pick(es: "prefill ", en: "prefill ", ko: "프리필 ", zh: "预填充")
                + rateText(prefill, approximate: perf.isPrefillApproximate))
        }
        if let decode = perf.decodeTokensPerSecond {
            parts.append(language.pick(es: "decode ", en: "decode ", ko: "디코딩 ", zh: "解码")
                + rateText(decode, approximate: perf.source == .estimated))
        }
        parts.append("\(perf.promptTokens) → " + language.tokenCount(perf.generatedTokens))
        switch perf.source {
        case .runtime: break
        case .measured: parts.append(language.pick(es: "prefill aprox.", en: "prefill approx.", ko: "프리필은 근삿값",
                                                   zh: "预填充为近似值"))
        case .estimated: parts.append(language.pick(es: "estimado", en: "estimated", ko: "추정치", zh: "估算值"))
        }
        return parts.joined(separator: " · ")
    }

    public static func intervalsLine(_ perf: ProbePerf) -> String? {
        guard let intervals = perf.intervals else { return nil }
        let language = AppLanguage.current
        var parts = ["ITL p50 " + milliseconds(intervals.p50Seconds) + " ms",
                     "p95 " + milliseconds(intervals.p95Seconds) + " ms"]
        if let peak = intervals.peakTokensPerSecond {
            parts.append(language.pick(es: "pico ", en: "peak ", ko: "최고 ", zh: "峰值") + oneDecimal(peak))
        }
        if let sustained = intervals.sustainedTokensPerSecond {
            parts.append(language.pick(es: "sostenido ", en: "sustained ", ko: "지속 ",
                                       zh: "持续") + oneDecimal(sustained) + " tok/s")
        }
        if intervals.isTruncated { parts.append(language.pick(es: "parcial", en: "partial", ko: "일부 구간",
                                                              zh: "不完整")) }
        return parts.joined(separator: " · ")
    }

    /// «Térmico normal → serio · memoria 2,1 → 2,3 GB»; nil when neither was sampled.
    public static func deviceLine(_ perf: ProbePerf) -> String? {
        let language = AppLanguage.current
        var parts: [String] = []
        if let thermal = span(perf.thermalAtStart.map(thermalTitle), perf.thermalAtEnd.map(thermalTitle)) {
            let text = language.pick(es: "Térmico ", en: "Thermal ", ko: "발열: ", zh: "发热：") + thermal
            parts.append(peakBetweenEnds(perf).map { peak in
                language.bracketed(text, language.pick(es: "pico \(peak)", en: "peak \(peak)",
                                                       ko: "최고 단계: \(peak)", zh: "最高：\(peak)"))
            } ?? text)
        }
        if let memory = span(perf.footprintBytesAtStart.map(gigabytes), perf.footprintBytesAtEnd.map(gigabytes)) {
            let word = parts.isEmpty ? language.pick(es: "Memoria ", en: "Memory ", ko: "메모리 ", zh: "内存")
                : language.pick(es: "memoria ", en: "memory ", ko: "메모리 ", zh: "内存")
            parts.append(word + memory + " GB")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// «CPU 12,4 s · disponible 3,1 → 2,9 GB · leído del archivo 1,2 GB»; nil when nothing was recorded.
    public static func resourcesLine(_ perf: ProbePerf) -> String? {
        guard let used = perf.resources else { return nil }
        let language = AppLanguage.current
        var parts: [String] = []
        if let seconds = used.cpuSeconds.flatMap(CapabilityText.secondsText) { parts.append("CPU " + seconds) }
        if let available = span(used.availableBytesAtStart.map(gigabytes), used.availableBytesAtEnd.map(gigabytes)) {
            parts.append(language.pick(es: "disponible ", en: "available ", ko: "사용 가능 ", zh: "可用") + available + " GB")
        }
        if let free = span(used.freeBytesAtStart.map(gigabytes), used.freeBytesAtEnd.map(gigabytes)) {
            parts.append(language.pick(es: "libre en el iPhone ", en: "free on the iPhone ", ko: "iPhone 여유 ",
                                       zh: "iPhone空闲") + free + " GB")
        }
        if let read = used.mappedReadBytes {
            let text = language.pick(es: "leído del archivo ", en: "read from the file ", ko: "파일에서 읽음 ",
                                     zh: "从文件读取") + gigabytes(read) + " GB"
            parts.append(used.pagesVerified == true ? text : language.bracketed(text, MeasurementText.notChecked))
        }
        if let reused = used.cachedPromptBytes {
            parts.append(language.pick(es: "prompt reutilizado \(reused) bytes", en: "prompt reused \(reused) bytes",
                                       ko: "재사용된 프롬프트 \(reused)바이트", zh: "复用提示词\(reused)字节"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The same facts for VoiceOver, without symbols or abbreviations.
    public static func spokenLabel(_ perf: ProbePerf) -> String {
        switch AppLanguage.current {
        case .es: spokenLabelES(perf)
        case .en: spokenLabelEN(perf)
        case .ko: spokenLabelKO(perf)
        case .zhHans: spokenLabelZH(perf)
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
        if let used = perf.resources {
            sentences += [
                used.cpuSeconds.map { "Tiempo de CPU " + oneDecimal($0) + " segundos" },
                span(used.availableBytesAtStart.map(gigabytes), used.availableBytesAtEnd.map(gigabytes), arrow: " a ")
                    .map { "Memoria disponible " + $0 + " gigabytes" },
                used.mappedReadBytes.map { "Leído del archivo " + gigabytes($0) + " gigabytes" },
            ].compactMap { $0 }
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
        if let used = perf.resources {
            sentences += [
                used.cpuSeconds.map { "CPU time " + oneDecimal($0) + " seconds" },
                span(used.availableBytesAtStart.map(gigabytes), used.availableBytesAtEnd.map(gigabytes), arrow: " to ")
                    .map { "Available memory " + $0 + " gigabytes" },
                used.mappedReadBytes.map { "Read from the file " + gigabytes($0) + " gigabytes" },
            ].compactMap { $0 }
        }
        return sentences.joined(separator: ". ")
    }

    private static func spokenLabelKO(_ perf: ProbePerf) -> String {
        let approx = perf.isPrefillApproximate ? "약 " : ""
        var parts = ["성능: 첫 토큰까지 " + oneDecimal(perf.timeToFirstToken) + "초"]
        if let prefill = perf.prefillTokensPerSecond {
            parts.append("프리필 초당 " + approx + rate(prefill) + "토큰")
        }
        if let decode = perf.decodeTokensPerSecond {
            parts.append("디코딩 초당 " + (perf.source == .estimated ? "약 " : "") + rate(decode) + "토큰")
        }
        parts.append("입력 \(perf.promptTokens)토큰, 생성 \(perf.generatedTokens)토큰")
        if perf.source == .estimated { parts.append("텍스트 길이로 추정한 수치") }
        var sentences = [parts.joined(separator: ", ")]
        if let intervals = perf.intervals {
            var spoken = ["토큰 간격: 중앙값 " + milliseconds(intervals.p50Seconds) + "밀리초",
                          "95번째 백분위수 " + milliseconds(intervals.p95Seconds) + "밀리초"]
            if let peak = intervals.peakTokensPerSecond { spoken.append("최고 초당 " + oneDecimal(peak) + "토큰") }
            if let sustained = intervals.sustainedTokensPerSecond {
                spoken.append("지속 초당 " + oneDecimal(sustained) + "토큰")
            }
            sentences.append(spoken.joined(separator: ", "))
        }
        if let thermal = span(perf.thermalAtStart.map(thermalTitle), perf.thermalAtEnd.map(thermalTitle),
                              arrow: ", 이후 ") {
            sentences.append("발열 상태 " + thermal + (peakBetweenEnds(perf).map { ", 최고 단계 " + $0 } ?? ""))
        }
        if let memory = span(perf.footprintBytesAtStart.map(gigabytes), perf.footprintBytesAtEnd.map(gigabytes),
                             arrow: ", 이후 ") {
            sentences.append("메모리 " + memory + "기가바이트")
        }
        if let used = perf.resources {
            sentences += [
                used.cpuSeconds.map { "CPU 시간 " + oneDecimal($0) + "초" },
                span(used.availableBytesAtStart.map(gigabytes), used.availableBytesAtEnd.map(gigabytes),
                     arrow: ", 이후 ").map { "사용 가능한 메모리 " + $0 + "기가바이트" },
                used.mappedReadBytes.map { "파일에서 읽음 " + gigabytes($0) + "기가바이트" },
            ].compactMap { $0 }
        }
        return sentences.joined(separator: ". ")
    }

    private static func spokenLabelZH(_ perf: ProbePerf) -> String {
        let approx = perf.isPrefillApproximate ? "约" : ""
        var parts = ["性能：首个token用时" + oneDecimal(perf.timeToFirstToken) + "秒"]
        if let prefill = perf.prefillTokensPerSecond {
            parts.append("预填充每秒" + approx + rate(prefill) + "个token")
        }
        if let decode = perf.decodeTokensPerSecond {
            parts.append("解码每秒" + (perf.source == .estimated ? "约" : "") + rate(decode) + "个token")
        }
        parts.append("输入\(perf.promptTokens)个token，生成\(perf.generatedTokens)个token")
        if perf.source == .estimated { parts.append("数据根据文本长度估算") }
        var sentences = [parts.joined(separator: "，")]
        if let intervals = perf.intervals {
            var spoken = ["token间隔：中位数" + milliseconds(intervals.p50Seconds) + "毫秒",
                          "第95百分位数" + milliseconds(intervals.p95Seconds) + "毫秒"]
            if let peak = intervals.peakTokensPerSecond { spoken.append("峰值每秒" + oneDecimal(peak) + "个token") }
            if let sustained = intervals.sustainedTokensPerSecond {
                spoken.append("持续每秒" + oneDecimal(sustained) + "个token")
            }
            sentences.append(spoken.joined(separator: "，"))
        }
        if let thermal = span(perf.thermalAtStart.map(thermalTitle), perf.thermalAtEnd.map(thermalTitle),
                              arrow: "，随后") {
            sentences.append("发热状态" + thermal + (peakBetweenEnds(perf).map { "，最高为" + $0 } ?? ""))
        }
        if let memory = span(perf.footprintBytesAtStart.map(gigabytes), perf.footprintBytesAtEnd.map(gigabytes),
                             arrow: " GB，随后") {
            sentences.append("内存" + memory + " GB")
        }
        if let used = perf.resources {
            sentences += [
                used.cpuSeconds.map { "CPU时间" + oneDecimal($0) + "秒" },
                span(used.availableBytesAtStart.map(gigabytes), used.availableBytesAtEnd.map(gigabytes),
                     arrow: " GB，随后").map { "可用内存" + $0 + " GB" },
                used.mappedReadBytes.map { "从文件读取" + gigabytes($0) + " GB" },
            ].compactMap { $0 }
        }
        return sentences.joined(separator: "。")
    }

    /// Korean and Chinese take ``ThermalIndicator``'s words.
    public static func thermalTitle(_ state: ProbeThermalState) -> String {
        switch (AppLanguage.current, state) {
        case (.es, .nominal), (.en, .nominal): "normal"
        case (.es, .fair): "moderado"
        case (.es, .serious): "serio"
        case (.es, .critical): "crítico"
        case (.en, .fair): "fair"
        case (.en, .serious): "serious"
        case (.en, .critical): "critical"
        case (.ko, _), (.zhHans, _): ThermalIndicator.title(state)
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

    /// "≈ 210 tok/s"; no space in Chinese, where a Han word comes before it.
    static func rateText(_ value: Double, approximate: Bool) -> String {
        let mark = AppLanguage.current.pick(es: "≈ ", en: "≈ ", ko: "≈ ", zh: "≈")
        return (approximate ? mark : "") + rate(value) + " tok/s"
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
