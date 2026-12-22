import Foundation
import JavaScriptCore
import Testing
@testable import TonamoxCore

/// The page's `ReasoningFallback` block, evaluated alone in JavaScriptCore and checked against Core's
/// `ReasoningSplitter`: the page splits a cumulative answer the way the splitter splits a stream.
@MainActor
private enum PageFallback {
    static let begin = "  // BEGIN ReasoningFallback."
    static let end = "  // END ReasoningFallback"

    static var block: String? {
        let script = PageSource.script
        guard let start = script.range(of: begin), let stop = script.range(of: end, range: start.upperBound..<script.endIndex)
        else { return nil }
        return String(script[start.lowerBound..<stop.upperBound])
    }

    static let context: JSContext? = {
        guard let block, let context = JSContext() else { return nil }
        context.evaluateScript("'use strict';\n" + block + "\nvar fallback = ReasoningFallback;")
        return context.exception == nil ? context : nil
    }()

    static func split(_ text: String, done: Bool) -> Outcome? {
        guard let value = context?.objectForKeyedSubscript("fallback")?.invokeMethod("split", withArguments: [text, done]),
              let object = value.toDictionary() else { return nil }
        return Outcome(reasoning: object["reasoning"] as? String ?? "?", answer: object["answer"] as? String ?? "?",
                       blocks: (object["blocks"] as? NSNumber)?.intValue ?? -1,
                       unterminated: object["unterminated"] as? Bool ?? false)
    }
}

private struct Outcome: Equatable, CustomStringConvertible {
    let reasoning: String
    let answer: String
    let blocks: Int
    let unterminated: Bool

    /// After `finish()`.
    init(finished splitter: ReasoningSplitter) {
        self.init(reasoning: splitter.reasoning, answer: splitter.answer, blocks: splitter.blockCount,
                  unterminated: splitter.isReasoningUnterminated)
    }

    /// Mid-stream: no block is unterminated yet.
    init(streaming splitter: ReasoningSplitter) {
        self.init(reasoning: splitter.reasoning, answer: splitter.answer, blocks: splitter.blockCount, unterminated: false)
    }

    init(reasoning: String, answer: String, blocks: Int, unterminated: Bool) {
        self.reasoning = reasoning
        self.answer = answer
        self.blocks = blocks
        self.unterminated = unterminated
    }

    var description: String { "reasoning \(reasoning.debugDescription) answer \(answer.debugDescription) blocks \(blocks)" }
}

@MainActor
@Suite("Browser page reasoning fallback")
struct PageReasoningFallbackTests {
    /// The ServerReasoningTests fixtures, lone closing tags, an unclosed block, partial tags and tags in the answer.
    nonisolated static let fixtures = [
        "<think>\nThe user asks.\n</think>\nlisto",
        "  <THINK>a</THINK> <think>b</think>\n3, 7, 19, 42",
        "<think>a<think>b</think>c</think>ans",
        "<thought>\nOctal.\n</thought>\nThe response is \"29\".",
        "Template opened it.</think>\nAnswer",
        "Let me check… ```bash\nrm -rf build\n```</think>\n\nUse make clean.",
        "  Template opened it.\n</THOUGHT>\n\nAnswer",
        "<think>sigo pensando",
        "<th",
        "a <",
        "Plain answer with <think>tag</think> later",
        "<think>r</think>b <think>c</think> </think>",
        "\u{FEFF}\u{00A0}<think>r</think>\u{3000}a",
        "<think>héllo 🧠 wörld</think>ünïcode ✅",
        "<thinking>x</thinking>y",
        "<think>a</thought>b</think>c",
        "<think></think>Hi",
        "Use <think> to open and </think> to close.",
    ]

    @Test func blockEvaluatesWithoutADOM() throws {
        let block = try #require(PageFallback.block)
        #expect(PageFallback.context != nil)
        #expect(!block.contains("document"))
        #expect(!block.contains("<|"), "marker formats are the server's job")
    }

    /// Every prefix, as the page sees the answer grow one character at a time: a finished stream matches `split`, an
    /// unfinished one matches the splitter mid-stream, held partial tags included.
    @Test(arguments: fixtures)
    func everyPrefixMatchesTheCoreSplitter(_ text: String) throws {
        for cut in 0...text.count {
            let prefix = String(text.prefix(cut))
            let finished = try #require(PageFallback.split(prefix, done: true))
            #expect(finished == Outcome(finished: ReasoningSplitter.split(prefix)), "done at \(cut)")
            var splitter = ReasoningSplitter()
            _ = splitter.consume(prefix)
            let streaming = try #require(PageFallback.split(prefix, done: false))
            #expect(streaming == Outcome(streaming: splitter), "streaming at \(cut)")
        }
    }

    @Test func partialOpeningTagIsNeverShownAsAnswer() throws {
        for prefix in ["<", "<th", " <THOU", "<think"] {
            #expect(try #require(PageFallback.split(prefix, done: false)).answer.isEmpty, "\(prefix)")
        }
        #expect(try #require(PageFallback.split("<th", done: true)).answer == "<th")
    }

    @Test func pageRunsTheFallbackOnlyWithoutServerReasoning() {
        let script = PageSource.script
        #expect(script.contains("if (reply.serverReasoning || reply.serverSplit) {\n      reply.answer = reply.raw;\n      return;\n    }"))
        #expect(script.contains("const split = ReasoningFallback.split(reply.raw, reply.complete);"))
        #expect(script.contains("reply.serverReasoning = true;"))
        #expect(script.contains("reply.reasoning.text.textContent = split.reasoning.trimStart();"))
        #expect(script.contains("if (data === '[DONE]') return completeReply(reply);"))
    }
}
