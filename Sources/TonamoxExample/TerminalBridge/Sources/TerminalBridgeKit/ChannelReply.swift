import Foundation

/// Inkling (Thinking Machines) writes a turn as `<|message_model|><|content_thinking|>…<|end_message|>` and
/// `<|message_model|><|content_text|>…<|end_message|>` parts. The Kit does not import TonamoxCore, so its graders
/// read that format by rewriting it to `<think>` blocks, with the rules of TonamoxCore's `ReasoningSplitter`.
enum ChannelReply {
    private static let markerPattern = "<\\|(message_model|content_thinking|content_text|end_message)\\|>"
    /// Whitespace and closed blocks the splitter skips before it reads the first marker.
    private static let leadPattern = "^(?:\\s|<(think|thought)>.*?</\\1>)*"

    /// Thinking parts become `<think>…</think>` (left open when never ended); the other markers are dropped.
    /// A reply that does not lead with a marker comes back unchanged: like the splitter, markers quoted inside an
    /// answer stay answer text.
    static func thinkTagged(_ reply: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: markerPattern, options: [.caseInsensitive]),
              let lead = try? NSRegularExpression(pattern: leadPattern,
                                                  options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return reply }
        let whole = NSRange(reply.startIndex..., in: reply)
        let leadEnd = lead.firstMatch(in: reply, range: whole)?.range.upperBound ?? 0
        let markers = regex.matches(in: reply, range: whole).filter { $0.range.location >= leadEnd }
        guard markers.first?.range.location == leadEnd else { return reply }
        var output = ""
        var cursor = reply.startIndex
        var isThinking = false
        for marker in markers {
            guard let range = Range(marker.range, in: reply), let nameRange = Range(marker.range(at: 1), in: reply)
            else { continue }
            output += reply[cursor..<range.lowerBound]
            cursor = range.upperBound
            let opensThinking = reply[nameRange].lowercased() == "content_thinking"
            if opensThinking, !isThinking {
                output += "<think>"
            } else if !opensThinking, isThinking {
                output += "</think>"
            }
            isThinking = opensThinking
        }
        return output + reply[cursor...]
    }
}
