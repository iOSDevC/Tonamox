import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ThermalIndicatorTests {
    static func perf(start: ProbeThermalState?, end: ProbeThermalState?, peak: ProbeThermalState?) -> ProbePerf {
        ProbePerf(source: .runtime, backend: "mlx", timeToFirstToken: 1, prefillTokensPerSecond: 200,
                  decodeTokensPerSecond: 20, promptTokens: 400, generatedTokens: 100, thermalAtStart: start,
                  thermalAtEnd: end, thermalPeak: peak)
    }

    @Test func everyLevelHasItsOwnSymbolTintAndLabel() {
        let states: [ProbeThermalState?] = ProbeThermalState.allCases + [nil]
        #expect(Set(states.map(ThermalIndicator.symbol)).count == states.count)
        #expect(Set(states.map(ThermalIndicator.spokenLabel)).count == states.count)
        #expect(ThermalIndicator.symbol(.nominal) != "thermometer.medium.slash")
        #expect(ThermalIndicator.spokenLabel(.serious) == "Estado térmico: serio")
    }

    @Test func copyIsEnglishUnderEnglish() {
        AppLanguage.$override.withValue(.en) {
            #expect(ThermalIndicator.spokenLabel(.serious) == "Thermal state: serious")
            #expect(ThermalIndicator.line(.critical) == "Thermal: critical")
            #expect(ThermalIndicator.title(nil) == "no data")
            #expect(ThermalIndicator.title(.nominal) == "normal")
            #expect(ThermalIndicator.title(.fair) == "fair")
            #expect(ThermalIndicator.batteryNote == "iOS reports only four levels, not degrees.")
            let states: [ProbeThermalState?] = ProbeThermalState.allCases + [nil]
            #expect(Set(states.map(ThermalIndicator.spokenLabel)).count == states.count)
            let spoken = states.map(ThermalIndicator.spokenLabel).joined(separator: " ")
            #expect(!spoken.lowercased().contains("temperature"))
        }
    }

    @Test func tintIsGreenYellowRed() {
        #expect(ThermalIndicator.tint(.nominal) == .green)
        #expect(ThermalIndicator.tint(.fair) == .yellow)
        #expect(ThermalIndicator.tint(.serious) == .red)
        #expect(ThermalIndicator.tint(.critical) == .red)
        #expect(ThermalIndicator.tint(nil) == .unknown)
    }

    @Test func spokenLabelHasNoSymbols() {
        let states: [ProbeThermalState?] = ProbeThermalState.allCases + [nil]
        let spoken = states.map(ThermalIndicator.spokenLabel).joined(separator: " ")
        #expect(!spoken.contains { "→·≈°()".contains($0) })
        #expect(!spoken.lowercased().contains("temperatura"))
    }

    @Test func worstOrdersBySeverityNotSpelling() {
        var tracker = ThermalPeakTracker(.critical)
        tracker.record(.fair)
        tracker.record(.serious)
        #expect(tracker.worst == .critical)
        var rising = ThermalPeakTracker()
        rising.record(.serious)
        rising.record(nil)
        rising.record(.nominal)
        #expect(rising.worst == .serious)
    }

    @Test func midAttemptPeakIsCapturedAndAggregated() {
        var tracker = ThermalPeakTracker(.nominal)
        tracker.record(.serious)
        tracker.record(.nominal)
        let perf = Self.perf(start: .nominal, end: .nominal, peak: tracker.worst)
        #expect(perf.thermalPeak == .serious)
        let result = ProbeResult(probeID: "a", state: .passed, reason: "", seconds: 1).measured(perf)
        #expect(CapabilityPerfSummary([result]).worstThermal == .serious)
        #expect(ProbePerfText.deviceLine(perf) == "Térmico normal → normal (pico serio)")
        #expect(ProbePerfText.spokenLabel(perf).contains("Estado térmico normal a normal, con pico serio"))
    }

    @Test func peakIsNeverCoolerThanEitherEnd() {
        #expect(Self.perf(start: .nominal, end: .critical, peak: .fair).thermalPeak == .critical)
        #expect(ProbePerfText.deviceLine(Self.perf(start: .nominal, end: .serious, peak: .serious))
                == "Térmico normal → serio")
    }

    @Test func perfSavedBeforeThePeakStillDecodes() throws {
        let json = """
            {"source":"runtime","backend":"mlx","timeToFirstToken":0.5,"promptTokens":3,"generatedTokens":4,
            "thermalAtStart":"nominal","thermalAtEnd":"fair"}
            """
        let perf = try JSONDecoder().decode(ProbePerf.self, from: Data(json.utf8))
        #expect(perf.thermalPeak == nil && perf.thermalAtEnd == .fair)
        let unknown = json.replacingOccurrences(of: "\"fair\"}", with: "\"fair\",\"thermalPeak\":\"melting\"}")
        #expect(try JSONDecoder().decode(ProbePerf.self, from: Data(unknown.utf8)).thermalPeak == nil)
    }

    @Test func peakRoundTrips() throws {
        let perf = Self.perf(start: .nominal, end: .fair, peak: .critical)
        let data = try JSONEncoder().encode(perf)
        #expect(String(decoding: data, as: UTF8.self).contains("\"thermalPeak\":\"critical\""))
        #expect(try JSONDecoder().decode(ProbePerf.self, from: data) == perf)
    }
}
