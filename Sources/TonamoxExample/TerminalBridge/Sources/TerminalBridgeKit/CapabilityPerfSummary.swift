import Foundation

/// How fast one run went, computed from the rows a report already stores (`seconds` and ``ProbePerf``); nothing is
/// stored, so reports saved before this existed get a summary too. Medians, not means: one slow probe would move a
/// mean. A figure without data is nil, never zero.
public struct CapabilityPerfSummary: Hashable, Sendable {
    /// Rows counted: graded rows (passed, failed, unrecognised, timed out). Busy, not-run, not-applicable and rows
    /// blocked before the model answered are left out: nothing was generated.
    public let countedProbes: Int
    /// Counted rows that carry a wall time.
    public let timedProbes: Int
    /// Counted rows that carry engine numbers (``ProbePerf``).
    public let perfProbes: Int
    /// Counted rows that ran out of time (a hand skip included); the engine rarely reports numbers for them.
    public let timedOutProbes: Int
    /// Sum of the counted rows' wall times. Rows reused from an earlier run keep the time they took then.
    public let totalSeconds: Double?
    public let medianSeconds: Double?
    /// Nearest rank.
    public let p90Seconds: Double?
    public let medianTimeToFirstToken: Double?
    public let medianDecodeTokensPerSecond: Double?
    public let medianPrefillTokensPerSecond: Double?
    /// Some counted decode rate was estimated from text length.
    public let isDecodeApproximate: Bool
    /// Some counted prefill rate came from an estimated prompt count (llama.cpp, or estimated numbers).
    public let isPrefillApproximate: Bool
    public let generatedTokens: Int?
    /// The highest footprint sampled at the start or end of any counted row.
    public let peakFootprintBytes: Int?
    public let worstThermal: ProbeThermalState?

    public init(_ results: [ProbeResult]) {
        let counted = results.filter(Self.counts)
        let seconds = counted.compactMap(\.seconds)
        let perfs = counted.compactMap(\.perf)
        let decoding = perfs.filter { $0.decodeTokensPerSecond != nil }
        let prefilling = perfs.filter { $0.prefillTokensPerSecond != nil }
        countedProbes = counted.count
        timedProbes = seconds.count
        perfProbes = perfs.count
        timedOutProbes = counted.filter { $0.state == .timedOut }.count
        totalSeconds = seconds.isEmpty ? nil : seconds.reduce(0, +)
        medianSeconds = Self.median(seconds)
        p90Seconds = Self.nearestRank(seconds, percentile: 90)
        medianTimeToFirstToken = Self.median(perfs.map(\.timeToFirstToken))
        medianDecodeTokensPerSecond = Self.median(decoding.compactMap(\.decodeTokensPerSecond))
        medianPrefillTokensPerSecond = Self.median(prefilling.compactMap(\.prefillTokensPerSecond))
        isDecodeApproximate = decoding.contains { $0.source == .estimated }
        isPrefillApproximate = prefilling.contains(where: \.isPrefillApproximate)
        generatedTokens = perfs.isEmpty ? nil : perfs.map(\.generatedTokens).reduce(0, +)
        peakFootprintBytes = perfs.flatMap { [$0.footprintBytesAtStart, $0.footprintBytesAtEnd] }
            .compactMap { $0 }.max()
        worstThermal = perfs.flatMap { [$0.thermalAtStart, $0.thermalAtEnd, $0.thermalPeak] }.compactMap { $0 }
            .max(by: Self.cooler)
    }

    /// `probeIDs`: only those rows (the comparison's shared set); nil counts every row of the report.
    public init(_ report: CapabilityReport, probeIDs: Set<String>? = nil) {
        self.init(report.results.filter { probeIDs?.contains($0.probeID) ?? true })
    }

    public static func counts(_ result: ProbeResult) -> Bool {
        result.state.isGraded && !result.isBlockedBeforeReply
    }

    /// Nothing ran, so there is nothing to show.
    public var isEmpty: Bool { countedProbes == 0 }

    /// The middle value; the mean of the two middle ones for an even count.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// The smallest value with at least `percentile` % of the values at or below it, like
    /// TonamoxCore's `DecodeIntervalStats`.
    static func nearestRank(_ values: [Double], percentile: Int) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let rank = (percentile * sorted.count + 99) / 100
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }

    static func cooler(_ first: ProbeThermalState, _ second: ProbeThermalState) -> Bool {
        ThermalIndicator.isCooler(first, than: second)
    }
}

// MARK: - Text

/// The «Rendimiento» copy, in the style of ``ProbePerfText``: integer arithmetic, no formatter.
public enum CapabilityPerfText {
    public static var sectionTitle: String { AppLanguage.current.pick(es: "Rendimiento", en: "Performance", ko: "성능",
                                                                      zh: "性能") }
    public static let identifier = "probes.savedReport.perf"
    public static var caveat: String {
        AppLanguage.current.pick(
            es: "Las cifras dependen de la temperatura del dispositivo y de otra carga: compara ejecuciones del mismo "
                + "dispositivo.",
            en: "The figures depend on the device's temperature and other load: compare runs on the same device.",
            ko: "수치는 기기 온도와 다른 부하에 따라 달라집니다. 같은 기기에서 실행한 결과끼리 비교하십시오.",
            zh: "这些数值受设备温度和其他负载影响：请仅比较同一设备上的运行结果。")
    }
    /// Beside the best value of a comparison row, so it never rests on bold alone.
    public static let fasterMark = "◆"
    public static var fasterLegend: String {
        fasterMark + " " + AppLanguage.current.pick(es: "el más rápido de la fila", en: "the fastest in the row",
                                                    ko: "행에서 가장 빠름", zh: "本行最快")
    }
    public static let missing = "—"

    /// «Tiempo total 12 min 34 s · 40 pruebas», then the per-probe, engine, device and coverage lines.
    public static func lines(_ summary: CapabilityPerfSummary) -> [String] {
        let tokens = summary.generatedTokens.map { "\($0)" } ?? missing
        let memory = memory(summary.peakFootprintBytes)
        let thermal = thermal(summary.worstThermal)
        let (median, p90) = (duration(summary.medianSeconds), duration(summary.p90Seconds))
        let lines: [String] = switch AppLanguage.current {
        case .es: [
            "Tiempo total " + duration(summary.totalSeconds) + " · " + probes(summary.countedProbes),
            "Por prueba: mediana \(median) · p90 \(p90)",
            "Primer token (mediana) " + duration(summary.medianTimeToFirstToken),
            "Decode (mediana) " + decodeRate(summary) + " · prefill " + prefillRate(summary),
            "Tokens generados " + tokens + " · memoria máxima " + memory + " · térmico peor " + thermal,
        ]
        case .en: [
            "Total time " + duration(summary.totalSeconds) + " · " + probes(summary.countedProbes),
            "Per test: median \(median) · p90 \(p90)",
            "First token (median) " + duration(summary.medianTimeToFirstToken),
            "Decode (median) " + decodeRate(summary) + " · prefill " + prefillRate(summary),
            "Tokens generated " + tokens + " · peak memory " + memory + " · worst thermal " + thermal,
        ]
        case .ko: [
            "총 시간 " + duration(summary.totalSeconds) + " · " + probes(summary.countedProbes),
            "테스트당: 중앙값 \(median) · p90 \(p90)",
            "첫 토큰(중앙값) " + duration(summary.medianTimeToFirstToken),
            "디코딩(중앙값) " + decodeRate(summary) + " · 프리필 " + prefillRate(summary),
            "생성된 토큰 " + tokens + " · 최대 메모리 " + memory + " · 최고 발열 단계: " + thermal,
        ]
        case .zhHans: [
            "总时间" + duration(summary.totalSeconds) + " · " + probes(summary.countedProbes),
            "每项测试：中位数\(median) · p90 \(p90)",
            "首个token（中位数）" + duration(summary.medianTimeToFirstToken),
            "解码（中位数）" + decodeRate(summary) + " · 预填充" + prefillRate(summary),
            "生成的token：" + tokens + " · 内存峰值" + memory + " · 最高发热状态：" + thermal,
        ]
        }
        return lines + [coverage(summary)]
    }

    /// «Datos del motor en 38 de 40 pruebas · 2 con tiempo agotado».
    public static func coverage(_ summary: CapabilityPerfSummary) -> String {
        let language = AppLanguage.current
        var text = language.pick(es: "Datos del motor en \(summary.perfProbes) de \(summary.countedProbes) pruebas",
                                 en: "Engine data in \(summary.perfProbes) of \(summary.countedProbes) tests",
                                 ko: "엔진 데이터: 테스트 \(summary.countedProbes)개 중 \(summary.perfProbes)개",
                                 zh: "\(summary.countedProbes)项测试中\(summary.perfProbes)项有引擎数据")
        if summary.timedOutProbes > 0 {
            text += " · " + timedOut(summary.timedOutProbes)
        }
        return text
    }

    /// «2 con tiempo agotado».
    static func timedOut(_ count: Int) -> String {
        AppLanguage.current.pick(es: "\(count) con tiempo agotado", en: "\(count) timed out", ko: "\(count)개 시간 초과",
                                 zh: "\(count)项超时")
    }

    /// The same facts for VoiceOver, words only.
    public static func spokenLabel(_ summary: CapabilityPerfSummary) -> String {
        let tokens = summary.generatedTokens.map { "\($0)" } ?? noData
        let decode = spokenRate(summary.medianDecodeTokensPerSecond, approximate: summary.isDecodeApproximate)
        let prefill = spokenRate(summary.medianPrefillTokensPerSecond, approximate: summary.isPrefillApproximate)
        let sentences: [String] = switch AppLanguage.current {
        case .es: [
            "Rendimiento: tiempo total " + spokenDuration(summary.totalSeconds) + " en " + probes(summary.countedProbes),
            "Por prueba, mediana " + spokenDuration(summary.medianSeconds) + " y percentil 90 "
                + spokenDuration(summary.p90Seconds),
            "Primer token, mediana " + spokenDuration(summary.medianTimeToFirstToken),
            "Decode, mediana " + decode + "; prefill " + prefill,
            "Tokens generados " + tokens + ", memoria máxima " + spokenMemory(summary.peakFootprintBytes)
                + ", estado térmico peor " + spokenThermal(summary.worstThermal),
            "Datos del motor en " + spokenCoverage(summary),
        ]
        case .en: [
            "Performance: total time " + spokenDuration(summary.totalSeconds) + " over "
                + probes(summary.countedProbes),
            "Per test, median " + spokenDuration(summary.medianSeconds) + " and 90th percentile "
                + spokenDuration(summary.p90Seconds),
            "First token, median " + spokenDuration(summary.medianTimeToFirstToken),
            "Decode, median " + decode + "; prefill " + prefill,
            "Tokens generated " + tokens + ", peak memory " + spokenMemory(summary.peakFootprintBytes)
                + ", worst thermal state " + spokenThermal(summary.worstThermal),
            "Engine data in " + spokenCoverage(summary),
        ]
        case .ko: [
            "성능: " + probes(summary.countedProbes) + ", 총 시간 " + spokenDuration(summary.totalSeconds),
            "테스트당 중앙값 " + spokenDuration(summary.medianSeconds) + ", 90번째 백분위수 "
                + spokenDuration(summary.p90Seconds),
            "첫 토큰 중앙값 " + spokenDuration(summary.medianTimeToFirstToken),
            "디코딩 중앙값 " + decode + ", 프리필 " + prefill,
            "생성된 토큰 " + tokens + ", 최대 메모리 " + spokenMemory(summary.peakFootprintBytes)
                + ", 최고 발열 단계 " + spokenThermal(summary.worstThermal),
            "엔진 데이터: " + spokenCoverage(summary),
        ]
        case .zhHans: [
            "性能：" + probes(summary.countedProbes) + "总时间" + spokenDuration(summary.totalSeconds),
            "每项测试中位数" + spokenDuration(summary.medianSeconds) + "，第90百分位数"
                + spokenDuration(summary.p90Seconds),
            "首个token中位数" + spokenDuration(summary.medianTimeToFirstToken),
            "解码中位数" + decode + "；预填充" + prefill,
            "生成的token：" + tokens + "，内存峰值" + spokenMemory(summary.peakFootprintBytes)
                + "，最高发热状态：" + spokenThermal(summary.worstThermal),
            "引擎数据：" + spokenCoverage(summary),
        ]
        }
        return sentences.joined(separator: AppLanguage.current.pick(es: ". ", en: ". ", ko: ". ", zh: "。"))
    }

    static var noData: String { AppLanguage.current.pick(es: "sin datos", en: "no data", ko: "데이터 없음", zh: "无数据") }

    /// «38 de 40 pruebas, 2 con tiempo agotado».
    static func spokenCoverage(_ summary: CapabilityPerfSummary) -> String {
        AppLanguage.current.pick(es: "\(summary.perfProbes) de \(summary.countedProbes) pruebas",
                                 en: "\(summary.perfProbes) of \(summary.countedProbes) tests",
                                 ko: "테스트 \(summary.countedProbes)개 중 \(summary.perfProbes)개",
                                 zh: "\(summary.countedProbes)项测试中的\(summary.perfProbes)项")
            + (summary.timedOutProbes > 0 ? AppLanguage.current.clauseComma + timedOut(summary.timedOutProbes) : "")
    }

    static func spokenMemory(_ bytes: Int?) -> String {
        guard let bytes else { return noData }
        let amount = ProbePerfText.gigabytes(bytes)
        return AppLanguage.current.pick(es: "\(amount) gigabytes", en: "\(amount) gigabytes",
                                        ko: "\(amount)기가바이트", zh: "\(amount) GB")
    }

    static func spokenThermal(_ state: ProbeThermalState?) -> String {
        state.map(ProbePerfText.thermalTitle) ?? noData
    }

    public static func decodeRate(_ summary: CapabilityPerfSummary) -> String {
        rate(summary.medianDecodeTokensPerSecond, approximate: summary.isDecodeApproximate)
    }

    public static func prefillRate(_ summary: CapabilityPerfSummary) -> String {
        rate(summary.medianPrefillTokensPerSecond, approximate: summary.isPrefillApproximate)
    }

    static func rate(_ value: Double?, approximate: Bool) -> String {
        value.map { ProbePerfText.rateText($0, approximate: approximate) } ?? missing
    }

    /// «0,8 s», «45,3 s», «12 min 04 s», «1 h 02 min»; «—» without data.
    public static func duration(_ seconds: Double?) -> String {
        guard let seconds else { return missing }
        guard showsMinutes(seconds) else { return CapabilityText.secondsText(seconds) ?? missing }
        let language = AppLanguage.current
        let whole = Int(seconds.rounded())
        if whole >= 3600 {
            let (hours, minutes) = (whole / 3600, twoDigits((whole % 3600) / 60))
            return language.pick(es: "\(hours) h \(minutes) min", en: "\(hours) h \(minutes) min",
                                 ko: "\(hours)시간 \(minutes)분", zh: "\(hours)小时\(minutes)分")
        }
        let (minutes, rest) = (whole / 60, twoDigits(whole % 60))
        return language.pick(es: "\(minutes) min \(rest) s", en: "\(minutes) min \(rest) s",
                             ko: "\(minutes)분 \(rest)초", zh: "\(minutes)分\(rest)秒")
    }

    static func spokenDuration(_ seconds: Double?) -> String {
        guard let seconds else { return noData }
        let language = AppLanguage.current
        guard showsMinutes(seconds) else {
            return ProbePerfText.oneDecimal(seconds) + language.pick(es: " segundos", en: " seconds", ko: "초",
                                                                     zh: "秒")
        }
        let whole = Int(seconds.rounded())
        if whole >= 3600 {
            return language.pick(es: "\(whole / 3600) horas y \((whole % 3600) / 60) minutos",
                                 en: "\(whole / 3600) hours and \((whole % 3600) / 60) minutes",
                                 ko: "\(whole / 3600)시간 \((whole % 3600) / 60)분",
                                 zh: "\(whole / 3600)小时\((whole % 3600) / 60)分钟")
        }
        return language.pick(es: "\(whole / 60) minutos y \(whole % 60) segundos",
                             en: "\(whole / 60) minutes and \(whole % 60) seconds",
                             ko: "\(whole / 60)분 \(whole % 60)초", zh: "\(whole / 60)分\(whole % 60)秒")
    }

    /// Decided on the tenths the seconds text shows, so 59,96 s reads «1 min 00 s», not «60,0 s».
    private static func showsMinutes(_ seconds: Double) -> Bool {
        Int((seconds * 10).rounded()) >= 600
    }

    static func spokenRate(_ value: Double?, approximate: Bool) -> String {
        guard let value else { return noData }
        let language = AppLanguage.current
        let about = language.pick(es: "aproximadamente ", en: "approximately ", ko: "약 ", zh: "约")
        let amount = (approximate ? about : "") + ProbePerfText.rate(value)
        return language.pick(es: "\(amount) tokens por segundo", en: "\(amount) tokens per second",
                             ko: "초당 \(amount)토큰", zh: "每秒\(amount)个token")
    }

    public static func memory(_ bytes: Int?) -> String {
        bytes.map { ProbePerfText.gigabytes($0) + " GB" } ?? missing
    }

    public static func thermal(_ state: ProbeThermalState?) -> String {
        state.map(ProbePerfText.thermalTitle) ?? missing
    }

    static func probes(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 prueba"
        case (.es, false): "\(count) pruebas"
        case (.en, true): "1 test"
        case (.en, false): "\(count) tests"
        case (.ko, _): "테스트 \(count)개"
        case (.zhHans, _): "\(count)项测试"
        }
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
