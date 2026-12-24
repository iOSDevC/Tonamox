import Foundation

/// `NAME=value` with a literal value, for an upper-case name that ends in SECRET, TOKEN, PASSWORD or KEY.
/// Case-sensitive: `let token = parser.next()` is code, `TOKEN=…` is a setting.
enum SecretAssignment {
    private enum Kind {
        case password
        /// SECRET, TOKEN and names such as API_KEY.
        case secret
        /// Any other KEY, often the name of something: `SETTINGS_KEY = "user_settings_v2"`.
        case key
    }

    /// How sure the text around the value makes it that this is a setting and not source code.
    private enum Form {
        /// `NAME=value` after a space or at the start of a line: a shell, a `.env` file, a Dockerfile.
        case setting
        /// `NAME: value`, which is YAML or an object in source code.
        case colon
        /// `NAME = value`, or a value inside a quoted or longer expression.
        case code
    }

    /// What an unquoted value runs to. A longer one than ``fullWidthMark`` also ends where the next name starts.
    private enum Extent {
        case fullWidthMark
        /// A full-width mark without a Latin letter or a digit after it: `Pass！2026，`.
        case lastMark
        case space
    }

    private struct Assignment {
        let secrecy: Kind
        let context: Form
        var ending = Extent.fullWidthMark
        let isQuoted: Bool
        /// Inside a string with its line breaks escaped, as a `.env` file in JSON.
        let isEscaped: Bool
        /// Where the next name starts.
        var limit = Int.max
        var range: NSRange
    }

    static func redact(_ text: String, placeholder: String) -> PIIRedactor.Result {
        let source = text as NSString
        let heads = head.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !heads.isEmpty else { return PIIRedactor.Result(redacted: text, count: 0) }
        var values: [NSRange] = []
        var end = 0
        var count = 0
        for (index, match) in heads.enumerated() where match.range.location >= end {
            let next = index + 1 < heads.count ? heads[index + 1].range.location : source.length
            guard let found = secret(match, before: next, in: source) else { continue }
            let value = whole(found, in: source)
            values.append(value)
            end = NSMaxRange(value)
            // What an earlier rule masked inside this value was already counted.
            if !source.substring(with: value).contains(maskStart) { count += 1 }
        }
        let out = NSMutableString(string: text)
        for value in values.reversed() { out.replaceCharacters(in: value, with: placeholder) }
        return PIIRedactor.Result(redacted: out as String, count: count)
    }

    private static func rx(_ pattern: String) -> NSRegularExpression {
        // Patterns are static and known-valid.
        try! NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
    }

    // MARK: Finding

    /// 1: the name after `ENV` · 2: the name before an operator · 3: a quote or bracket after it · 4: the space before
    /// the operator · 5: the operator · 6: the space after it.
    private static let head: NSRegularExpression = {
        let name = "([A-Z0-9_]{0,60}(?:SECRET_KEY_BASE|SECRET|TOKEN|PASSWORD|KEY))"
        let type = #"(?::[ \t]*[A-Za-z]{1,40}\??(?=[ \t]*=(?!=)[ \t]*\S))?"#
        return rx(PIIRedactor.wordStart + "(?:(?<=^ENV )" + name + "[ \t]+(?![ \t=])|" + name + #"(["']?\]?)"# + type
            + #"([ \t]*)(:=|=>|[:=](?!=)|[：＝])([ \t]*))"#)
    }()

    private static let otherKeyNames = [
        "PUBLIC_KEY", "CACHE_KEY", "PRIMARY_KEY", "FOREIGN_KEY", "SORT_KEY", "PARTITION_KEY", "LOOKUP_KEY", "STORAGE_KEY"
    ]
    private static let secretKeyNames = [
        "API_KEY", "SECRET_KEY", "ACCESS_KEY", "AUTH_KEY", "PRIVATE_KEY", "ENCRYPTION_KEY", "SIGNING_KEY", "MASTER_KEY"
    ]

    private static func kind(of name: String) -> Kind? {
        if name.hasSuffix("PASSWORD") { return .password }
        guard name.hasSuffix("KEY") else { return .secret }
        if otherKeyNames.contains(where: name.hasSuffix) { return nil }
        return secretKeyNames.contains(where: name.hasSuffix) ? .secret : .key
    }

    private static func secret(_ match: NSTextCheckingResult, before next: Int, in source: NSString) -> Assignment? {
        // Source code has no full-width signs.
        let sign = match.range(at: 5)
        let isWideSign = sign.length == 1 && isWide(source.character(at: sign.location))
        func reading(_ extent: Extent) -> Assignment? {
            assignment(match, isWideSign: isWideSign, extent: extent, before: next, in: source)
        }
        guard let found = reading(.fullWidthMark) else { return nil }
        if isWideSign, startsWithWord(found, in: source) || isSentence(found, in: source) { return nil }
        let isWhole = isLiteral(found, in: source)
        guard isCut(found, from: NSMaxRange(match.range), in: source) else { return isWhole ? found : nil }
        if found.secrecy == .password, !found.isQuoted, let longer = reading(.lastMark), isLiteral(longer, in: source) {
            return longer
        }
        if isWhole { return found }
        guard let longer = reading(.space), isPart(found, of: longer, isWideSign: isWideSign, in: source),
              isLiteral(longer, in: source) else { return nil }
        return longer
    }

    private static func assignment(
        _ match: NSTextCheckingResult, isWideSign: Bool, extent: Extent, before next: Int, in source: NSString
    ) -> Assignment? {
        let isEnvironmentLine = match.range(at: 1).location != NSNotFound
        let name = match.range(at: isEnvironmentLine ? 1 : 2)
        guard let kind = kind(of: source.substring(with: name)) else { return nil }
        var start = NSMaxRange(match.range)
        if extent != .space {
            while start < source.length, source.character(at: start) == wideSpace { start += 1 }
        }
        guard start < source.length else { return nil }
        let isNameBare = isEnvironmentLine || match.range(at: 3).length == 0
        let isTight = !isEnvironmentLine && match.range(at: 4).length == 0 && match.range(at: 6).length == 0
        let sign = isEnvironmentLine ? "" : source.substring(with: match.range(at: 5))
        let before = name.location == 0 ? nil : source.character(at: name.location - 1)
        // The only letter that can come before a name ends an escape: `\n`, or the `m` of a colour code.
        let isEscaped = before.map(isLetter) ?? false
        let startsWord = isEscaped || before.map { isSpace($0) || isWide($0) } ?? true
        let form: Form = if isEnvironmentLine || (isNameBare && isWideSign)
            || (isTight && isNameBare && sign != ":" && startsWord) {
            .setting
        } else if sign == ":", !isTight, isNameBare {
            .colon
        } else {
            .code
        }
        let isQuoteEscaped = isEscaped && source.character(at: start) == backslash && start + 1 < source.length
        let opening = isQuoteEscaped ? start + 1 : start
        let first = source.character(at: opening)
        if first == doubleQuote || first == singleQuote {
            guard let end = closingQuote(first, from: opening + 1, isEscaped: isQuoteEscaped, in: source) else {
                return nil
            }
            return Assignment(secrecy: kind, context: form, isQuoted: true, isEscaped: isEscaped,
                              range: span(opening + 1, end))
        }
        if extent != .space, let closing = closingMarks[first] {
            start += 1
            if let end = closingMark(closing, after: first, from: start, in: source) {
                return Assignment(secrecy: kind, context: form, isQuoted: true, isEscaped: isEscaped,
                                  range: span(start, end))
            }
        }
        var found = Assignment(secrecy: kind, context: form, ending: extent, isQuoted: false, isEscaped: isEscaped,
                               limit: isWideSign || extent != .fullWidthMark ? next : .max, range: span(start, start))
        found.range = unquotedValue(of: found, upTo: judgedLength, in: source)
        return found
    }

    private static func whole(_ found: Assignment, in source: NSString) -> NSRange {
        found.isQuoted ? found.range : unquotedValue(of: found, upTo: source.length, in: source)
    }

    /// Nil when a space comes first: a sentence, not a secret.
    private static func closingQuote(_ quote: UInt16, from start: Int, isEscaped: Bool, in source: NSString) -> Int? {
        var index = start
        while index < source.length {
            let character = source.character(at: index)
            if isEscaped, character == backslash, index + 1 < source.length, source.character(at: index + 1) == quote {
                return index
            }
            if character == quote { return index }
            if isSpace(character) { return nil }
            index += character == backslash ? 2 : 1
        }
        return nil
    }

    /// Nil when a space or a second opening mark comes first.
    private static func closingMark(_ closing: UInt16, after opening: UInt16, from start: Int, in source: NSString)
        -> Int? {
        var index = start
        while index < source.length {
            let character = source.character(at: index)
            if character == closing { return index }
            if isSpace(character) || character == opening { return nil }
            index += 1
        }
        return nil
    }

    /// Outside a setting it leaves out the punctuation of the code or JSON around the value.
    private static func unquotedValue(of found: Assignment, upTo length: Int, in source: NSString) -> NSRange {
        let (start, form, isEscaped) = (found.range.location, found.context, found.isEscaped)
        let last = max(start, min(source.length, start + length, found.limit))
        let isInString = isEscaped || form == .code
        var end = start
        while end < last {
            let character = source.character(at: end)
            if isSpace(character) || character == escape || endsValue(at: end, found.ending, in: source) { break }
            if form == .code, quotes.contains(character) { break }
            if isInString, character == backslash {
                let next = afterBackslashes(from: end, to: last, in: source)
                guard next < last else { break }
                let escaped = source.character(at: next)
                if lineBreakLetters.contains(escaped) || (form == .code && quotes.contains(escaped)) { break }
                end = next + 1
                continue
            }
            if isEscaped, character == doubleQuote { break }
            end += 1
        }
        if found.ending == .lastMark {
            while end > start, isWidePunctuation(source.character(at: end - 1)) { end -= 1 }
        }
        // A password can end in Korean or Chinese, so there the words that touch it are masked too.
        if found.secrecy != .password, found.ending != .space {
            end = endWithoutWideWords(from: start, to: end, in: source)
        }
        guard form != .setting || isEscaped else { return span(start, end) }
        while end > start, isClosing(source.character(at: end - 1), isEscaped: isEscaped) { end -= 1 }
        return span(start, end)
    }

    /// Whether the full-width mark at `index` ends a value.
    private static func endsValue(at index: Int, _ extent: Extent, in source: NSString) -> Bool {
        guard extent != .space, isWidePunctuation(source.character(at: index)) else { return false }
        return extent == .fullWidthMark || index + 1 >= source.length
            || !isLetterOrDigit(source.character(at: index + 1))
    }

    /// Where a value of plain characters ends when a Korean particle or a Chinese word follows it without a space.
    private static func endWithoutWideWords(from start: Int, to end: Int, in source: NSString) -> Int {
        var head = start
        while head < end, !isWide(source.character(at: head)) { head += 1 }
        guard head < end, (head..<end).allSatisfy({
            let character = source.character(at: $0)
            return isWide(character) || sentenceMarks.contains(character)
        }) else { return end }
        let isMasked = source.substring(with: span(start, min(head, start + maskStart.count))) == maskStart
        return isMasked || head - start >= shortestSecret ? head : end
    }

    private static func afterBackslashes(from start: Int, to last: Int, in source: NSString) -> Int {
        var index = start
        while index < last, source.character(at: index) == backslash { index += 1 }
        return index
    }

    private static func isClosing(_ character: UInt16, isEscaped: Bool) -> Bool {
        closing.contains(character) || (isEscaped && (quotes.contains(character) || character == backslash))
    }

    // MARK: Judging

    /// Only the start of a value is judged, so a long line of assignments does not take quadratic time.
    private static let judgedLength = 300
    private static let shortestSecret = 16
    private static let maskStart = "[REDACTED_"

    private static func shortest(_ kind: Kind) -> Int { kind == .password ? 8 : shortestSecret }

    private static func judged(_ found: Assignment, in source: NSString) -> String {
        source.substring(with: span(found.range.location,
                                    min(NSMaxRange(found.range), found.range.location + judgedLength)))
    }

    /// Whether full-width marks or words were left out of `found`, whose value could start at `start`.
    private static func isCut(_ found: Assignment, from start: Int, in source: NSString) -> Bool {
        if found.range.location > start, isWide(source.character(at: start)) { return true }
        var end = NSMaxRange(found.range)
        while end < source.length, isClosing(source.character(at: end), isEscaped: found.isEscaped) { end += 1 }
        return !found.isQuoted && end < source.length && isWide(source.character(at: end))
    }

    /// Whether `found`, which is no secret alone, can be the start of one that goes on after a full-width mark.
    private static func isPart(
        _ found: Assignment, of longer: Assignment, isWideSign: Bool, in source: NSString
    ) -> Bool {
        let value = judged(found, in: source)
        guard !matches(onlyMasked, value), !matches(absolutePath, value) else { return false }
        guard found.range.length < shortest(found.secrecy) || !hasSecretShape(value, found) else { return false }
        // A sentence after a short word is more likely than a key with full-width marks, but not than a password.
        return (found.secrecy == .password && !isWideSign)
            || (!isSentence(longer, in: source) && !judged(longer, in: source).contains(maskStart))
    }

    /// Whether the value starts with a Korean or Chinese word.
    private static func startsWithWord(_ found: Assignment, in source: NSString) -> Bool {
        judged(found, in: source).utf16.first { !isWidePunctuation($0) }.map(isWide) ?? false
    }

    /// Korean or Chinese words, with nothing between them that is long enough to be a secret.
    private static func isSentence(_ found: Assignment, in source: NSString) -> Bool {
        let characters = judged(found, in: source).utf16.drop(while: isWidePunctuation)
        guard let first = characters.first else { return false }
        let isPlain = characters.split(whereSeparator: isWide).contains { $0.count >= shortest(found.secrecy) }
        return !isPlain && (isWide(first) || characters.count(where: isWide) * 2 > characters.count)
    }

    private static func isLiteral(_ found: Assignment, in source: NSString) -> Bool {
        guard found.range.length >= shortest(found.secrecy) else { return false }
        let value = judged(found, in: source)
        if value.contains(maskStart) { return !matches(onlyMasked, value) && !value.contains("://") }
        guard hasSecretShape(value, found), !matches(variable, value) else { return false }
        if !found.isQuoted, matches(found.context == .code ? codeCall : call, value) { return false }
        if matches(absolutePath, value) { return false }
        let isSetting = found.context == .setting
        if found.secrecy == .password {
            if found.isQuoted { return isSetting || !matches(dottedWords, value) }
            return !isExpression(value, found, in: source)
        }
        if matches(relativePath, value) || (hasFewDigits(value) && matches(dottedWords, value)) { return false }
        if found.isQuoted {
            return found.secrecy != .key || isSetting || !hasFewDigits(value) || !matches(words, value)
        }
        return !isExpression(value, found, in: source)
    }

    private static func hasSecretShape(_ value: String, _ found: Assignment) -> Bool {
        let hasDigit = value.utf8.contains { (0x30...0x39).contains($0) }
        guard found.secrecy == .password else {
            return hasDigit && value.utf8.contains { (0x41...0x5A).contains($0 & 0xDF) }
        }
        // «reset-password» in source code is a route or a message id.
        let symbols = found.context == .setting ? "!@#$%^&*+?~=-" : "!@#$%^&*+?~"
        return hasDigit || value.contains { symbols.contains($0) }
    }

    /// An unquoted value that source code would read as a name.
    private static func isExpression(_ value: String, _ found: Assignment, in source: NSString) -> Bool {
        guard !found.isQuoted, found.context != .setting else { return false }
        if found.context == .code, matches(dottedName, value) { return true }
        let end = NSMaxRange(found.range)
        let endsStatement = end < source.length && [comma, semicolon].contains(source.character(at: end))
        if matches(dottedConstant, value) || (endsStatement && matches(secretConstant, value)) { return true }
        if found.secrecy == .password {
            // «hunter2pass» looks like a name too, so ask for two joined words.
            return endsStatement && matches(joinedWords, value) && matches(identifier, value)
        }
        return (endsStatement || found.context == .code) && hasFewDigits(value) && matches(identifier, value)
    }

    private static func hasFewDigits(_ value: String) -> Bool {
        value.utf8.count { (0x30...0x39).contains($0) } * 3 <= value.utf8.count
    }

    private static func matches(_ pattern: NSRegularExpression, _ value: String) -> Bool {
        pattern.firstMatch(in: value, options: .anchored, range: span(0, value.utf16.count)) != nil
    }

    /// Words with few digits between them, unlike a random value: `nextToken2`, `server1`, `privkey`.
    private static let word = "(?:(?:[A-Z]?[a-z]{2,}+|[A-Z]{2,5}+(?![A-Z0-9])|v(?=[0-9]))(?:[0-9]{1,5}+)?+)"
    private static let segment = "(?:" + word + "|[0-9]{1,4}+(?![A-Za-z0-9]))(?:[_-]*+(?:" + word
        + "|(?<=[_-])[0-9]{1,4}+(?![A-Za-z0-9])))*+"

    private static let identifier = rx("_*+(?:" + segment + #")\z"#)
    private static let joinedWords = rx("[A-Za-z0-9]*?(?:_|[a-z0-9][A-Z])")
    private static let words = rx("(?:" + segment + ")(?:[.:/](?:" + segment + #"))*+\z"#)
    private static let dottedWords = rx("(?:" + segment + #")(?:\.(?:"# + segment + #")){2,}+\z"#)
    private static let dottedName = rx("_*+(?:" + segment + #")(?:[?!]?\.(?:"# + segment + #"))++[?!]?\z"#)
    /// The words of `S3_API_KEY_V2` or `HS256_SECRET`, with few digits, unlike a random value.
    private static let capitals = "(?:(?:AES|SHA|RSA|ED|HS|RS|ES|P|X)[0-9]{3,5}+|[A-Z]++[0-9]{0,2}+)(?![A-Z0-9])"
        + "(?:_(?:[A-Z]++[0-9]{0,2}+|[0-9]{1,4}+)(?![A-Z0-9]))++"
    private static let dottedConstant = rx(#"(?:[A-Za-z_][A-Za-z0-9_]*+[?!]?\.)++_*+"# + capitals + #"[?!]?\z"#)
    private static let secretConstant = rx(capitals + "(?<=_(?:KEY|SECRET|TOKEN|PASSWORD)(?:_V?[0-9]{1,2})?)" + #"\z"#)
    private static let relativePath = rx(#"(?:~|\.{1,2})/|arn:[a-z-]+:|"# + "(?:" + segment + #")(?:[./](?:"# + segment
        + #"))*+(?<=/[^/]{1,100})\z"#)
    private static let absolutePath = rx(#"(?:/\.?(?:"# + segment + #")(?:\.(?:"# + segment + #"))*+)++/?\z"#)

    /// Variables, templates, placeholders and patterns.
    private static let variable = rx(
        #"\$\{|\$\(|\$[A-Za-z_][A-Za-z0-9_]*+(?=[/:.]|\z)|\$[A-Z_]{2,}+(?![a-z0-9])|%[A-Za-z_][A-Za-z0-9_]*+%"#
            + #"|(?:process|import\.meta)\.env\.[A-Za-z_]"#
            + #"|%\(|[*&][A-Za-z_][A-Za-z0-9_]*+\z|[`\\]|\{[^}]*\}|<[^>]*>|\[[^\]]*\]|\([^)]*\)"#
            + #"|.*?(?:\$\{[^}]*\}|\$\([^)]*\)|\\\(|#\{[^}]*\})"#)
    private static let onlyMasked = rx(#"\[REDACTED_[A-Z_]+(?:\][;,)\]}>"'`]*)?\z"#)
    /// `Secret123(x` can be a password, so digits end the name of a call where the value is not surely code.
    private static let call = rx(#"[A-Za-z_][A-Za-z_.]*+[(\[]|[A-Za-z_][A-Za-z0-9_.]*+[(\[]["'`)]"#)
    private static let codeCall = rx(#"[A-Za-z_][A-Za-z0-9_.?!]*+[(\[]"#)

    // MARK: Characters

    private static let doubleQuote = UInt16(UInt8(ascii: "\""))
    private static let singleQuote = UInt16(UInt8(ascii: "'"))
    private static let backslash = UInt16(UInt8(ascii: "\\"))
    private static let comma = UInt16(UInt8(ascii: ","))
    private static let semicolon = UInt16(UInt8(ascii: ";"))
    private static let escape: UInt16 = 0x1B
    private static let lineBreakLetters = Set("nrt".utf16)
    private static let quotes = Set("\"'`".utf16)
    private static let closing = Set(";,)]}>".utf16)
    private static let sentenceMarks = Set(".,;:!?".utf16)
    private static let wideSpace: UInt16 = 0x3000
    private static let closingMarks = Dictionary(
        uniqueKeysWithValues: zip("「『【（《〈〔［｛".utf16, "」』】）》〉〕］｝".utf16))

    private static func isSpace(_ character: UInt16) -> Bool {
        character == 0x20 || (0x09...0x0D).contains(character)
    }

    private static func isWide(_ character: UInt16) -> Bool {
        // Runs for each character of a value: nothing below the first Hangul jamo is wide.
        character >= 0x1100 && TokenEstimate.Script(character) != .other
    }

    private static func isWidePunctuation(_ character: UInt16) -> Bool {
        guard isWide(character), let scalar = Unicode.Scalar(character) else { return false }
        return !CharacterSet.alphanumerics.contains(scalar)
    }

    private static func isLetterOrDigit(_ character: UInt16) -> Bool {
        isLetter(character) || (0x30...0x39).contains(character)
    }

    private static func isLetter(_ character: UInt16) -> Bool {
        // The mask drops the high byte, so 비 (U+BE44) would read as a D.
        (0x41...0x5A).contains(character & 0xDF) && !isWide(character)
    }

    private static func span(_ start: Int, _ end: Int) -> NSRange {
        NSRange(location: start, length: end - start)
    }
}
