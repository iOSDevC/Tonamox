import Darwin
import Foundation
import TerminalBridgeKit
import TonamoxCore

/// The device state the battery samples at the start and end of each probe attempt.
struct ProbeDeviceSample {
    let thermal: ProbeThermalState?
    let footprintBytes: Int?

    static func current() -> ProbeDeviceSample {
        ProbeDeviceSample(thermal: ProbeThermalState(ProcessInfo.processInfo.thermalState),
                          footprintBytes: ProcessMemory.physicalFootprint())
    }
}

nonisolated enum ProcessMemory {
    /// `phys_footprint`, the figure jetsam compares against the app's memory limit; nil when the kernel refuses.
    static func physicalFootprint() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : nil
    }
}

extension ProbePerf {
    /// Nil when the engine gave no stats: the battery never fills in numbers it was not given.
    init?(stats: GenerationStats?, start: ProbeDeviceSample, end: ProbeDeviceSample,
          thermalPeak: ProbeThermalState? = nil, resources: ProbeResources? = nil) {
        guard let stats else { return nil }
        self.init(source: ProbePerfSource(stats.source), backend: stats.backend.rawValue,
                  timeToFirstToken: stats.timeToFirstToken, prefillTokensPerSecond: stats.prefillTokensPerSecond,
                  decodeTokensPerSecond: stats.decodeTokensPerSecond, promptTokens: stats.promptTokens,
                  generatedTokens: stats.generatedTokens, thermalAtStart: start.thermal, thermalAtEnd: end.thermal,
                  footprintBytesAtStart: start.footprintBytes, footprintBytesAtEnd: end.footprintBytes,
                  intervals: stats.decodeIntervals.map(ProbeDecodeIntervals.init), thermalPeak: thermalPeak,
                  resources: resources)
    }
}

extension ProbePerfSource {
    init(_ provenance: GenerationStats.Provenance) {
        switch provenance {
        case .runtime: self = .runtime
        case .measured: self = .measured
        case .estimated: self = .estimated
        }
    }
}

extension ProbeDecodeIntervals {
    init(_ stats: DecodeIntervalStats) {
        self.init(sampleCount: stats.sampleCount, p50Seconds: stats.p50Interval, p95Seconds: stats.p95Interval,
                  peakTokensPerSecond: stats.peakTokensPerSecond,
                  sustainedTokensPerSecond: stats.sustainedTokensPerSecond, isTruncated: stats.isTruncated)
    }
}

extension ProbeThermalState {
    init?(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: return nil
        }
    }
}
