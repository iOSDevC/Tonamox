import Foundation
import Testing
@testable import TerminalBridgeKit

/// The cases of TonamoxCore's `GGUFSplitNameTests`: the two parsers must agree.
struct SplitModelNameTests {

    @Test func parsesCanonicalPartNames() throws {
        let second = try #require(SplitModelName("Qwen4-IQ2_XS-00002-of-00003.gguf"))
        #expect(second.prefix == "Qwen4-IQ2_XS")
        #expect(second.index == 2)
        #expect(second.total == 3)
        #expect(second.allParts == ["Qwen4-IQ2_XS-00001-of-00003.gguf", "Qwen4-IQ2_XS-00002-of-00003.gguf",
                                    "Qwen4-IQ2_XS-00003-of-00003.gguf"])
        #expect(SplitModelName("Q4 dir/a--b-ñ--00002-of-00002.gguf")?.prefix == "Q4 dir/a--b-ñ-")
    }

    @Test(arguments: [
        "m-00001-of-00002.GGUF", "m-00001-OF-00002.gguf", "m-0001-of-0002.gguf", "m-000001-of-000002.gguf",
        "m-00000-of-00002.gguf", "m-00003-of-00002.gguf", "m-+0001-of-00002.gguf", "m-00001-of-+0002.gguf",
        "m-٠٠٠٠١-of-00002.gguf", "m_00001-of-00002.gguf", "m-00001-of-00002.gguf.partial", "m-00001-of-00002",
        "-00001-of-00002.gguf", "sub/-00001-of-00002.gguf", "00001-of-00002.gguf", "m-Q4_K_M.gguf", ".gguf", "",
        "m-00001-of-00001.gguf", "m-00001-of-00257.gguf", "m-00001-of-99999.gguf",
    ])
    func rejectsWhatTheCoreParserRejects(name: String) {
        #expect(SplitModelName(name) == nil)
    }

    @Test func accepts256Parts() {
        #expect(SplitModelName("m-00256-of-00256.gguf")?.allParts.count == 256)
    }
}
