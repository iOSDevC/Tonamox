import Foundation

/// Who wrote a saved turn. A new case needs a `HistoryFileFormat.currentVersion` bump: an unknown case fails the
/// whole file on an older build.
public enum HistoryAuthor: String, Codable, Hashable, Sendable {
    case user
    case assistant
    case notice
    /// Lines the app generated (read-back, cleanup).
    case capture
}

/// Saved copy of a reply's leading reasoning. The duration is plain seconds, not `Duration`'s own encoding.
public struct HistoryReasoning: Codable, Hashable, Sendable {
    public var text: String
    public var durationSeconds: Double?
    public var endedWithoutAnswer: Bool
    public var wasInterrupted: Bool
    public var wasCut: Bool

    public init(
        text: String,
        duration: Duration?,
        endedWithoutAnswer: Bool = false,
        wasInterrupted: Bool = false,
        wasCut: Bool = false
    ) {
        self.text = text
        self.durationSeconds = duration.map(Self.seconds)
        self.endedWithoutAnswer = endedWithoutAnswer
        self.wasInterrupted = wasInterrupted
        self.wasCut = wasCut
    }

    public var elapsed: Duration? {
        durationSeconds.map { Duration.seconds($0) }
    }

    static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    private enum CodingKeys: String, CodingKey {
        case text, durationSeconds, endedWithoutAnswer, wasInterrupted, wasCut
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        text = try values.decode(String.self, forKey: .text)
        durationSeconds = try values.decodeIfPresent(Double.self, forKey: .durationSeconds)
        endedWithoutAnswer = try values.decodeIfPresent(Bool.self, forKey: .endedWithoutAnswer) ?? false
        wasInterrupted = try values.decodeIfPresent(Bool.self, forKey: .wasInterrupted) ?? false
        wasCut = try values.decodeIfPresent(Bool.self, forKey: .wasCut) ?? false
    }
}

/// Saved copy of what a «Pegar salida» turn sent.
public struct HistoryPaste: Codable, Hashable, Sendable {
    public var title: String
    public var byteCount: Int
    public var prompt: String
    public var includesCommand: Bool

    public init(title: String, byteCount: Int, prompt: String, includesCommand: Bool) {
        self.title = title
        self.byteCount = byteCount
        self.prompt = prompt
        self.includesCommand = includesCommand
    }
}

/// Codable mirror of `WebTurnMark`; a restored reply keeps asking before its commands are sent.
public struct HistoryWebMark: Codable, Hashable, Sendable {
    public struct Source: Codable, Hashable, Sendable {
        public var number: Int
        public var host: String
        public var url: String
    }

    public var results: [Source]
    public var question: String

    public init(_ mark: WebTurnMark) {
        results = mark.results.map { Source(number: $0.number, host: $0.host, url: $0.url) }
        question = mark.question
    }

    public var restoredMark: WebTurnMark {
        WebTurnMark(
            results: results.map { WebTurnMark.Result(number: $0.number, host: $0.host, url: $0.url) },
            question: question)
    }
}

/// Saved copy of a remote reply's usage caption.
public struct HistoryUsage: Codable, Hashable, Sendable {
    public var line: String
    public var spoken: String

    public init(line: String, spoken: String) {
        self.line = line
        self.spoken = spoken
    }
}

/// One saved bubble. Ids, segments, ordinals and candidate positions are re-derived on load; Test Mode fields and
/// image bytes are never saved.
public struct HistoryTurn: Codable, Hashable, Sendable {
    public var author: HistoryAuthor
    public var text: String
    public var createdAt: Date
    public var reasoning: HistoryReasoning?
    public var paste: HistoryPaste?
    public var isError: Bool
    public var spokenText: String?
    public var webOrigin: HistoryWebMark?
    public var remoteUsage: HistoryUsage?
    public var sentInClear: Bool
    /// Candidate ids change on re-parse, so the truncation mark is kept per turn and re-applied to the last line.
    public var isPossiblyTruncated: Bool
    /// A capture turn's `text` is its caption; these are the lines its rows were parsed from.
    public var captureLines: [String]?
    /// The turn carried an image, which is not saved.
    public var hadImage: Bool

    public init(
        author: HistoryAuthor,
        text: String,
        createdAt: Date,
        reasoning: HistoryReasoning? = nil,
        paste: HistoryPaste? = nil,
        isError: Bool = false,
        spokenText: String? = nil,
        webOrigin: HistoryWebMark? = nil,
        remoteUsage: HistoryUsage? = nil,
        sentInClear: Bool = false,
        isPossiblyTruncated: Bool = false,
        captureLines: [String]? = nil,
        hadImage: Bool = false
    ) {
        self.author = author
        self.text = text
        self.createdAt = createdAt
        self.reasoning = reasoning
        self.paste = paste
        self.isError = isError
        self.spokenText = spokenText
        self.webOrigin = webOrigin
        self.remoteUsage = remoteUsage
        self.sentInClear = sentInClear
        self.isPossiblyTruncated = isPossiblyTruncated
        self.captureLines = captureLines
        self.hadImage = hadImage
    }

    private enum CodingKeys: String, CodingKey {
        case author, text, createdAt, reasoning, paste, isError, spokenText, webOrigin, remoteUsage, sentInClear
        case isPossiblyTruncated, captureLines, hadImage
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        author = try values.decode(HistoryAuthor.self, forKey: .author)
        text = try values.decode(String.self, forKey: .text)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        reasoning = try values.decodeIfPresent(HistoryReasoning.self, forKey: .reasoning)
        paste = try values.decodeIfPresent(HistoryPaste.self, forKey: .paste)
        isError = try values.decodeIfPresent(Bool.self, forKey: .isError) ?? false
        spokenText = try values.decodeIfPresent(String.self, forKey: .spokenText)
        webOrigin = try values.decodeIfPresent(HistoryWebMark.self, forKey: .webOrigin)
        remoteUsage = try values.decodeIfPresent(HistoryUsage.self, forKey: .remoteUsage)
        sentInClear = try values.decodeIfPresent(Bool.self, forKey: .sentInClear) ?? false
        isPossiblyTruncated = try values.decodeIfPresent(Bool.self, forKey: .isPossiblyTruncated) ?? false
        captureLines = try values.decodeIfPresent([String].self, forKey: .captureLines)
        hadImage = try values.decodeIfPresent(Bool.self, forKey: .hadImage) ?? false
    }

    /// UTF-8 bytes of the text a turn keeps; what the per-conversation cap counts.
    public var textBytes: Int {
        let parts = [text, reasoning?.text ?? "", paste?.prompt ?? "", spokenText ?? ""] + (captureLines ?? [])
        return parts.reduce(0) { $0 + $1.utf8.count }
    }
}

/// A restored turn's rows, rebuilt from its saved text.
public struct RestoredSegments: Sendable {
    public let segments: [ReplySegment]
    /// The candidate a truncated reply may have cut mid-command; empty otherwise.
    public let truncated: Set<UUID>
}

extension HistoryTurn {
    /// How the app builds a capture turn's block; restoring uses the same text so the rows match.
    public static func captureMarkdown(_ lines: [String]) -> String {
        "```bash\n" + lines.joined(separator: "\n") + "\n```\n"
    }

    /// Only an assistant answer and a capture's own lines become rows; user, notice and reasoning text never do.
    public func restoredSegments() -> RestoredSegments {
        let segments: [ReplySegment]
        switch author {
        case .assistant:
            let hasAnswer = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            segments = hasAnswer ? CodeBlockParser.parse(text) : []
        case .capture:
            let lines = captureLines ?? []
            segments = lines.isEmpty ? [] : CodeBlockParser.parse(Self.captureMarkdown(lines))
        case .user, .notice:
            segments = []
        }
        let truncated = isPossiblyTruncated ? Self.lastLineOfUnclosedBlock(in: segments) : []
        return RestoredSegments(segments: segments, truncated: truncated)
    }

    /// Same rule as the chat at turn end: the last line of a block the reply never closed.
    public static func lastLineOfUnclosedBlock(in segments: [ReplySegment]) -> Set<UUID> {
        guard case .code(let block)? = segments.last, !block.isClosed, let last = block.candidates.last,
              last.lineIndex == block.lines.count - 1 else { return [] }
        return [last.id]
    }
}
