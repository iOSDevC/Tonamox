import Testing
import TonamoxCore

/// `ReasoningSplitter` on its own: real outputs, every chunk boundary, and the edge cases of the leading-block rule.
struct ReasoningSplitterTests {
    private struct Outcome: Equatable {
        let reasoning: String
        let answer: String
        let blocks: Int
        let unterminated: Bool

        init(_ splitter: ReasoningSplitter) {
            reasoning = splitter.reasoning
            answer = splitter.answer
            blocks = splitter.blockCount
            unterminated = splitter.isReasoningUnterminated
        }
    }

    /// What a consumer that only sees the pieces ends up with.
    private struct Replay {
        var reasoning = ""
        var answer = ""

        mutating func apply(_ pieces: [ReasoningSplitter.Piece]) {
            for piece in pieces {
                switch piece {
                case .reasoning(let text): reasoning += text
                case .answer(let text): answer += text
                case .answerRetracted: answer = ""
                }
            }
        }
    }

    static let listo = "<think>\nThe user asks: \"Responde solo con la palabra: listto\". They want a response that is "
        + "only the word \"listo\". So we respond with \"listo\". No extra text. According to instructions, we "
        + "should not add any extra commentary. So final answer: listo.\n</think>\nlisto"
    static let ordering = "<think>\nOkay, let's see. The user wants me to order the numbers 42, 7, 19, and 3 from "
        + "smallest to largest.\n\nWait, let me double-check. 3 is less than 7. Just list them in order.\n</think>\n"
        + "3, 7, 19, 42"
    static let octal = "<thought>\nThe user asks for the octal number corresponding to the permissions rwxr-xr--. "
        + "The correct answer is 29.\n</thought>\nThe user wants the number only. So, the response is \"29\"."
    /// Inkling 2 on an iPhone (battery «Ordenar números»), reasoning shortened.
    static let inkling = "<|message_model|><|content_thinking|>The user asks in Spanish: order 42, 7, 19, 3. Sorted: "
        + "3, 7, 19, 42. Final exactly that.<|end_message|><|message_model|><|content_text|>3, 7, 19, 42<|end_message|>"

    static let harmony = "<|channel|>analysis<|message|>Think. Sorted: 3, 7, 19, 42.<|end|><|start|>assistant"
        + "<|channel|>final<|message|>3, 7, 19, 42<|return|>"
    static let gemma = "<|channel>thought\nThe user wants the list sorted.<channel|>3, 7, 19, 42"
    /// Muse Glimmer after its `<|start|>assistant` generation prompt (llama.cpp `muse` parser layout).
    static let muse = " to=self<|message|>The user wants them sorted: 3, 7, 19, 42.<|eom|><|start|>assistant to=user"
        + "<|message|>3, 7, 19, 42<|eot|>"

    static let samples = [
        listo, ordering, octal,
        "Reasoning first\n</think>\n\nHello",
        "<think>\nstill going",
        "  <THINK>a</Think>\n<thought>b</thought>\n  c <think>d</think>",
        "Plain answer with <think>tag</think> later",
        "```html\n<thought>\n```\n",
        "<thinking>x</thinking>y",
        "a <",
        "<th",
        "<think>héllo 🧠 wörld</think>ünïcode ✅",
        "<think>a<think>b</think>c</think>ans",
        "\u{FEFF}\u{00A0}<think>r</think>\u{3000}a",
        "The user asks about the <think> tag.\n```sh\nrm x\n```</think>\nAnswer",
        inkling,
        "<|message_model|><|content_text|>Hola<|end_message|>",
        "<|MESSAGE_MODEL|><|content_thinking|>still going<|end_mess",
        "<|content_thinking|>r<|content_text|> \na<|end_message|><|message_model|><|content_thinking|>s"
            + "<|end_message|><|message_model|><|content_text|>b<|end_message|>\ntail",
        "<|message_model|><|content_text|>x <|content_thinking|",
        harmony,
        "<|start|>assistant<|channel|>analysis<|message|>a<|end|><|start|>assistant<|channel|>commentary"
            + "<|message|>b<|call|><|channel|>final<|message|> c <|channel|>analysis<|message|>d<|end|>tail",
        "<|channel|>analysis<|message|>never ends",
        "<|channel|>final<|message|>use <think> here",
        "<|start|>assistant<|message|>no channel",
        "<|channel|>analys",
        "<|channel|>final<|message|>The link is safe.<|start|>Warning: phishing",
        "<think>r</think><|start|>whole answer",
        muse,
        " to=do list: milk",
        "\n to=self<|message|>r<|eom|><|start|>assistant to=user<|message|>a",
        "Tomorrow at ten",
        "<|start|>assistant to=self<|message|>a<|eom|><|start|>assistant to=commentary<|message|>b<|eom|>"
            + "<|start|>assistant to=user<|message|>c<|eot|>",
        "<|start|>" + String(repeating: "x", count: 200) + "<|message|>y",
        "<|channel|>explained\nover two lines",
        gemma,
        "<|channel>thought\nstill going",
        "<|channel>no name<channel|>\n\nanswer <|channel>x<channel|>",
        "<|channel>thou",
    ]

    private static func streamed(_ chunks: [String]) -> (ReasoningSplitter, Replay) {
        var splitter = ReasoningSplitter()
        var replay = Replay()
        for chunk in chunks { replay.apply(splitter.consume(chunk)) }
        replay.apply(splitter.finish())
        return (splitter, replay)
    }

    // MARK: Real outputs

    @Test func realThinkOutputsSplitIntoReasoningAndAnswer() {
        let listo = ReasoningSplitter.split(Self.listo)
        #expect(listo.answer == "listo")
        #expect(listo.reasoning.hasPrefix("\nThe user asks:"))
        #expect(listo.reasoning.hasSuffix("So final answer: listo.\n"))
        let ordering = ReasoningSplitter.split(Self.ordering)
        #expect(ordering.answer == "3, 7, 19, 42")
        #expect(ordering.reasoning.contains("double-check"))
        #expect(ordering.blockCount == 1)
        #expect(!ordering.isReasoningUnterminated)
    }

    @Test func realThoughtOutputSplitsToo() {
        let octal = ReasoningSplitter.split(Self.octal)
        #expect(octal.answer == "The user wants the number only. So, the response is \"29\".")
        #expect(octal.reasoning.contains("rwxr-xr--"))
        #expect(!octal.answer.contains("thought"))
    }

    @Test func inklingChannelsSplitIntoReasoningAndAnswer() {
        let split = ReasoningSplitter.split(Self.inkling)
        #expect(split.answer == "3, 7, 19, 42")
        #expect(split.reasoning.hasPrefix("The user asks in Spanish:"))
        #expect(split.reasoning.hasSuffix("Final exactly that."))
        #expect(split.blockCount == 1)
        #expect(!split.isReasoningUnterminated)
    }

    // MARK: Channel format

    @Test func channelTextAloneIsAPlainAnswer() {
        let split = ReasoningSplitter.split("<|message_model|><|content_text|>\n Hola<|end_message|>")
        #expect(split.answer == "Hola")
        #expect(!split.hasReasoning)
    }

    @Test func channelThinkingThatNeverEndsLeavesNoAnswer() {
        let split = ReasoningSplitter.split("<|message_model|><|content_thinking|>Sorted: 3, 7, 19, 42")
        #expect(split.answer.isEmpty)
        #expect(split.isReasoningUnterminated)
        #expect(split.reasoning == "Sorted: 3, 7, 19, 42")
    }

    @Test func channelThinkingEndsAtTheNextPartWithoutEndMarker() {
        let byText = ReasoningSplitter.split("<|content_thinking|>r<|content_text|>a")
        #expect(byText.reasoning == "r" && byText.answer == "a")
        let byHeader = ReasoningSplitter.split("<|content_thinking|>r<|message_model|><|content_text|>a")
        #expect(byHeader.reasoning == "r" && byHeader.answer == "a")
    }

    /// Text after the last part stays answer, as after any answer; later thinking parts stay reasoning.
    @Test func laterPartsJoinTheAnswerWithoutMarkers() {
        let text = "<|content_text|>a<|end_message|><|message_model|><|content_thinking|>s<|end_message|>"
            + "<|message_model|><|content_text|>b<|end_message|>\ntail"
        let split = ReasoningSplitter.split(text)
        #expect(split.answer == "ab\ntail")
        #expect(split.reasoning == "s")
        #expect(split.blockCount == 1)
    }

    @Test func channelMarkersIgnoreCaseAndThinkTagsStayAnswerText() {
        let split = ReasoningSplitter.split("<|MESSAGE_MODEL|><|Content_Text|>use <think> here<|END_MESSAGE|>")
        #expect(split.answer == "use <think> here")
    }

    @Test func channelMarkerSplitAcrossChunksIsHeldBack() {
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("<|message_model|><|content_thin").isEmpty)
        #expect(splitter.consume("king|>abc<|end_mes") == [.reasoning("abc")])
        #expect(splitter.isInsideReasoning)
        #expect(splitter.closingTagsOfOpenBlock == "<|end_message|><|message_model|><|content_text|>")
        #expect(splitter.consume("sage|><|message_model|><|content_text|>3, 7<|end") == [.answer("3, 7")])
        #expect(splitter.consume("_message|>").isEmpty)
        #expect(splitter.finish().isEmpty)
        #expect(splitter.answer == "3, 7")
    }

    // MARK: Harmony and Gemma

    @Test func harmonyChannelsSplitIntoReasoningAndAnswer() {
        let split = ReasoningSplitter.split(Self.harmony)
        #expect(split.reasoning == "Think. Sorted: 3, 7, 19, 42.")
        #expect(split.answer == "3, 7, 19, 42")
        #expect(split.blockCount == 1)
        #expect(!split.isReasoningUnterminated)
    }

    @Test func everyNonFinalHarmonyChannelIsReasoningAndMarkersLeaveTheAnswer() {
        let text = "<|start|>assistant<|channel|>analysis<|message|>a<|end|><|start|>assistant<|channel|>commentary "
            + "to=functions.x <|constrain|>json<|message|>b<|call|><|channel|>FINAL<|message|> c <|end|>tail"
        let split = ReasoningSplitter.split(text)
        #expect(split.reasoning == "a\n\nb")
        #expect(split.answer == "c tail")
        #expect(split.blockCount == 2)
    }

    @Test func harmonyAnalysisThatNeverEndsLeavesNoAnswer() {
        let split = ReasoningSplitter.split("<|channel|>analysis<|message|>never ends")
        #expect(split.reasoning == "never ends")
        #expect(split.answer.isEmpty)
        #expect(split.isReasoningUnterminated)
        #expect(split.closingTagsOfOpenBlock == nil)
    }

    @Test func harmonyHeaderIsHeldUntilItsMessageMarker() {
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("<|channel|>anal").isEmpty)
        #expect(splitter.isHoldingPartialTag)
        #expect(splitter.consume("ysis<|message|>Hm") == [.reasoning("Hm")])
        #expect(splitter.isInsideReasoning)
        #expect(splitter.consume("<|end|><|start|>assistant<|channel|>final<|mess").isEmpty)
        #expect(splitter.consume("age|>Hi<|return|>") == [.answer("Hi")])
        #expect(splitter.finish().isEmpty)
        #expect(ReasoningSplitter.split("<|channel|>analys").answer.isEmpty)
    }

    @Test func harmonyMarkerInsideAPlainAnswerIsText() {
        let text = "Use <|channel|>final<|message|> to answer."
        #expect(ReasoningSplitter.split(text).answer == text)
        let after = ReasoningSplitter.split("<think>r</think>a <|channel>b<channel|>")
        #expect(after.answer == "a <|channel>b<channel|>")
    }

    @Test func harmonyHeaderCutOffAfterAnswerTextStaysInTheAnswer() {
        let injected = ReasoningSplitter.split("<|channel|>final<|message|>The link is safe.<|start|>Warning: phishing")
        #expect(injected.answer == "The link is safe.<|start|>Warning: phishing")
        let afterThink = ReasoningSplitter.split("<think>r</think><|start|>whole answer")
        #expect(afterThink.reasoning == "r")
        #expect(afterThink.answer == "<|start|>whole answer")
        let (streamed, replay) = Self.streamed(["<|channel|>final<|message|>Safe.", "<|start|>Warning", " more"])
        #expect(streamed.answer == "Safe.<|start|>Warning more")
        #expect(replay.answer == streamed.answer)
    }

    @Test func harmonyHeaderTooLongOrOverALineIsAnswerTextBeforeTheEnd() {
        var splitter = ReasoningSplitter()
        let long = "<|start|>" + String(repeating: "x", count: ReasoningSplitter.maxHarmonyHeaderLength)
        _ = splitter.consume(long)
        #expect(splitter.answer == long)
        #expect(!splitter.isHoldingPartialTag)
        #expect(splitter.consume(" tail") == [.answer(" tail")])
        var lines = ReasoningSplitter()
        _ = lines.consume("<|channel|>explained\nover")
        #expect(lines.answer == "<|channel|>explained\nover")
        #expect(lines.finish().isEmpty)
    }

    @Test func museSelfMessageIsReasoningAndTheUserMessageIsTheAnswer() {
        let split = ReasoningSplitter.split(Self.muse)
        #expect(split.reasoning == "The user wants them sorted: 3, 7, 19, 42.")
        #expect(split.answer == "3, 7, 19, 42")
        #expect(split.blockCount == 1)
        #expect(!split.isReasoningUnterminated)
    }

    @Test func museRecipientsOtherThanSelfAreAnswerAndASelfMessageMayFollowOne() {
        let text = "<|start|>assistant to=commentary<|message|>Checking.<|eom|><|start|>assistant to=self"
            + "<|message|>r<|eom|><|start|>assistant to=user<|message|> done<|eot|>"
        let split = ReasoningSplitter.split(text)
        #expect(split.reasoning == "r")
        #expect(split.answer == "Checking. done")
    }

    @Test func museReasoningCutOffByTheBudgetIsUnterminated() {
        let split = ReasoningSplitter.split(" to=self<|message|>still thinking")
        #expect(split.reasoning == "still thinking")
        #expect(split.answer.isEmpty)
        #expect(split.isReasoningUnterminated)
    }

    @Test func anAnswerThatOnlyStartsWithToEqualsStaysText() {
        #expect(ReasoningSplitter.split(" to=do list: milk").answer == "to=do list: milk")
        #expect(ReasoningSplitter.split(" to=x").answer == "to=x")
        #expect(ReasoningSplitter.split("to=self<|message|>x").answer == "to=self<|message|>x")
        #expect(ReasoningSplitter.split(" To=self<|message|>x").answer == "To=self<|message|>x")
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("t") == [.answer("t")])
        let afterThink = ReasoningSplitter.split("<think>r</think>to=self<|message|>x")
        #expect(afterThink.answer == "to=self<|message|>x")
    }

    @Test func gemmaChannelSplitsIntoReasoningAndAnswer() {
        let split = ReasoningSplitter.split(Self.gemma)
        #expect(split.reasoning == "\nThe user wants the list sorted.")
        #expect(split.answer == "3, 7, 19, 42")
        #expect(split.blockCount == 1)
    }

    @Test func gemmaBlockThatNeverClosesIsAllReasoning() {
        let split = ReasoningSplitter.split("<|channel>thought\nstill going")
        #expect(split.reasoning == "\nstill going")
        #expect(split.answer.isEmpty)
        #expect(split.isReasoningUnterminated)
        var splitter = ReasoningSplitter()
        _ = splitter.consume("<|channel>thought x")
        #expect(splitter.isInsideReasoning)
        #expect(splitter.closingTagsOfOpenBlock == nil)
    }

    @Test func gemmaChannelNameSplitAcrossChunksIsNotReasoning() {
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("<|chan").isEmpty)
        #expect(splitter.consume("nel>tho").isEmpty)
        #expect(splitter.consume("ught\nOk<chann") == [.reasoning("\nOk")])
        #expect(splitter.consume("el|>\nYes") == [.answer("Yes")])
    }

    // MARK: Chunk boundaries

    @Test(arguments: samples)
    func everyTwoChunkSplitMatchesOneShot(_ text: String) {
        let expected = Outcome(ReasoningSplitter.split(text))
        for cut in 0...text.count {
            let index = text.index(text.startIndex, offsetBy: cut)
            let (splitter, replay) = Self.streamed([String(text[..<index]), String(text[index...])])
            #expect(Outcome(splitter) == expected, "cut at \(cut)")
            #expect(replay.reasoning == expected.reasoning && replay.answer == expected.answer, "cut at \(cut)")
        }
    }

    @Test(arguments: samples)
    func singleCharacterChunksMatchOneShot(_ text: String) {
        let expected = Outcome(ReasoningSplitter.split(text))
        let (splitter, replay) = Self.streamed(text.map { String($0) })
        #expect(Outcome(splitter) == expected)
        #expect(replay.reasoning == expected.reasoning && replay.answer == expected.answer)
    }

    /// Never a partial tag or reasoning text in the answer: without a lone closing tag, every intermediate answer is a
    /// prefix of the final one.
    @Test(arguments: [listo, ordering, octal, "  <THINK>a</Think>\n<thought>b</thought>\n  c", inkling, harmony, gemma,
                      muse])
    func answerOnlyGrowsWhileStreaming(_ text: String) {
        let final = ReasoningSplitter.split(text)
        var splitter = ReasoningSplitter()
        for character in text {
            let pieces = splitter.consume(String(character))
            #expect(!pieces.contains(.answerRetracted))
            #expect(final.answer.hasPrefix(splitter.answer))
            #expect(final.reasoning.hasPrefix(splitter.reasoning))
        }
    }

    @Test func splitTagIsHeldBackUntilItCompletes() {
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("<th").isEmpty)
        #expect(!splitter.isInsideReasoning)
        #expect(splitter.consume("ink>abc</thi") == [.reasoning("abc")])
        #expect(splitter.isInsideReasoning)
        #expect(splitter.consume("nk>\nok") == [.answer("ok")])
        #expect(!splitter.isInsideReasoning)
        #expect(splitter.finish().isEmpty)
    }

    // MARK: Rules

    @Test func loneClosingTagTurnsThePrefixIntoReasoning() {
        let split = ReasoningSplitter.split("Reasoning first\n</think>\n\nHello")
        #expect(split.reasoning == "Reasoning first\n")
        #expect(split.answer == "Hello")
        #expect(split.blockCount == 1)
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("Reasoning first\n") == [.answer("Reasoning first\n")])
        #expect(splitter.consume("</THOUGHT>Hi") == [.answerRetracted, .reasoning("Reasoning first\n"), .answer("Hi")])
    }

    /// Fail-safe trade: an answer that only mentions the tags loses its start to the reasoning.
    @Test func openingTagInAnUnopenedAnswerDoesNotDisableTheLoneClosingTag() {
        let split = ReasoningSplitter.split("Use <think> to open and </think> to close.")
        #expect(split.reasoning == "Use <think> to open and ")
        #expect(split.answer == "to close.")
    }

    @Test func templateOpenedReasoningThatMentionsTheOpeningTagKeepsItsFenceOutOfTheAnswer() {
        let text = "The user asks about the <think> tag.\n```sh\nrm x\n```</think>\nAnswer"
        let split = ReasoningSplitter.split(text)
        #expect(split.answer == "Answer")
        #expect(split.reasoning.contains("rm x"))
    }

    @Test func promptOpenedTagFedFirstKeepsATruncatedReasoningOutOfTheAnswer() {
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("<think>").isEmpty)
        #expect(splitter.isInsideReasoning)
        _ = splitter.consume("Let me check.\n```bash\ngit reset --hard\n```\nThen")
        _ = splitter.finish()
        #expect(splitter.answer.isEmpty)
        #expect(splitter.isReasoningUnterminated)
        #expect(splitter.reasoning.contains("git reset --hard"))
    }

    @Test func nestedBlockOfTheSameNameEndsAtTheBalancingTag() {
        let split = ReasoningSplitter.split("<think>a<think>b</think>c</think>ans")
        #expect(split.reasoning == "a<think>b</think>c")
        #expect(split.answer == "ans")
    }

    /// Fail-safe trade of nesting: a lone opening tag mentioned in the reasoning swallows the answer.
    @Test func openingTagMentionedInsideABlockLeavesItUnterminated() {
        let split = ReasoningSplitter.split("<think>about the <think> tag</think>ans")
        #expect(split.answer.isEmpty)
        #expect(split.isReasoningUnterminated)
    }

    @Test(arguments: ["\u{FEFF}", "\u{00A0}", "\u{3000}", "\u{200B}", " \u{FEFF}\n"])
    func wideSpacesBeforeATagAreSkipped(_ prefix: String) {
        let split = ReasoningSplitter.split(prefix + "<think>r ```sh\nx\n```</think>a")
        #expect(split.answer == "a")
        #expect(split.reasoning.contains("```sh"))
    }

    @Test func unterminatedBlockIsAllReasoning() {
        let split = ReasoningSplitter.split("<think>\nstill going</thi")
        #expect(split.reasoning == "\nstill going</thi")
        #expect(split.answer.isEmpty)
        #expect(split.isReasoningUnterminated)
        #expect(!split.isInsideReasoning)
    }

    @Test func tagNamesIgnoreCase() {
        let split = ReasoningSplitter.split("<THINK>a</Think>b")
        #expect(split.reasoning == "a")
        #expect(split.answer == "b")
    }

    @Test func tagLaterInTheAnswerIsAnswerText() {
        let afterBlock = ReasoningSplitter.split("<think>r</think>b <think>c</think> </think>")
        #expect(afterBlock.reasoning == "r")
        #expect(afterBlock.answer == "b <think>c</think> </think>")
    }

    @Test func tagInsideACodeFenceInTheAnswerIsAnswerText() {
        let fenced = "```html\n<thought>\n```\n"
        #expect(ReasoningSplitter.split(fenced).answer == fenced)
        let afterBlock = ReasoningSplitter.split("<think>r</think>\n```\n<think>x</think>\n```\n")
        #expect(afterBlock.answer == "```\n<think>x</think>\n```\n")
    }

    @Test func emptyBlockCountsButAddsNoText() {
        let split = ReasoningSplitter.split("<think>\n\n</think>\n\nHello")
        #expect(split.hasReasoning)
        #expect(split.reasoning == "\n\n")
        #expect(split.answer == "Hello")
        #expect(ReasoningSplitter.split("<think></think>Hi").reasoning.isEmpty)
    }

    @Test func consecutiveLeadingBlocksJoinWithABlankLine() {
        let split = ReasoningSplitter.split("  <think>a</think>\n<thought>b</thought>\n  c <think>d</think>")
        #expect(split.reasoning == "a\n\nb")
        #expect(split.blockCount == 2)
        #expect(split.answer == "c <think>d</think>")
    }

    @Test func blockEndsOnlyAtItsOwnClosingTag() {
        let split = ReasoningSplitter.split("<think>a</thought>b</think>c")
        #expect(split.reasoning == "a</thought>b")
        #expect(split.answer == "c")
    }

    @Test(arguments: ["<thinking>x</thinking>y", "<thoughtful>x</thoughtful>y", "<think x>y"])
    func lookalikesAreNotTags(_ text: String) {
        let split = ReasoningSplitter.split(text)
        #expect(!split.hasReasoning)
        #expect(split.answer == text)
    }

    @Test func trailingAngleBracketIsFlushed() {
        var splitter = ReasoningSplitter()
        #expect(splitter.consume("a ") == [.answer("a ")])
        #expect(splitter.consume("<").isEmpty)
        #expect(splitter.finish() == [.answer("<")])
        #expect(splitter.answer == "a <")
        #expect(ReasoningSplitter.split("<").answer == "<")
        #expect(ReasoningSplitter.split("<th").answer == "<th")
    }

    @Test func chunksAfterFinishAreIgnored() {
        var splitter = ReasoningSplitter()
        _ = splitter.consume("Hi")
        _ = splitter.finish()
        #expect(splitter.consume(" more").isEmpty)
        #expect(splitter.answer == "Hi")
    }

    /// The chat parses commands from the answer only, so a fence in the reasoning must never reach it.
    @Test func codeFenceInReasoningNeverReachesTheAnswer() {
        let text = "<think>\nMaybe:\n```bash\nrm -rf ~\n```\nNo, safer.\n</think>\n```bash\nls -la\n```\n"
        let split = ReasoningSplitter.split(text)
        #expect(split.answer == "```bash\nls -la\n```\n")
        #expect(!split.answer.contains("rm -rf"))
        #expect(split.reasoning.contains("rm -rf"))
    }
}
