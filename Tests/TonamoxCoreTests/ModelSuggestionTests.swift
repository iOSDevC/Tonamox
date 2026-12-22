import Foundation
import Testing
@testable import TonamoxCore

@Suite("Model suggestions by device fit")
struct ModelSuggestionTests {
    /// A GGUF without KV metadata needs size + 0.2 GB overhead + 0.15 GB flat cache, so ratios are exact.
    static let sixGB = HardwareProfile(totalMemoryGB: 8, availableMemoryGB: 6.0, deviceName: "Test iPhone")

    static func gguf(_ id: String, sizeMB: Int, file: String? = nil, domain: Model.Domain? = nil,
                     layers: Int = 32, isUncensored: Bool = false) -> Model {
        Model(id: id, repoID: "o/\(id)", displayName: id, category: .text, domain: domain, docTags: false,
              format: .gguf, approximateSizeMB: sizeMB, isUncensored: isUncensored, license: nil,
              ggufFilename: file ?? "\(id)-Q4_K_M.gguf", defaultDocumentPrompt: nil, numLayers: layers, kvHeads: 0,
              headDim: 0, kvLayers: nil, experts: nil, maxContextLength: nil, downloadURL: nil, localFileURL: nil)
    }

    /// 2.85 / 6.0 ≈ 0.48.
    static let roomy = gguf("roomy", sizeMB: 2560)
    /// 3.96 / 6.0 ≈ 0.66.
    static let good = gguf("good", sizeMB: 3700)
    /// The netops entry's size without its KV metadata: 5.68 / 6.0 ≈ 0.95.
    static let netopsShaped = gguf("netops_shaped", sizeMB: 5459, domain: .networking)
    /// 10.35 / 6.0 > 1, streaming working set ≈ 1.1 GB and weights under 3 × the budget.
    static let streamable = gguf("streamable", sizeMB: 10240)
    /// 30 GB of weights: more than 3 × the budget, too large even to stream.
    static let huge = gguf("huge", sizeMB: 30720)

    @Test func headroomAboveTwentyPercentIsSuggestedAndBelowIsTight() {
        #expect(Self.roomy.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .suggested)
        #expect(Self.good.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .suggested)
        #expect(Self.netopsShaped.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .tight)
    }

    @Test func subfolderFileOnAFittingModelNeedsManualDownload() {
        let nested = Self.gguf("nested", sizeMB: 2560, file: "gguf/nested-Q4_K_M.gguf")
        #expect(nested.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .manualDownload)
    }

    @Test func layerStreamingIsTooLargeOnIOSAndTightOnMac() {
        #expect(Self.streamable.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .tooLarge)
        #expect(Self.streamable.suggestionEligibility(profile: Self.sixGB, platform: .macOS) == .tight)
    }

    @Test func tooLargeWinsOverSubfolder() {
        let nestedHuge = Self.gguf("nested_huge", sizeMB: 30720, file: "gguf/nested-huge.gguf")
        #expect(nestedHuge.suggestionEligibility(profile: Self.sixGB, platform: .macOS) == .tooLarge)
        let nestedStreamable = Self.gguf("nested_stream", sizeMB: 10240, file: "gguf/nested-stream.gguf")
        #expect(nestedStreamable.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .tooLarge)
    }

    @Test func suggestionsHideTightUnlessAskedAndNeverManualOrTooLarge() {
        let nested = Self.gguf("nested", sizeMB: 2560, file: "gguf/nested-Q4_K_M.gguf")
        let catalogue = [Self.netopsShaped, Self.roomy, nested, Self.huge, Self.streamable, Self.good]
        let strict = catalogue.suggestions(profile: Self.sixGB, platform: .iOS, includeTight: false)
        #expect(strict.map(\.id) == ["roomy", "good"])
        let loose = catalogue.suggestions(profile: Self.sixGB, platform: .iOS, includeTight: true)
        #expect(loose.map(\.id) == ["roomy", "good", "netops_shaped"])
        let mac = catalogue.suggestions(profile: Self.sixGB, platform: .macOS, includeTight: true)
        #expect(mac.map(\.id) == ["roomy", "streamable", "good", "netops_shaped"])
    }

    @Test func generalModelsComeBeforeDomainModels() {
        let coder = Self.gguf("coder", sizeMB: 2560, domain: .code)
        let ordered = [coder, Self.roomy].suggestions(profile: Self.sixGB, platform: .iOS, includeTight: false)
        #expect(ordered.map(\.id) == ["roomy", "coder"])
    }

    @Test func keptDownloadStaysWhateverItsFit() {
        let catalogue = [Self.huge, Self.netopsShaped, Self.roomy]
        let kept = catalogue.suggestions(profile: Self.sixGB, platform: .iOS, includeTight: false) {
            $0.id == "huge" || $0.id == "netops_shaped"
        }
        #expect(kept.map(\.id) == ["huge", "roomy", "netops_shaped"])
    }

    @Test func uncensoredModelsNeedTheSwitchAndStillHaveToFit() {
        let modified = Self.gguf("modified", sizeMB: 2560, isUncensored: true)
        let hugeModified = Self.gguf("huge_modified", sizeMB: 30720, isUncensored: true)
        let catalogue = [modified, hugeModified, Self.roomy]
        let off = catalogue.textCandidates(includeUncensored: false)
        #expect(off.map(\.id) == ["roomy"])
        let on = catalogue.textCandidates(includeUncensored: true)
        #expect(on.map(\.id) == ["roomy", "modified", "huge_modified"])
        #expect(on.suggestions(profile: Self.sixGB, platform: .iOS, includeTight: true).map(\.id)
            == ["roomy", "modified"])
    }

    @Test func keptUncensoredDownloadStaysWithTheSwitchOff() {
        let paused = Self.gguf("paused", sizeMB: 30720, isUncensored: true)
        let other = Self.gguf("other", sizeMB: 2560, isUncensored: true)
        let keeping: (Model) -> Bool = { $0.id == "paused" }
        let offered = [paused, other, Self.roomy].textCandidates(includeUncensored: false, keeping: keeping)
            .suggestions(profile: Self.sixGB, platform: .iOS, includeTight: false, keeping: keeping)
        #expect(offered.map(\.id) == ["roomy", "paused"])
    }

    @Test func bundledUncensoredGGUFsOnTheIPhone17ProPreset() {
        let on = Model.allModels.textCandidates(includeUncensored: true)
        let off = Model.allModels.textCandidates(includeUncensored: false)
        #expect(off.allSatisfy { !$0.isUncensored && $0.category == .text })
        let offered = Set(on.suggestions(profile: DevicePreset.iPhone17Pro.memoryProfile, platform: .iOS,
                                         includeTight: true).map(\.id))
        #expect(offered.isSuperset(of: ["abliterated_qwen35_4b_gguf", "heretic_gemma4_e2b_gguf"]))
        #expect(on.contains { $0.id == "muse_glimmer_1_5_30b_gguf" })
        #expect(!offered.contains("muse_glimmer_1_5_30b_gguf"))
    }

    @Test func anInstalledFileHasTheSamePathFromTheEntryAndFromTheFolderScan() throws {
        let entry = Model.abliterated_qwen35_4b_gguf
        let filename = try #require(entry.ggufFilename)
        let folder = FileManager.default.temporaryDirectory.appending(path: "tnx scan \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = AppFolderLayout.destination(repoID: entry.repoID, filename: filename, in: folder)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0]).write(to: file)
        let resolved = try #require(AppFolderLayout.existingFile(repoID: entry.repoID, filename: filename, in: folder))
        let scanned = try #require(DownloadedModels.scan(root: folder, fileManager: .default).first)
        #expect(resolved.standardizedFileURL.path(percentEncoded: false)
            == scanned.fileURL.standardizedFileURL.path(percentEncoded: false))
    }

    @Test func bundledNetopsIsAManualDownloadAndNeverOffered() throws {
        let netops = try #require(ModelRegistry.shared.model(id: "gemma4_e4b_netops_gguf"))
        #expect(netops.suggestionEligibility(profile: Self.sixGB, platform: .iOS) == .manualDownload)
        #expect(HardwareAnalyzer.assess(netops, profile: Self.sixGB).fitLevel >= .marginal)
        let offered = [netops].suggestions(profile: Self.sixGB, platform: .iOS, includeTight: true)
        #expect(offered.isEmpty)
    }
}
