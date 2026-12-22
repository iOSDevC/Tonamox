import Foundation
import Testing

@Suite("Browser page reasoning")
struct PageReasoningTests {
    private static func lines(containing needle: String, in text: String) -> [String] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(needle) }
    }

    @Test func transcriptSentBackHoldsTheAnswerOnly() {
        let script = PageSource.script
        #expect(Set(Self.lines(containing: "state.history.push(", in: script)) == [
            "state.history.push({ role: 'user', content: text });",
            "state.history.push({ role: 'assistant', content: reply.answer });",
        ])
        // Content accumulates raw; the answer is only ever the split of it.
        #expect(Self.lines(containing: "reply.raw +=", in: script) == ["reply.raw += delta.content;"])
        #expect(!script.contains("reply.answer +="))
        #expect(Set(Self.lines(containing: "reply.answer = ", in: script)) == [
            "reply.answer = reply.raw;", "reply.answer = split.answer;",
        ])
        #expect(Self.lines(containing: "messages: state.history", in: script) == ["messages: state.history,"])
        #expect(Self.lines(containing: "reasoning_effort: ", in: script).filter { !$0.hasPrefix("invalid_") }
            == ["reasoning_effort: state.reason,"])
        #expect(!script.contains("content: target.textContent"))
    }

    @Test func reasoningIsACollapsedNativeDisclosureFilledAsText() {
        let script = PageSource.script
        #expect(script.contains("details: element('details', 'reasoning'),"))
        #expect(script.contains("const summary = element('summary');"))
        #expect(script.contains("reply.reasoning.text.textContent = thought;"))
        #expect(!script.contains(".open ="))
        #expect(!script.contains("'open'"))
        #expect(Self.lines(containing: "reasoningBlock(target)", in: script).count == 2)
        #expect(script.contains("if (!reply.reasoning) reply.reasoning = reasoningBlock(target);"))
    }

    @Test func stopOrFailureMidReasoningShowsItInterrupted() {
        let script = PageSource.script
        #expect(script.contains("if (reply.reasoning && reply.reasoning.ended === null) reply.reasoning.interrupted = true;"))
        #expect(script.contains("text = t('chat.reasoning.interrupted');"))
    }

    @Test func durationIsMeasuredInThePageAndRedrawnOnALanguageSwitch() {
        let script = PageSource.script
        // The reasoning block's start and end, and the reply's send, first text and end (stats line, fallback).
        #expect(Self.lines(containing: "performance.now()", in: script).count == 5)
        #expect(script.contains("reply.reasoning.started = reply.firstText;"))
        #expect(script.contains("if (reply.reasoning) endReasoning(reply.reasoning);"))
        #expect(script.contains("plural('chat.reasoning.done', seconds, { seconds: number(seconds) })"))
        #expect(script.contains("state.reasoningBlocks.forEach(drawReasoning);"))
        #expect(Self.lines(containing: "state.reasoningBlocks = [];", in: script).count == 2)
    }

    @Test func expandedReasoningIsDimmerWithARuleOnTheLeft() throws {
        let css = try PageSource.text("app.css")
        #expect(css.contains(".message-item .reasoning { margin: 0; font-size: 0.9375rem; color: var(--muted); }"))
        #expect(css.contains("border-left: 3px solid var(--tertiary)"))
        #expect(css.contains(".message-item .reasoning summary:focus-visible"))
    }

    /// The app's header: no native marker, a CSS chevron that turns when open, a spinner only while live.
    @Test func summaryLooksLikeTheAppHeader() throws {
        let css = try PageSource.text("app.css")
        #expect(css.contains(".message-item .reasoning summary::-webkit-details-marker { display: none; }"))
        #expect(css.contains(".message-item .reasoning[open] summary::after { transform: rotate(45deg); }"))
        #expect(css.contains(".message-item .reasoning.live .spinner { display: inline-block; }"))
        let script = PageSource.script
        #expect(script.contains("block.details.classList.toggle('live', block.ended === null && !block.interrupted);"))
    }

    @Test func motionStopsWhenTheReaderAsksForLess() throws {
        let css = try PageSource.text("app.css")
        let reduced = try #require(css.range(of: "@media (prefers-reduced-motion: reduce) {"))
        let rules = css[reduced.upperBound...].prefix { $0 != "@" }
        #expect(rules.contains(".spinner { animation: none; }"))
        #expect(rules.contains("transition: none;"))
        #expect(css.components(separatedBy: "animation:").count == 3, "one spinner animation and its reduced form")
    }
}
