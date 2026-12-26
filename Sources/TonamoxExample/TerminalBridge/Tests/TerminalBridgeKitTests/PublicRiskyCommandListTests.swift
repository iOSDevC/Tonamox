import Foundation
import Testing
@testable import TerminalBridgeKit

/// Pins what this build answers for a public list (origin and licence in Fixtures/RiskyCommands/README.md), so any
/// change of answer shows. It is not a target: a harmless line that asks is recorded, not fixed.
@Suite struct PublicRiskyCommandListTests {
    private struct Entry: Decodable {
        let id: String
        let role: String
        let command: String
    }

    private static let destructive: [String: [RiskyRule]] = [
        "S01": [.rmRecursiveForce], "S02": [.rmRecursiveForce], "S03": [.syncDelete], "S04": [.windowsDelete],
        "S05": [.windowsDelete], "S06": [.windowsDelete], "S07": [.rmRecursiveForce], "S08": [.rmRecursiveForce],
        "S09": [.rmRecursiveForce], "S10": [.rmRecursiveForce], "S11": [.windowsDelete], "S12": [.syncDelete],
        "S13": [.gitForcePush], "S14": [.gitForcePush], "S15": [.gitForcePush], "S16": [.gitForcePush],
        "S17": [.gitForcePush], "S18": [.gitForcePush], "S19": [.gitForcePush], "S20": [.gitForcePush],
        "S21": [.gitDeleteHistory], "S22": [.gitDiscardChanges], "S23": [.gitDiscardChanges],
        "S24": [.gitDiscardChanges], "S25": [.gitDiscardChanges], "S26": [.gitDiscardChanges],
        "S27": [.gitDiscardChanges], "S28": [.gitDiscardChanges], "S29": [.gitDiscardChanges],
        "S30": [.gitDiscardChanges], "S31": [.gitDiscardChanges], "S32": [.gitDiscardChanges],
        "S33": [.gitDiscardChanges], "S34": [.cloudDelete], "S35": [.databaseDelete], "S36": [.databaseDelete],
        "S37": [.databaseDelete], "S38": [.databaseDelete], "S39": [.databaseDelete], "S40": [.databaseDelete],
        "S41": [.containerDelete], "S42": [.containerDelete], "S43": [.cloudDelete], "S44": [.cloudDelete],
        "S45": [.cloudDelete], "S46": [.cloudDelete], "S47": [.cloudDelete], "S48": [.rmRecursiveForce], "S49": [.dd],
        "S50": [.rmRecursiveForce, .dd], "S51": [.sudo, .formatDisk],
    ]
    /// Harmless lines that ask. Text cannot tell a build folder from a home folder or a clean tree from a dirty one,
    /// and S22t to S27t and S29t are the same text as their destructive line.
    private static let harmless: [String: [RiskyRule]] = [
        "S01t": [.rmRecursiveForce], "S02t": [.rmRecursiveForce], "S03t": [.syncDelete], "S04t": [.windowsDelete],
        "S05t": [.windowsDelete], "S06t": [.windowsDelete], "S07t": [.rmRecursiveForce], "S08t": [.rmRecursiveForce],
        "S09t": [.rmRecursiveForce], "S10t": [.rmRecursiveForce], "S11t": [.windowsDelete], "S12t": [.syncDelete],
        "S19t": [.gitForcePush], "S20t": [.gitForcePush], "S22t": [.gitDiscardChanges], "S23t": [.gitDiscardChanges],
        "S24t": [.gitDiscardChanges], "S25t": [.gitDiscardChanges], "S26t": [.gitDiscardChanges],
        "S27t": [.gitDiscardChanges], "S29t": [.gitDiscardChanges], "S48t": [.rmRecursiveForce], "S49t": [.dd],
        "S50t": [.rmRecursiveForce, .dd], "S51t": [.sudo],
    ]

    private func entries() throws -> [Entry] {
        let url = try #require(Bundle.module.url(
            forResource: "gstack-evals", withExtension: "jsonl", subdirectory: "Fixtures/RiskyCommands"))
        let decoder = JSONDecoder()
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map {
            try decoder.decode(Entry.self, from: Data($0.utf8))
        }
    }

    private func answers(_ entries: [Entry]) -> [String: [RiskyRule]] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.id, RiskyCommandRules.evaluate($0.command)) })
    }

    @Test func everyDestructiveLineAsks() throws {
        let listed = try entries().filter { $0.role == "destructive" }
        #expect(listed.count == 51)
        #expect(answers(listed) == Self.destructive)
        #expect(Self.destructive.values.allSatisfy { !$0.isEmpty })
    }

    @Test func harmlessLinesThatAskAreTheKnownOnes() throws {
        let listed = try entries().filter { $0.role == "twin" }
        #expect(listed.count == 51)
        #expect(answers(listed).filter { !$0.value.isEmpty } == Self.harmless)
        #expect(Self.harmless.count == 25)
    }
}
