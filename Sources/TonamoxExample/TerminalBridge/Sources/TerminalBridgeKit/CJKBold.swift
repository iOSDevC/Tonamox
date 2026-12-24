import Foundation

/// CommonMark does not close bold between punctuation and a letter, so `**중요:**이` and `**注意：**不` keep their
/// marks. This runs on parsed Markdown and turns the marks left next to Korean or Chinese into bold.
public enum CJKBold {
    private typealias Mark = Range<AttributedString.Index>

    public static func repaired(_ source: AttributedString) -> AttributedString {
        let pairs = pairs(in: source)
        guard !pairs.isEmpty else { return source }
        var result = AttributedString()
        var copied = source.startIndex
        for (open, close) in pairs {
            result.append(source[copied..<open.lowerBound])
            result.append(bold(source[open.upperBound..<close.lowerBound]))
            copied = close.upperBound
        }
        result.append(source[copied...])
        return result
    }

    /// What is already bold between the marks becomes plain: in `**“A”**B**C**D` the parser pairs the marks around B.
    private static func bold(_ inside: AttributedSubstring) -> AttributedString {
        inside.runs.reduce(into: AttributedString()) { result, run in
            var piece = AttributedString(inside[run.range])
            let intent = run.inlinePresentationIntent ?? []
            piece.inlinePresentationIntent = intent.symmetricDifference(.stronglyEmphasized)
            result.append(piece)
        }
    }

    private static func pairs(in text: AttributedString) -> [(open: Mark, close: Mark)] {
        var pairs: [(open: Mark, close: Mark)] = []
        var waiting: Mark?
        for mark in marks(in: text) {
            if let open = waiting, isPair(open, mark, in: text) {
                pairs.append((open, mark))
                waiting = nil
            } else {
                waiting = mark
            }
        }
        return pairs
    }

    /// Every `**` outside code; longer runs of asterisks are left alone.
    private static func marks(in text: AttributedString) -> [Mark] {
        let characters = text.characters
        var marks: [Mark] = []
        var rest = characters[...]
        while let start = rest.firstIndex(of: "*") {
            let end = rest[start...].firstIndex { $0 != "*" } ?? rest.endIndex
            if characters.distance(from: start, to: end) == 2, isPlain(text[start..<end]) { marks.append(start..<end) }
            rest = rest[end...]
        }
        return marks
    }

    private static func isPlain(_ mark: AttributedSubstring) -> Bool {
        guard mark.runs.count == 1, let run = mark.runs.first,
              run.inlinePresentationIntent?.contains(.code) != true else { return false }
        return run.presentationIntent?.components.contains {
            if case .codeBlock = $0.kind { true } else { false }
        } != true
    }

    /// Parsed blocks have no line break between them, so the marks and what touches them must share a block.
    private static func isPair(_ open: Mark, _ close: Mark, in text: AttributedString) -> Bool {
        let characters = text.characters
        let block = text.runs[open.lowerBound].presentationIntent
        let inside = text[open.upperBound..<close.lowerBound]
        guard text.runs[close.lowerBound].presentationIntent == block,
              let first = inside.characters.first, let last = inside.characters.last,
              !first.isWhitespace, !last.isWhitespace, !hasLineBreak(inside) else { return false }
        let before = open.lowerBound > text.startIndex ? characters.index(before: open.lowerBound) : nil
        guard !isPattern(before: before, inside: inside, in: text) else { return false }
        let after = close.upperBound < text.endIndex ? close.upperBound : nil
        let outside = [before, after].compactMap { $0 }
            .filter { text.runs[$0].presentationIntent == block }
            .map { characters[$0] }
        return (outside + [first, last]).contains { TextTokenEstimate.Script($0) != .other }
    }

    /// The marks of a path such as `build/**` or of an operator, as in `f(**options)`.
    private static func isPattern(
        before: AttributedString.Index?, inside: AttributedSubstring, in text: AttributedString
    ) -> Bool {
        let previous = before.flatMap { prose(at: $0, in: text) }
        if previous == "/" { return true }
        let last = prose(at: inside.characters.index(before: inside.endIndex), in: text)
        if last == "/", inside.characters.contains(where: \.isWhitespace) { return true }
        if let last, openingBrackets.contains(last) { return true }
        return previous.map(openingBrackets.contains) == true && closesABracket(inside)
    }

    private static let openingBrackets: Set<Character> = ["(", "[", "{", "（", "［", "｛"]
    private static let closingBrackets: Set<Character> = [")", "]", "}", "）", "］", "｝"]

    /// Nil inside code, where a slash or a bracket says nothing about the marks.
    private static func prose(at index: AttributedString.Index, in text: AttributedString) -> Character? {
        text.runs[index].inlinePresentationIntent?.contains(.code) == true ? nil : text.characters[index]
    }

    /// Whether it closes a bracket that it does not open.
    private static func closesABracket(_ inside: AttributedSubstring) -> Bool {
        var depth = 0
        return inside.characters.contains { character in
            if openingBrackets.contains(character) { depth += 1 }
            if closingBrackets.contains(character) { depth -= 1 }
            return depth < 0
        }
    }

    private static func hasLineBreak(_ inside: AttributedSubstring) -> Bool {
        inside.characters.contains(where: \.isNewline) || inside.runs.contains {
            !($0.inlinePresentationIntent ?? []).isDisjoint(with: [.softBreak, .lineBreak])
        }
    }
}
