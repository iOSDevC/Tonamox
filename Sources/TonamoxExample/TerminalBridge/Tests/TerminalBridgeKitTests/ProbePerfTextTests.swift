import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ProbePerfTextTests {
    static let intervals = ProbeDecodeIntervals(sampleCount: 95, p50Seconds: 0.052, p95Seconds: 0.0904,
                                                peakTokensPerSecond: 21, sustainedTokensPerSecond: 18.44,
                                                isTruncated: false)

    static func perf(_ source: ProbePerfSource = .runtime, intervals: ProbeDecodeIntervals? = Self.intervals,
                     thermal: (ProbeThermalState?, ProbeThermalState?) = (.nominal, .serious),
                     footprint: (Int?, Int?) = (2_100_000_000, 2_340_000_000)) -> ProbePerf {
        ProbePerf(source: source, backend: "mlx", timeToFirstToken: 0.84, prefillTokensPerSecond: 210.4,
                  decodeTokensPerSecond: 18.44, promptTokens: 412, generatedTokens: 96,
                  thermalAtStart: thermal.0, thermalAtEnd: thermal.1,
                  footprintBytesAtStart: footprint.0, footprintBytesAtEnd: footprint.1, intervals: intervals)
    }

    @Test func runtimePrefillIsExact() {
        #expect(ProbePerfText.mainLine(Self.perf())
                == "Primer token 0,8 s · prefill 210 tok/s · decode 18,4 tok/s · 412 → 96 tokens")
    }

    @Test func measuredPrefillIsMarkedApproximate() {
        let line = ProbePerfText.mainLine(Self.perf(.measured))
        #expect(line == "Primer token 0,8 s · prefill ≈ 210 tok/s · decode 18,4 tok/s · 412 → 96 tokens"
                + " · prefill aprox.")
        #expect(Self.perf(.measured).isPrefillApproximate && !Self.perf().isPrefillApproximate)
    }

    @Test func estimatedNumbersSaySoAndDropIntervals() {
        let estimated = Self.perf(.estimated)
        #expect(estimated.intervals == nil)
        #expect(ProbePerfText.mainLine(estimated).hasSuffix("decode ≈ 18,4 tok/s · 412 → 96 tokens · estimado"))
        #expect(ProbePerfText.intervalsLine(estimated) == nil)
    }

    @Test func intervalsLineRoundsToMilliseconds() {
        #expect(ProbePerfText.intervalsLine(Self.perf())
                == "ITL p50 52 ms · p95 90 ms · pico 21,0 · sostenido 18,4 tok/s")
        #expect(ProbePerfText.intervalsLine(Self.perf(intervals: nil)) == nil)
    }

    @Test func truncatedIntervalsArePartial() {
        let cut = ProbeDecodeIntervals(sampleCount: 4096, p50Seconds: 0.05, p95Seconds: 0.06,
                                       peakTokensPerSecond: nil, sustainedTokensPerSecond: 20, isTruncated: true)
        #expect(ProbePerfText.intervalsLine(Self.perf(intervals: cut))
                == "ITL p50 50 ms · p95 60 ms · sostenido 20,0 tok/s · parcial")
    }

    @Test func deviceLineShowsWhatWasSampled() {
        #expect(ProbePerfText.deviceLine(Self.perf()) == "Térmico normal → serio · memoria 2,1 → 2,3 GB")
        #expect(ProbePerfText.deviceLine(Self.perf(thermal: (nil, nil))) == "Memoria 2,1 → 2,3 GB")
        #expect(ProbePerfText.deviceLine(Self.perf(thermal: (.fair, nil), footprint: (nil, nil)))
                == "Térmico moderado")
        #expect(ProbePerfText.deviceLine(Self.perf(thermal: (nil, nil), footprint: (nil, nil))) == nil)
        #expect(ProbePerfText.lines(Self.perf(intervals: nil, thermal: (nil, nil), footprint: (nil, nil))).count == 1)
    }

    @Test func spokenLabelHasNoSymbols() {
        let label = ProbePerfText.spokenLabel(Self.perf(.measured))
        #expect(label.hasPrefix("Rendimiento: primer token en 0,8 segundos, prefill aproximadamente 210 tokens"))
        #expect(label.contains("mediana 52 milisegundos"))
        #expect(label.contains("Estado térmico normal a serio"))
        #expect(label.contains("Memoria 2,1 a 2,3 gigabytes"))
        #expect(!label.contains("→") && !label.contains("≈") && !label.contains("tok/s") && !label.contains("ITL"))
    }
}
