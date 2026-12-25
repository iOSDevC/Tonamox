import Foundation
import Testing
@testable import TonamoxCore

struct HistorySupportTests {
    private static let phone = HardwareProfile(totalMemoryGB: 12, availableMemoryGB: 6.4, deviceName: "test")
    private static let mac = HardwareProfile(totalMemoryGB: 64, availableMemoryGB: 48, deviceName: "test")

    /// A user-supplied file whose header names `architecture`, with a hole for its weights.
    private static func file(_ architecture: String, in folder: SparseGGUFFolder) throws -> Model {
        var header = GGUFBytes()
        header.key("general.architecture", .string) { $0.string(architecture) }
        let numbers: [(String, UInt32)] = [("block_count", 28), ("attention.head_count", 16),
                                           ("attention.head_count_kv", 4), ("attention.key_length", 128),
                                           ("attention.value_length", 128), ("context_length", 32_768)]
        for (name, value) in numbers { header.key("\(architecture).\(name)", .uint32) { $0.int(value) } }
        let url = try folder.write(Qwen4Fixture.Part(bytes: header.encoded, fileSize: 2 << 30),
                                   as: "\(architecture).gguf")
        return try #require(Model.from(.localFile(url)))
    }

    @Test func aGGUFWithoutRecurrentStateReusesItsPrompt() {
        for model in [Model.ministral3_3b_gguf, .granite4_2_3b_gguf, .gemma4_e2b_gguf] {
            #expect(model.historySupport(profile: Self.phone) == .reusesPrompt, "\(model.id)")
        }
    }

    @Test func aRecurrentGGUFThatFitsReadsItsPromptAgain() {
        for model in [Model.qwen35_4b_gguf, .lfm2_5_350m_gguf] {
            #expect(model.historySupport(profile: Self.phone) == .rereadsPrompt, "\(model.id)")
        }
    }

    @Test func aMixtureWithItsExpertsInStorageIsTooSlow() throws {
        #expect(Model.inkling2_mini_gguf.historySupport(profile: Self.phone) == .tooSlow)
        #expect(Model.inkling2_mini_gguf.historySupport(profile: Self.mac) == .rereadsPrompt,
                "whole in memory, it still has a recurrent state")

        let folder = try SparseGGUFFolder()
        let local = try folder.model(of: Qwen4Fixture.set())
        let qwen = try #require(local.withLocalHeaderMetadata())
        #expect(qwen.historySupport(profile: Self.phone) == .tooSlow)
        #expect(qwen.historySupport(profile: Self.mac) == .rereadsPrompt)
        #expect(try #require(local.withLocalExpertFootprint()).historySupport(profile: Self.phone) == .tooSlow)
    }

    /// The answer the app gets agrees with the placement a load picks.
    @Test func tooSlowIsTheRouteWithExpertOffload() {
        for model in Model.allModels where model.format == .gguf {
            for profile in [Self.phone, Self.mac] {
                let offloads = BackendRouter.expertOffloadModel(model, profile: profile) != nil
                #expect((model.historySupport(profile: profile) == .tooSlow) == offloads, "\(model.id)")
            }
        }
    }

    @Test func mlxReusesOnlyACacheEveryLayerCanCut() {
        #expect(Model.granite4_2_3b.historySupport(profile: Self.phone) == .reusesPrompt)
        #expect(Model.minicpm5_2b.historySupport(profile: Self.phone) == .reusesPrompt)
        #expect(Model.qwen35_4b.historySupport(profile: Self.phone) == .rereadsPrompt, "recurrent layers")
        #expect(Model.gemma4_e2b_ud.historySupport(profile: Self.phone) == .rereadsPrompt, "a 512-token window")
        #expect(Model.medgemma_1_5_4b.historySupport(profile: Self.phone) == .rereadsPrompt, "a vision model")
    }

    @Test func aFileOutsideTheCatalogueIsUnknownUntilItsHeaderIsRead() throws {
        let folder = try SparseGGUFFolder()
        let cuttable = try Self.file("spark2_5", in: folder)
        #expect(cuttable.historySupport(profile: Self.phone) == .rereadsPrompt)
        let read = try #require(cuttable.withLocalHeaderMetadata())
        #expect(read.kvLayers == nil, "precondition: the header alone gives no layout")
        #expect(read.historySupport(profile: Self.phone) == .reusesPrompt)
        #expect(read.withContextWindow(4096).historySupport(profile: Self.phone) == .reusesPrompt)

        let hybrid = try #require(Self.file("qwen35", in: folder).withLocalHeaderMetadata())
        #expect(hybrid.historySupport(profile: Self.phone) == .rereadsPrompt)
    }

    @Test func theExpertFootprintKeepsWhatTheHeaderSaysOfTheState() throws {
        let folder = try SparseGGUFFolder()
        let sized = try #require(folder.model(of: Qwen4Fixture.set(architecture: "qwen3moe"))
            .withLocalExpertFootprint())
        #expect(sized.kvLayers == nil, "precondition: no layout to tell from")
        #expect(sized.historySupport(profile: Self.mac) == .reusesPrompt)
    }

    @Test func aDownloadLoadedInPlaceAnswersAsItsCatalogueEntry() throws {
        let local = try #require(Model.from(.localFile(URL(fileURLWithPath: "/nowhere/model.gguf"))))
        for entry in [Model.ministral3_3b_gguf, .qwen35_4b_gguf, .inkling2_mini_gguf, .gemma4_e2b_gguf] {
            for profile in [Self.phone, Self.mac] {
                #expect(local.loadedInPlace(from: entry).historySupport(profile: profile)
                        == entry.historySupport(profile: profile), "\(entry.id)")
            }
        }
    }

    /// The figures stay with the model, so asking again needs no file.
    @Test func theAnswerReadsNoFile() throws {
        let folder = try SparseGGUFFolder()
        let read = try #require(Self.file("spark2_5", in: folder).withLocalHeaderMetadata())
        try FileManager.default.removeItem(at: folder.root)
        #expect(read.historySupport(profile: Self.phone) == .reusesPrompt)
    }

    @Test func aStoredModelKeepsWhatItsHeaderSaid() throws {
        let folder = try SparseGGUFFolder()
        let read = try #require(Self.file("spark2_5", in: folder).withLocalHeaderMetadata())
        let decoded = try JSONDecoder().decode(Model.self, from: JSONEncoder().encode(read))
        #expect(decoded.historySupport(profile: Self.phone) == .reusesPrompt)
    }
}
