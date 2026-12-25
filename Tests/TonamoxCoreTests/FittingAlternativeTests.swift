import Foundation
import Testing
@testable import TonamoxCore

@Suite("An alternative that fits")
struct FittingAlternativeTests {

    // MARK: Fixtures

    private static func entry(_ id: String, _ base: String?, sizeMB: Int = 2560, domain: Model.Domain? = nil,
                              format: ModelFormat = .gguf, repoID: String? = nil, file: String? = nil,
                              isUncensored: Bool = false) -> Model {
        var model = Model(id: id, repoID: repoID ?? "o/\(id)", displayName: id, category: .text, domain: domain,
                          docTags: false, format: format, approximateSizeMB: sizeMB, isUncensored: isUncensored,
                          license: nil, ggufFilename: format == .gguf ? file ?? "\(id)-Q4_K_M.gguf" : nil,
                          defaultDocumentPrompt: nil, numLayers: 32, kvHeads: 0, headDim: 0, kvLayers: nil,
                          experts: nil, maxContextLength: nil, downloadURL: nil, localFileURL: nil)
        model.baseName = base
        return model
    }

    private static let general = entry("general", "MiniCPM5 2B")
    private static let qwen2B = entry("qwen_2b", "Qwen3.5 2B", sizeMB: 1200)
    private static let qwen4B = entry("qwen_4b", "Qwen3.5 4B")
    private static let coder = entry("coder", nil, domain: .code)
    private static let catalogue = [general, qwen2B, qwen4B, coder]

    /// A GGUF repo whose only version weighs `gigabytes`.
    private static func report(_ repoID: String, gigabytes: Int64 = 60, on target: DevicePreset = .iPhone17Pro,
                               baseModels: [String] = [], architecture: String = "qwen2") -> CompatibilityReport {
        let file = RepoFile(path: "m-Q4_K_M.gguf", sizeBytes: gigabytes * 1_000_000_000)
        let listing = HFRepoInfo(repoID: repoID, files: [file],
                                 tags: ["gguf"], pipelineTag: "text-generation", licenseID: "apache-2.0",
                                 ggufArchitecture: architecture, baseModels: baseModels)
        return CompatibilityEvaluator.evaluate(
            RepoSnapshot(repoID: repoID, listing: listing, ggufSamplePath: "m-Q4_K_M.gguf"), on: target)
    }

    // MARK: Order

    @Test func anotherVersionOfTheSameBaseComesFirst() throws {
        let found = try #require(Self.catalogue.alternative(to: Self.report("x/Qwen_Qwen3.5-2B-BF16-GGUF")))
        #expect(found.entry.id == "qwen_2b")
        #expect(found.likeness == .base)
        #expect(found.isSimilar)
    }

    @Test func thenTheLargestOfTheSameFamilyThatFits() throws {
        let tooLarge = Self.entry("qwen_9b", "Qwen3.5 9B", sizeMB: 9000)
        let found = try #require((Self.catalogue + [tooLarge]).alternative(to: Self.report("x/Qwen3.5-122B-A10B-GGUF")))
        #expect(found.entry.id == "qwen_4b")
        #expect(found.likeness == .family)
        #expect(found.isSimilar)
    }

    @Test func thenTheSameDomainAndThenTheFirstGeneralOne() throws {
        let domain = try #require(Self.catalogue.alternative(to: Self.report("x/Big-Coder-70B-GGUF")))
        #expect(domain.entry.id == "coder")
        #expect(domain.likeness == .domain)
        #expect(!domain.isSimilar)

        let general = try #require(Self.catalogue.alternative(to: Self.report("x/Something-70B-GGUF")))
        #expect(general.entry.id == "general")
        #expect(general.likeness == .general)
        #expect(!general.isSimilar)
    }

    @Test func theCardsBaseModelCountsWhenTheNameSaysNothing() throws {
        let found = Self.catalogue.alternative(to: Self.report("x/Nightjar-GGUF", baseModels: ["Qwen/Qwen3.5-27B"]))
        #expect(found?.entry.id == "qwen_4b")
        #expect(found?.likeness == .family)
    }

    @Test func theCatalogueSaysTheDomainOfItsOwnRepoAndNeverOffersItBack() {
        let own = Self.entry("big", nil, sizeMB: 1000, domain: .code, repoID: "X/Plain-70B-GGUF")
        let found = ([own] + Self.catalogue).alternative(to: Self.report("x/Plain-70B-GGUF"))
        #expect(found?.entry.id == "coder")
        #expect([own].alternative(to: Self.report("x/Plain-70B-GGUF")) == nil)
    }

    // MARK: What is never offered

    @Test func onlyModelsWithMarginAreOffered() {
        let tight = Self.entry("tight", "Qwen3.5 4B", sizeMB: 5700)
        let nested = Self.entry("nested", "Qwen3.5 4B", file: "gguf/nested-Q4_K_M.gguf")
        let huge = Self.entry("huge", "Qwen3.5 4B", sizeMB: 30_000)
        let profile = DevicePreset.iPhone17Pro.memoryProfile
        #expect([tight, nested, huge].map { $0.suggestionEligibility(profile: profile, platform: .iOS) }
            == [.tight, .manualDownload, .tooLarge])
        #expect([tight, nested, huge].alternative(to: Self.report("x/Qwen3.5-4B-BF16-GGUF")) == nil)
        #expect([tight, nested, huge, Self.general].alternative(to: Self.report("x/Qwen3.5-4B-BF16-GGUF"))?.entry.id
            == "general")
    }

    @Test func anUncensoredModelNeedsTheSwitch() {
        let uncensored = Self.entry("modified", nil, isUncensored: true)
        let report = Self.report("x/Something-70B-GGUF")
        #expect([uncensored].alternative(to: report) == nil)
        #expect([uncensored].alternative(to: report, includeUncensored: true)?.entry.id == "modified")
        #expect([uncensored, Self.general].alternative(to: report, includeUncensored: true)?.entry.id == "general")
    }

    @Test func whereMLXCannotRunOnlyGGUFIsOffered() {
        let mlx = Self.entry("mlx", "Qwen3.5 4B", format: .mlx)
        let report = Self.report("x/Qwen3.5-27B-GGUF")
        #expect([mlx, Self.general].alternative(to: report)?.entry.id == "mlx")
        #expect([mlx, Self.general].alternative(to: report, allowsMLX: false)?.entry.id == "general")
    }

    // MARK: When there is one

    @Test func onlyMemoryBlockersAskForAnAlternative() throws {
        let runs = Self.report("x/Qwen3.5-4B-GGUF", gigabytes: 2)
        try #require(runs.status.isRunnable)
        #expect(!runs.isBlockedOnlyByMemory)
        #expect(Self.catalogue.alternative(to: runs) == nil)

        let encoder = Self.report("x/Big-GGUF", architecture: "bert")
        try #require(encoder.blockers.contains { $0.rule == "fit" })
        #expect(!encoder.isBlockedOnlyByMemory)
        #expect(Self.catalogue.alternative(to: encoder) == nil)

        #expect(Self.report("x/Qwen3.5-27B-GGUF").isBlockedOnlyByMemory)
    }

    @Test func theDeviceOfTheReportDecides() {
        let nine = Self.entry("qwen_9b", "Qwen3.5 9B", sizeMB: 9000)
        let models = Self.catalogue + [nine]
        #expect(models.alternative(to: Self.report("x/Qwen3.5-122B-GGUF", on: .iPhone4GB))?.entry.id == "qwen_2b")
        #expect(models.alternative(to: Self.report("x/Qwen3.5-122B-GGUF", on: .iPhone17Pro))?.entry.id == "qwen_4b")
        #expect(models.alternative(to: Self.report("x/Qwen3.5-122B-GGUF", gigabytes: 400, on: .mac32GB))?.entry.id
            == "qwen_9b")
    }

    @Test func theBundledCatalogueOffersAPlainModelOnEveryPhone() throws {
        let models = ModelRegistry.shared.catalogModels
        for target in DevicePreset.classes {
            let report = Self.report("x/Qwen3.5-122B-GGUF", gigabytes: 900, on: target)
            for allowsMLX in [true, false] {
                let found = try #require(models.alternative(to: report, allowsMLX: allowsMLX), "\(target.id)")
                #expect(!found.entry.isUncensored)
                #expect(found.entry.category == .text)
                #expect(allowsMLX || found.entry.format == .gguf)
                #expect(found.entry.suggestionEligibility(profile: target.memoryProfile, platform: target.platform)
                    == .suggested)
            }
        }
    }

    // MARK: Names

    @Test(arguments: [
        ("bartowski/Qwen_Qwen3.5-4B-GGUF", "Qwen3.5 4B", true, true),
        ("mlx-community/Qwen3.5-27B-4bit", "Qwen3.5 4B", false, true),
        ("unsloth/Qwen3-4B-GGUF", "Qwen3.5 4B", false, false),
        ("bartowski/google_gemma-4-31B-it-GGUF", "Gemma 4 E2B", false, true),
        ("o/gemma4-e2b", "Gemma 4 E2B", true, true),
        ("o/gemma-3-4b-it", "Gemma 4 E2B", false, false),
        ("google/medgemma-4-27b", "Gemma 4 E2B", false, false),
        ("LiquidAI/LFM3-8B-GGUF", "LFM3 1.7B", false, true),
        ("LiquidAI/LFM3-8B-GGUF", "LFM3-VL 2B", false, false),
        ("LiquidAI/LFM2.5-8B-A1B-GGUF", "LFM3 1.7B", false, false),
        ("mistralai/Ministral-3-14B-Instruct-2512-GGUF", "Ministral 3 3B", false, true),
        ("Qwen3.5-4B/other", "Qwen3.5 4B", false, false),
    ])
    func namesTellVersionsAndFamilies(repoID: String, base: String, isBase: Bool, isFamily: Bool) {
        let name = ModelNameWords(name: repoID)
        #expect(name.contains(ModelNameWords(name: base)) == isBase)
        #expect(name.contains(ModelNameWords(name: base).family) == isFamily)
    }

    @Test func everyBundledBaseIsReadFromItsOwnRepoName() {
        for model in ModelRegistry.shared.catalogModels {
            guard let base = model.baseName else { continue }
            #expect(ModelNameWords(name: model.repoID).contains(ModelNameWords(name: base)), "\(model.id)")
        }
    }
}
