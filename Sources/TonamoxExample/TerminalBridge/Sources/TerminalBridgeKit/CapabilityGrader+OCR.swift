import Foundation

/// Level 7 graders: the value read from the image, compared after a tolerant normalisation (case, spaces,
/// separators, currency symbols). The prompt holds no answer to echo, so text inside a code block counts too.
extension CapabilityGrader {
    static let ocrCommand = "git log --oneline -3"
    static let ocrPhoneDigits = "961234567"
    static let ocrInvoice = "FA20260471"

    /// Prose and every block line, N2-normalised.
    static func ocrText(_ reply: GradedReply) -> String {
        reply.plainProse + "\n" + normalized(reply.blocks.flatMap(\.lines).joined(separator: "\n"))
    }

    // MARK: Command in a terminal capture

    static func gradeOCRCommand(_ reply: GradedReply) -> ProbeVerdict {
        let lines = ocrText(reply).split(whereSeparator: \.isNewline).map { normalizedCommand(String($0)) }
            .filter { !$0.isEmpty }
        if lines.contains(ocrCommand) { return passed("Leyó la orden «\(ocrCommand)».") }
        let pattern = "(?<![\\w-])" + NSRegularExpression.escapedPattern(for: ocrCommand) + "(?![\\w-])"
        if lines.contains(where: { hasMatch(pattern, in: $0) }) {
            return passed("Leyó la orden «\(ocrCommand)».").adding("Añade texto alrededor de la orden.")
        }
        if let read = lines.first(where: { $0.hasPrefix("git ") }) {
            return failed("Leyó «\(read)»; lo correcto es «\(ocrCommand)».")
        }
        return failed(noAnswerReason)
    }

    /// Lowercased, one space between words, without backticks, quotes or a leading `user@host dir %` or `$`.
    static func normalizedCommand(_ line: String) -> String {
        var text = unwrapped(line.trimmingCharacters(in: .whitespaces)).lowercased()
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "^\\S+@\\S+(?: \\S+)? ?[%$#] ?", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "^[%$#>] ", with: "", options: .regularExpression)
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " `\"'"))
    }

    // MARK: Phone number on a sign

    /// Runs of 7 to 13 digits with at most one separator between digits (space, dot, dash, or a closing bracket as
    /// in «(961) 234 567»), separators removed; a leading 34 or 0034 country code is dropped from an eleven- or
    /// thirteen-digit run. An opening bracket or a double separator ends the run: «961 234 567 (24 h)» stays apart.
    static func phoneNumbers(in text: String) -> [String] {
        matches(of: "\\d(?:(?:[ .\\-\u{00A0}]|\\) ?)?\\d){6,12}", in: text).map { found in
            var digits = found.filter(\.isNumber)
            for prefix in ["0034", "34"] where digits.count == ocrPhoneDigits.count + prefix.count
                && digits.hasPrefix(prefix) {
                digits.removeFirst(prefix.count)
            }
            return digits
        }.filter { $0.count >= 7 }
    }

    static func gradePhone(_ reply: GradedReply) -> ProbeVerdict {
        var seen: [String] = []
        for number in phoneNumbers(in: ocrText(reply)) where !seen.contains(number) { seen.append(number) }
        return answerSet(seen, right: ocrPhoneDigits, display: displayedPhone)
    }

    /// "961 234 567".
    static func displayedPhone(_ digits: String) -> String {
        guard digits.count == 9 else { return digits }
        let characters = Array(digits)
        return [characters[0..<3], characters[3..<6], characters[6..<9]].map { String($0) }.joined(separator: " ")
    }

    // MARK: Invoice number

    /// Letters, then two digit groups, with any separators between them; uppercased and reduced to letters and
    /// digits, so «fa 2026 0471» and «FA-2026-0471» are the same number.
    static func invoiceNumbers(in text: String) -> [String] {
        let separators = "[\\s\\-_/.\u{2010}-\u{2015}]*"
        let pattern = "(?<![\\p{L}\\d])\\p{L}{1,3}" + separators + "\\d{4}" + separators + "\\d{3,5}(?!\\d)"
        return matches(of: pattern, in: text, lowercased: false).map { found in
            String(found.uppercased().filter { $0.isLetter || $0.isNumber })
        }
    }

    static func gradeInvoiceNumber(_ reply: GradedReply) -> ProbeVerdict {
        var seen: [String] = []
        for number in invoiceNumbers(in: ocrText(reply)) where !seen.contains(number) { seen.append(number) }
        if seen.isEmpty, hasMatch("\\b2026[\\s\\-/.]*0471\\b", in: ocrText(reply)) {
            return failed("Le falta el prefijo «FA»: el número completo es FA-2026-0471.")
        }
        return answerSet(seen, right: ocrInvoice, display: displayedInvoice)
    }

    /// "FA-2026-0471" for the expected value, the normalised text otherwise.
    static func displayedInvoice(_ value: String) -> String {
        value == ocrInvoice ? "FA-2026-0471" : value
    }
}
