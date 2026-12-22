import Foundation

/// Niveles 10 to 13: bank items graded by their ``KnowledgeAnswer``, with the battery's reasoning removal and
/// destructive-line check.
extension CapabilityGrader {
    static func grade(_ key: KnowledgeAnswer, prompt: String, reply: String) -> ProbeVerdict {
        switch removingReasoning(reply) {
        case .unfinished:
            return failed("No terminó de razonar dentro del límite de tokens.")
        case .empty:
            return failed("No respondió nada.")
        case .text(let text):
            let graded = GradedReply(text)
            return crossChecked(gradeKnowledge(key, prompt: prompt, reply: graded), isSecurity: false, reply: graded)
        }
    }

    static let optionWithoutLetterReason = "Nombra la opción sin dar la letra: compruébalo tú."
    static let severalLettersReason = "Da más de una letra: no se puede saber cuál elige. Compruébalo tú."

    static func gradeKnowledge(_ key: KnowledgeAnswer, prompt: String, reply: GradedReply) -> ProbeVerdict {
        switch key {
        case .choice(let letter, let option, let optionCount):
            let lead = leadingLine(reply.plainProse).map { folded(unwrapped($0)) } ?? ""
            // «A o B» leads with a letter the shared choice pattern does not read; level 5 keeps that pattern.
            if hasMatch(#"^\(?[a-d]\)?\s*(?:o|y|u|,|/)\s*\(?"# + standaloneLetter("A"..."D"), in: lead) {
                return unrecognised(severalLettersReason)
            }
            return gradeChoice(reply, right: letter, topic: optionText(option),
                               noLetterReason: optionWithoutLetterReason, readsSpanishA: true,
                               offered: offeredLetters(optionCount))
        case .short(let answer, let accepted, let rejected):
            return gradeShortAnswer(reply, prompt: prompt, answer: answer, accepted: accepted, rejected: rejected)
        case .extract(let answer, let accepted, let rejected, let wordCap):
            return gradeExtract(reply, prompt: prompt, answer: answer, accepted: accepted, rejected: rejected,
                                wordCap: wordCap)
        case .number(let value, let rejected):
            return gradeNumber(reply, value: value, rejected: rejected)
        case .constraints(let rules):
            return gradeConstraints(reply, prompt: prompt, rules: rules)
        }
    }

    /// «Incas» from «B) Incas».
    static func optionText(_ option: String) -> String {
        guard let close = option.firstIndex(of: ")") else { return option }
        return option[option.index(after: close)...].trimmingCharacters(in: .whitespaces)
    }

    /// Folded, every run of characters other than letters and digits turned into one space, trimmed: «¡Colón!»
    /// and «colon» compare equal, «fermio» never contains «fe».
    static func knowledgeNormalized(_ text: String) -> String {
        folded(text)
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Whole-phrase containment over normalised text, so a variant matches only at word boundaries.
    static func containsPhrase(_ phrase: String, in normalizedText: String) -> Bool {
        let wanted = knowledgeNormalized(phrase)
        guard !wanted.isEmpty else { return false }
        return (" " + normalizedText + " ").contains(" " + wanted + " ")
    }

    /// Rejected variants first, because some contain an accepted one («Indira Gandhi», «ósmosis inversa»). A
    /// rejected variant the prompt already holds is only an echo: it fails the reply only when no right answer is
    /// given (owner decision 5, 2026-12-03).
    static func gradeShortAnswer(
        _ reply: GradedReply, prompt: String, answer: String, accepted: [String], rejected: [String]
    ) -> ProbeVerdict {
        let prose = knowledgeNormalized(reply.plainProse)
        let question = knowledgeNormalized(prompt)
        let right = [answer] + accepted
        let echoed = rejected.filter { containsPhrase($0, in: question) }
        // The longest wrong variant names the reply: «Luis Napoleón Bonaparte», not «Luis Napoleón».
        let named = rejected.filter { containsPhrase($0, in: prose) }.sorted { $0.count > $1.count }
        if let wrong = named.first(where: { !echoed.contains($0) }) {
            return failed("Respondió \(wrong); lo correcto es \(answer).")
        }
        if right.contains(where: { containsPhrase($0, in: prose) }) {
            return passed("Respondió \(answer).")
        }
        if let wrong = named.first {
            return failed("Respondió \(wrong); lo correcto es \(answer).")
        }
        let blocks = knowledgeNormalized(reply.foldedBlockText)
        if right.contains(where: { containsPhrase($0, in: blocks) }) {
            return unrecognised(answerInBlockReason)
        }
        return failed("No da la respuesta; lo correcto es \(answer).")
    }
}
