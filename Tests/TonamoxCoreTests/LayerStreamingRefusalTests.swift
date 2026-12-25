import Foundation
import LocalLLMClientLlama
import Testing
@testable import TonamoxCore

/// On iPhone and iPad a GGUF that only layer streaming would run is refused before its download; a mixture of experts
/// that runs through expert offload keeps its route.
@MainActor
@Suite struct LayerStreamingRefusalTests {
    private static let budgetGB = 6.4
    private static let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: budgetGB, deviceName: "iPhone")
    private static let cacheBytes = 2 << 30
    private static let reachedTheBackend = "reached the backend"
    private let dense = sized(bytes: 9000 << 20)

    /// Files that do not exist: a load that passes the check fails on the missing file, without a network.
    private nonisolated static func sized(bytes: Int64, layers: Int = 24, experts: ExpertRouting? = nil) -> Model {
        let file = URL(fileURLWithPath: "/nonexistent/streaming.gguf")
        return TonamoxCore.Model.from(.localFile(file))!.loadedInPlace(from: CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: bytes, layers: layers, kvHeads: 8, headDim: 128, experts: experts))
    }

    /// Shaped as Qwen4 on this phone: only the part outside the experts fits.
    private nonisolated static func mixture(layers: Int) -> Model {
        sized(bytes: 12_000 << 20, layers: layers, experts: ExpertRouting(
            routedExperts: 256, expertsPerToken: 8, activeSizeMB: 2300, expertSizeMB: 10_240,
            offloadResidentSizeMB: 1669))
    }

    /// Without expert offload, the second one's layers are too big even to stream.
    private nonisolated static let mixtures = [mixture(layers: 24), mixture(layers: 5)]

    private func load(_ model: Model, on platform: TargetOS,
                      experts: GGUFExpertPlacement = .automatic) async -> String {
        let bytes = Int(Self.budgetGB * 1_073_741_824)
        return await HardwareProfile.$availableMemoryReaderOverride.withValue({ bytes }) {
            let manager = ModelManager(makeInstance: { model, _, _, _ in
                Tonamox(engine: TonamoxEngine(model: model, backend: UnavailableBackend(Self.reachedTheBackend)))
            }, observesSystemMemory: false, platform: platform)
            do {
                _ = try await manager.load(model, experts: experts)
                return ""
            } catch {
                #expect(manager.state(for: model) == .failed(error.localizedDescription))
                return error.localizedDescription
            }
        }
    }

    private func route(_ model: Model, on platform: TargetOS, experts: GGUFExpertPlacement = .automatic)
        -> any InferenceBackend {
        BackendRouter.selectBackend(for: model, profile: Self.phone, experts: experts, platform: platform)
    }

    // MARK: Dense

    @Test func aStreamingOnlyModelIsRefusedBeforeTheDownloadOnIOSOnly() async {
        #expect(HardwareAnalyzer.assess(dense, profile: Self.phone).fitLevel == .streamingRequired, "precondition")
        #expect(await load(dense, on: .iOS).contains("only run by layer streaming"))
        #expect(await load(dense, on: .macOS).contains("File not found"))
    }

    @Test func theRouterStreamsLayersOnlyOnAMac() async throws {
        #expect(route(dense, on: .macOS) is LayerStreamingBackend)
        let refused = try #require(route(dense, on: .iOS) as? UnavailableBackend)
        guard case .modelTooLarge(let reason)? = refused.failure as? TonamoxError else {
            Issue.record("\(refused.failure)")
            return
        }
        #expect(reason.contains("only on Macs"))
    }

    @Test func forcedExpertPlacementsNeverStreamSoTheyAreNotRefused() async {
        for placement in [GGUFExpertPlacement.cpu, .cpuFirstLayers(4)] {
            #expect(route(dense, on: .iOS, experts: placement) is LlamaCppBackend)
            #expect(await load(dense, on: .iOS, experts: placement).contains("File not found"))
        }
    }

    @Test func recommendedBackendNamesNoTierThatIsOff() {
        #expect(BackendRouter.recommendedBackend(for: dense, profile: Self.phone, platform: .macOS) == .layerStreaming)
        #expect(BackendRouter.recommendedBackend(for: dense, profile: Self.phone, platform: .iOS) == .llamaCpp)
    }

    @Test func onIOSAResidentIsEvictedRatherThanCountingTheNextModelAsStreaming() {
        let next = Self.sized(bytes: 4000 << 20)
        func evictions(on platform: TargetOS) -> Int? {
            ModelManager.evictionsBeforeLoading(
                next, residents: [Self.sized(bytes: 3000 << 20)], budget: 2, profile: Self.phone,
                residentsCountAgainstProfile: true,
                isRefused: { BackendRouter.layerStreamingRefusal(for: next, profile: $0, platform: platform) != nil })
        }
        #expect(evictions(on: .iOS) == 1)
        #expect(evictions(on: .macOS) == 0)
    }

    // MARK: Files with no size in their entry

    private nonisolated static let gibibyte: UInt64 = 1 << 30

    /// Each only runs by layer streaming here: a dense one, and a mixture whose part outside the experts is too big.
    private nonisolated static func unsizedFile(isMixture: Bool, in folder: SparseGGUFFolder) throws -> Model {
        let feedForward = isMixture ? "blk.0.ffn_up_exps.weight" : "blk.0.ffn_up.weight"
        let part = try Qwen4Fixture.part(architecture: "llama", tensors: [
            ("token_embd.weight", gibibyte / 5), ("blk.0.attn_q.weight", gibibyte * 6), (feedForward, gibibyte * 3),
        ], experts: isMixture)
        let file = try folder.write(part, as: "imported.gguf")
        return try #require(Model.from(.localFile(file)))
    }

    @Test(arguments: [false, true])
    func anImportedFileIsJudgedByItsFileOnIOSOnly(isMixture: Bool) async throws {
        let folder = try SparseGGUFFolder()
        let model = try Self.unsizedFile(isMixture: isMixture, in: folder)
        #expect(model.approximateSizeMB == 0, "precondition")

        #expect(await load(model, on: .iOS).contains("only run by layer streaming"))
        #expect(await load(model, on: .macOS).contains(Self.reachedTheBackend))
        #expect(route(model, on: .iOS) is UnavailableBackend)
        #expect(route(model, on: .macOS) is LlamaCppBackend)
    }

    /// How the Terminal loads Qwen4: the file alone, with no catalogue figures.
    @Test func anImportedQwen4ReachesItsBackendOnIOS() async throws {
        let folder = try SparseGGUFFolder()
        let imported = try folder.model(of: Qwen4Fixture.set())
        #expect(await load(imported, on: .iOS).contains(Self.reachedTheBackend))
    }

    // MARK: Lists and downloads

    @Test func aStreamingOnlyModelIsNotListedAsRunnableOnIOS() {
        let models = [dense, Self.sized(bytes: 3000 << 20), Self.mixture(layers: 24)]
        func sizes(on platform: TargetOS) -> [Int] {
            Model.runnable(among: models, profile: Self.phone, platform: platform).map(\.approximateSizeMB)
        }
        #expect(sizes(on: .iOS) == [3000, 12_000])
        #expect(sizes(on: .macOS) == [9000, 3000, 12_000])
    }

    @Test func theDownloadPlaceholderOffersNoDownloadThatCouldNotLoad() {
        func refused(_ model: Model, on platform: TargetOS) -> Set<String> {
            DiskState(models: [RequiredModel(model, purpose: "")], profile: Self.phone, platform: platform).refusedHere
        }
        #expect(refused(dense, on: .iOS) == [dense.id])
        #expect(refused(dense, on: .macOS).isEmpty)
        #expect(refused(Self.mixture(layers: 24), on: .iOS).isEmpty)
    }

    // MARK: Mixtures of experts

    @Test(arguments: mixtures, [false, true])
    func aMixtureThatRunsWithExpertOffloadKeepsItsRouteOnIOS(model: Model, usesCache: Bool) throws {
        let backend = try #require(route(cached(model, usesCache), on: .iOS) as? LlamaCppBackend)
        #expect(backend.experts == .cpu)
    }

    @Test(arguments: mixtures, [false, true])
    func aMixtureThatRunsWithExpertOffloadReachesItsDownloadOnIOS(model: Model, usesCache: Bool) async {
        #expect(await load(cached(model, usesCache), on: .iOS).contains("File not found"))
    }

    private func cached(_ model: Model, _ usesCache: Bool) -> Model {
        usesCache ? model.withExpertCache(ExpertCacheOptions(bytes: Self.cacheBytes)) : model
    }

    @Test func theFixturesCoverBothPlainFits() {
        let fits = Self.mixtures.map {
            HardwareAnalyzer.assess($0, profile: Self.phone, allowsExpertOffload: false).fitLevel
        }
        #expect(fits == [.streamingRequired, .tooLarge])
    }

    /// Sized as the checker sizes the listed IQ2_XS set: both parts, 11.72 and 10.73 GiB, and the table apart. The
    /// expert share is ``Qwen4Fixture``'s. 8.88 GB is the memory limit iOS gives an app on a 12 GB iPhone.
    @Test(arguments: [6.4, 8.88], [false, true])
    func aListedQwen4KeepsItsRouteBeforeAndAfterItsDownload(budgetGB: Double, usesCache: Bool) throws {
        let gibibyte = 1_073_741_824.0
        let header = try Qwen4Fixture.part(tensors: Qwen4Fixture.weights).header()
        let entry = CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: Int64(22.45 * gibibyte), layers: header.blockCount, kvHeads: 2, headDim: 256,
            experts: ExpertRouting(routedExperts: 256, expertsPerToken: 8, activeSizeMB: 2900, expertSizeMB: 9405,
                                   offloadResidentSizeMB: 2390),
            lookupTableBytes: Int64(10.73 * gibibyte))
        let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: budgetGB, deviceName: "iPhone")
        let plain = HardwareAnalyzer.assess(entry, profile: phone, allowsExpertOffload: false).fitLevel
        #expect(plain.on(.iOS) == .tooLarge, "precondition")
        let folder = try SparseGGUFFolder()
        let onDisk = try folder.model(of: Qwen4Fixture.set()).loadedInPlace(from: entry)

        for model in [cached(entry, usesCache), cached(onDisk, usesCache)] {
            #expect(BackendRouter.layerStreamingRefusal(for: model, profile: phone, platform: .iOS) == nil)
            let backend = BackendRouter.selectBackend(for: model, profile: phone, platform: .iOS)
            #expect((backend as? LlamaCppBackend)?.experts == .cpu)
        }
    }

    @Test func aMixtureOnDiskIsJudgedByItsFile() throws {
        let folder = try SparseGGUFFolder()
        let supplied = try folder.model(of: Qwen4Fixture.set())
        let wholeSet = try #require(supplied.withLocalHeaderMetadata()).approximateSizeMB
        let listed = supplied.loadedInPlace(from: CompatibilityEvaluator.sizingModel(
            format: .gguf, bytes: Int64(wholeSet) << 20, layers: 40, kvHeads: 2, headDim: 256))
        #expect(HardwareAnalyzer.assess(listed, profile: Self.phone).fitLevel == .tooLarge, "precondition")
        for model in [supplied, listed] {
            let backend = try #require(route(model, on: .iOS) as? LlamaCppBackend)
            #expect(backend.experts == .cpu)
            #expect(BackendRouter.layerStreamingRefusal(for: model, profile: Self.phone, platform: .iOS) == nil)
        }
    }

    @Test func aMixtureOfUnknownFootprintIsNotRefusedBeforeItsDownload() async {
        let unread = Self.sized(bytes: 12_000 << 20, experts: ExpertRouting(
            routedExperts: 256, expertsPerToken: 8, activeSizeMB: 2300))
        #expect(await load(unread, on: .iOS).contains("File not found"))
        #expect(await load(unread, on: .iOS, experts: .gpu).contains("only run by layer streaming"))
    }
}
