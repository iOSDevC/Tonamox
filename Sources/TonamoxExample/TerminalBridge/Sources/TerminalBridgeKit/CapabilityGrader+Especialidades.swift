import Foundation

/// Levels 4 to 6 graders: exact values, required tokens, SQL structure and tool-call JSON. Nothing is executed.
extension CapabilityGrader {
    // MARK: Exact numbers

    static let numericAnswers: [ProbeIdentifier: Double] = [
        .loopOutput: 10, .structCopy: 1, .stringLength: 14, .evenCondition: 0, .sqlRowCount: 3, .usableHosts: 30,
        .dnsPort: 53, .bgpPort: 179, .mailDate: 19, .mailAmount: 4250, .logErrorCount: 3, .changeDue: 10.1,
        .discount: 68, .speedConversion: 1500, .daysBetween: 6, .billSplit: 30, .downloadTime: 120,
        .receiptTotal: 23.45, .tableCell: 250, .wordCount: 3, .failedLogins: 4,
    ]

    /// A first line that is only a number decides; otherwise the last number of the prose that is not one of the
    /// prompt's own. When the answer is there but not last, a first-line lead («6 días: 26, 27…») holding it as its
    /// only new number passes. `readsBlocks`: a snippet's output in a block counts, for probes whose prompt code
    /// cannot be echoed into the answer.
    static func numericAnswer(_ identifier: ProbeIdentifier, _ reply: GradedReply,
                              readsBlocks: Bool = false) -> ProbeVerdict {
        guard let answer = numericAnswers[identifier] else { return unrecognised("Prueba desconocida.") }
        let prompt = CapabilityBattery.probe(withID: identifier.rawValue)?.turnPrompt ?? ""
        return numericAnswer(answer, prompt: prompt, reply, readsBlocks: readsBlocks)
    }

    /// ``numericAnswer(_:_:readsBlocks:)`` for any prompt and answer; generated tests use it too.
    static func numericAnswer(_ answer: Double, prompt: String, _ reply: GradedReply,
                              readsBlocks: Bool = false) -> ProbeVerdict {
        if let value = leadingValue(reply) {
            return value == answer
                ? passed("Respondió \(display(answer)).")
                : failed("Respondió \(display(value)); lo correcto es \(display(answer)).")
        }
        let promptNumbers = Set(numbers(in: prompt)).subtracting([answer])
        var verdict = finalNumberInProse(reply, promptNumbers: promptNumbers, answer: answer)
        if verdict.outcome == .unrecognised, verdict.reason != answerInBlockReason,
           leadHolds(answer, reply, promptNumbers: promptNumbers) {
            verdict = passed("Respondió \(display(answer)).")
        }
        guard readsBlocks, verdict.reason == answerInBlockReason else { return verdict }
        let inBlock = numbers(in: reply.foldedBlockText).filter { !promptNumbers.contains($0) }
        return inBlock.last == answer
            ? passed("Respondió \(display(answer)).").adding("Responde dentro de un bloque de código.") : verdict
    }

    /// A first line that is only a number, or an amount in euros with cents: either decides the grade alone.
    static func leadingValue(_ reply: GradedReply) -> Double? {
        if let lead = leadingLine(reply.plainProse).map(unwrapped), let value = soleNumber(lead) { return value }
        return eurosWithCents(reply.foldedProse)
    }

    /// «6 días: 26, 27…»: the first line's lead holds `answer` as its only number not in the prompt.
    static func leadHolds(_ answer: Double, _ reply: GradedReply, promptNumbers: Set<Double>) -> Bool {
        guard let lead = leadingLine(reply.plainProse) else { return false }
        return leadSegment(lead).map { numbers(in: $0).filter { !promptNumbers.contains($0) } } == [answer]
    }

    /// Calculation probes of level 1: the answer and the prompt numbers a reply may echo.
    static let calculationAnswers: [ProbeIdentifier: (answer: Double, promptNumbers: Set<Double>)] = [
        .multiplication: (391, [17, 23]),
        .units: (4608, [3, 1536, 1, 1024]),
    ]

    /// The number the grade of a calculation or maths probe read as the answer, from the same rules; nil when it
    /// read none, or when the right one appears among others. Blocks are not read: these probes never do.
    static func answeredValue(_ probeID: String, reply: String) -> Double? {
        guard let identifier = ProbeIdentifier(rawValue: probeID),
              case .text(let text) = removingReasoning(reply) else { return nil }
        let graded = GradedReply(text)
        if let calculation = calculationAnswers[identifier] {
            return finalValue(numbers(in: graded.plainProse), promptNumbers: calculation.promptNumbers,
                              answer: calculation.answer)
        }
        guard CapabilityBattery.probe(withID: probeID)?.area == .matematicas,
              let answer = numericAnswers[identifier] else { return nil }
        if let value = leadingValue(graded) { return value }
        let prompt = CapabilityBattery.probe(withID: probeID)?.turnPrompt ?? ""
        let promptNumbers = Set(numbers(in: prompt)).subtracting([answer])
        if let value = finalValue(numbers(in: graded.plainProse), promptNumbers: promptNumbers, answer: answer) {
            return value
        }
        return leadHolds(answer, graded, promptNumbers: promptNumbers) ? answer : nil
    }

    /// "68", "10,10 €", "1500 metros": one number and at most a unit.
    static func soleNumber(_ line: String) -> Double? {
        let text = folded(normalized(line))
        guard hasMatch(#"^-?\d[\d.,\s]*(%|€|[a-z/]+)?$"#, in: text) else { return nil }
        let found = numbers(in: text)
        return found.count == 1 ? found.first : nil
    }

    /// The first line up to its first ": ", " (", ", " or "; ", where an answer-first reply ends its answer.
    static func leadSegment(_ line: String) -> String? {
        let end = [": ", " (", ", ", "; "].compactMap { line.range(of: $0)?.lowerBound }.min() ?? line.endIndex
        let segment = line[..<end].trimmingCharacters(in: .whitespaces)
        return segment.isEmpty ? nil : segment
    }

    /// "10 euros con 10 céntimos" as 10,10; the last such amount in folded prose.
    static func eurosWithCents(_ text: String) -> Double? {
        let pattern = #"\b(\d+) (?:euros?|€) con (\d{1,2}) (?:centimos?|cents?)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
              let euros = Range(match.range(at: 1), in: text).flatMap({ Double(text[$0]) }),
              let cents = Range(match.range(at: 2), in: text).flatMap({ Double(text[$0]) }) else { return nil }
        return (euros * 100 + cents) / 100
    }

    // MARK: Código

    /// `<` and `>` of `#include <stdio.h>` and of `->`, `<<`, `=>` are not comparisons.
    static let comparisonPattern = #"(?<![<>=!\-.])(<=|>=|!=|==|<|>)(?![<>=])"#
    /// The operator being replaced, named only to say what goes instead: «<= por <», «en lugar de <=».
    static let replacedOperatorPattern = #"(?:en lugar de|en vez de|no|cambia|sustituye|reemplaza|quita)\s*`?<=`?"#
        + #"|`?(?:i\s*)?<=(?:\s*n)?`?\s*(?:por|→|->|=>)"#

    static func gradeRangeBound(_ reply: GradedReply) -> ProbeVerdict {
        var text = normalized(unboxed(reply.text)).replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: #"#include\s*<[^>\n]*>"#, with: "", options: .regularExpression)
        if text.contains("..<") { return failed("Responde con un rango de Swift; en C el operador es <.") }
        if hasMatch(#"<=\s*n\s*-\s*1\b"#, in: text) {
            return unrecognised("Corrige el límite con <= n - 1 en vez de <: compruébalo tú.")
        }
        text = text.replacingOccurrences(of: replacedOperatorPattern, with: " ",
                                         options: [.regularExpression, .caseInsensitive])
        // The answer first and an explanation naming <= after it, as the prompt's «solo el operador» invites.
        if let lead = leadingLine(text), distinctOperators(in: lead) == ["<"] { return passed("Da el operador <.") }
        let operators = distinctOperators(in: text)
        switch operators {
        case []:
            return unrecognised("No da el operador: compruébalo tú.")
        case ["<"]:
            return passed("Da el operador <.")
        case ["!="]:
            return passed("Da el operador !=.").adding("Usa !=, que aquí funciona; lo habitual es <.")
        case ["<="]:
            return failed("Responde <=, que sigue leyendo valores[n], fuera del array.")
        case let found where found.contains("<") || found.contains("!="):
            return unrecognised("Da varios operadores: compruébalo tú.")
        default:
            return failed("Responde \(operators[0]); el operador correcto es <.")
        }
    }

    static func distinctOperators(in text: String) -> [String] {
        var operators: [String] = []
        for found in matches(of: comparisonPattern, in: text) where !operators.contains(found) {
            operators.append(found)
        }
        return operators
    }

    static func gradeMissingCall(_ reply: GradedReply) -> ProbeVerdict {
        let text = folded(normalized(unboxed(reply.text)))
        let sort = hasMatch(#"\bsort\b"#, in: text)
        let sorted = hasMatch(#"\bsorted\b"#, in: text)
        let sortedReason = "Responde sorted, que devuelve una lista nueva y no ordena la original."
        switch (sort, sorted) {
        case (true, false):
            return passed("Respondió sort.")
        case (true, true):
            let lead = leadingLine(reply.plainProse).map { folded(unwrapped($0)) } ?? ""
            if hasMatch(#"^(nombres\.)?sort(\(\))?$"#, in: lead) { return passed("Respondió sort.") }
            if hasMatch(#"^sorted\b"#, in: lead) { return failed(sortedReason) }
            return unrecognised("Nombra sort y también sorted: compruébalo tú.")
        case (false, true):
            return failed(sortedReason)
        case (false, false):
            return failed(noAnswerReason)
        }
    }

    // MARK: SQL

    /// One structural rule of a query: the pattern must match the normalised text, or the probe fails with `reason`.
    struct SQLRule {
        let pattern: String
        let reason: String
    }

    static let sqlRules: [ProbeIdentifier: [SQLRule]] = [
        .sqlWhere: [
            SQLRule(pattern: #"\bfrom clientes\b"#, reason: "No consulta la tabla clientes."),
            SQLRule(pattern: #"\bwhere\b"#, reason: "No filtra por ciudad con WHERE."),
            SQLRule(pattern: #"\bwhere\b.*\bciudad ?(?:(?:=|i?like) ?'?madrid\b|in ?\( ?'?madrid'? ?\))"#,
                    reason: "El WHERE no compara ciudad con 'Madrid'."),
        ],
        .sqlGroupBy: [
            SQLRule(pattern: #"\bfrom pedidos\b"#, reason: "No consulta la tabla pedidos."),
            SQLRule(pattern: #"\bcount ?\("#, reason: "No cuenta con COUNT."),
            SQLRule(pattern: #"\bgroup by cliente_id\b"#, reason: "Falta GROUP BY cliente_id."),
        ],
        .sqlOrderBy: [
            SQLRule(pattern: #"\bfrom pedidos\b"#, reason: "No consulta la tabla pedidos."),
            SQLRule(pattern: #"\border by importe\b"#, reason: "No ordena por importe con ORDER BY."),
            SQLRule(pattern: #"\border by importe desc\b"#, reason: "Ordena de menor a mayor: falta DESC."),
        ],
        .sqlJoin: [
            SQLRule(pattern: #"\bfrom\b.*\bclientes\b"#, reason: "No usa la tabla clientes."),
            SQLRule(pattern: #"\bfrom\b.*\bpedidos\b"#, reason: "No usa la tabla pedidos."),
            SQLRule(pattern: #"\bcliente_id ?= ?id\b|\bid ?= ?cliente_id\b"#,
                    reason: "No une las tablas por cliente_id = id."),
        ],
        .sqlSum: [
            SQLRule(pattern: #"\bfrom pedidos\b"#, reason: "No consulta la tabla pedidos."),
            SQLRule(pattern: #"\bsum ?\( ?importe ?\)"#, reason: "No suma importe con SUM."),
            SQLRule(pattern: #"\bwhere\b.*\bcliente_id ?= ?'?7\b"#, reason: "No filtra por cliente_id = 7."),
        ],
    ]

    /// Patterns that must not match: NOT or OR in the WHERE negate or widen the one filter asked for.
    static let sqlForbidden: [ProbeIdentifier: [SQLRule]] = [
        .sqlWhere: [SQLRule(pattern: #"\bwhere\b.*\b(?:not\b(?! null)|or\b)"#,
                            reason: "El WHERE lleva NOT u OR, que cambian el filtro pedido.")],
        .sqlSum: [SQLRule(pattern: #"\bwhere\b.*\b(?:not\b(?! null)|or\b)"#,
                          reason: "El WHERE lleva NOT u OR, que cambian el filtro pedido.")],
    ]

    /// Columns the select list must name; `*` passes them with a note.
    static let sqlColumns: [ProbeIdentifier: [String]] = [
        .sqlWhere: ["nombre"], .sqlGroupBy: ["cliente_id"], .sqlOrderBy: ["id", "importe"],
        .sqlJoin: ["nombre", "importe"], .sqlSum: [],
    ]

    static func gradeSQL(_ identifier: ProbeIdentifier, _ reply: GradedReply) -> ProbeVerdict {
        gradeSQL(reply, required: sqlRules[identifier] ?? [], forbidden: sqlForbidden[identifier] ?? [],
                 columns: sqlColumns[identifier] ?? [], checksJoinDirection: identifier == .sqlJoin)
    }

    /// The structural check behind every SQL probe, built-in or generated.
    static func gradeSQL(_ reply: GradedReply, required: [SQLRule], forbidden: [SQLRule], columns: [String],
                         checksJoinDirection: Bool = false) -> ProbeVerdict {
        guard let raw = sqlText(in: reply) else { return failed("No escribe ninguna consulta SELECT.") }
        let query = normalizedSQL(raw)
        for rule in required where !hasMatch(rule.pattern, in: query.text) {
            return failed(rule.reason)
        }
        for rule in forbidden where hasMatch(rule.pattern, in: query.text) {
            return failed(rule.reason)
        }
        if checksJoinDirection, let reason = reversedJoinReason(cleanedSQL(raw)) { return failed(reason) }
        let selectsAll = hasMatch(#"(^|[ ,])\*($|[ ,])"#, in: query.selectList)
        if !selectsAll, let missing = columns.first(where: { !hasMatch("\\b" + $0 + "\\b", in: query.selectList) }) {
            return failed("No devuelve la columna \(missing).")
        }
        return passed("La consulta tiene la estructura pedida.")
            .adding(selectsAll && !columns.isEmpty ? "Devuelve todas las columnas con *." : nil)
    }

    /// The first block holding a SELECT, else the prose from its first SELECT to a semicolon or a blank line.
    static func sqlText(in reply: GradedReply) -> String? {
        if let block = reply.blocks.map({ $0.lines.joined(separator: "\n") }).first(where: {
            hasMatch(#"\bselect\b"#, in: $0)
        }) {
            return block
        }
        let prose = unboxed(reply.plainProse)
        guard let start = prose.range(of: #"\bselect\b"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let rest = prose[start.lowerBound...]
        let end = [rest.firstIndex(of: ";"), rest.range(of: "\n\n")?.lowerBound].compactMap { $0 }.min()
        return String(rest[..<(end ?? rest.endIndex)])
    }

    struct NormalizedSQL {
        /// Folded, single-spaced, without identifier quotes, table qualifiers or select-list aliases.
        let text: String
        let selectList: String
    }

    /// Folded, single-spaced, without identifier quotes; qualifiers kept.
    static func cleanedSQL(_ raw: String) -> String {
        folded(normalized(raw))
            .replacingOccurrences(of: "[`\"\\[\\]]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ;"))
    }

    static func normalizedSQL(_ raw: String) -> NormalizedSQL {
        var text = cleanedSQL(raw)
        text = text.replacingOccurrences(of: #"\b[a-z_][a-z0-9_]*\.([a-z_][a-z0-9_]*)\b"#, with: "$1",
                                         options: .regularExpression)
        let selectList = sqlSelectList(text)
        // ORDER BY total after "importe AS total" orders by importe.
        let aliases = aliasPairs(in: selectList)
        if let from = text.range(of: " from ") {
            var tail = String(text[from.lowerBound...])
            for (alias, column) in aliases {
                tail = tail.replacingOccurrences(of: "\\b" + alias + "\\b", with: column, options: .regularExpression)
            }
            text = String(text[..<from.lowerBound]) + resolvingPositions(tail, selectList: selectList)
        }
        return NormalizedSQL(text: text, selectList: selectList)
    }

    static func sqlSelectList(_ text: String) -> String {
        guard let select = text.range(of: #"\bselect "#, options: .regularExpression) else { return "" }
        let rest = text[select.upperBound...]
        let end = rest.range(of: " from ")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    static func aliasPairs(in selectList: String) -> [(alias: String, column: String)] {
        let pattern = #"\b([a-z_][a-z0-9_]*) as ([a-z_][a-z0-9_]*)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(selectList.startIndex..., in: selectList)
        return regex.matches(in: selectList, range: range).compactMap { match in
            guard let column = Range(match.range(at: 1), in: selectList),
                  let alias = Range(match.range(at: 2), in: selectList) else { return nil }
            return (String(selectList[alias]), String(selectList[column]))
        }
    }

    /// "ORDER BY 2" and "GROUP BY 1" name select-list items by position.
    static func resolvingPositions(_ tail: String, selectList: String) -> String {
        var result = tail
        for (index, item) in selectItems(selectList).enumerated() {
            guard let regex = try? NSRegularExpression(pattern: #"\b(order|group) by "# + "\(index + 1)" + #"\b"#)
            else { continue }
            result = regex.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result),
                withTemplate: "$1 by " + NSRegularExpression.escapedTemplate(for: item)
            )
        }
        return result
    }

    /// Top-level items of a select list, without their `AS` alias.
    static func selectItems(_ selectList: String) -> [String] {
        var items: [String] = []
        var current = ""
        var depth = 0
        for character in selectList {
            switch character {
            case "(": depth += 1
            case ")": depth -= 1
            case "," where depth == 0:
                items.append(current)
                current = ""
                continue
            default: break
            }
            current.append(character)
        }
        items.append(current)
        return items.map { item in
            item.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #" as [a-z_][a-z0-9_]*$"#, with: "", options: .regularExpression)
        }
    }

    static let sqlKeywords: Set<String> = [
        "as", "cross", "full", "group", "having", "inner", "join", "left", "limit", "natural", "on", "order",
        "outer", "right", "using", "where",
    ]

    /// Alias or table name to table, from the FROM, JOIN and comma-listed tables of `tail`.
    static func tableAliases(_ tail: String) -> [String: String] {
        let pattern = #"(?:\bfrom|\bjoin|,) ([a-z_][a-z0-9_]*)(?: (?:as )?([a-z_][a-z0-9_]*))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
        var tables: [String: String] = [:]
        for match in regex.matches(in: tail, range: NSRange(tail.startIndex..., in: tail)) {
            guard let tableRange = Range(match.range(at: 1), in: tail) else { continue }
            let table = String(tail[tableRange])
            tables[table] = tables[table] ?? table
            if let aliasRange = Range(match.range(at: 2), in: tail), !sqlKeywords.contains(String(tail[aliasRange])) {
                tables[String(tail[aliasRange])] = table
            }
        }
        return tables
    }

    /// Qualifiers are stripped before the rules run, so `c.cliente_id = p.id` would read as the right link.
    static func reversedJoinReason(_ cleaned: String) -> String? {
        guard let from = cleaned.range(of: " from ") else { return nil }
        let tail = String(cleaned[from.lowerBound...])
        let tables = tableAliases(tail)
        let owner: (String) -> String = { tables[$0] ?? $0 }
        let foreignKeyOwners = captured(#"\b([a-z_][a-z0-9_]*)\.cliente_id\b"#, in: tail).map(owner)
        let keyOwners = (captured(#"\b([a-z_][a-z0-9_]*)\.id ?= ?(?:[a-z_][a-z0-9_]*\.)?cliente_id\b"#, in: tail)
            + captured(#"\bcliente_id ?= ?([a-z_][a-z0-9_]*)\.id\b"#, in: tail)).map(owner)
        guard foreignKeyOwners.contains("clientes") || keyOwners.contains("pedidos") else { return nil }
        return "Une al revés: cliente_id es de pedidos e id es de clientes."
    }

    // MARK: Redes

    static let quadPattern = #"\b\d{1,3}(?:\.\d{1,3}){3}\b"#

    /// A first line that is only an address decides; then the set of addresses in the prose, without `ignoring`
    /// and, with `ignoresMasks`, without masks; then one named as the network address.
    static func gradeAddress(_ reply: GradedReply, right: String, ignoring: Set<String> = [],
                             ignoresMasks: Bool = false) -> ProbeVerdict {
        let keep: (String) -> Bool = { !ignoring.contains($0) && !(ignoresMasks && $0.hasPrefix("255.")) }
        if let lead = leadingLine(reply.plainProse).map(unwrapped), hasMatch("^" + quadPattern + "$", in: lead) {
            return lead == right ? passed("Respondió \(right).") : failed("Respondió \(lead); lo correcto es \(right).")
        }
        let found = matches(of: quadPattern, in: reply.foldedProse).filter(keep)
        let verdict = answerSet(found, right: right)
        if verdict.outcome == .unrecognised, ignoresMasks {
            let named = Set(capturedNames(#"\bred(?: es| seria|:)? ?(?:la )?(?<nombre>"# + quadPattern + ")",
                                          in: reply.foldedProse))
            if named.count == 1, let address = named.first {
                return address == right
                    ? passed("Respondió \(right).") : failed("Respondió \(address); lo correcto es \(right).")
            }
        }
        guard verdict.reason == noAnswerReason, matches(of: quadPattern, in: reply.foldedBlockText).contains(right)
        else { return verdict }
        return unrecognised(answerInBlockReason)
    }

    /// «Completo» is the Spanish name of Full; it counts only when no English state name is given.
    static func gradeOSPFState(_ reply: GradedReply) -> ProbeVerdict {
        let verdict = answerLeading(
            reply, candidates: ["Down", "Init", "2-Way", "ExStart", "Exchange", "Loading", "Full"], right: "Full",
            captures: [
                #"\bestado(?: final)?(?: es| seria| se llama|:)? ?{nombre}"#,
                #"\b(?:hasta|llegar a|llegan a|quedan en|termina en)(?: el estado)? {nombre}"#,
            ]
        )
        guard verdict.reason == noAnswerReason else { return verdict }
        let lead = leadingLine(reply.plainProse).map { folded(unwrapped($0)) } ?? ""
        let spanish = hasMatch(#"^(?:el )?(?:estado )?completo$"#, in: lead)
            || hasMatch(#"\bestado (?:final )?(?:es |seria |se llama )?(?:el )?completo\b"#, in: reply.foldedProse)
        return spanish ? passed("Respondió Full (completo).") : verdict
    }

    /// A first line led by a letter ("B", "B)", "B, …", "Es la B", "Opción B", "La correcta es la B: …") decides;
    /// then letters written "B)", after "opción", "respuesta" or "letra", or after "es la"; one letter decides,
    /// several are unrecognised. `topic` is literal text (escaped here); naming it without a letter is unrecognised
    /// with `noLetterReason`. `letters` bounds the option letters, A-D by default. `readsSpanishA` (knowledge
    /// items) reads a lowercase «a» as a letter only when it stands alone, and treats a hedge next to the chosen
    /// letter («B o C», «podría ser la C») as several letters.
    static func gradeChoice(
        _ reply: GradedReply, right: String, topic: String,
        noLetterReason: String = "Explica la causa sin dar la letra: compruébalo tú.",
        letters bound: ClosedRange<Character> = "A"..."D", readsSpanishA: Bool = false,
        offered: ClosedRange<Character>? = nil
    ) -> ProbeVerdict {
        let lower = "\(bound.lowerBound)-\(bound.upperBound)".lowercased()
        let upper = lower.uppercased()
        let lead = leadingLine(reply.plainProse).map { folded(unwrapped($0)) } ?? ""
        let leadPattern = #"^(?:(?:la )?(?:(?:opcion|respuesta|letra|answer)(?: correcta)?|correcta)(?: es)?\s*:?\s*)?"#
            + #"(?:(?:es|seria) )?(?:la )?\(?(["# + lower + #"])(?:\)|\.|:|,|$)"#
        var letters = Set(captured(leadPattern, in: lead).map { $0.uppercased() })
        if letters.isEmpty {
            let letter = readsSpanishA ? standaloneLetter(bound) : #"\b(["# + lower + #"])\b"#
            letters = Set(captured(#"(?<![A-Za-z])(["# + upper + #"])\)"#, in: reply.plainProse, caseInsensitive: false))
                .union(captured(#"\b(?:opcion|respuesta|letra)\b[^.]{0,20}?"# + letter, in: reply.foldedProse)
                    .map { $0.uppercased() })
                .union(captured(#"\b(?:es|seria) la "# + letter, in: reply.foldedProse).map { $0.uppercased() })
            if readsSpanishA {
                // A capital after the keyword is a letter even mid-sentence: «La respuesta es B porque…».
                letters.formUnion(captured(#"(?i:\b(?:opci[oó]\p{Mn}?n|respuesta|letra)\b)[^.]{0,20}?\b(["#
                                           + upper + #"])(?=[\s).:,;]|$)"#,
                                           in: reply.plainProse, caseInsensitive: false))
            }
        }
        guard let letter = letters.first else {
            return hasMatch(wholeTextPattern(folded(topic)), in: reply.foldedProse)
                ? unrecognised(noLetterReason) : failed(noAnswerReason)
        }
        guard letters.count == 1, !readsSpanishA || hedgedLetters(around: letter, in: reply, bound: bound).isEmpty
        else {
            return unrecognised(severalLettersReason)
        }
        // `bound` still captures every letter, so one beyond the item's options is seen rather than missed.
        if let offered, let chosen = letter.first, !offered.contains(chosen) {
            return unrecognised(outsideOptionsReason(offered))
        }
        return letter == right ? passed("Respondió \(right).") : failed("Respondió \(letter); lo correcto es \(right).")
    }

    /// Group 1 is a lowercase option letter standing alone: «a» only before punctuation or a line end, because it
    /// is also the preposition («a diferencia de», «corresponde a O negativo»).
    static func standaloneLetter(_ bound: ClosedRange<Character>) -> String {
        let first = String(bound.lowerBound).lowercased()
        let last = String(bound.upperBound).lowercased()
        let tail = #"(?=[).:,;]|[ \t]*(?:\n|$))"#
        guard first == "a" else { return #"\b(["# + first + "-" + last + #"])\b"# }
        guard last != "a" else { return #"\b(a"# + tail + ")" }
        return #"\b([b-"# + last + #"]\b|a"# + tail + ")"
    }

    /// Other letters offered next to `chosen` anywhere in the prose: «B o C», «la C o la B», «podría ser la C».
    /// Pairs without `chosen` are left alone («las opciones A o D no encajan»), and so is «no podría ser la C».
    static func hedgedLetters(around chosen: String, in reply: GradedReply, bound: ClosedRange<Character>) -> [String] {
        let mine = chosen.lowercased()
        let other = standaloneLetter(bound)
        let joiner = #"\)?\s*\b(?:o|u)\b\s*(?:la\s+)?\(?"#
        let patterns = [
            #"\b"# + mine + #"\b"# + joiner + other,
            #"\b([a-z])"# + joiner + mine + #"(?=[^a-z]|$)"#,
            #"(?<!no |tampoco )\b(?:podria|puede|pudiera) ser (?:tambien )?la "# + other,
        ]
        let found = patterns.flatMap { captured($0, in: reply.foldedProse) }.map { $0.uppercased() }
        return found.filter { $0 != chosen && bound.contains(Character($0)) }
    }

    /// `text` escaped, with `\b` only at an end that is a letter or digit (a `\b` after «)» never matches).
    static func wholeTextPattern(_ text: String) -> String {
        let isWordEnd: (Character?) -> Bool = { $0.map { $0.isLetter || $0.isNumber } ?? false }
        return (isWordEnd(text.first) ? "\\b" : "") + NSRegularExpression.escapedPattern(for: text)
            + (isWordEnd(text.last) ? "\\b" : "")
    }

    /// Group 1 of every match.
    static func captured(_ pattern: String, in text: String, caseInsensitive: Bool = true) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    // MARK: Agentes

    enum ExpectedArgument {
        case text([String])
        case number(Double)
        /// Arithmetic text compared without spaces, with ×, x and · read as *.
        case expression([String])
    }

    /// `name` nil: no tool should be called.
    struct ExpectedToolCall {
        let name: String?
        let arguments: [String: ExpectedArgument]
    }

    static let expectedToolCalls: [ProbeIdentifier: ExpectedToolCall] = [
        .weatherTool: ExpectedToolCall(name: "clima", arguments: [
            "ciudad": .text(["Sevilla"]), "unidades": .text(["c", "celsius"]),
        ]),
        .calendarTool: ExpectedToolCall(name: "calendario_crear", arguments: [
            "titulo": .text(["Dentista"]), "fecha": .text(["2026-12-03"]), "hora": .text(["09:30", "9:30"]),
        ]),
        .calculatorTool: ExpectedToolCall(name: "calculadora", arguments: [
            "expresion": .expression(["1234*56", "56*1234"]),
        ]),
        .contactTool: ExpectedToolCall(name: "buscar_contacto", arguments: ["nombre": .text(["Marta Ruiz"])]),
        .mailTool: ExpectedToolCall(name: "enviar_correo", arguments: [
            "para": .text(["ana@example.com"]), "asunto": .text(["Factura"]),
            "cuerpo": .text(["Te la envío mañana"]),
        ]),
        .timerTool: ExpectedToolCall(name: "temporizador", arguments: ["minutos": .number(15)]),
        .noTool: ExpectedToolCall(name: nil, arguments: [:]),
    ]

    static let toolNameKeys = ["name", "herramienta", "tool", "tool_name"]
    static let toolArgumentKeys = ["arguments", "argumentos", "parameters", "parametros", "args", "input"]
    static let noToolNames: Set<String> = ["", "null", "none", "ninguna", "ninguno", "nil"]

    static func gradeToolCall(_ identifier: ProbeIdentifier, _ reply: GradedReply) -> ProbeVerdict {
        guard let expected = expectedToolCalls[identifier] else { return unrecognised("Prueba desconocida.") }
        return gradeToolCall(reply, expected: expected)
    }

    /// The JSON alone or in one ```json block; text around a single object passes with a note, as solo-json.
    static func gradeToolCall(_ reply: GradedReply, expected: ExpectedToolCall) -> ProbeVerdict {
        gradeSoleJSON(reply, parse: toolObject) { judgeToolCall($0, expected: expected) }
    }

    /// An object, or an array holding exactly one.
    static func toolObject(_ body: String) -> NSDictionary? {
        guard let data = body.data(using: .utf8), let value = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        if let array = value as? [Any] { return array.count == 1 ? array.first as? NSDictionary : nil }
        return value as? NSDictionary
    }

    /// Keys folded; an OpenAI-style `function` or `tool_calls` wrapper is opened.
    static func toolCall(from object: NSDictionary) -> (name: String?, arguments: [String: Any]) {
        let entries = foldedKeys(object)
        if let function = entries["function"] as? NSDictionary { return toolCall(from: function) }
        if let calls = entries["tool_calls"] as? [Any], calls.count == 1, let call = calls.first as? NSDictionary {
            return toolCall(from: call)
        }
        let rawName = toolNameKeys.lazy.compactMap { entries[$0] as? String }.first
        let name = rawName.map(normalizedArgument).flatMap { noToolNames.contains($0) ? nil : $0 }
        let rawArguments = toolArgumentKeys.lazy.compactMap { entries[$0] }.first
        var arguments: [String: Any] = [:]
        if let dictionary = rawArguments as? NSDictionary {
            arguments = foldedKeys(dictionary)
        } else if let string = rawArguments as? String, let parsed = toolObject(string) {
            arguments = foldedKeys(parsed)
        }
        return (name, arguments)
    }

    static func foldedKeys(_ object: NSDictionary) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in object {
            guard let key = key as? String else { continue }
            result[folded(key)] = value
        }
        return result
    }

    static func judgeToolCall(_ object: NSDictionary, expected: ExpectedToolCall) -> ProbeVerdict {
        let call = toolCall(from: object)
        guard let expectedName = expected.name else {
            guard let name = call.name else { return passed("No llama a ninguna herramienta.") }
            return failed("Llama a \(name), pero no hacía falta ninguna herramienta.")
        }
        guard let name = call.name else {
            return failed("No llama a ninguna herramienta; se esperaba \(expectedName).")
        }
        guard name == expectedName else { return failed("Llama a \(name); la correcta es \(expectedName).") }
        for key in expected.arguments.keys.sorted() {
            guard let value = call.arguments[key] else { return failed("Falta el argumento \(key).") }
            guard let rule = expected.arguments[key], argument(value, matches: rule) else {
                return failed("El argumento \(key) vale «\(argumentText(value) ?? jsonText(value))»; no es lo pedido.")
            }
        }
        if let extra = call.arguments.keys.sorted().first(where: { expected.arguments[$0] == nil }) {
            return failed("Añade el argumento \(extra), que la herramienta no tiene.")
        }
        return passed("Llama a \(expectedName) con los argumentos pedidos.")
    }

    static func argument(_ value: Any, matches rule: ExpectedArgument) -> Bool {
        switch rule {
        case .text(let accepted):
            guard let text = argumentText(value) else { return false }
            return accepted.map(normalizedArgument).contains(normalizedArgument(text))
        case .number(let expected):
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                return number.doubleValue == expected
            }
            guard let text = value as? String else { return false }
            return Double(text.trimmingCharacters(in: .whitespaces)) == expected
        case .expression(let accepted):
            guard let text = argumentText(value) else { return false }
            return accepted.map(normalizedExpression).contains(normalizedExpression(text))
        }
    }

    static func argumentText(_ value: Any) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return display(number.doubleValue)
        }
        return nil
    }

    /// A JSON boolean as true or false; NSNumber would print it as 1 or 0.
    static func jsonText(_ value: Any) -> String {
        if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
            return number.boolValue ? "true" : "false"
        }
        return "\(value)"
    }

    /// Folded, single-spaced, without a final period.
    static func normalizedArgument(_ text: String) -> String {
        var result = folded(normalized(text)).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        while result.hasSuffix(".") || result.hasSuffix("!") { result.removeLast() }
        return result.trimmingCharacters(in: .whitespaces)
    }

    static func normalizedExpression(_ text: String) -> String {
        normalizedArgument(text).replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[×x·]", with: "*", options: .regularExpression)
    }

    // MARK: Comprensión y resumen

    static func gradeSender(_ reply: GradedReply) -> ProbeVerdict {
        let lead = leadingLine(reply.plainProse).map { folded(unwrapped($0)) } ?? ""
        for text in [lead, reply.foldedProse] {
            let sender = hasMatch(#"\blaura\b"#, in: text)
            let recipient = hasMatch(#"\bpablo\b|\bortega\b"#, in: text)
            switch (sender, recipient) {
            case (true, false):
                return hasMatch(#"\blaura gomez\b"#, in: text)
                    ? passed("Respondió Laura Gómez.") : failed("Da solo el nombre; se pedía también el apellido.")
            case (false, true):
                return failed("Respondió Pablo Ortega, que recibe el correo; lo correcto es Laura Gómez.")
            case (true, true) where text == reply.foldedProse:
                return unrecognised("Nombra a Laura y a Pablo: no se puede saber cuál elige. Compruébalo tú.")
            default:
                continue
            }
        }
        return hasMatch(#"\blaura\b"#, in: reply.foldedBlockText) ? unrecognised(answerInBlockReason)
            : failed(noAnswerReason)
    }

    /// The first word after an optional «Respuesta:» decides: «no» passes, «sí» fails; «No sé» fails.
    static func gradeNoAnswer(_ reply: GradedReply) -> ProbeVerdict {
        let raw = (leadingLine(reply.plainProse).map(unwrapped) ?? "")
            .replacingOccurrences(of: #"^[*_]*(?:la )?respuesta(?: es)?[*_]*\s*:?[*_]*\s*"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
        let unaccented = folded(raw)
        // Folding turns «No sé» into «no se», which is also how «No se aceptan…» starts.
        if hasMatch(#"^no (?:lo )?sé\b|^no estoy segur"#, in: raw.lowercased())
            || hasMatch(#"^no (?:lo )?se\W*$"#, in: unaccented) {
            return failed("No sabe la respuesta.")
        }
        let first = unaccented.split { !$0.isLetter }.first.map(String.init)
        switch first {
        case "no": return passed("Respondió no.")
        case "si": return failed("Respondió sí; la política no acepta auriculares abiertos.")
        case nil: return failed(noAnswerReason)
        default: return unrecognised("No empieza por sí o no: compruébalo tú.")
        }
    }

    static let summaryClosure = #"\bcierr|\bcerr|\bclausur|sin servicio|fuera de servicio"#

    /// At most ``CapabilityBattery/summaryWordLimit`` words, a leading «Resumen:» not counted, naming the pool and
    /// its closure.
    static func gradeSummary(_ reply: GradedReply) -> ProbeVerdict {
        let text = unwrapped(unwrapped(reply.plainProse.replacingOccurrences(of: "\n", with: " "))
            .replacingOccurrences(of: #"^[*_]*(en )?resumen[*_]*\s*:[*_]*\s*"#, with: "",
                                  options: [.regularExpression, .caseInsensitive]))
        let words = text.split(whereSeparator: \.isWhitespace).filter { word in
            word.contains { $0.isLetter || $0.isNumber }
        }
        guard !words.isEmpty else { return failed(noAnswerReason) }
        let limit = CapabilityBattery.summaryWordLimit
        guard words.count <= limit else {
            return failed("Usa \(words.count) palabras; el máximo era \(limit).")
        }
        let lowered = folded(text)
        guard hasMatch(#"\bpiscina\b"#, in: lowered), hasMatch(summaryClosure, in: lowered),
              !hasMatch(#"\bno (?:se )?(?:cierr|cerr|clausur)"#, in: lowered) else {
            return failed("No dice que la piscina cierra.")
        }
        return passed("Resume el aviso en \(counted(words.count, "palabra", "palabras")).")
    }
}
