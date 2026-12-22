#if canImport(MLXLLM)
import Foundation
import MLXLMCommon
import Testing
import Tokenizers
@testable import TonamoxCore

/// A snapshot without `chat_template` must reach mlx-swift-lm's plain-text fallback instead of failing the turn.
struct MLXTokenizerBridgeTests {
    @Test func aMissingTemplateIsReportedAsMLXLMCommonsError() {
        #expect(throws: MLXLMCommon.TokenizerError.missingChatTemplate) {
            try TonamoxTokenizerLoader.renderingTemplate { throw Tokenizers.TokenizerError.missingChatTemplate }
        }
    }

    @Test func otherErrorsAndResultsPassThrough() throws {
        struct Other: Error {}
        #expect(throws: Other.self) { try TonamoxTokenizerLoader.renderingTemplate { throw Other() } }
        #expect(try TonamoxTokenizerLoader.renderingTemplate { [1, 2] } == [1, 2])
    }
}
#endif
