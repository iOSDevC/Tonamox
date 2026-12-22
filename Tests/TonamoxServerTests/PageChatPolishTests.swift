import Foundation
import Testing

@Suite("Browser chat polish")
struct PageChatPolishTests {
    @Test func streamTheServerMarkedSplitIsNotSplitAgain() {
        let script = PageSource.script
        #expect(script.contains("event.tonamox.reasoning.split === true"))
        #expect(script.contains("if (reply.serverReasoning || reply.serverSplit) {"))
    }

    @Test func whitespaceOnlyServerReasoningOpensNoDisclosure() {
        let script = PageSource.script
        let start = script.range(of: "if (typeof delta.reasoning_content === 'string' && delta.reasoning_content) {")
        let block = start.map { script[$0.upperBound...].prefix(420) } ?? ""
        let guarded = block.range(of: "if (thought) {")
        let opened = block.range(of: "ensureReasoning(target, reply);")
        #expect(guarded != nil && opened != nil)
        if let guarded, let opened { #expect(guarded.lowerBound < opened.lowerBound) }
    }

    @Test func codeCopyFeedbackAgreesWithCodigo() {
        let script = PageSource.script
        #expect(script.contains("'chat.copiedCode': {\n      es: 'Copiado',\n      en: 'Copied',"))
        #expect(script.contains("copyFeedback(button, copyText(text), 'chat.copiedCode')"))
    }

    @Test func composerShowsThreeLinesWithoutFieldSizing() {
        let css = PageSource.stylesheet
        #expect(css.contains("@supports not (field-sizing: content) {\n  .composer textarea { min-height: 5.25rem; resize: vertical; }"))
    }

    /// Text buttons (Request code, Pair, the pressed language) meet WCAG AA for body text in light and dark.
    @Test func filledTextButtonsMeetAAContrast() throws {
        let css = PageSource.stylesheet
        #expect(css.contains("button {\n  font: inherit; border: 0; background: var(--accent-fill); color: var(--accent-fill-text);"))
        #expect(css.contains(#".language button[aria-pressed="true"] { background: var(--accent-fill); color: var(--accent-fill-text); }"#))
        let dark = try #require(css.range(of: "@media (prefers-color-scheme: dark)"))
        for scheme in [String(css[..<dark.lowerBound]), String(css[dark.lowerBound...])] {
            let fill = try #require(Self.token("--accent-fill", in: scheme))
            let text = try #require(Self.token("--accent-fill-text", in: scheme))
            #expect(Self.contrast(fill, text) >= 4.5, "\(fill) / \(text)")
        }
    }

    private static func token(_ name: String, in css: String) -> String? {
        guard let range = css.range(of: "\(name): #") else { return nil }
        return String(css[range.upperBound...].prefix(6))
    }

    private static func luminance(_ hex: String) -> Double {
        let value = Int(hex, radix: 16) ?? 0
        let channels = [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF].map { channel -> Double in
            let c = Double(channel) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }

    private static func contrast(_ first: String, _ second: String) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
