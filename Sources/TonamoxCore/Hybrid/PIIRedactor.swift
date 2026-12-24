import Foundation

/// Redacts obvious secrets / PII from text before it leaves the device — a
/// best-effort privacy backstop (not a guarantee). Patterns ask for distinctive
/// prefixes/formats, because the security domain routinely sends source code. A
/// long literal assigned to an upper-case `…_KEY` or `…_PASSWORD` is still masked there.
public struct PIIRedactor: Sendable {
    public struct Result: Sendable {
        public let redacted: String
        public let count: Int
    }

    public init() {}

    private static func rx(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are static and known-valid.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// After an escaped line break (`\n` in JSON) or a terminal colour code, whose letter is not part of the next word.
    /// The second lookbehind is slow, so the first one leaves it out of most positions.
    private static let escapeEnd = #"(?:(?<=\\[nrt])|(?<=[\[0-9]m)(?<=\[[0-9;]{0,12}m))"#
    /// Not `\b`, for which Korean and Chinese characters are part of the word.
    static let wordStart = "(?:(?<![A-Za-z0-9_])|" + escapeEnd + ")"
    private static let wordEnd = "(?<=[A-Za-z0-9_])(?![A-Za-z0-9_])"

    /// Korean, Chinese and full-width characters, which can touch a secret with no space between them.
    private static let wide = #"\u1100-\u11FF\u2E80-\u30FF\u3130-\u318F\u31C0-\u9FFF\uA960-\uA97F\uAC00-\uD7FF"#
        + #"\uF900-\uFAFF\uFF00-\uFFEF"#
    private static let widePunctuation = "[[" + wide + #"]&&[^\p{L}\p{M}\p{N}]]"#

    private static let rules: [(NSRegularExpression, String)] = [
        // Before the email rule, which takes the password for the name of an address and can leave its start.
        (urlPassword, "$1:[REDACTED_PASSWORD]@"),
        // From the start of a word or where the last match ended; from every character it would take quadratic time.
        (rx(#"(?:(?<![A-Za-z0-9._%+-])|\G)(?!%[a-z]@)(?<!%\([^()\s]{1,60}\))[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, .caseInsensitive), "[REDACTED_EMAIL]"),
        (word(#"(?:sk|pk|rk)[-_][A-Za-z0-9]{16,}"#), "[REDACTED_KEY]"),                            // sk-…, pk_…
        (word(#"Bearer\s+[A-Za-z0-9._\-]{16,}"#), "Bearer [REDACTED_TOKEN]"),
        (word("xox[baprs]-[A-Za-z0-9-]{10,}"), "[REDACTED_TOKEN]"),                                // Slack
        (word("(?:AKIA|ASIA)[0-9A-Z]{16}"), "[REDACTED_KEY]"),                                     // AWS access key id
        (word("gh[posru]_[A-Za-z0-9]{20,}"), "[REDACTED_TOKEN]"),                                  // GitHub
        (rx(wordStart + #"github_pat_[A-Za-z0-9_]{20,}"#), "[REDACTED_TOKEN]"),
        (rx(wordStart + #"sk-(?:ant|proj|or|svcacct|admin)-[A-Za-z0-9_-]{16,}"#), "[REDACTED_KEY]"),
        (rx(wordStart + #"(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}"#), "[REDACTED_KEY]"),          // Stripe
        (rx(wordStart + #"AIza[A-Za-z0-9_-]{30,}"#), "[REDACTED_KEY]"),                            // Google
        (rx(wordStart + #"(?:xai-|gsk_)[A-Za-z0-9]{30,}"#), "[REDACTED_KEY]"),                     // xAI, Groq
        (rx(wordStart + #"tnx_[A-Za-z0-9_-]{30,}"#), "[REDACTED_KEY]"),                            // Tonamox server
        (rx(wordStart + #"hf_[A-Za-z0-9]{30,}"#), "[REDACTED_TOKEN]"),                             // Hugging Face
        (rx(wordStart + #"glpat-[A-Za-z0-9_-]{20,}"#), "[REDACTED_TOKEN]"),                        // GitLab
        (rx(wordStart + #"npm_[A-Za-z0-9]{36,}"#), "[REDACTED_TOKEN]"),
        // JWT, tried only near the start of a word: from every hyphen it would take quadratic time.
        (rx("(?<![A-Za-z0-9_-])(-{0,2}(?:[A-Za-z0-9_]{1,32}-){0,3}?)" + jwt), "$1[REDACTED_TOKEN]"),
        (rx(escapeEnd + jwt), "[REDACTED_TOKEN]"),
        // The AWS CLI writes these names in lower case and in camel case.
        (awsValue(name: "secret_?access_?key", value: "[A-Za-z0-9/+]{40}"), "$1[REDACTED_SECRET]"),
        (awsValue(name: "session_?token", value: "[A-Za-z0-9/+]{100,}+={0,2}+"), "$1[REDACTED_SECRET]"),
    ]

    private static let jwt = #"eyJ[A-Za-z0-9_-]{10,}+\.[A-Za-z0-9_-]{10,}+(?:\.[A-Za-z0-9_-]*+){1,3}"#

    /// The next `@`, the last of its word, is that of an email: a letter or digit before it, no port or path after it.
    private static let beforeEmail = #"(?=[^\s/"'<>]*[A-Za-z0-9._%+-]@"#
        + #"(?![A-Za-z0-9.-]++(?:(?::\d{1,5}+)?+/|:\d{1,5}+(?:[\s"'<>]|\z)))[^\s/"'<>@]*+(?:[\s/"'<>]|\z))"#

    /// `http://localhost:3000에서 …@…`: digits next to Korean or Chinese are a port only after a name that reads as a
    /// host in a web address. Anywhere else they can start a password.
    private static let portBeforeWords = #"(?=\d{1,5}["# + wide
        + #"])(?<=https?://(?:localhost|[A-Za-z0-9.-]{1,120}\.[A-Za-z0-9-]{1,63}):)"# + beforeEmail

    /// The password of `scheme://user:password@host`, unless it is a variable or a placeholder of a template.
    private static let urlPassword = rx(#"(://[^\s/:"'<>]*):"#
        + #"(?!\d{1,5}[?#])"# + "(?!" + portBeforeWords + ")"
        + #"(?!\[REDACTED_|\$\{|\$\(|\$[A-Z_]+@|\\\(|#?\{[^{}\s]*\}@|%[a-z]@|%\([^()\s]*\)s@)"#
        // A sentence can go on after the host, up to the `@` of an email.
        + "(?:" + beforeEmail + #"[^\s/"'<>]+?@(?=[A-Za-z0-9.-]+(?::\d{1,5})?"# + widePunctuation + #")|[^\s/"'<>]+@)"#)

    private static func awsValue(name: String, value: String) -> NSRegularExpression {
        rx("(" + name + #"\\{0,4}["']?[ \t]*(?:=>|[:=：＝])[ \t]*\\{0,4}["']?)"# + value + "(?![A-Za-z0-9/+=])",
           .caseInsensitive)
    }

    private static func word(_ pattern: String) -> NSRegularExpression {
        rx(wordStart + pattern + wordEnd, .caseInsensitive)
    }

    // MARK: Private keys

    private static let privateKeyPlaceholder = "[REDACTED_PRIVATE_KEY]"

    /// A run of base64 lines with its BEGIN and END markers, either of which a cut paste can have lost. A run without
    /// any marker matches too, so the search stays linear; only runs with a marker are replaced. The line limit keeps
    /// ICU below its stack limit, past which it reports no match at all.
    private static let privateKeyRun: NSRegularExpression = {
        let lineBreak = #"(?:[ \t"'`,>|+]*+(?:\r?\n|\\r|\\n))++[ \t"'`,>|]*+"#
        let separator = "(?:" + lineBreak + #"|[ \t]++)"#
        let markerName = "[A-Z0-9 ]{0,30}PRIVATE KEY(?: BLOCK)?-----)"
        let header = #"(?:Proc-Type|DEK-Info|Version|Comment|Hash|Charset|MessageID):[^\r\n\\]*+"#
        let line = #"[A-Za-z0-9+/]{16,}+={0,2}+"#
        let shortLine = #"[A-Za-z0-9+/]{1,15}+={0,2}+"#
        let lineEnd = #"(?=[ \t"'`,|]*+(?:[\r\n\\"# + wide + #"]|\z))"#
        let begin = "(-----BEGIN " + markerName
            + "(?:" + separator + #"\+?"# + header + ")*+" + separator
        // The lookahead leaves out the empty lines of a diff: a run of them would be read again from each one.
        let cutStart = #"(?<![^\n"'`])[ \t>|]*+(?=\+*+[A-Za-z0-9/])"# + shortLine + lineBreak
        let lastLine = "(?:" + lineBreak + shortLine + lineEnd + #"|[ \t]++"# + shortLine + #"(?=[ \t]++-----END))"#
        let checksum = lineBreak + #"\+?=[A-Za-z0-9+/]{4}"# + lineEnd
        return rx("(?:" + begin + "|" + cutStart + #"|(?<![A-Za-z0-9+/=_-])|(?<=\\n))"#
            + line + "(?:" + separator + line + "){0,20000}+(?:" + lastLine + ")?+(?:" + checksum + ")?+"
            + "(?:" + separator + #"\+?(-----END "# + markerName + ")?+")
    }()

    private static func redactPrivateKeys(_ text: String) -> Result {
        guard text.contains("PRIVATE KEY") else { return Result(redacted: text, count: 0) }
        let marked = privateKeyRun.matches(in: text, range: NSRange(text.startIndex..., in: text)).filter {
            $0.range(at: 1).location != NSNotFound || $0.range(at: 2).location != NSNotFound
        }
        let out = NSMutableString(string: text)
        for match in marked.reversed() {
            out.replaceCharacters(in: match.range, with: privateKeyPlaceholder)
        }
        return Result(redacted: out as String, count: marked.count)
    }

    private static func redactAllPrivateKeys(_ text: String) -> Result {
        guard text.contains("PRIVATE KEY") else { return Result(redacted: text, count: 0) }
        // Unusual prefixes go first: the plain pattern would take a long file name for the first line of the key.
        let named = PrefixedPrivateKey.redact(text, scope: .unusualPrefixes, placeholder: privateKeyPlaceholder)
        let plain = redactPrivateKeys(named.redacted)
        let rest = PrefixedPrivateKey.redact(plain.redacted, scope: .all, placeholder: privateKeyPlaceholder)
        return Result(redacted: rest.redacted, count: named.count + plain.count + rest.count)
    }

    /// Replace matches with placeholders; returns the redacted text and the count.
    public func redact(_ text: String) -> Result {
        let keys = Self.redactAllPrivateKeys(text)
        var out = keys.redacted
        var total = keys.count
        for (regex, replacement) in Self.rules {
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            let matches = regex.numberOfMatches(in: out, options: [], range: range)
            guard matches > 0 else { continue }
            total += matches
            out = regex.stringByReplacingMatches(in: out, options: [], range: range, withTemplate: replacement)
        }
        let secrets = SecretAssignment.redact(out, placeholder: "[REDACTED_SECRET]")
        return Result(redacted: secrets.redacted, count: total + secrets.count)
    }
}
