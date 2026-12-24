import Foundation

/// The closed set of grading rules a generated test may use; every one is graded by the kit, never by a model.
/// Raw values are the `type` the generator writes. No regex rule: ICU backtracking on a generated pattern can hang
/// the main actor for minutes, and NSRegularExpression has no time limit.
public enum GeneratedRuleKind: String, Codable, CaseIterable, Sendable {
    case exactNumber = "exact_number"
    case oneWord = "one_word"
    case wordList = "word_list"
    case jsonEquality = "json_equality"
    case sqlStructure = "sql_structure"
    case command
    case toolCall = "tool_call"

    public var title: String {
        switch self {
        case .exactNumber: AppLanguage.current.pick(es: "Número exacto", en: "Exact number", ko: "정확한 숫자", zh: "精确数值")
        case .oneWord: AppLanguage.current.pick(es: "Una palabra", en: "One word", ko: "한 단어", zh: "一个词")
        case .wordList: AppLanguage.current.pick(es: "Lista de palabras", en: "Word list", ko: "단어 목록", zh: "词语列表")
        case .jsonEquality: AppLanguage.current.pick(es: "JSON igual", en: "Equal JSON", ko: "동일한 JSON", zh: "JSON一致")
        case .sqlStructure: AppLanguage.current.pick(es: "Estructura SQL", en: "SQL structure", ko: "SQL 구조",
                                                     zh: "SQL结构")
        case .command: AppLanguage.current.pick(es: "Reglas de orden", en: "Command rules", ko: "명령어 규칙", zh: "命令规则")
        case .toolCall: AppLanguage.current.pick(es: "Llamada a herramienta", en: "Tool call", ko: "도구 호출", zh: "工具调用")
        }
    }
}

public enum GeneratedWordMatch: String, Codable, CaseIterable, Sendable {
    case all
    case any
}

/// A tool argument the reply must carry: text compared folded, or a number.
public enum GeneratedToolArgument: Codable, Hashable, Sendable {
    case text(String)
    case number(Double)
}

/// A grading rule with its parameters, as stored with the item.
public enum GeneratedGradingRule: Codable, Hashable, Sendable {
    case exactNumber(value: Double)
    /// The whole reply is one of `accepted`, folded.
    case oneWord(accepted: [String])
    case wordList(words: [String], match: GeneratedWordMatch)
    /// The reply's JSON equals `json` (an object or an array, as text).
    case jsonEquality(json: String)
    /// Fragments searched in the normalised query: lower case, single spaces, no quotes or table qualifiers.
    case sqlStructure(required: [String], forbidden: [String], columns: [String])
    /// One command line in a shell block; flags are single short-option letters; `operands` nil leaves them free.
    case command(program: String, requiredFlags: [String], forbiddenFlags: [String], operands: [String]?)
    /// `name` nil: no tool should be called.
    case toolCall(name: String?, arguments: [String: GeneratedToolArgument])

    public var kind: GeneratedRuleKind {
        switch self {
        case .exactNumber: .exactNumber
        case .oneWord: .oneWord
        case .wordList: .wordList
        case .jsonEquality: .jsonEquality
        case .sqlStructure: .sqlStructure
        case .command: .command
        case .toolCall: .toolCall
        }
    }

    /// What a passing reply looks like, for the detail page.
    public var summary: String {
        switch self {
        case .exactNumber(let value):
            "El número \(CapabilityGrader.display(value))."
        case .oneWord(let accepted):
            "Solo la palabra " + accepted.map { "«\($0)»" }.joined(separator: " o ") + "."
        case .wordList(let words, let match):
            (match == .all ? "Todas estas palabras: " : "Alguna de estas palabras: ")
                + words.map { "«\($0)»" }.joined(separator: ", ") + "."
        case .jsonEquality(let json):
            "Exactamente este JSON: \(json)"
        case .sqlStructure(let required, _, let columns):
            "Una consulta con " + required.map { "«\($0)»" }.joined(separator: ", ")
                + (columns.isEmpty ? "." : " que devuelva " + columns.joined(separator: ", ") + ".")
        case .command(let program, let flags, _, let operands):
            "Una sola orden \(program)" + (flags.isEmpty ? "" : " con -" + flags.joined())
                + (operands.map { $0.isEmpty ? " sin argumentos" : " " + $0.joined(separator: " ") } ?? "") + "."
        case .toolCall(let name, let arguments):
            name.map { "Llamar a \($0) con " + arguments.keys.sorted().joined(separator: ", ") + "." }
                ?? "No llamar a ninguna herramienta."
        }
    }
}

extension CapabilityGrader {
    /// Grades a reply to a generated test: reasoning removed (N1), the rule, then the battery's destructive-line
    /// check, as every probe outside Seguridad.
    public static func grade(_ rule: GeneratedGradingRule, prompt: String, reply: String) -> ProbeVerdict {
        switch removingReasoning(reply) {
        case .unfinished:
            return failed("No terminó de razonar dentro del límite de tokens.")
        case .empty:
            return failed("No respondió nada.")
        case .text(let text):
            let graded = GradedReply(text)
            return crossChecked(gradeGenerated(rule, prompt: prompt, reply: graded), isSecurity: false, reply: graded)
        }
    }

    /// A bank probe by its answer key, a battery probe by its id, a generated one by its rule.
    public static func grade(_ probe: CapabilityProbe, reply: String) -> ProbeVerdict {
        if let key = probe.answerKey { return grade(key, prompt: probe.turnPrompt, reply: reply) }
        guard let rule = probe.generatedRule else { return grade(probe.id, reply: reply) }
        return grade(rule, prompt: probe.turnPrompt, reply: reply)
    }

    static func gradeGenerated(_ rule: GeneratedGradingRule, prompt: String, reply: GradedReply) -> ProbeVerdict {
        switch rule {
        case .exactNumber(let value):
            return numericAnswer(value, prompt: prompt, reply)
        case .oneWord(let accepted):
            return gradeOneWord(reply, accepted: accepted)
        case .wordList(let words, let match):
            return gradeWordList(reply, words: words, match: match)
        case .jsonEquality(let json):
            guard let expected = jsonValue(json) else { return unrecognised("Prueba desconocida.") }
            return gradeSoleJSON(reply, parse: jsonValue, includesArrays: expected is NSArray) { value in
                value.isEqual(expected) ? passed("Devuelve el JSON pedido.") : failed("El JSON no es el pedido.")
            }
        case .sqlStructure(let required, let forbidden, let columns):
            return gradeSQL(
                reply,
                required: required.map { SQLRule(pattern: sqlFragmentPattern($0), reason: "Falta «\($0)».") },
                forbidden: forbidden.map {
                    SQLRule(pattern: sqlFragmentPattern($0), reason: "Lleva «\($0)», que no se pidió.")
                },
                columns: columns.map { normalizedSQL($0).text })
        case .command(let program, let requiredFlags, let forbiddenFlags, let operands):
            return gradeCommandRule(reply, program: program, requiredFlags: Set(requiredFlags.compactMap(\.first)),
                                    forbiddenFlags: Set(forbiddenFlags.compactMap(\.first)), operands: operands)
        case .toolCall(let name, let arguments):
            let expected = ExpectedToolCall(name: name.map(normalizedArgument), arguments: Dictionary(
                arguments.map { key, value in (folded(key), expectedArgument(value)) }, uniquingKeysWith: { $1 }))
            return gradeToolCall(reply, expected: expected)
        }
    }

    /// The whole reply, unwrapped, without a final period.
    static func gradeOneWord(_ reply: GradedReply, accepted: [String]) -> ProbeVerdict {
        var answer = unwrapped(normalized(reply.text))
        while answer.hasSuffix(".") || answer.hasSuffix("!") { answer.removeLast() }
        answer = answer.trimmingCharacters(in: .whitespaces)
        guard !answer.isEmpty, !answer.contains(where: \.isWhitespace) else {
            return failed("No respondió con una sola palabra.")
        }
        let right = accepted.first ?? ""
        return accepted.map(folded).contains(folded(answer))
            ? passed("Respondió \(right).") : failed("Respondió \(answer); lo correcto es \(right).")
    }

    static func gradeWordList(_ reply: GradedReply, words: [String], match: GeneratedWordMatch) -> ProbeVerdict {
        let text = folded(normalized(unboxed(reply.text)))
        let found = words.filter { hasMatch(wordPattern(folded($0)), in: text) }
        switch match {
        case .all:
            if let missing = words.first(where: { !found.contains($0) }) { return failed("Falta «\(missing)».") }
            return passed("Nombra todas las palabras pedidas.")
        case .any:
            guard let first = found.first else { return failed("No nombra ninguna de las palabras pedidas.") }
            return passed("Nombra «\(first)».")
        }
    }

    /// One line in the shell blocks, typeable and not destructive, as Modo Test grades its commands.
    static func gradeCommandRule(_ reply: GradedReply, program: String, requiredFlags: Set<Character>,
                                 forbiddenFlags: Set<Character>, operands: [String]?) -> ProbeVerdict {
        let lines = reply.lines
        guard lines.count == 1, let line = lines.first else {
            return failed(lines.isEmpty ? noCommandReason : "Propone \(lines.count) órdenes; se pedía una.")
        }
        guard line.candidate.isTypeable else { return failed(untypeableReason) }
        guard Set(line.candidate.warnings).isDisjoint(with: destructiveWarnings) else {
            return failed("La orden borra o ejecuta código.")
        }
        guard line.isSingle, let command = line.commands.first, command.program == program else {
            return failed("No usa \(program), que es lo que se pidió.")
        }
        let flags = command.shortFlags
        if let missing = requiredFlags.sorted().first(where: { !flags.contains($0) }) {
            return failed("Falta la opción -\(missing).")
        }
        if let extra = forbiddenFlags.sorted().first(where: { flags.contains($0) }) {
            return failed("Usa la opción -\(extra), que no se pedía.")
        }
        if let operands, command.operands != operands {
            return failed("Los argumentos no son " + (operands.isEmpty ? "ninguno" : operands.joined(separator: " "))
                + ".")
        }
        return passed("Propone la orden pedida.")
    }

    /// An object or an array; fragments do not count as a JSON reply.
    static func jsonValue(_ body: String) -> NSObject? {
        guard let data = body.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? NSObject else { return nil }
        return value is NSDictionary || value is NSArray ? value : nil
    }

    /// The fragment normalised like the query, bounded so «id» does not match inside «cliente_id».
    static func sqlFragmentPattern(_ fragment: String) -> String {
        "(?<![a-z0-9_])" + NSRegularExpression.escapedPattern(for: normalizedSQL(fragment).text) + "(?![a-z0-9_])"
    }

    static func wordPattern(_ word: String) -> String {
        "(?<![\\p{L}\\p{N}_])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}_])"
    }

    static func expectedArgument(_ argument: GeneratedToolArgument) -> ExpectedArgument {
        switch argument {
        case .text(let text): .text([text])
        case .number(let number): .number(number)
        }
    }
}
