import Foundation
import Testing
@testable import TonamoxCore

struct GGUFSplitNameTests {

    @Test func parsesCanonicalPartNames() throws {
        let second = try #require(GGUFSplitName("Qwen4-IQ2_XS-00002-of-00003.gguf"))
        #expect(second.prefix == "Qwen4-IQ2_XS")
        #expect(second.index == 2)
        #expect(second.total == 3)
        #expect(second.firstPart == "Qwen4-IQ2_XS-00001-of-00003.gguf")
        #expect(second.allParts == ["Qwen4-IQ2_XS-00001-of-00003.gguf", "Qwen4-IQ2_XS-00002-of-00003.gguf",
                                    "Qwen4-IQ2_XS-00003-of-00003.gguf"])
    }

    @Test(arguments: [
        "m-00001-of-00002.GGUF", "m-00001-OF-00002.gguf", "m-0001-of-0002.gguf", "m-000001-of-000002.gguf",
        "m-00000-of-00002.gguf", "m-00003-of-00002.gguf", "m-+0001-of-00002.gguf", "m-00001-of-+0002.gguf",
        "m-٠٠٠٠١-of-00002.gguf", "m_00001-of-00002.gguf", "m-00001-of-00002.gguf.partial", "m-00001-of-00002",
        "-00001-of-00002.gguf", "sub/-00001-of-00002.gguf", "00001-of-00002.gguf", "m-Q4_K_M.gguf", ".gguf", "",
    ])
    func rejectsUppercaseShortDigitsZeroIndexAndIndexPastTotal(name: String) {
        #expect(GGUFSplitName(name) == nil)
    }

    @Test func oneOfOneIsNotASplit() {
        #expect(GGUFSplitName("m-00001-of-00001.gguf") == nil)
    }

    @Test func rejectsMoreThan256Parts() {
        #expect(GGUFSplitName("m-00256-of-00256.gguf")?.allParts.count == 256)
        #expect(GGUFSplitName("m-00001-of-00257.gguf") == nil)
        #expect(GGUFSplitName("m-00001-of-99999.gguf") == nil)
    }

    @Test func keepsDoubleHyphensAndSubfolders() {
        let part = GGUFSplitName("Q4 dir/a--b-ñ--00002-of-00002.gguf")
        #expect(part?.prefix == "Q4 dir/a--b-ñ-")
        #expect(part?.firstPart == "Q4 dir/a--b-ñ--00001-of-00002.gguf")
    }

    @Test func partFilenamesOfASingleFileAndOfMLX() throws {
        #expect(try Self.savedModel(format: "gguf", file: "m-Q4_0.gguf").ggufPartFilenames == ["m-Q4_0.gguf"])
        #expect(try Self.savedModel(format: "gguf", file: "m-00001-of-00001.gguf").ggufPartFilenames
            == ["m-00001-of-00001.gguf"])
        #expect(try Self.savedModel(format: "gguf", file: nil).ggufPartFilenames.isEmpty)
        #expect(try Self.savedModel(format: "mlx", file: "m-Q4_0.gguf").ggufPartFilenames.isEmpty)
    }

    @Test func savedModelNamedPartTwoStillDecodes() throws {
        let model = try Self.savedModel(format: "gguf", file: "m-Q4_0-00002-of-00002.gguf")
        #expect(model.id == "x")
        #expect(model.ggufFilename == "m-Q4_0-00002-of-00002.gguf")
        #expect(model.ggufPartFilenames == ["m-Q4_0-00001-of-00002.gguf", "m-Q4_0-00002-of-00002.gguf"])
    }

    private static func savedModel(format: String, file: String?) throws -> Model {
        let name = file.map { "\"\($0)\"" } ?? "null"
        let json = #"{"id":"x","repoID":"a/b","displayName":"X","category":"text","docTags":false,"format":"\#(format)","#
            + #""approximateSizeMB":100,"isUncensored":false,"ggufFilename":\#(name),"defaultDocumentPrompt":null,"#
            + #""numLayers":1,"kvHeads":0,"headDim":0}"#
        return try JSONDecoder().decode(Model.self, from: Data(json.utf8))
    }
}
