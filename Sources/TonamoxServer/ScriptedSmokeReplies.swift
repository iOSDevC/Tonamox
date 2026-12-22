import Foundation

/// Replies for checking the browser chat by hand (`tonamox serve --scripted --browser`): one per reasoning format,
/// and one per case the page must split itself.
@MainActor
package enum ScriptedSmokeReplies {
    private struct Reply {
        let id: String
        let pieces: [String]
        let splitsReasoning: Bool
    }

    private static let replies = [
        Reply(id: "scripted-channel",
              pieces: ["<|message_model|><|content_thin", "king|>The user wants ", "a sorted list.<|end_message|>",
                       "<|message_model|><|content_text|>", "3, 7, 19, 42", "<|end_message|>"],
              splitsReasoning: true),
        Reply(id: "scripted-harmony",
              pieces: ["<|channel|>analysis<|mess", "age|>Sort 42, 7, 19 ", "and 3.<|end|>",
                       "<|start|>assistant<|channel|>final<|message|>", "3, 7, 19, 42", "<|return|>"],
              splitsReasoning: true),
        Reply(id: "scripted-gemma",
              pieces: ["<|channel>thought\n", "Sort the numbers.", "<chan", "nel|>", "3, 7, 19, 42"],
              splitsReasoning: true),
        // No opened tag is reported, so the relay passes the raw text through and the page splits it.
        Reply(id: "scripted-lone-close",
              pieces: ["Template ", "opened it.</th", "ink>\n", "**Answer** with `code`"],
              splitsReasoning: true),
        Reply(id: "scripted-raw-think",
              pieces: ["<th", "ink>raw ", "tags</think>", "Answer"],
              splitsReasoning: false),
        Reply(id: "scripted-code",
              pieces: ["Steps:\n\n", "1. List the files.\n", "2. Count them.\n\n", "```bash\n", "ls -la | wc -l\n",
                       "```\n\nDone."],
              splitsReasoning: false),
    ]

    package static var all: [ScriptedChatModel] {
        replies.map(model)
    }

    private static func model(_ reply: Reply) -> ScriptedChatModel {
        let model = ScriptedChatModel(id: reply.id, pieces: reply.pieces, delay: .milliseconds(150),
                                      usage: ServedUsage(promptTokens: 12, completionTokens: reply.pieces.count))
        model.splitsReasoning = reply.splitsReasoning
        return model
    }
}
