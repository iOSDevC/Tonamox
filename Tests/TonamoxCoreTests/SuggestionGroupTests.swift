import Foundation
import Testing
@testable import TonamoxCore

@Suite("Suggestions grouped by base model")
struct SuggestionGroupTests {
    private static let mlx = entry("mlx", base: "Qwen3.5 4B", format: .mlx, repoID: "o/Qwen3.5-4B-4bit")
    private static let coder = entry("coder", base: "Qwen3.5 4B", format: .mlx, repoID: "o/Qwen3.5-4B-4bit",
                                     domain: .code)
    private static let gguf = entry("gguf", base: "Qwen3.5 4B")
    private static let other = entry("other", base: "Gemma 4 E2B")
    private static let tune = entry("tune", base: nil, domain: .security)

    private static func entry(_ id: String, base: String?, format: ModelFormat = .gguf, repoID: String? = nil,
                              domain: Model.Domain? = nil, isUncensored: Bool = false) -> Model {
        var model = Model(id: id, repoID: repoID ?? "o/\(id)", displayName: id, category: .text, domain: domain,
                          docTags: false, format: format, approximateSizeMB: 2560, isUncensored: isUncensored,
                          license: nil, ggufFilename: format == .gguf ? "\(id)-Q4_K_M.gguf" : nil,
                          defaultDocumentPrompt: nil, numLayers: 32, kvHeads: 0, headDim: 0, kvLayers: nil,
                          experts: nil, maxContextLength: nil, downloadURL: nil, localFileURL: nil)
        model.baseName = base
        return model
    }

    private static func group(leading: Set<String> = [], running: Set<String> = []) throws -> SuggestionGroup {
        try #require([mlx, gguf, coder].groupedByBase(leading: { leading.contains($0.id) },
                                                      running: { running.contains($0.id) }).first)
    }

    // MARK: Grouping

    @Test func versionsOfOneBaseAreOneGroupInThePlaceOfTheFirst() {
        let groups = [Self.mlx, Self.other, Self.gguf, Self.tune, Self.coder].groupedByBase()
        #expect(groups.map { $0.entries.map(\.id) } == [["mlx", "gguf", "coder"], ["other"], ["tune"]])
        #expect(groups[0].id == "Qwen3.5 4B")
        #expect(groups.allSatisfy { $0.leadingID == nil })
        #expect([Model]().groupedByBase().isEmpty)
    }

    @Test func twoEntriesOfOneFileAreASingleVersion() throws {
        let group = try Self.group()
        #expect(group.versions.map(\.id) == ["mlx", "gguf"])
        #expect(group.entries(sharingDownloadWith: Self.mlx).map(\.id) == ["mlx", "coder"])
        #expect(group.entries(sharingDownloadWith: Self.gguf).map(\.id) == ["gguf"])
    }

    @Test func aVersionTakesTheDomainOfTheOtherEntryOfItsFile() throws {
        let group = try Self.group()
        #expect(group.domain(of: Self.mlx) == .code)
        #expect(group.domain(of: Self.coder) == .code)
        #expect(group.domain(of: Self.gguf) == nil)
    }

    @Test func anUncensoredModelKeepsItsOwnGroup() {
        let uncensored = Self.entry("modified", base: "Qwen3.5 4B", isUncensored: true)
        #expect([Self.gguf, uncensored].groupedByBase().map { $0.entries.map(\.id) } == [["gguf"], ["modified"]])
    }

    @Test func aDownloadLeadsItsGroupWithoutMovingIt() {
        let groups = [Self.other, Self.mlx, Self.gguf, Self.coder].groupedByBase { $0.id == "gguf" }
        #expect(groups.map { $0.entries.map(\.id) } == [["other"], ["gguf", "mlx", "coder"]])
        #expect(groups.map(\.leadingID) == [nil, "gguf"])
    }

    @Test func theRunningDownloadLeadsTheStoppedOnes() throws {
        let group = try Self.group(leading: ["mlx", "coder", "gguf"], running: ["gguf"])
        #expect(group.entries.map(\.id) == ["gguf", "mlx", "coder"])
        #expect(group.leadingIDs == ["gguf", "mlx"])
        #expect(group.leadingID == "gguf")
        #expect(group.runningID == "gguf")
        #expect(group.shownVersion(picked: nil).id == "gguf")
        #expect(try Self.group(running: ["gguf"]).leadingID == "gguf")
        #expect(try Self.group(leading: ["mlx", "gguf"]).runningID == nil)
    }

    // MARK: Version on the card

    @Test func theFirstOfferedVersionIsTheDefaultAndAPickReplacesIt() throws {
        let group = try Self.group()
        #expect(group.shownVersion(picked: nil).id == "mlx")
        #expect(group.shownVersion(picked: group.pick(Self.gguf)).id == "gguf")
        #expect(group.shownVersion(picked: group.pick(Self.other)).id == "mlx", "no longer offered")
    }

    @Test func theListFilterChoosesTheVersionUntilSomeonePicksOne() throws {
        let group = try Self.group()
        let wantsGGUF = { (model: Model) in model.format == .gguf }
        #expect(group.shownVersion(picked: nil, matching: wantsGGUF).id == "gguf")
        #expect(group.shownVersion(picked: nil) { _ in false }.id == "mlx")
        #expect(group.shownVersion(picked: group.pick(Self.mlx), matching: wantsGGUF).id == "mlx")
    }

    @Test func aDownloadThatStartsTakesTheCardBackFromAnEarlierPick() throws {
        let pick = try Self.group().pick(Self.gguf)
        let downloading = try Self.group(leading: ["mlx", "coder"])
        #expect(downloading.shownVersion(picked: pick).id == "mlx")
        #expect(downloading.shownVersion(picked: nil) { $0.format == .gguf }.id == "mlx", "whatever the filter")
        #expect(downloading.shownVersion(picked: downloading.pick(Self.gguf)).id == "gguf", "still free to look")
    }

    @Test func aRunningDownloadTakesTheCardBackFromAPickMadeWhileAnotherWasPaused() throws {
        let paused = try Self.group(leading: ["mlx", "coder"])
        let running = try Self.group(leading: ["mlx", "coder", "gguf"], running: ["gguf"])
        #expect(running.shownVersion(picked: paused.pick(Self.mlx)).id == "gguf")
        #expect(running.shownVersion(picked: running.pick(Self.mlx)).id == "mlx", "still free to look")
        let bothPaused = try Self.group(leading: ["mlx", "coder", "gguf"])
        #expect(running.shownVersion(picked: bothPaused.pick(Self.mlx)).id == "gguf", "resumed after the pick")
    }

    @Test func aDownloadThatStopsKeepsTheCardItHadWhileRunning() throws {
        let running = try Self.group(leading: ["mlx", "coder", "gguf"], running: ["gguf"])
        let stopped = try Self.group(leading: ["mlx", "coder", "gguf"])
        #expect(stopped.shownVersion(picked: nil).id == "mlx")
        #expect(stopped.shownVersion(picked: running.pickFollowingDownload(nil)).id == "gguf")

        let looking = running.pick(Self.mlx)
        #expect(running.pickFollowingDownload(looking) == looking, "a pick made during the download stays")
        #expect(running.pickFollowingDownload(stopped.pick(Self.mlx))?.versionID == "gguf")
        #expect(stopped.pickFollowingDownload(looking) == looking)
        #expect(stopped.pickFollowingDownload(nil) == nil)
    }

    @Test func aNewFilterDropsAPickOnlyWhenItFindsAnotherVersion() throws {
        let group = try Self.group()
        let pick = group.pick(Self.gguf)
        #expect(group.pick(pick) { $0.format == .mlx } == nil)
        #expect(group.pick(pick) { $0.format == .gguf } == pick)
        #expect(group.pick(pick) { _ in false } == pick)
        #expect(group.pick(nil) { _ in true } == nil)
    }

    // MARK: Bundled catalogue

    @Test func bundledTextModelsMakeOneCardPerBase() {
        let groups = ModelRegistry.shared.catalogModels.textCandidates(includeUncensored: true).groupedByBase()
        let shared = Dictionary(uniqueKeysWithValues: groups.filter { $0.entries.count > 1 }
            .map { ($0.id, Set($0.entries.map(\.id))) })
        #if canImport(MLXLLM)
        #expect(shared == [
            "Qwen3.5 4B": ["qwen35_4b", "qwen35_4b_gguf", "qwen35_4b_coder_mlx"],
            "Gemma 4 E2B": ["gemma4_e2b_ud", "gemma4_e2b_gguf"],
            "Granite 4.2 3B": ["granite4_2_3b", "granite4_2_3b_gguf"],
        ])
        let qwen = groups.first { $0.id == "Qwen3.5 4B" }
        #expect(qwen?.versions.map(\.id) == ["qwen35_4b", "qwen35_4b_gguf"], "the coder entry is the same download")
        #else
        #expect(shared.isEmpty)
        #endif
    }

    /// A fine-tune is a model of its own, so it names no base; every other entry does.
    @Test func bundledFineTunesAndUncensoredModelsNameNoBase() {
        let unnamed = Set(ModelRegistry.shared.catalogModels
            .filter { $0.baseName == nil && !$0.isUncensored }.map(\.id))
        #expect(unnamed.isSuperset(of: ["security_slm_1_5b_gguf", "security_gemma_e2b_gguf", "gemma4_e4b_netops_gguf",
                                        "prem_1b_sql_gguf"]))
        #expect(unnamed.subtracting(["security_slm_1_5b_gguf", "security_gemma_e2b_gguf", "gemma4_e4b_netops_gguf",
                                     "prem_1b_sql_gguf", "medgemma_1_5_4b"]).isEmpty)
        #expect(ModelRegistry.shared.catalogModels.allSatisfy { !$0.isUncensored || $0.baseName == nil })
    }

    // MARK: Field

    @Test func aRecordFromAnEarlierVersionDecodesWithoutABase() throws {
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.gguf)) as? [String: Any])
        #expect(fields.removeValue(forKey: "baseName") as? String == "Qwen3.5 4B")
        let old = try JSONDecoder().decode(Model.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(old.id == "gguf")
        #expect(old.baseName == nil)
    }

    @Test func aCatalogEntryWritesItsBaseOnlyWhenItHasOne() throws {
        let entry = { (base: String?) in
            CatalogEntry(id: "m", repoID: "o/m", displayName: "M (GGUF)", modelCategory: .text, weightFormat: .gguf,
                         approximateSizeMB: 700, isUncensored: false, ggufFilename: "m-Q4_0.gguf", numLayers: 4,
                         kvHeads: 2, headDim: 8, maxContextLength: nil, baseName: base)
        }
        #expect(entry("M 4B").jsonText().contains("\"displayName\": \"M (GGUF)\",\n  \"baseName\": \"M 4B\",\n"))
        #expect(entry("M 4B").decodedModel()?.baseName == "M 4B")
        #expect(!entry(nil).jsonText().contains("baseName"))
        let other = GGUFQuantGroup(paths: ["m-Q8_0.gguf"], label: "Q8_0", totalBytes: 1_000_000_000)
        #expect(entry("M 4B").replacingQuant(other)?.baseName == "M 4B")
    }

    @Test func theBaseSurvivesLoadingInPlace() {
        #expect(Self.gguf.loadedInPlace(from: Self.other).baseName == "Qwen3.5 4B")
    }
}
