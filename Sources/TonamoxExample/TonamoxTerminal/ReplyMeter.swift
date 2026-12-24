import Darwin
import Foundation
import TerminalBridgeKit
import TonamoxCore

/// What the app and the iPhone use around one reply: create it just before the reply and finish it just after.
struct ReplyMeter {
    private let usage = ProcessUsage.current()
    private let memory = SystemMemoryReading.current()

    func finish(cachedPromptBytes: Int?) -> ProbeResources {
        let (usageAfter, memoryAfter) = (ProcessUsage.current(), SystemMemoryReading.current())
        var used = ProbeResources()
        if let usage, let usageAfter {
            used.cpuSeconds = usageAfter.cpuSeconds - usage.cpuSeconds
            used.mappedReadBytes = usageAfter.mappedPageIns.map {
                ($0 - (usage.mappedPageIns ?? 0)) * Int(getpagesize())
            }
        }
        used.pagesVerified = MeasurementStore().loadStorage()?.countsMappedPages
        used.cachedPromptBytes = cachedPromptBytes
        used.availableBytesAtStart = memory.availableBytes
        used.availableBytesAtEnd = memoryAfter.availableBytes
        used.freeBytesAtStart = memory.freeBytes
        used.freeBytesAtEnd = memoryAfter.freeBytes
        used.wiredBytesAtStart = memory.wiredBytes
        used.wiredBytesAtEnd = memoryAfter.wiredBytes
        return used
    }
}

enum MeasurementPreferences {
    static let revealedKey = "terminal.measurements.revealed.v1"
    /// Off unless the user turned it on in «Mediciones».
    static let batteryFiguresKey = "terminal.measurements.batteryFigures.v1"

    static var recordsBatteryFigures: Bool { UserDefaults.standard.bool(forKey: batteryFiguresKey) }
}
