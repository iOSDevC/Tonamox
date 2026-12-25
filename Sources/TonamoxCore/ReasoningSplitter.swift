import Foundation

/// Separates the reasoning a model writes before its answer from the answer itself, chunk by chunk or in one shot.
///
/// Rules:
/// - A reasoning block is `<think>…</think>` or `<thought>…</thought>`. Tag names are ASCII case-insensitive and a
///   block ends only at the closing tag of its own name; `<thinking>` or `<thoughtful>` are not tags.
/// - Only leading blocks count: optional whitespace, then one or more consecutive blocks with optional whitespace
///   between them. Their texts join with a blank line. The first other character starts the answer, and from there
///   no tag is special, so a tag later in the answer or inside a code fence stays answer text.
/// - Inside a block, an opening tag of the same name nests: the block ends at the closing tag that balances it.
/// - In output that does not start with a block, the first closing tag (either name) ends a block the chat template
///   opened in the prompt, even after an opening tag: everything before it becomes reasoning. While streaming that
///   text was already yielded as answer, so the splitter yields ``Piece/answerRetracted`` and then the same text as
///   ``Piece/reasoning(_:)``. Such a tag is taken as the end of reasoning wherever it appears, fenced or not, so an
///   answer that only mentions a closing tag loses the text before it to the reasoning.
/// - A block that never closes makes everything after its opening tag reasoning: ``finish()`` sets
///   ``isReasoningUnterminated`` and the answer stays empty.
/// - Whitespace before and between blocks and before the answer is dropped: ASCII whitespace, U+00A0, U+200B,
///   U+3000 and a byte order mark. Block text and the answer's end are kept as written.
/// - Channel format (Inkling): a turn is a run of `<|message_model|><|content_thinking|>…<|end_message|>` and
///   `<|message_model|><|content_text|>…<|end_message|>` parts. Leading `<|message_model|>` and `<|end_message|>`
///   markers are skipped like whitespace. `<|content_thinking|>` opens a block that `<|end_message|>`,
///   `<|content_text|>` or `<|message_model|>` ends; `<|content_text|>` starts the answer. Once a reply uses these
///   markers, the answer drops every `<|message_model|>`, `<|content_text|>` and `<|end_message|>`, keeps the text
///   after a final `<|end_message|>` (as any text after an answer is kept), and a later `<|content_thinking|>` part
///   is reasoning, not answer. A part that never ends is unterminated reasoning; after an answer part, that answer
///   is kept. Markers the model copies as text (from a quoted page, say) count the same.
/// - Harmony (gpt-oss): a turn is a run of `<|channel|>NAME<|message|>…<|end|>` messages, each optionally preceded
///   by `<|start|>ROLE`. Channel `final` is answer; any other channel (`analysis`, `commentary`) is reasoning, which
///   `<|end|>`, `<|return|>`, `<|call|>` or the next `<|start|>`/`<|channel|>` ends. A `<|start|>` header with no
///   channel is answer. Once a reply uses these markers, the answer drops every Harmony marker and header.
/// - Muse (Glimmer, Spark): Harmony's markers with a recipient instead of a channel,
///   `<|start|>assistant to=NAME<|message|>…<|eom|>`, the turn ending in `<|eot|>`. A `<|start|>` header that ends
///   at `<|message|>` and names `to=self` is reasoning; any other recipient is answer. The template's generation
///   prompt is `<|start|>assistant`, so output that opens with whitespace and then a lowercase `to=` (the parser's
///   ` to=self`) is read as that header.
/// - Gemma: a leading `<|channel>` opens a block that `<channel|>` closes; a channel name `thought` right after the
///   opening is not reasoning text. Text after the block is a plain answer.
///
/// When the prompt itself ends with the opening tag, feed that tag first (``Tonamox/promptOpenedReasoningTag``), so
/// the output starts inside the block.
///
/// Streaming holds back at most the bytes that could still begin a tag or marker (nineteen), so one split across
/// chunks never shows up as answer or reasoning text; ``finish()`` releases them. A Harmony header is the exception:
/// it is held whole until its `<|message|>` says which channel follows. A header longer than
/// ``maxHarmonyHeaderLength`` bytes or holding a line break is not a header: it is answer text, opener included. One
/// the stream ends in is dropped, unless answer text or a non-Harmony block came before it; then it is answer text.
public struct ReasoningSplitter: Sendable {
    /// What one ``consume(_:)`` or ``finish()`` call adds.
    public enum Piece: Sendable, Equatable {
        /// More reasoning text.
        case reasoning(String)
        /// More answer text.
        case answer(String)
        /// Everything yielded as answer so far was reasoning (a lone closing tag arrived). Drop it; it follows as
        /// ``reasoning(_:)``.
        case answerRetracted
    }

    private enum Phase: Sendable {
        /// Before the first block, between blocks, or before the answer: whitespace is skipped.
        case leading
        /// `depth` counts nested opening tags of the block's own name.
        case reasoning(open: [UInt8], close: [UInt8], depth: Int)
        /// A `<|content_thinking|>` part.
        case channelReasoning
        /// An answer in the channel format: its markers are dropped.
        case channelAnswer
        /// A Harmony header up to `<|message|>`; `role` is a `<|start|>` header, where `<|channel|>` may still follow.
        case harmonyHeader(role: Bool)
        /// A Harmony message on a channel other than `final`.
        case harmonyReasoning
        /// A Harmony answer: its markers and headers are dropped.
        case harmonyAnswer
        /// Right after Gemma's `<|channel>`, where the channel name may still follow.
        case gemmaName
        /// Inside a Gemma `<|channel>` block.
        case gemmaReasoning
        /// An answer that did not start with a block: a lone closing tag may still turn it into reasoning.
        case openAnswer
        /// Plain text to the end.
        case answer
    }

    /// Reasoning so far: block texts joined by a blank line.
    public private(set) var reasoning = ""
    /// Answer so far.
    public private(set) var answer = ""
    /// Leading blocks seen, a template-opened one included. An empty block counts.
    public private(set) var blockCount = 0
    /// The stream ended inside a block.
    public private(set) var isReasoningUnterminated = false
    /// ``finish()`` ran; later chunks are ignored.
    public private(set) var isFinished = false

    private var state = Phase.leading
    private var held: [UInt8] = []
    private var usesChannels = false
    private var usesHarmony = false
    private var sawHarmonyMessage = false
    /// The open Harmony header's bytes consumed so far, openers included: released as answer if it is not a header.
    private var openHeader: [UInt8] = []

    /// Only whitespace has been read, so a `to=` continues the `<|start|>assistant` a Muse prompt ends with. The
    /// whitespace is required so that an answer starting with "t" is not held back.
    private var acceptsRecipientLead: Bool {
        sawLeadingWhitespace && !usesHarmony && !usesChannels && blockCount == 0 && answer.isEmpty
    }
    private var sawLeadingWhitespace = false

    /// The tags of a `<think>`, `<thought>` or Gemma block.
    static let blockTags = Set((ReasoningTag.openings.flatMap { [$0.open, $0.close] }
        + [ReasoningTag.Gemma.open, ReasoningTag.Gemma.close]).map { String(decoding: $0, as: UTF8.self) })

    /// Longest Harmony header, openers included, before it counts as answer text.
    package static let maxHarmonyHeaderLength = 128

    public init() {}

    /// At least one leading block was seen.
    public var hasReasoning: Bool { blockCount > 0 }

    /// A block or a marker format was seen, so no later closing tag can retract the answer.
    package var isAnswerSettled: Bool { hasReasoning || usesChannels || usesHarmony }

    /// The text being received is reasoning: a block is open and not yet closed.
    public var isInsideReasoning: Bool {
        switch state {
        case .reasoning, .channelReasoning, .harmonyReasoning, .gemmaName, .gemmaReasoning: true
        case .leading, .channelAnswer, .harmonyHeader, .harmonyAnswer, .openAnswer, .answer: false
        }
    }

    /// The closing tags that would end the open block, one per nesting level; `nil` outside a block. In the channel
    /// format, the markers that end the thinking part and open the answer. `nil` in Harmony and Gemma blocks: their
    /// markers are special tokens that decoding them as text may not reproduce, so a budget cannot force them.
    package var closingTagsOfOpenBlock: String? {
        switch state {
        case .reasoning(_, let close, let depth):
            String(repeating: String(decoding: close, as: UTF8.self), count: depth + 1)
        case .channelReasoning:
            String(decoding: ReasoningTag.Channel.forcedClose, as: UTF8.self)
        case .leading, .channelAnswer, .harmonyHeader, .harmonyReasoning, .harmonyAnswer, .gemmaName, .gemmaReasoning,
             .openAnswer, .answer:
            nil
        }
    }

    /// The end of the last chunk may be the start of a tag, kept until the next chunk says.
    package var isHoldingPartialTag: Bool { !held.isEmpty }

    /// Length of the whitespace the splitter drops at the start of `bytes`.
    package static func leadingWhitespaceLength(_ bytes: [UInt8]) -> Int {
        ReasoningTag.skippableLength(bytes, from: 0)
    }

    /// Splits a complete output: the same result as one ``consume(_:)`` of `text` and ``finish()``.
    public static func split(_ text: String) -> ReasoningSplitter {
        var splitter = ReasoningSplitter()
        _ = splitter.consume(text)
        _ = splitter.finish()
        return splitter
    }

    /// `text` without its leading reasoning, as a conversation sends an earlier answer back to a model: templates
    /// expect past turns without it. Unchanged when it has none; empty when a block never closes.
    package static func withoutReasoning(_ text: String) -> String {
        let split = split(text)
        return split.hasReasoning ? split.answer : text
    }

    /// Adds one chunk and returns what it made definite, in order.
    public mutating func consume(_ chunk: String) -> [Piece] {
        guard !isFinished, !chunk.isEmpty else { return [] }
        var bytes = held
        bytes.append(contentsOf: chunk.utf8)
        held = []
        var pieces: [Piece] = []
        var cursor: Int? = 0
        while let start = cursor, start < bytes.count {
            cursor = step(bytes, from: start, into: &pieces)
        }
        return pieces
    }

    /// Ends the stream: releases held bytes (a lone `<` included) and records an unterminated block.
    public mutating func finish() -> [Piece] {
        guard !isFinished else { return [] }
        isFinished = true
        var pieces: [Piece] = []
        let rest = held[...]
        held = []
        if isInsideReasoning {
            isReasoningUnterminated = true
            appendReasoning(rest, into: &pieces)
        } else if case .harmonyHeader = state {
            // A header cut off at the start names a channel; one after answer text or a <think> block is text, and
            // so is an answer that merely starts with `to=`.
            if !answer.isEmpty || hasReasoning && !sawHarmonyMessage || openHeader == ReasoningTag.Harmony.recipient {
                appendAnswer((openHeader + rest)[...], into: &pieces)
            }
            openHeader = []
        } else {
            appendAnswer(rest, into: &pieces)
        }
        state = .answer
        return pieces
    }

    // MARK: Steps

    /// Handles bytes from `start`; returns where to continue, or nil when the rest was yielded or held.
    private mutating func step(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        switch state {
        case .leading:
            return stepLeading(bytes, from: start, into: &pieces)
        case .reasoning(let open, let close, let depth):
            return stepReasoning(bytes, from: start, tag: ReasoningTag.Pair(open: open, close: close), depth: depth,
                                 into: &pieces)
        case .channelReasoning:
            return stepChannelReasoning(bytes, from: start, into: &pieces)
        case .channelAnswer:
            return stepChannelAnswer(bytes, from: start, into: &pieces)
        case .harmonyHeader(let role):
            return stepHarmonyHeader(bytes, from: start, role: role, into: &pieces)
        case .harmonyReasoning:
            return stepHarmonyReasoning(bytes, from: start, into: &pieces)
        case .harmonyAnswer:
            return stepHarmonyAnswer(bytes, from: start, into: &pieces)
        case .gemmaName:
            return stepGemmaName(bytes, from: start)
        case .gemmaReasoning:
            return stepGemmaReasoning(bytes, from: start, into: &pieces)
        case .openAnswer:
            return stepOpenAnswer(bytes, from: start, into: &pieces)
        case .answer:
            appendAnswer(bytes[start...], into: &pieces)
            return nil
        }
    }

    private mutating func stepLeading(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        let index = start + ReasoningTag.skippableLength(bytes, from: start)
        if index > start { sawLeadingWhitespace = true }
        guard index < bytes.count else { return nil }
        if let tag = ReasoningTag.openings.first(where: { ReasoningTag.matches($0.open, in: bytes, at: index) }) {
            openBlock(into: &pieces)
            state = .reasoning(open: tag.open, close: tag.close, depth: 0)
            return index + tag.open.count
        }
        if let marker = ReasoningTag.Channel.all.first(where: { ReasoningTag.matches($0, in: bytes, at: index) }) {
            usesChannels = true
            if marker == ReasoningTag.Channel.thinking {
                openBlock(into: &pieces)
                state = .channelReasoning
            } else if marker == ReasoningTag.Channel.text {
                state = .channelAnswer
            }
            return index + marker.count
        }
        if acceptsRecipientLead, bytes[index...].starts(with: ReasoningTag.Harmony.recipient) {
            usesHarmony = true
            openHeader = ReasoningTag.Harmony.recipient
            state = .harmonyHeader(role: true)
            return index + ReasoningTag.Harmony.recipient.count
        }
        if let marker = ReasoningTag.Harmony.openers.first(where: { ReasoningTag.matches($0, in: bytes, at: index) }) {
            usesHarmony = true
            openHeader = marker
            state = .harmonyHeader(role: marker == ReasoningTag.Harmony.start)
            return index + marker.count
        }
        if usesHarmony,
           let marker = ReasoningTag.Harmony.messageEnds.first(where: { ReasoningTag.matches($0, in: bytes, at: index) }) {
            return index + marker.count
        }
        if ReasoningTag.matches(ReasoningTag.Gemma.open, in: bytes, at: index) {
            openBlock(into: &pieces)
            state = .gemmaName
            return index + ReasoningTag.Gemma.open.count
        }
        if ReasoningTag.leadingTokens.contains(where: { ReasoningTag.isProperPrefix(bytes[index...], of: $0) })
            || acceptsRecipientLead && ReasoningTag.Harmony.recipient.starts(with: bytes[index...]) {
            held = Array(bytes[index...])
            return nil
        }
        state = usesChannels ? .channelAnswer : usesHarmony ? .harmonyAnswer : hasReasoning ? .answer : .openAnswer
        return index
    }

    private mutating func openBlock(into pieces: inout [Piece]) {
        if !reasoning.isEmpty { appendReasoning("\n\n", into: &pieces) }
        blockCount += 1
    }

    /// `<|end_message|>` is consumed; a marker that starts the next part is left for ``stepLeading``.
    private mutating func stepChannelReasoning(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        let ends = ReasoningTag.Channel.reasoningEnds
        if let found = ReasoningTag.firstMatch(of: ends, in: bytes, from: start) {
            appendReasoning(bytes[start..<found.position], into: &pieces)
            state = .leading
            return found.token == ReasoningTag.Channel.end ? found.position + found.token.count : found.position
        }
        let keep = ReasoningTag.heldSuffixLength(bytes, from: start, tokens: ends)
        appendReasoning(bytes[start..<(bytes.count - keep)], into: &pieces)
        held = Array(bytes[(bytes.count - keep)...])
        return nil
    }

    private mutating func stepChannelAnswer(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        let from = answer.isEmpty ? start + ReasoningTag.skippableLength(bytes, from: start) : start
        guard from < bytes.count else { return nil }
        let markers = ReasoningTag.Channel.all
        guard let found = ReasoningTag.firstMatch(of: markers, in: bytes, from: from) else {
            let keep = ReasoningTag.heldSuffixLength(bytes, from: from, tokens: markers)
            appendAnswer(bytes[from..<(bytes.count - keep)], into: &pieces)
            held = Array(bytes[(bytes.count - keep)...])
            return nil
        }
        appendAnswer(bytes[from..<found.position], into: &pieces)
        if found.token == ReasoningTag.Channel.thinking {
            openBlock(into: &pieces)
            state = .channelReasoning
        }
        return found.position + found.token.count
    }

    private mutating func stepHarmonyHeader(_ bytes: [UInt8], from start: Int, role: Bool,
                                            into pieces: inout [Piece]) -> Int? {
        let harmony = ReasoningTag.Harmony.self
        let ends = role ? [harmony.channel, harmony.message] : [harmony.message]
        let found = ReasoningTag.firstMatch(of: ends, in: bytes, from: start)
        let nameEnd = found?.position ?? bytes.count - ReasoningTag.heldSuffixLength(bytes, from: start, tokens: ends)
        let name = bytes[start..<nameEnd]
        if openHeader.count + name.count > Self.maxHarmonyHeaderLength || name.contains(ReasoningTag.lineFeed) {
            appendAnswer(openHeader[...], into: &pieces)
            openHeader = []
            state = .harmonyAnswer
            return start
        }
        guard let found else {
            held = Array(bytes[start...])
            return nil
        }
        if found.token == harmony.channel {
            openHeader += bytes[start..<(found.position + found.token.count)]
            state = .harmonyHeader(role: false)
            return found.position + found.token.count
        }
        let recipient = harmony.recipient(in: openHeader + name)
        openHeader = []
        sawHarmonyMessage = true
        if role, recipient.map(harmony.isSelf) == true {
            openBlock(into: &pieces)
            state = .harmonyReasoning
        } else if role || harmony.isFinal(name) {
            state = .harmonyAnswer
        } else {
            openBlock(into: &pieces)
            state = .harmonyReasoning
        }
        return found.position + found.token.count
    }

    /// A message end is consumed; a header that starts the next message is left for ``stepLeading``.
    private mutating func stepHarmonyReasoning(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        let ends = ReasoningTag.Harmony.messageEnds + ReasoningTag.Harmony.openers
        if let found = ReasoningTag.firstMatch(of: ends, in: bytes, from: start) {
            appendReasoning(bytes[start..<found.position], into: &pieces)
            state = .leading
            let consumed = ReasoningTag.Harmony.messageEnds.contains(found.token)
            return consumed ? found.position + found.token.count : found.position
        }
        let keep = ReasoningTag.heldSuffixLength(bytes, from: start, tokens: ends)
        appendReasoning(bytes[start..<(bytes.count - keep)], into: &pieces)
        held = Array(bytes[(bytes.count - keep)...])
        return nil
    }

    private mutating func stepHarmonyAnswer(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        let from = answer.isEmpty ? start + ReasoningTag.skippableLength(bytes, from: start) : start
        guard from < bytes.count else { return nil }
        let markers = ReasoningTag.Harmony.all
        guard let found = ReasoningTag.firstMatch(of: markers, in: bytes, from: from) else {
            let keep = ReasoningTag.heldSuffixLength(bytes, from: from, tokens: markers)
            appendAnswer(bytes[from..<(bytes.count - keep)], into: &pieces)
            held = Array(bytes[(bytes.count - keep)...])
            return nil
        }
        appendAnswer(bytes[from..<found.position], into: &pieces)
        if ReasoningTag.Harmony.openers.contains(found.token) {
            openHeader = found.token
            state = .harmonyHeader(role: found.token == ReasoningTag.Harmony.start)
        }
        return found.position + found.token.count
    }

    private mutating func stepGemmaName(_ bytes: [UInt8], from start: Int) -> Int? {
        let name = ReasoningTag.Gemma.name
        if ReasoningTag.matches(name, in: bytes, at: start) {
            state = .gemmaReasoning
            return start + name.count
        }
        if ReasoningTag.isProperPrefix(bytes[start...], of: name) {
            held = Array(bytes[start...])
            return nil
        }
        state = .gemmaReasoning
        return start
    }

    private mutating func stepGemmaReasoning(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        let close = [ReasoningTag.Gemma.close]
        if let found = ReasoningTag.firstMatch(of: close, in: bytes, from: start) {
            appendReasoning(bytes[start..<found.position], into: &pieces)
            state = .leading
            return found.position + found.token.count
        }
        let keep = ReasoningTag.heldSuffixLength(bytes, from: start, tokens: close)
        appendReasoning(bytes[start..<(bytes.count - keep)], into: &pieces)
        held = Array(bytes[(bytes.count - keep)...])
        return nil
    }

    private mutating func stepReasoning(_ bytes: [UInt8], from start: Int, tag: ReasoningTag.Pair, depth: Int,
                                        into pieces: inout [Piece]) -> Int? {
        let tokens = [tag.open, tag.close]
        if let found = ReasoningTag.firstMatch(of: tokens, in: bytes, from: start) {
            let end = found.position + found.token.count
            if found.token == tag.open {
                appendReasoning(bytes[start..<end], into: &pieces)
                state = .reasoning(open: tag.open, close: tag.close, depth: depth + 1)
            } else if depth > 0 {
                appendReasoning(bytes[start..<end], into: &pieces)
                state = .reasoning(open: tag.open, close: tag.close, depth: depth - 1)
            } else {
                appendReasoning(bytes[start..<found.position], into: &pieces)
                state = .leading
            }
            return end
        }
        let keep = ReasoningTag.heldSuffixLength(bytes, from: start, tokens: tokens)
        appendReasoning(bytes[start..<(bytes.count - keep)], into: &pieces)
        held = Array(bytes[(bytes.count - keep)...])
        return nil
    }

    /// Opening tags do not end this phase: template-opened reasoning that mentions `<think>` still closes at its tag.
    private mutating func stepOpenAnswer(_ bytes: [UInt8], from start: Int, into pieces: inout [Piece]) -> Int? {
        guard let found = ReasoningTag.firstMatch(of: ReasoningTag.closings, in: bytes, from: start) else {
            let keep = ReasoningTag.heldSuffixLength(bytes, from: start, tokens: ReasoningTag.closings)
            appendAnswer(bytes[start..<(bytes.count - keep)], into: &pieces)
            held = Array(bytes[(bytes.count - keep)...])
            return nil
        }
        let retracted = answer + String(decoding: bytes[start..<found.position], as: UTF8.self)
        answer = ""
        pieces.append(.answerRetracted)
        appendReasoning(retracted, into: &pieces)
        blockCount = 1
        state = .leading
        return found.position + found.token.count
    }

    // MARK: Output

    private mutating func appendReasoning(_ bytes: ArraySlice<UInt8>, into pieces: inout [Piece]) {
        appendReasoning(String(decoding: bytes, as: UTF8.self), into: &pieces)
    }

    private mutating func appendReasoning(_ text: String, into pieces: inout [Piece]) {
        guard !text.isEmpty else { return }
        reasoning += text
        pieces.append(.reasoning(text))
    }

    private mutating func appendAnswer(_ bytes: ArraySlice<UInt8>, into pieces: inout [Piece]) {
        guard !bytes.isEmpty else { return }
        let text = String(decoding: bytes, as: UTF8.self)
        answer += text
        pieces.append(.answer(text))
    }
}

/// Byte-level matching is safe: every tag byte is ASCII and UTF-8 continuation bytes never are, so each cut falls
/// on a character boundary.
private enum ReasoningTag {
    struct Pair {
        let open: [UInt8]
        let close: [UInt8]
    }

    struct Match {
        let position: Int
        let token: [UInt8]
    }

    static let openings: [Pair] = ["think", "thought"].map { name in
        Pair(open: Array("<\(name)>".utf8), close: Array("</\(name)>".utf8))
    }
    static let closings: [[UInt8]] = openings.map(\.close)
    static let leadingTokens: [[UInt8]] = openings.map(\.open) + Channel.all + Harmony.all + [Gemma.open]

    /// Inkling's (Thinking Machines) turn markers, as llama.cpp's `inkling` chat parser reads them.
    enum Channel {
        static let header = Array("<|message_model|>".utf8)
        static let thinking = Array("<|content_thinking|>".utf8)
        static let text = Array("<|content_text|>".utf8)
        static let end = Array("<|end_message|>".utf8)
        static let all = [header, thinking, text, end]
        static let reasoningEnds = [end, text, header]
        static let forcedClose = end + header + text
    }

    /// OpenAI's Harmony format (gpt-oss), and Muse's variant of it (`<|eom|>`, `<|eot|>`, `to=` recipients).
    enum Harmony {
        static let start = Array("<|start|>".utf8)
        static let channel = Array("<|channel|>".utf8)
        static let message = Array("<|message|>".utf8)
        static let recipient = Array("to=".utf8)
        static let openers = [start, channel]
        static let messageEnds = [Array("<|end|>".utf8), Array("<|return|>".utf8), Array("<|call|>".utf8),
                                  Array("<|eom|>".utf8), Array("<|eot|>".utf8)]
        static let all = openers + [message] + messageEnds
        private static let final = Array("final".utf8)
        private static let selfName = Array("self".utf8)

        /// The name after the header's first `to=`, up to a space or `<`.
        static func recipient(in header: [UInt8]) -> ArraySlice<UInt8>? {
            guard let index = header.indices.first(where: { ReasoningTag.matches(recipient, in: header, at: $0) })
            else { return nil }
            return header[(index + recipient.count)...].prefix {
                !ReasoningTag.isWhitespace($0) && $0 != ReasoningTag.openAngle
            }
        }

        static func isSelf(_ name: ArraySlice<UInt8>) -> Bool {
            name.count == selfName.count && zip(name, selfName).allSatisfy { ReasoningTag.lowered($0) == $1 }
        }

        /// The channel name, up to a space or `<|constrain|>`, is `final`.
        static func isFinal(_ header: ArraySlice<UInt8>) -> Bool {
            let trimmed = header.drop { ReasoningTag.isWhitespace($0) }
            let name = trimmed.prefix { !ReasoningTag.isWhitespace($0) && $0 != ReasoningTag.openAngle }
            return name.count == final.count && zip(name, final).allSatisfy { ReasoningTag.lowered($0) == $1 }
        }
    }

    /// Gemma's thinking channel.
    enum Gemma {
        static let open = Array("<|channel>".utf8)
        static let close = Array("<channel|>".utf8)
        static let name = Array("thought".utf8)
    }
    static let openAngle = UInt8(ascii: "<")
    static let lineFeed = UInt8(ascii: "\n")
    /// U+00A0, U+200B, U+3000 and U+FEFF: tokenizers emit them before a tag.
    static let wideSpaces: [[UInt8]] = [[0xC2, 0xA0], [0xE2, 0x80, 0x8B], [0xE3, 0x80, 0x80], [0xEF, 0xBB, 0xBF]]

    static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    /// Length of the whitespace from `start`. Chunks are whole strings, so a multi-byte space never arrives split.
    static func skippableLength(_ bytes: [UInt8], from start: Int) -> Int {
        var index = start
        while index < bytes.count {
            if isWhitespace(bytes[index]) {
                index += 1
            } else if let space = wideSpaces.first(where: { matches($0, in: bytes, at: index) }) {
                index += space.count
            } else {
                break
            }
        }
        return index - start
    }

    static func lowered(_ byte: UInt8) -> UInt8 {
        (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
    }

    /// `token` (lowercase) starts at `index`, ignoring ASCII case.
    static func matches(_ token: [UInt8], in bytes: [UInt8], at index: Int) -> Bool {
        guard bytes.count - index >= token.count else { return false }
        return token.indices.allSatisfy { lowered(bytes[index + $0]) == token[$0] }
    }

    /// `bytes` is shorter than `token` and could still grow into it.
    static func isProperPrefix(_ bytes: ArraySlice<UInt8>, of token: [UInt8]) -> Bool {
        guard bytes.count < token.count else { return false }
        return zip(bytes, token).allSatisfy { lowered($0) == $1 }
    }

    static func firstMatch(of tokens: [[UInt8]], in bytes: [UInt8], from start: Int) -> Match? {
        var index = start
        var token: [UInt8]?
        while index < bytes.count, token == nil {
            if bytes[index] == openAngle { token = tokens.first { matches($0, in: bytes, at: index) } }
            if token == nil { index += 1 }
        }
        return token.map { Match(position: index, token: $0) }
    }

    /// Length of the longest tail of `bytes[start...]` that could still become one of `tokens`.
    static func heldSuffixLength(_ bytes: [UInt8], from start: Int, tokens: [[UInt8]]) -> Int {
        let longest = min(bytes.count - start, (tokens.map(\.count).max() ?? 1) - 1)
        guard longest > 0 else { return 0 }
        return (1...longest).reversed().first { length in
            tokens.contains { isProperPrefix(bytes[(bytes.count - length)...], of: $0) }
        } ?? 0
    }
}
