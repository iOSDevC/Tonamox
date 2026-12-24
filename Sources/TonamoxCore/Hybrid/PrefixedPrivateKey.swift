import Foundation

/// Private keys whose lines have something before the base64: line numbers, a file name, the service of a log or a
/// comment mark.
enum PrefixedPrivateKey {
    enum Scope {
        /// Only prefixes the plain pattern of ``PIIRedactor`` cannot cross; it could take one for the key.
        case unusualPrefixes
        case all
    }

    private struct Marker {
        let range: NSRange
        let opens: Bool
    }

    private struct Line {
        let range: NSRange
        /// The base64 that ends the line, without the quotes and commas after it.
        let body: NSRange
        /// What precedes ``body``, with every number and space made equal, so that lines 9 and 10 match.
        let prefix: String
    }

    private static let longestPrefix = 200
    private static let fullLine = 16
    private static let certainLine = 40
    private static let skippedLines = 12

    private static func rx(_ pattern: String) -> NSRegularExpression {
        // Patterns are static and known-valid.
        try! NSRegularExpression(pattern: pattern)
    }

    private static let markerPattern = rx("-----(?:(BEGIN)|END) [A-Z0-9 ]{0,30}PRIVATE KEY(?: BLOCK)?-----")
    private static let lineBreak = rx(#"(?:\\{1,8}r)?\\{1,8}n|\r?\n"#)
    private static let header = rx("(?:Proc-Type|DEK-Info|Version|Comment|Hash|Charset|MessageID):")
    private static let numbers = rx("[0-9]+")
    private static let spaces = rx("[ \t]+")
    private static let longRun = rx("[A-Za-z0-9+/]{16,}+={0,2}+")
    private static let joinedMarks = CharacterSet(charactersIn: " +/=")

    static func redact(_ text: String, scope: Scope, placeholder: String) -> PIIRedactor.Result {
        let source = text as NSString
        let whole = NSRange(location: 0, length: source.length)
        let markers = markerPattern.matches(in: text, range: whole).map {
            Marker(range: $0.range, opens: $0.range(at: 1).location != NSNotFound)
        }
        guard !markers.isEmpty else { return PIIRedactor.Result(redacted: text, count: 0) }
        let keys = keyRanges(markers: markers, lines: lineRanges(of: text, whole), in: source, scope: scope)
        let out = NSMutableString(string: text)
        for key in keys.reversed() { out.replaceCharacters(in: key, with: placeholder) }
        return PIIRedactor.Result(redacted: out as String, count: keys.count)
    }

    private static func lineRanges(of text: String, _ whole: NSRange) -> [NSRange] {
        var start = 0
        var lines = lineBreak.matches(in: text, range: whole).map { match in
            defer { start = NSMaxRange(match.range) }
            return span(start, match.range.location)
        }
        lines.append(span(start, whole.length))
        return lines
    }

    private static func keyRanges(
        markers: [Marker], lines: [NSRange], in source: NSString, scope: Scope
    ) -> [NSRange] {
        var keys: [NSRange] = []
        var lineIndex = 0
        /// First line that no earlier marker or key has used.
        var firstFree = 0
        for (index, marker) in markers.enumerated() {
            while NSMaxRange(lines[lineIndex]) <= marker.range.location { lineIndex += 1 }
            if let last = keys.last, marker.range.location < NSMaxRange(last) { continue }
            let next = index + 1 < markers.count ? markers[index + 1] : nil
            let key = marker.opens
                ? keyAfter(marker, next: next, at: lineIndex, lines: lines, in: source, scope: scope)
                : keyBefore(marker, at: lineIndex, firstFree: firstFree, lines: lines, in: source, scope: scope)
            if let key, key.location >= keys.last.map(NSMaxRange) ?? 0 {
                keys.append(key)
                while lineIndex + 1 < lines.count, lines[lineIndex + 1].location < NSMaxRange(key) { lineIndex += 1 }
            }
            firstFree = lineIndex + 1
        }
        return keys
    }

    /// From BEGIN to END, or to the last line of the key when END was cut off.
    private static func keyAfter(
        _ marker: Marker, next: Marker?, at markerLine: Int, lines: [NSRange], in source: NSString, scope: Scope
    ) -> NSRange? {
        let markerPrefix = normalized(span(lines[markerLine].location, marker.range.location), in: source)
        var keyPrefix: String?
        var end = 0
        var lastWasFull = true
        var skipped = 0
        for range in lines[(markerLine + 1)...] {
            if let next, NSMaxRange(range) > next.range.location {
                if keyPrefix != nil, !next.opens { end = NSMaxRange(next.range) }
                break
            }
            guard let line = parse(range, in: source) else { break }
            if let known = keyPrefix {
                let isFull = line.body.length >= fullLine
                if line.body.length > 0, line.prefix == known || line.prefix.isEmpty, isFull || lastWasFull {
                    end = NSMaxRange(line.body)
                    lastWasFull = isFull
                } else if isChecksum(line, prefix: known) {
                    end = NSMaxRange(line.body)
                } else if !isBlank(line, prefix: known, in: source) {
                    if lastWasFull, let last = bodyBeforeText(range, prefix: known, minimum: fullLine, in: source) {
                        end = NSMaxRange(last)
                    }
                    break
                }
            } else if startsKey(line, markerPrefix: markerPrefix, in: source) {
                guard scope == .all || isUnusual(line.prefix) else { return nil }
                keyPrefix = line.prefix
                end = NSMaxRange(line.body)
            } else if let only = bodyBeforeText(range, prefix: markerPrefix, minimum: certainLine, in: source) {
                guard scope == .all || isUnusual(markerPrefix) else { return nil }
                return span(marker.range.location, NSMaxRange(only))
            } else {
                skipped += 1
                guard skipped <= skippedLines, isBlank(line, prefix: markerPrefix, in: source)
                    || isHeader(range, in: source) else { break }
            }
        }
        return keyPrefix == nil ? nil : span(marker.range.location, end)
    }

    /// The lines that precede an END whose BEGIN was cut off.
    private static func keyBefore(
        _ marker: Marker, at markerLine: Int, firstFree: Int, lines: [NSRange], in source: NSString, scope: Scope
    ) -> NSRange? {
        guard firstFree < markerLine else { return nil }
        let markerPrefix = normalized(span(lines[markerLine].location, marker.range.location), in: source)
        var keyPrefix: String?
        var start = 0
        var isKey = false
        for range in lines[firstFree..<markerLine].reversed() {
            guard let line = parse(range, in: source) else { break }
            guard line.body.length > 0 else {
                if isBlank(line, prefix: keyPrefix ?? markerPrefix, in: source) { continue }
                break
            }
            if let known = keyPrefix {
                let isWhole = line.prefix == known && line.body.length >= fullLine
                guard isWhole || known.hasSuffix(line.prefix) else { break }
                start = line.body.location
                isKey = isKey || startsKey(line, markerPrefix: markerPrefix, in: source)
                // The line the paste was cut in, which has lost its start.
                if !isWhole { break }
            } else if isChecksum(line, prefix: markerPrefix) {
                continue
            } else {
                keyPrefix = line.prefix
                start = line.body.location
                isKey = startsKey(line, markerPrefix: markerPrefix, in: source)
            }
        }
        guard isKey, let keyPrefix, scope == .all || isUnusual(keyPrefix) else { return nil }
        return span(start, NSMaxRange(marker.range))
    }

    // MARK: Lines

    /// Nil when the line is too long before its base64 to be a line of a key.
    private static func parse(_ range: NSRange, in source: NSString) -> Line? {
        var end = NSMaxRange(range)
        while end > range.location, isTrailing(at: end - 1, from: range.location, in: source) { end -= 1 }
        var start = end
        while start > range.location, end - start < 2, source.character(at: start - 1) == equalsSign { start -= 1 }
        let padding = start
        while start > range.location, isBase64(source.character(at: start - 1)) { start -= 1 }
        guard start - range.location <= longestPrefix else { return nil }
        if start == padding { start = end }
        return Line(range: range, body: span(start, end), prefix: normalized(span(range.location, start), in: source))
    }

    private static func startsKey(_ line: Line, markerPrefix: String, in source: NSString) -> Bool {
        let looksAlike = trimmed(line.prefix) == trimmed(markerPrefix)
        return line.body.length >= (looksAlike ? fullLine : certainLine) && looksRandom(line.body, in: source)
    }

    private static func looksRandom(_ body: NSRange, in source: NSString) -> Bool {
        let scalars = source.substring(with: body).unicodeScalars
        return scalars.contains { ("0"..."9").contains($0) } && scalars.contains { ("a"..."z").contains($0) }
            && scalars.contains { ("A"..."Z").contains($0) }
    }

    /// The base64 of a line that goes on with other text: `MIIE…1234...`, or a sentence after a cut key.
    private static func bodyBeforeText(
        _ range: NSRange, prefix known: String, minimum: Int, in source: NSString
    ) -> NSRange? {
        let marks = trimmed(known)
        return longRun.matches(in: source as String, range: range).lazy.map(\.range).first { body in
            guard body.length >= minimum, body.location - range.location <= longestPrefix else { return false }
            let prefix = normalized(span(range.location, body.location), in: source)
            let hasMarks = prefix.contains { $0 != " " }
            return (hasMarks ? isEdge(trimmed(prefix), of: marks) : marks.isEmpty) && looksRandom(body, in: source)
        }
    }

    /// The `=aB3d` that ends a PGP block.
    private static func isChecksum(_ line: Line, prefix known: String) -> Bool {
        line.prefix.hasSuffix("=") && line.body.length == 4 && trimmed(line.prefix) == trimmed(known)
    }

    /// The line of a marker can have more before it than the others, such as a quote or the name of a field.
    private static func isEdge(_ prefix: String, of marks: String) -> Bool {
        marks.hasPrefix(prefix) || marks.hasSuffix(prefix)
    }

    private static func isBlank(_ line: Line, prefix known: String, in source: NSString) -> Bool {
        guard line.range.length <= longestPrefix else { return false }
        let content = trimmed(normalized(line.range, in: source))
        return isEdge(content, of: trimmed(known)) || !content.contains { $0.isLetter || $0.isNumber }
    }

    /// Without the marks of a diff, a comment or a checksum that are next to the base64.
    private static func trimmed(_ prefix: String) -> String {
        prefix.trimmingCharacters(in: joinedMarks)
    }

    private static func isHeader(_ range: NSRange, in source: NSString) -> Bool {
        let content = source.substring(with: range)
        return header.firstMatch(in: content, range: span(0, range.length)) != nil
    }

    private static func isUnusual(_ prefix: String) -> Bool {
        prefix.contains { !" \t\"'`>|,+".contains($0) }
    }

    /// `:` and `-` count as equal because `grep -A` changes one for the other after the matching line.
    private static func normalized(_ range: NSRange, in source: NSString) -> String {
        guard range.length <= longestPrefix else { return source.substring(with: range) }
        let text = replace(numbers, with: "0", in: source.substring(with: range))
        return replace(spaces, with: " ", in: text).replacingOccurrences(of: "-", with: ":")
    }

    private static func replace(_ pattern: NSRegularExpression, with template: String, in text: String) -> String {
        pattern.stringByReplacingMatches(in: text, range: span(0, text.utf16.count), withTemplate: template)
    }

    private static func span(_ start: Int, _ end: Int) -> NSRange {
        NSRange(location: start, length: end - start)
    }

    // MARK: Characters

    private static let equalsSign = UInt16(UInt8(ascii: "="))
    private static let plusSign = UInt16(UInt8(ascii: "+"))
    private static let trailing = Set(" \t\r\"'`,;|│┃\\)".utf16)

    /// A `+` ends a line of source code only after a space or a quote; otherwise it is base64.
    private static func isTrailing(at index: Int, from start: Int, in source: NSString) -> Bool {
        let character = source.character(at: index)
        if trailing.contains(character) || TokenEstimate.Script(character) != .other { return true }
        return character == plusSign && index > start && trailing.contains(source.character(at: index - 1))
    }

    private static func isBase64(_ character: UInt16) -> Bool {
        switch character {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2B, 0x2F: true
        default: false
        }
    }
}
