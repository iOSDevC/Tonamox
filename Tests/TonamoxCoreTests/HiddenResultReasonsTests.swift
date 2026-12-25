import Foundation
import Testing
@testable import TonamoxCore

@Suite("Hidden search results: one main reason each")
struct HiddenResultReasonsTests {

    private static func report(_ snapshot: RepoSnapshot, on target: DevicePreset = .iPhone4GB) -> CompatibilityReport {
        CompatibilityEvaluator.evaluate(snapshot, on: target)
    }

    private static let header = GGUFHeader(version: 3, tensorCount: 300, declaredKeyCount: 3, metadata: [
        "general.architecture": .string("llama"), "general.type": .string("model"), "llama.block_count": .uint32(32),
    ], isComplete: true)

    private static let hugeMLX = Fixture.mlx("o/huge", config: Fixture.config(type: "llama"),
                                             weightMap: Fixture.weightMap(["model": 4]),
                                             sizes: [30_000_000_000, 30_000_000_000])
    private static let draft = Fixture.mlx("o/m-DFlash", config: Fixture.facts(#"""
        {"model_type": "qwen3", "architectures": ["DFlash2DraftModel"], "quantization": {"bits": 4}}
        """#), weightMap: nil, sizes: [60_000_000_000])
    private static let unknownType = Fixture.mlx("o/new", config: Fixture.config(type: "not_a_type"),
                                                 weightMap: Fixture.weightMap(["model": 4]),
                                                 sizes: [30_000_000_000, 30_000_000_000])

    private static func bigGGUF(_ files: [(String, Int64)]) -> RepoSnapshot { Fixture.gguf(header: header, files: files) }

    @Test func eachReportCountsOnceUnderItsFirstReason() throws {
        let hidden = [Self.hugeMLX, Self.draft, Self.unknownType,
                      Self.bigGGUF([("m-Q4_K_M.gguf", 20_000_000_000)])].map { Self.report($0) }
        try #require(hidden.allSatisfy { $0.status == .notRunnable })

        let reasons = HiddenResultReasons(hidden)

        #expect(reasons.tooLarge == 2)
        #expect(reasons.notChatModels == 1)
        #expect(reasons.unsupported == 1)
        #expect(reasons.total == hidden.count)
    }

    private static func expectOnlyNotAChatModel(_ report: CompatibilityReport) {
        let reasons = HiddenResultReasons([report])
        #expect(reasons.notChatModels == 1)
        #expect(reasons.total == 1)
        #expect(reasons.shortfall == nil)
    }

    @Test func anUnconvertedAdapterIsNotAChatModelBeforeItsFormat() throws {
        let files = [RepoFile(path: "adapter_model.safetensors", sizeBytes: 90_000_000)]
        let listing = HFRepoInfo(repoID: "o/m-lora", files: files, tags: ["peft", "base_model:adapter:o/m"],
                                 pipelineTag: "text-generation", licenseID: "apache-2.0")
        let report = Self.report(RepoSnapshot(repoID: "o/m-lora", listing: listing))
        try #require(Set(report.blockers.map(\.rule)).isSuperset(of: ["artifact", "format"]))
        Self.expectOnlyNotAChatModel(report)
    }

    @Test func anOversizedEmbeddingModelIsNotAChatModelBeforeItsMemory() throws {
        let embedding = Fixture.mlx("o/big-embedding", config: Fixture.config(type: "llama"),
                                    weightMap: Fixture.weightMap(["model": 4]), sizes: [30_000_000_000, 30_000_000_000])
        let report = Self.report(embedding)
        try #require(Set(report.blockers.map(\.rule)).isSuperset(of: ["generative", "fit"]))
        Self.expectOnlyNotAChatModel(report)
    }

    @Test func aGGUFOfAnotherKindIsNotAChatModel() throws {
        let projector = Self.report(Fixture.gguf(architecture: "clip", files: [("m-Q8_0.gguf", 20_000_000_000)]))
        try #require(projector.blockers.contains { $0.fact == .visionProjectorOnly })
        Self.expectOnlyNotAChatModel(projector)

        let matrix = Self.report(Fixture.gguf(files: [("m-imatrix.gguf", 90_000_000)]))
        let onlyAMatrix = FindingFact.auxiliaryOnly(.importanceMatrix, files: ["m-imatrix.gguf"])
        try #require(matrix.blockers.contains { $0.fact == onlyAMatrix })
        Self.expectOnlyNotAChatModel(matrix)

        let namedAdapter = Self.report(Fixture.gguf(files: [("m-lora-F16.gguf", 90_000_000)]))
        try #require(!namedAdapter.artifact.isCertain)
        Self.expectOnlyNotAChatModel(namedAdapter)

        let encoder = Self.report(Fixture.gguf(architecture: "bert", files: [("m-Q8_0.gguf", 20_000_000_000)]))
        try #require(encoder.blockers.contains { $0.fact.map(Self.isNotChatArchitecture) ?? false })
        try #require(encoder.blockers.contains { $0.rule == "fit" })
        Self.expectOnlyNotAChatModel(encoder)
    }

    private static func isNotChatArchitecture(_ fact: FindingFact) -> Bool {
        if case .notChatArchitecture = fact { return true }
        return false
    }

    /// On a Mac only memory blocks it, and its diffusion peak is not a chat model's need.
    @Test(arguments: [DevicePreset.mac16GB, .iPhone17Pro])
    func anOversizedImagePipelineIsNotAChatModelOnAnyDevice(target: DevicePreset) throws {
        let files = [RepoFile(path: "transformer/0.safetensors", sizeBytes: 24_000_000_000)]
        let listing = HFRepoInfo(repoID: "o/flux", files: files, tags: ["diffusers"], pipelineTag: "text-to-image",
                                 licenseID: "apache-2.0")
        let report = Self.report(RepoSnapshot(repoID: "o/flux", listing: listing), on: target)
        try #require(report.blockers.contains { $0.rule == "fit" })
        Self.expectOnlyNotAChatModel(report)
    }

    @Test func reportsThatRunAreNotCounted() {
        let small = Self.report(Self.bigGGUF([("m-Q4_K_M.gguf", 500_000_000)]), on: .mac32GB)
        #expect(small.status != .notRunnable)
        #expect(HiddenResultReasons([small]).total == 0)
    }

    @Test func theSmallestNeedCoversEveryVersionOfTheMemoryOnlyRepos() throws {
        let first = Self.report(Self.bigGGUF([("m-Q8_0.gguf", 20_000_000_000), ("m-Q4_K_M.gguf", 12_000_000_000)]))
        let second = Self.report(Self.bigGGUF([("n-Q4_K_M.gguf", 9_000_000_000)]))
        let shortfall = try #require(HiddenResultReasons([first, Self.report(Self.hugeMLX), second]).shortfall)

        #expect(shortfall.requiredGB == second.quantFits.first?.memory.requiredGB)
        #expect(shortfall.budgetGB == DevicePreset.iPhone4GB.budgetGB)
    }

    @Test func anIncompleteSplitIsNotTheSmallestVersion() throws {
        let hidden = Self.report(Self.bigGGUF([("m-Q2_K-00001-of-00002.gguf", 7_000_000_000),
                                               ("m-Q8_0.gguf", 20_000_000_000)]))
        let whole = try #require(hidden.quantFits.first { $0.option.firstPath == "m-Q8_0.gguf" })
        #expect(HiddenResultReasons([hidden]).shortfall?.requiredGB == whole.memory.requiredGB)
    }

    @Test(arguments: [
        (7.04, 6.0, 7.0, 6.0, 1), (6.44, 6.38, 6.44, 6.38, 2), (6.4021, 6.4, 6.41, 6.4, 2),
    ])
    func roundedAmountsNeverLookEqual(required: Double, budget: Double, shownRequired: Double, shownBudget: Double,
                                      decimals: Int) throws {
        let shown = try #require(MemoryShortfall(requiredGB: required, budgetGB: budget)).rounded
        #expect(abs(shown.requiredGB - shownRequired) < 0.0001)
        #expect(abs(shown.budgetGB - shownBudget) < 0.0001)
        #expect(shown.decimals == decimals)
        let format = "%.\(shown.decimals)f"
        #expect(String(format: format, shown.requiredGB) != String(format: format, shown.budgetGB))
    }

    @Test func aNeedWithinTheBudgetIsNoShortfall() {
        #expect(MemoryShortfall(requiredGB: 6, budgetGB: 6) == nil)
        #expect(MemoryShortfall(requiredGB: .infinity, budgetGB: 6) == nil)
    }
}
