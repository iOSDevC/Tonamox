import Foundation
import LocalLLMClientCore
import Testing
@testable import LocalLLMClientLlama
@testable import TonamoxCore

/// A device whose chip lacks the ARM dot-product instruction (before the A13) refuses every GGUF before a download or a
/// load, and keeps MLX.
@MainActor
@Suite struct GGUFChipSupportTests {
    private typealias Model = TonamoxCore.Model
    private static let olderChip = HardwareProfile(totalMemoryGB: 6, availableMemoryGB: 6, deviceName: "iPhone",
                                                   runsGGUF: false)
    private let gguf = ModelSuggestionTests.roomy

    // MARK: Reading

    @Test func theEngineRefusesBeforeItOpensTheFile() {
        let missing = URL(fileURLWithPath: "/nonexistent/chip.gguf")
        func failure(flag: Int32) -> LLMError? {
            do {
                _ = try LocalLLMClientLlama.Model(url: missing, dotProduct: .init(flag: flag, cpuFamily: nil))
                return nil
            } catch {
                return error
            }
        }
        guard case .unsupportedOperation(let reason)? = failure(flag: 0) else {
            Issue.record("the chip was not checked first")
            return
        }
        #expect(reason.contains("dot-product instruction"))
        guard case .failedToLoad? = failure(flag: 1) else {
            Issue.record("a chip with the instruction must reach the file")
            return
        }
    }

    @Test func onlyAnOlderFamilyIsRefusedWhenTheFlagIsUnreadable() {
        #expect(!DotProductInstruction(flag: nil, cpuFamily: 0x07d3_4b9f).isAvailable)
        #expect(!DotProductInstruction(flag: nil, cpuFamily: 0x67ce_ee93).isAvailable)
        #expect(DotProductInstruction(flag: nil, cpuFamily: 0x4625_04d2).isAvailable)
        #expect(DotProductInstruction(flag: nil, cpuFamily: nil).isAvailable)
        #expect(!DotProductInstruction(flag: 0, cpuFamily: 0x4625_04d2).isAvailable)
        #expect(DotProductInstruction(flag: 1, cpuFamily: 0x07d3_4b9f).isAvailable)
    }

    @Test func theMeasuredProfileCarriesTheReading() async {
        #expect(HardwareProfile.current().runsGGUF)
        await GGUFChipSupport.$isAvailableOverride.withValue(false) {
            #expect(!HardwareProfile.current().runsGGUF)
            #expect(!DevicePreset.thisDevice().memoryProfile.runsGGUF)
        }
        #expect(!DevicePreset.classes.contains { !$0.runsGGUF })
    }

    // MARK: Loads and downloads

    @Test func aManagedLoadIsRefusedBeforeTheDownload() async throws {
        let manager = ModelManager(makeInstance: { _, _, _, _ in
            fatalError("nothing may be built")
        }, observesSystemMemory: false)
        let missing = try #require(Model.from(.localFile(URL(fileURLWithPath: "/nonexistent/chip.gguf"))))
        await GGUFChipSupport.$isAvailableOverride.withValue(false) {
            await #expect(throws: UnsupportedGGUFChipError()) { try await manager.load(missing) }
            await #expect(throws: UnsupportedGGUFChipError()) {
                try await manager.loadUncached(missing, temperature: nil)
            }
        }
        #expect(manager.state(for: missing) == .failed(UnsupportedGGUFChipError().localizedDescription))
    }

    @Test func everyDownloadRouteRefusesAGGUF() async {
        // Without a file name a download fails before any request, so this test never reaches the network.
        let nameless = CompatibilityEvaluator.sizingModel(format: .gguf, bytes: 1 << 30, layers: 24, kvHeads: 8,
                                                          headDim: 128)
        await GGUFChipSupport.$isAvailableOverride.withValue(false) {
            await #expect(throws: UnsupportedGGUFChipError()) {
                try await ModelDownloads.download(nameless) { _, _ in }
            }
            await #expect(throws: UnsupportedGGUFChipError()) {
                try await GGUFModelDownloader().download(model: nameless) { _ in }
            }
            #expect(throws: UnsupportedGGUFChipError()) { try GGUFChipSupport.require(for: gguf) }
            #expect(throws: Never.self) { try GGUFChipSupport.require(for: .medgemma_1_5_4b) }
        }
    }

    @Test(arguments: [GGUFExpertPlacement.automatic, .gpu, .cpu, .cpuFirstLayers(2)])
    func theRouterBuildsNoGGUFBackend(experts: GGUFExpertPlacement) async {
        let backend = BackendRouter.selectBackend(for: gguf, profile: Self.olderChip, experts: experts)
        #expect(backend is UnavailableBackend)
        await #expect(throws: UnsupportedGGUFChipError()) { try await backend.load { _ in } }
        #expect(!(BackendRouter.selectBackend(for: gguf, profile: ModelSuggestionTests.sixGB, experts: experts)
            is UnavailableBackend))
    }

    // MARK: Verdicts

    @Test func aSmallGGUFIsNotOfferedAndAnMLXModelStillIs() {
        let mlx = Model.medgemma_1_5_4b
        let assessment = HardwareAnalyzer.assess(gguf, profile: Self.olderChip)
        #expect(assessment.fitLevel == .tooLarge)
        #expect(assessment.needsNewerChip)
        #expect(assessment.verdict == "Needs a newer chip")
        #expect(!HardwareAnalyzer.assess(mlx, profile: Self.olderChip).needsNewerChip)
        #expect(HardwareAnalyzer.assess(mlx, profile: Self.olderChip).fitLevel.isRunnable)
        #expect([gguf, mlx].suggestions(profile: Self.olderChip, platform: .iOS, includeTight: true) == [mlx])
    }

    @Test func theCheckerNamesTheChipAndOffersNoVersion() throws {
        let report = CompatibilityEvaluator.evaluate(
            Fixture.gguf(architecture: "llama", files: [("m-Q4_K_M.gguf", 1_000_000_000)]),
            on: .thisDevice(profile: Self.olderChip))

        #expect(report.status == .notRunnable)
        #expect(report.blockers.map(\.rule) == ["gguf.chip"])
        #expect(report.suggestedEntry == nil)
        #expect(QuantFit.downloadChoices(in: report.quantFits).isEmpty)
        #expect(!report.isBlockedOnlyByMemory, "a smaller model would not help")
        let blocker = try #require(report.blockers.first)
        #expect(blocker.fact == .ggufNeedsNewerChip)
        #expect(blocker.title.hasSuffix("GGUF models need a newer chip"))
        #expect(blocker.detail == UnsupportedGGUFChipError().localizedDescription)
        for named in ["dot-product", "A13", "M1", "iPad", "MLX", "remote", "Apple Intelligence"] {
            #expect(blocker.detail.contains(named))
        }
        #expect(!blocker.detail.contains("A12"), "older iPad chips lack the instruction too")
    }

    @Test func theCheckerJudgesOtherDevicesAndMLXAsBefore() {
        let gguf = Fixture.gguf(architecture: "llama", files: [("m-Q4_K_M.gguf", 1_000_000_000)])
        #expect(CompatibilityEvaluator.evaluate(gguf, on: .iPhone4GB).status.isRunnable)
        let mlx = Fixture.mlx("o/m", config: Fixture.config(type: "llama"), weightMap: nil, sizes: [1_000_000_000])
        let report = CompatibilityEvaluator.evaluate(mlx, on: .thisDevice(profile: Self.olderChip))
        #expect(!report.blockers.contains { $0.rule == "gguf.chip" })
    }
}
