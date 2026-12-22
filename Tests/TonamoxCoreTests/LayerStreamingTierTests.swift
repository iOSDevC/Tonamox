import Foundation
import Testing
@testable import TonamoxCore

/// TD-074: a GGUF that only layer streaming would run is not runnable on iPhone or iPad; a Mac keeps the caveat.
@Suite struct LayerStreamingTierTests {
    private static let mebibyte: Int64 = 1_048_576

    /// 32 dense layers, so an 8000 MiB file streams within a 6.4 GB budget (as `testDenseModelTooLargeStillStreams`).
    private static let header = GGUFHeader(version: 3, tensorCount: 1, declaredKeyCount: 5, metadata: [
        "general.architecture": .string("llama"), "llama.block_count": .uint32(32),
        "llama.attention.head_count_kv": .uint32(8), "llama.attention.key_length": .uint32(128),
        "llama.context_length": .uint32(8192),
    ], isComplete: true)

    private static let macWithPhoneBudget = DevicePreset(
        id: "mac-test", displayName: "Mac, test", platform: .macOS, totalMemoryGB: 12, budgetGB: 6.4,
        isMeasured: false, source: "Test preset.")

    private static func snapshot(_ files: [(String, Int64)]) -> RepoSnapshot {
        Fixture.gguf(header: header, architecture: "llama", files: files)
    }

    @Test func streamingIsTooLargeOnlyWhereTheTierIsOff() {
        #expect(ModelFitLevel.streamingRequired.on(.iOS) == .tooLarge)
        #expect(ModelFitLevel.streamingRequired.on(.macOS) == .streamingRequired)
        for level in [ModelFitLevel.excellent, .good, .marginal, .tooLarge] {
            #expect(level.on(.iOS) == level)
        }
    }

    @Test func onAnIPhoneAStreamingOnlyQuantWontRun() throws {
        let report = CompatibilityEvaluator.evaluate(Self.snapshot([("m-Q4_K_M.gguf", 8000 * Self.mebibyte)]),
                                                     on: .iPhone17Pro)

        let quant = try #require(report.quantFits.first)
        #expect(quant.memory.rating == .tooLarge)
        #expect(quant.memory.needsLayerStreaming)
        #expect(report.status == .notRunnable)
        #expect(report.suggestedEntry == nil)
        let fit = try #require(report.blockers.first { $0.rule == "fit" })
        #expect(fit.fit == .layerStreamingOff)
        #expect(fit.title == "Won't run on iPhone 17 Pro (12 GB): only by layer streaming")
    }

    @Test func onAMacTheSameQuantStreamsWithACaveat() throws {
        let report = CompatibilityEvaluator.evaluate(Self.snapshot([("m-Q4_K_M.gguf", 8000 * Self.mebibyte)]),
                                                     on: Self.macWithPhoneBudget)

        let quant = try #require(report.quantFits.first)
        #expect(quant.memory.rating == .streamingRequired)
        #expect(!quant.memory.needsLayerStreaming)
        #expect(report.status == .runnableWithCaveats)
        let fit = try #require(report.caveats.first { $0.rule == "fit" })
        #expect(fit.fit == .layerStreamingOnly)
        #expect(fit.title == "Only by layer streaming on Mac, test")
    }

    @Test func aSmallerQuantStillRunsOnTheIPhoneAndTheTallyNamesTheStreamingOne() throws {
        let report = CompatibilityEvaluator.evaluate(
            Self.snapshot([("m-Q2_K.gguf", 2000 * Self.mebibyte), ("m-Q4_K_M.gguf", 8000 * Self.mebibyte)]),
            on: .iPhone17Pro)

        #expect(report.suggestedEntry?.ggufFilename == "m-Q2_K.gguf")
        let fit = try #require(report.findings.first { $0.rule == "fit" })
        #expect(fit.fit == .versionsFit(fitting: 1, total: 2))
        #expect(fit.detail.contains("1 only by layer streaming, which is off on iPhone and iPad."), "\(fit.detail)")
    }

    @Test func theDetailDropsOnlyTheLayerStreamingNoteSoTheInterfaceCanTranslateIt() throws {
        let report = CompatibilityEvaluator.evaluate(Self.snapshot([("m-Q4_K_M.gguf", 8000 * Self.mebibyte)]),
                                                     on: .iPhone17Pro)
        let fit = try #require(report.blockers.first { $0.rule == "fit" })

        #expect(fit.detail.hasSuffix(CompatibilityEvaluator.layerStreamingOffNote))
        #expect(!fit.detailWithoutLayerStreamingNote.contains("layer streaming"))
        #expect(fit.detailWithoutLayerStreamingNote + " " + CompatibilityEvaluator.layerStreamingOffNote == fit.detail)
        let other = CompatibilityFinding(rule: "fit", level: .blocker, title: "t",
                                         detail: "x " + CompatibilityEvaluator.layerStreamingOffNote, fit: .tooLarge)
        #expect(other.detailWithoutLayerStreamingNote == other.detail)
    }

    @Test(arguments: [
        ("this-device", "This device (iPhone)", TargetOS.iOS, AppleDeviceFamily?.some(.iPhone)),
        ("this-device", "This device (iPad)", .iOS, .iPad),
        ("this-device", "This device (MacBook Pro de Ana)", .macOS, .mac),
        ("this-device", "This device (Apple Device)", .iOS, nil),
        ("iphone-17-pro", "iPhone 17 Pro (12 GB)", .iOS, nil),
    ])
    func theMeasuredFamilyIgnoresTheHostNameAndPresetClasses(id: String, name: String, platform: TargetOS,
                                                             expected: AppleDeviceFamily?) {
        let preset = DevicePreset(id: id, displayName: name, platform: platform, totalMemoryGB: 8, budgetGB: 6,
                                  isMeasured: true, source: "Test preset.")
        #expect(preset.measuredFamily == expected)
    }
}
