import Foundation
import Testing
@testable import TonamoxCore

@MainActor
struct SplitLoadTests {

    private let placeholder = Data("part".utf8)

    private func loadErrors(of model: Model) async -> [String] {
        let backends: [any InferenceBackend] = [LlamaCppBackend(model: model), LayerStreamingBackend(model: model)]
        var messages: [String] = []
        for backend in backends {
            do {
                try await backend.load { _ in }
                messages.append("loaded")
            } catch {
                messages.append(error.localizedDescription)
            }
        }
        return messages
    }

    @Test func bothBackendsNameTheMissingPart() async throws {
        let folder = try SparseGGUFFolder()
        let first = folder.root.appendingPathComponent("m-Q4_0-00001-of-00003.gguf")
        for present in [first, folder.root.appendingPathComponent("m-Q4_0-00003-of-00003.gguf")] {
            try placeholder.write(to: present)
        }
        let model = try #require(Model.from(.localFile(first), displayName: "M"))
        let expected = TonamoxError.invalidResponse(
            "M cannot load: m-Q4_0-00002-of-00003.gguf is missing (part 2 of 3). "
                + "Download the model again to fetch only that part.").localizedDescription

        #expect(await loadErrors(of: model) == [expected, expected])

        try placeholder.write(to: folder.root.appendingPathComponent("m-Q4_0-00002-of-00003.gguf"))
        #expect(model.ggufLoadProblem() == nil, "a complete set goes on to llama.cpp")
    }

    @Test func partTwoIsRefusedAsEntry() async throws {
        let folder = try SparseGGUFFolder()
        for name in ["m-Q4_0-00001-of-00002.gguf", "m-Q4_0-00002-of-00002.gguf"] {
            try placeholder.write(to: folder.root.appendingPathComponent(name))
        }
        let second = folder.root.appendingPathComponent("m-Q4_0-00002-of-00002.gguf")
        let model = try #require(Model.from(.localFile(second), displayName: "M"))
        let expected = TonamoxError.invalidResponse(
            "m-Q4_0-00002-of-00002.gguf is part 2 of 2. Open part 1, m-Q4_0-00001-of-00002.gguf.").localizedDescription

        #expect(await loadErrors(of: model) == [expected, expected])
    }

    @Test func singleFileMessageIsUnchanged() async throws {
        let folder = try SparseGGUFFolder()
        let expected = TonamoxError.invalidResponse("GGUF file not found. Download M first.").localizedDescription
        for name in ["m-Q4_0.gguf", "m-Q4_0-00001-of-00002.gguf"] {
            let model = try #require(Model.from(.localFile(folder.root.appendingPathComponent(name)), displayName: "M"))
            #expect(await loadErrors(of: model) == [expected, expected], "nothing on disk: \(name)")
        }
    }

    @Test(arguments: ["m-Q4_0-00001-of-00002.gguf", "m-Q4_0-00002-of-00002.gguf"])
    func wholeFileWithAPartNameIsNotRefused(name: String) throws {
        let folder = try SparseGGUFFolder()
        let whole = try folder.write(Qwen4Fixture.part(tensors: Qwen4Fixture.weights), as: name)
        #expect(try #require(Model.from(.localFile(whole))).ggufLoadProblem() == nil)

        try folder.write(Qwen4Fixture.part(tensors: Qwen4Fixture.weights, split: (0, 2)), as: name)
        #expect(try #require(Model.from(.localFile(whole))).ggufLoadProblem() != nil, "a real part")
    }
}
