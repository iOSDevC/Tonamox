import Foundation
import Testing
@testable import TerminalBridgeKit

/// `scripts/finetune/battery-prompts.json` is the contamination list `prepare_dataset.py` checks training data
/// against; it must hold every probe prompt the battery sends today.
@Suite struct BatteryPromptsSnapshotTests {
    struct Snapshot: Codable, Equatable {
        var regenerate: String
        var levels: [LevelEntry]
        var probes: [ProbeEntry]
    }

    struct LevelEntry: Codable, Equatable {
        var level: String
        var number: Int
        var version: Int
    }

    struct ProbeEntry: Codable, Equatable {
        var id: String
        var level: String
        var area: String
        var prompt: String
        var request: String
    }

    static let regenerateFlag = "TONAMOX_REGEN_BATTERY_PROMPTS"

    static let snapshotURL = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "scripts/finetune/battery-prompts.json")

    static func liveSnapshot() -> Snapshot {
        Snapshot(
            regenerate: "\(regenerateFlag)=1 swift test --package-path Sources/TonamoxExample/TerminalBridge "
                + "--filter BatteryPromptsSnapshotTests",
            levels: CapabilityLevel.allCases.map {
                LevelEntry(level: $0.rawValue, number: $0.number, version: $0.version)
            },
            probes: CapabilityBattery.allProbes.map {
                ProbeEntry(id: $0.id, level: $0.level.rawValue, area: $0.area.rawValue, prompt: $0.turnPrompt,
                           request: $0.request)
            }
        )
    }

    @Test func checkedInListMatchesTheLiveBattery() throws {
        let live = Self.liveSnapshot()
        if ProcessInfo.processInfo.environment[Self.regenerateFlag] == "1" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            var data = try encoder.encode(live)
            data.append(0x0A)
            try data.write(to: Self.snapshotURL, options: .atomic)
            return
        }
        let data = try Data(contentsOf: Self.snapshotURL)
        let stored = try JSONDecoder().decode(Snapshot.self, from: data)
        #expect(stored.levels == live.levels, "battery-prompts.json is stale; regenerate: \(live.regenerate)")
        #expect(stored.probes.map(\.id) == live.probes.map(\.id), "probe ids differ; regenerate: \(live.regenerate)")
        for (old, new) in zip(stored.probes, live.probes) where old != new {
            Issue.record("\(new.id) changed; regenerate: \(live.regenerate)")
        }
    }

    @Test func everyProbeHasAPromptToCheck() {
        for probe in Self.liveSnapshot().probes {
            #expect(!probe.prompt.isEmpty && !probe.request.isEmpty, "\(probe.id)")
        }
    }
}
