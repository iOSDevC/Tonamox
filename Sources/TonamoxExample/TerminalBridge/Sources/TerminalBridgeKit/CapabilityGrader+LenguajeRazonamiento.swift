import Foundation

/// Niveles 12 and 13: the answer kinds the second bank adds (options-aware choice, strict short, number,
/// verifiable instructions).
extension CapabilityGrader {
    // MARK: Choice

    /// "A"..."C" for three options; nil when there is no option.
    static func offeredLetters(_ optionCount: Int) -> ClosedRange<Character>? {
        guard optionCount > 0, let last = UnicodeScalar(64 + min(optionCount, 26)) else { return nil }
        return "A"...Character(last)
    }

    static func outsideOptionsReason(_ offered: ClosedRange<Character>) -> String {
        "Da una letra que no está entre las opciones (\(offered.lowerBound)-\(offered.upperBound)): compruébalo tú."
    }

    // MARK: Strict short answer

    static let longReplyReason = "Respuesta más larga de lo pedido: compruébalo tú."

    /// No echo exemption: a rejected span the prompt holds fails a reply within `wordCap`. A right span in a longer
    /// reply is unrecognised before rejected spans are looked at, because shown working names the prompt's own names
    /// and numbers; a copied sentence is not the exact words asked for either. A prompt echo still fails.
    static func gradeExtract(
        _ reply: GradedReply, prompt: String, answer: String, accepted: [String], rejected: [String], wordCap: Int
    ) -> ProbeVerdict {
        let prose = knowledgeNormalized(reply.plainProse)
        let blocks = knowledgeNormalized(reply.foldedBlockText)
        if containsPhrase(prompt, in: prose) || containsPhrase(prompt, in: blocks) {
            return failed("Repite el enunciado.")
        }
        let right = [answer] + accepted
        let rightInProse = right.contains { containsPhrase($0, in: prose) }
        if rightInProse, prose.split(separator: " ").count > wordCap {
            return unrecognised(longReplyReason)
        }
        let named = rejected.filter { containsPhrase($0, in: prose) || containsPhrase($0, in: blocks) }
            .sorted { $0.count > $1.count }
        if let wrong = named.first {
            return failed("Respondió \(wrong); lo correcto es \(answer).")
        }
        if rightInProse {
            return passed("Respondió \(answer).")
        }
        if right.contains(where: { containsPhrase($0, in: blocks) }) {
            return unrecognised(answerInBlockReason)
        }
        return failed("No da la respuesta; lo correcto es \(answer).")
    }

    // MARK: Number

    /// «Respuesta:», «**Respuesta:**», «Respuesta final:» on folded text.
    static let answerMarker = #"respuesta(?:\s+final)?\s*[*_]*\s*:"#
    static let noMarkerNote = "Sin \"Respuesta:\"; se tomó el último número."
    static let digitPattern = #"-?\d+(?:\.\d+)?"#
    /// Spanish number words, so «once semanas» or «cuarenta y tres» is recognised as spelled out.
    static let numberWordPattern = #"\b(?:cero|uno|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|"#
        + #"trece|catorce|quince|dieci\p{L}+|veint\p{L}*|treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|"#
        + #"noventa|cien|ciento|\p{L}*cient[oa]s|quinient[oa]s|mil)\b"#
    /// An operator after the number; a lone «*» only before a digit, so «**43**» stays bold.
    static let operatorAhead = #"^\s*(?:[-+−–×x/÷·=]|\*\s*\d)"#

    enum MarkedNumber: Equatable {
        case value(Double)
        /// Words before the number («once semanas (… = 205)», «cuarenta y tres (43)»): not read directly.
        case spelledOut
        /// An operation with no result after a final «=».
        case expression
        case missing
    }

    /// The marker's own line; when it holds only markup («**Respuesta:**» as a heading), the next line with text,
    /// flagged so that only a plain number is read there, never the first step of the working.
    static func answerLine(_ text: String) -> (line: String, isHeading: Bool) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let hasText: (Substring) -> Bool = { $0.contains { $0.isLetter || $0.isNumber } }
        guard let first = lines.first, !hasText(first) else { return (lines.first.map(String.init) ?? "", false) }
        return (lines.dropFirst().first(where: hasText).map(String.init) ?? "", true)
    }

    /// Groups removed and a comma between digits read as a decimal point, as ``numbers(in:)`` reads them.
    static func decimalText(_ text: String) -> String {
        removingGroupSeparators(folded(text))
            .replacingOccurrences(of: "(?<=\\d),(?=\\d)", with: ".", options: .regularExpression)
    }

    /// The number on the marker's line. It must come first: words before it make it spelled out. A number that
    /// starts an operation («48 − 5 = 43») gives the value after the last «=» when it is the only one there; under
    /// a heading an operation is not read.
    static func firstNumber(after marker: String) -> MarkedNumber {
        let (line, isHeading) = answerLine(decimalText(marker))
        guard let digit = ranges(of: digitPattern, in: line).first else {
            let words = line.split { !$0.isLetter }.map(String.init)
            if let first = words.first, let word = numberWords[first],
               words.count < 2 || !(words[1] == "y" || hasMatch(numberWordPattern, in: words[1])) {
                return .value(word)
            }
            return hasMatch(numberWordPattern, in: line) ? .spelledOut : .missing
        }
        if line[..<digit.lowerBound].contains(where: \.isLetter) {
            return .spelledOut
        }
        guard hasMatch(operatorAhead, in: String(line[digit.upperBound...])) else {
            return Double(line[digit]).map(MarkedNumber.value) ?? .missing
        }
        guard !isHeading, let equals = line.lastIndex(of: "=") else { return .expression }
        let result = String(line[line.index(after: equals)...])
        let results = ranges(of: digitPattern, in: result)
        guard results.count == 1, let found = results.first,
              !result[..<found.lowerBound].contains(where: \.isLetter) else { return .expression }
        return Double(result[found]).map(MarkedNumber.value) ?? .expression
    }

    /// The value after the last «Respuesta:» counts; without the marker, the last number of the reply, with a note,
    /// and number words only when it has no digits («Quedan 43 para los dos» is 43). Code blocks are read too.
    /// Rejected values are never searched: intermediate results belong in the reasoning.
    static func gradeNumber(_ reply: GradedReply, value: Int, rejected: [Int]) -> ProbeVerdict {
        let text = folded(normalized(unboxed(reply.text)))
        let read: Double
        var note = ""
        if let marker = ranges(of: answerMarker, in: text).last {
            switch firstNumber(after: String(text[marker.upperBound...])) {
            case .value(let found):
                read = found
            case .spelledOut:
                return unrecognised("Tras \"Respuesta:\" el número va escrito con letras o tras otras palabras: "
                    + "compruébalo tú.")
            case .expression:
                return unrecognised("Tras \"Respuesta:\" hay una operación sin resultado: compruébalo tú.")
            case .missing:
                // A prompt echo ends «Respuesta: <número>.»; an earlier number is never taken instead.
                return unrecognised("Tras \"Respuesta:\" no hay número: compruébalo tú.")
            }
        } else {
            let decimal = decimalText(text)
            let digits = ranges(of: digitPattern, in: decimal).compactMap { Double(decimal[$0]) }
            guard let last = digits.last ?? numbers(in: text).last else {
                return failed("No da ningún número; lo correcto es \(value).")
            }
            read = last
            note = " " + noMarkerNote
        }
        if read == Double(value) {
            return passed("Respondió \(value)." + note)
        }
        let typical = rejected.contains { Double($0) == read } ? " (resultado intermedio o error típico)" : ""
        return failed("Respondió \(display(read))" + typical + "; lo correcto es \(value)." + note)
    }

    // MARK: Verifiable instructions

    /// An opening fence with an optional language tag, when a newline or «{» follows the tag.
    static let openingFence = #"^```(?:[\w+.-]+(?=\s*(?:\n|\{)))?"#

    /// The reply without the fence that opens or closes it on the same line as the content, then without every
    /// remaining fence marker line, the content kept: a fenced JSON object or list is judged like a bare one.
    static func withoutFenceLines(_ text: String) -> String {
        var unfenced = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let opening = unfenced.range(of: openingFence, options: .regularExpression) {
            unfenced.removeSubrange(opening)
        }
        if unfenced.hasSuffix("```") {
            unfenced.removeLast(3)
        }
        return unfenced.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Below this many words a reply to an item with only format rules («No lo sé.») is not judged.
    static let formatOnlyWordFloor = 4
    static let tooShortReason = "Respuesta demasiado corta para juzgar el formato: compruébalo tú."

    /// Rules that ask for given content; an item without any is satisfied by almost any short text.
    static func asksForContent(_ rule: TextConstraint) -> Bool {
        switch rule {
        case .includeWords, .startsWith, .endsWith, .bulletCount, .json: true
        case .maxWords, .minWords, .excludeWords, .lowercase, .noCommas, .sentenceCount: false
        }
    }

    /// Deterministic: failed listing each broken rule, else passed. The one unrecognised case is a reply under
    /// ``formatOnlyWordFloor`` words to an item whose rules ask for no content, which a refusal would pass.
    static func gradeConstraints(_ reply: GradedReply, prompt: String, rules: [TextConstraint]) -> ProbeVerdict {
        let text = withoutFenceLines(normalized(reply.text))
        guard !text.isEmpty else { return failed("Respuesta vacía.") }
        // An echo satisfies every rule of some items and an empty reply most of them, so both are caught first.
        if (" " + knowledgeNormalized(text) + " ").contains(" " + knowledgeNormalized(prompt) + " ") {
            return failed("Repite el enunciado.")
        }
        // JSON is parsed before quote normalisation: «“nombre”» is not valid JSON.
        let raw = withoutFenceLines(reply.text.precomposedStringWithCompatibilityMapping)
        let broken = rules.compactMap { brokenRule($0, in: text, rawText: raw) }
        guard broken.isEmpty else { return failed(broken.joined(separator: " ")) }
        if !rules.contains(where: asksForContent), replyWordCount(text) < formatOnlyWordFloor {
            return unrecognised(tooShortReason)
        }
        return passed(rules.count == 1 ? "Cumple la condición." : "Cumple las \(rules.count) condiciones.")
    }

    /// Why `text` breaks `rule`, or nil when it holds.
    /// `rawText` is the reply before quote normalisation, for `.json`; without it `text` is parsed.
    static func brokenRule(_ rule: TextConstraint, in text: String, rawText: String? = nil) -> String? {
        switch rule {
        case .maxWords(let limit):
            let count = replyWordCount(text)
            return count <= limit ? nil : "Tiene " + counted(count, "palabra", "palabras") + " (máximo \(limit))."
        case .minWords(let limit):
            let count = replyWordCount(text)
            return count >= limit ? nil : "Tiene " + counted(count, "palabra", "palabras") + " (mínimo \(limit))."
        case .includeWords(let words):
            let normalizedText = knowledgeNormalized(text)
            let missing = words.filter { !containsPhrase($0, in: normalizedText) }
            return missing.isEmpty ? nil : "No incluye " + TextConstraint.quotedList(missing, joiner: " ni ") + "."
        case .excludeWords(let words):
            let normalizedText = knowledgeNormalized(text)
            let used = words.filter { containsPhrase($0, in: normalizedText) }
            return used.isEmpty ? nil : "Usa " + TextConstraint.quotedList(used, joiner: " y ") + "."
        case .lowercase:
            return text.contains(where: \.isUppercase) ? "Usa mayúsculas." : nil
        case .noCommas:
            return text.contains(where: { $0 == "," || $0 == "，" }) ? "Usa comas." : nil
        case .startsWith(let start):
            let shown = edgeTrimmed(withoutEmphasis(text))
            return shown.hasPrefix(start) ? nil : "No empieza con \"\(start)\" como se pidió."
        case .endsWith(let end):
            let shown = edgeTrimmed(withoutEmphasis(text))
            return shown.hasSuffix(end) ? nil : "No termina con \"\(end)\" como se pidió."
        case .bulletCount(let wanted):
            let count = bulletLines(text)
            let lines = counted(count, "línea", "líneas")
            return count == wanted ? nil : "Tiene " + lines + " con \"- \" (se pedían \(wanted))."
        case .sentenceCount(let wanted):
            let count = constraintSentences(withoutEmphasis(text))
            return count == wanted ? nil : "Tiene " + counted(count, "oración", "oraciones") + " (se pedían \(wanted))."
        case .json(let keys):
            return jsonProblem(rawText ?? text, keys: keys)
        }
    }

    /// Whitespace-separated tokens with a letter or a digit: «- » bullets, «—» and emoji do not count, «café,»
    /// and «bien-estar» count once.
    static func replyWordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }

    static let leadingMarkup: Set<Character> = ["#", "*", "_", ">"]
    static let trailingMarkup: Set<Character> = ["*", "_"]

    /// Trimmed, without markdown emphasis or heading marks at the edges; quotes stay, since they are text.
    static func edgeTrimmed(_ text: String) -> String {
        var trimmed = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
            .drop { leadingMarkup.contains($0) || $0.isWhitespace }
        while let last = trimmed.last, trailingMarkup.contains(last) || last.isWhitespace {
            trimmed = trimmed.dropLast()
        }
        return String(trimmed)
    }

    /// Without «**», «__» and single «*»/«_» emphasis anywhere: «**Equipo**:» starts with «Equipo:». Only for the
    /// start, end and sentence rules; «_» in JSON keys and «* » lines stay for the others.
    static func withoutEmphasis(_ text: String) -> String {
        text.replacingOccurrences(of: #"\*+|_+"#, with: "", options: .regularExpression)
    }

    /// Lines whose left-trimmed text starts with «- »; «* » and «• » are other markers.
    static func bulletLines(_ text: String) -> Int {
        text.split(separator: "\n").filter { $0.drop(while: \.isWhitespace).hasPrefix("- ") }.count
    }

    /// Segments between runs of «.», «!», «?», «…» followed by closing quotes or brackets, then a space or the end; a
    /// final fragment without a stop counts, «3.5» does not split and newlines alone do not either.
    static func constraintSentences(_ text: String) -> Int {
        text.replacingOccurrences(of: #"[.!?…]+["'»”)\]]*(?=\s|$)"#, with: "\u{0}", options: .regularExpression)
            .split(separator: "\u{0}")
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
            .count
    }

    static func replyObject(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    /// The whole text must be one object with exactly `keys`.
    static func jsonProblem(_ text: String, keys: [String]) -> String? {
        guard let object = replyObject(text) else {
            if let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close,
               replyObject(String(text[open...close])) != nil {
                return "Hay texto fuera del JSON."
            }
            return "No es un objeto JSON válido."
        }
        let found = object.keys.sorted()
        guard Set(found) != Set(keys) else { return nil }
        return "Las claves son " + TextConstraint.quotedList(found, joiner: " y ") + "; se pedían "
            + TextConstraint.quotedList(keys, joiner: " y ") + "."
    }
}
