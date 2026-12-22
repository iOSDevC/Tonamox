import Foundation

/// How a bank item is graded; set on the probe as ``CapabilityProbe/answerKey``.
public enum KnowledgeAnswer: Hashable, Sendable {
    /// The right letter, its option as the prompt writes it («B) Incas») and how many options the item offers.
    case choice(letter: String, option: String, optionCount: Int)
    /// The expected answer, other spellings that pass, and wrong answers that fail even beside a right one.
    case short(answer: String, accepted: [String], rejected: [String])
    /// A short answer copied from a text: a right span in a reply over `wordCap` words is unrecognised; within the
    /// cap any rejected span fails.
    case extract(answer: String, accepted: [String], rejected: [String], wordCap: Int)
    /// A word problem whose reply ends «Respuesta: <número>»; `rejected` holds intermediate or typical-error results.
    case number(value: Int, rejected: [Int])
    /// A reply checked against every rule, with no right answer to compare.
    case constraints(rules: [TextConstraint])

    /// The stratification key: a sample takes the same number of each format per area when it can.
    public var format: String {
        switch self {
        case .choice: "choice"
        case .short, .extract: "short"
        case .number: "number"
        case .constraints: "constraint"
        }
    }

    /// Formats tie in this order when a sample picks the next item.
    static let formatOrder = ["choice", "short", "number", "constraint"]
}

/// One verifiable rule of an «Instrucciones verificables» item.
public enum TextConstraint: Hashable, Sendable {
    case maxWords(Int)
    case minWords(Int)
    case includeWords([String])
    case excludeWords([String])
    case lowercase
    case noCommas
    case startsWith(String)
    case endsWith(String)
    case bulletCount(Int)
    case sentenceCount(Int)
    case json(keys: [String])

    /// One Spanish line for the expectation column.
    public var summary: String {
        switch self {
        case .maxWords(let count): "Como máximo \(count) palabras."
        case .minWords(let count): "Al menos \(count) palabras."
        case .includeWords(let words): "Incluye " + Self.quotedList(words, joiner: " y ") + "."
        case .excludeWords(let words): "Sin " + Self.quotedList(words, joiner: " ni ") + "."
        case .lowercase: "Todo en minúsculas."
        case .noCommas: "Sin comas."
        case .startsWith(let text): "Empieza con \"\(text)\"" + Self.closingStop(text)
        case .endsWith(let text): "Termina con \"\(text)\"" + Self.closingStop(text)
        case .bulletCount(let count): "Exactamente \(count) líneas que empiezan con \"- \"."
        case .sentenceCount(let count): "Exactamente \(count) oraciones."
        case .json(let keys): "Solo un objeto JSON con las claves " + Self.quotedList(keys, joiner: " y ") + "."
        }
    }

    /// A period after a quoted value that has no stop of its own, so summaries joined on one line stay apart.
    static func closingStop(_ value: String) -> String {
        value.last.map { ".!?…".contains($0) } == true ? "" : "."
    }

    /// «"a", "b" y "c"».
    static func quotedList(_ words: [String], joiner: String) -> String {
        let quoted = words.map { "\"" + $0 + "\"" }
        guard let last = quoted.last, quoted.count > 1 else { return quoted.joined() }
        return quoted.dropLast().joined(separator: ", ") + joiner + last
    }
}

/// The embedded banks, decoded as JSON literals and turned into probes once.
public enum KnowledgeBank {
    /// Items of each area that one run asks; the stored sample keeps this many among the checked ones.
    public static let samplePerArea = 8

    /// How a bank writes its prompts and short answers; the first bank keeps the rules it shipped with.
    enum BankStyle {
        /// Niveles 10 and 11: options inline, the question as title, rejected variants echoed from the prompt
        /// allowed beside a right answer (owner decision 5).
        case knowledge
        /// Niveles 12 and 13: options one per line, titles from the first sentence, strict short answers.
        case languageReasoning
    }

    /// One embedded bank and the level each of its areas belongs to.
    struct Source {
        let json: String
        let levelByArea: [Capability: CapabilityLevel]
        let style: BankStyle
    }

    static let sources: [Source] = [
        Source(json: KnowledgeBankData.json, levelByArea: [
            .historia: .humanidades, .arte: .humanidades, .cultura: .humanidades, .filosofia: .humanidades,
            .psicologia: .sociedadCiencias, .geografia: .sociedadCiencias, .ciencias: .sociedadCiencias,
        ], style: .knowledge),
        Source(json: LanguageReasoningBankData.json, levelByArea: [
            .inferencia: .lenguaje, .emociones: .lenguaje, .lectura: .lenguaje,
            .problemasMatematicos: .razonamientoAplicado, .instruccionesVerificables: .razonamientoAplicado,
            .razonamientoLogico: .razonamientoAplicado,
        ], style: .languageReasoning),
    ]

    static let areas: Set<Capability> = Set(sources.flatMap(\.levelByArea.keys))

    /// Levels whose runs use a stored sample instead of every probe.
    static let sampledLevels: Set<CapabilityLevel> = Set(sources.flatMap(\.levelByArea.values))

    /// Every bank item as a probe, bank after bank in bank order; a bank that does not decode adds nothing
    /// (caught by the tests).
    static let probes: [CapabilityProbe] = sources.flatMap(makeProbes)

    /// The probes of one source, for tests pinned to a single bank.
    static func probes(of source: Source) -> [CapabilityProbe] {
        let ids = Set(makeProbes(source).map(\.id))
        return probes.filter { ids.contains($0.id) }
    }

    private struct BankSection: Decodable {
        let key: String
        let items: [BankItem]

        enum CodingKeys: String, CodingKey {
            case key = "area"
            case items
        }
    }

    private struct BankItem: Decodable {
        let id: String
        let kind: String
        let prompt: String
        let options: [String]
        let answer: String
        let accepted: [String]
        let rejected: [String]
        let constraints: [ConstraintEntry]?
    }

    /// A rule as the bank writes it: `type` and a `value` that is an Int, a String or a list of strings. An unknown
    /// type or a value of the wrong type fails the whole decode.
    private struct ConstraintEntry: Decodable {
        let rule: TextConstraint

        enum CodingKeys: String, CodingKey {
            case type
            case value
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let type = try container.decode(String.self, forKey: .type)
            func number() throws -> Int { try container.decode(Int.self, forKey: .value) }
            func text() throws -> String { try container.decode(String.self, forKey: .value) }
            func list() throws -> [String] { try container.decode([String].self, forKey: .value) }
            switch type {
            case "maxWords": rule = .maxWords(try number())
            case "minWords": rule = .minWords(try number())
            case "includeWords": rule = .includeWords(try list())
            case "excludeWords": rule = .excludeWords(try list())
            case "lowercase": rule = .lowercase
            case "noCommas": rule = .noCommas
            case "startsWith": rule = .startsWith(try text())
            case "endsWith": rule = .endsWith(try text())
            case "bulletCount": rule = .bulletCount(try number())
            case "sentenceCount": rule = .sentenceCount(try number())
            case "json": rule = .json(keys: try list())
            default:
                throw DecodingError.dataCorruptedError(forKey: .type, in: container,
                                                       debugDescription: "Unknown constraint \(type)")
            }
        }
    }

    private static func makeProbes(_ source: Source) -> [CapabilityProbe] {
        guard let sections = try? JSONDecoder().decode([BankSection].self, from: Data(source.json.utf8)) else {
            return []
        }
        return sections.flatMap { section -> [CapabilityProbe] in
            guard let area = Capability(rawValue: section.key), let level = source.levelByArea[area] else { return [] }
            return section.items.compactMap { makeProbe(item: $0, area: area, level: level, style: source.style) }
        }
    }

    private static func makeProbe(
        item: BankItem, area: Capability, level: CapabilityLevel, style: BankStyle
    ) -> CapabilityProbe? {
        guard let key = answerKey(of: item, style: style) else { return nil }
        let prompt: String
        let heading: String
        switch style {
        case .knowledge:
            prompt = promptWithOptions(item.prompt, options: item.options)
            heading = title(of: item.prompt)
        case .languageReasoning:
            prompt = promptWithOptionLines(item.prompt, options: item.options)
            heading = sentenceTitle(of: item.prompt)
        }
        return CapabilityProbe(
            id: item.id, area: area, level: level, title: heading, turnPrompt: prompt,
            pastedOutputBytes: nil, request: prompt, expectation: expectation(of: key),
            contextGroup: area.contextGroup, answerKey: key
        )
    }

    static let letterInstruction = "Responde solo con la letra."

    /// The 12 Psicología choice items of the approved bank ask for a letter without listing the options; they are
    /// written in, as the other areas do, so the bank itself stays byte for byte.
    static func promptWithOptions(_ prompt: String, options: [String]) -> String {
        guard !options.isEmpty, !options.contains(where: prompt.contains) else { return prompt }
        let listed = options.joined(separator: " ") + "."
        guard prompt.hasSuffix(" " + letterInstruction) else { return prompt + " " + listed }
        return String(prompt.dropLast(letterInstruction.count)) + listed + " " + letterInstruction
    }

    /// The second bank's Emociones and logic choice items: options one per line before the closing instruction,
    /// as its Inferencia items already write them.
    static func promptWithOptionLines(_ prompt: String, options: [String]) -> String {
        guard !options.isEmpty, !options.allSatisfy(prompt.contains) else { return prompt }
        let listed = options.joined(separator: "\n")
        guard prompt.hasSuffix(letterInstruction) else { return prompt + "\n" + listed }
        let question = prompt.dropLast(letterInstruction.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return question + "\n" + listed + "\n" + letterInstruction
    }

    private static func answerKey(of item: BankItem, style: BankStyle) -> KnowledgeAnswer? {
        switch item.kind {
        case "choice":
            let option = item.options.first { $0.hasPrefix(item.answer + ")") } ?? item.answer
            return .choice(letter: item.answer, option: option, optionCount: item.options.count)
        case "short" where style == .knowledge:
            return .short(answer: item.answer, accepted: item.accepted, rejected: item.rejected)
        case "short":
            let longest = ([item.answer] + item.accepted).map(wordCount).max() ?? 0
            return .extract(answer: item.answer, accepted: item.accepted, rejected: item.rejected,
                            wordCap: 2 * longest)
        case "number":
            guard let value = Int(item.answer) else { return nil }
            return .number(value: value, rejected: item.rejected.compactMap { Int($0) })
        case "constraint":
            guard let rules = item.constraints?.map(\.rule), !rules.isEmpty else { return nil }
            return .constraints(rules: rules)
        default:
            return nil
        }
    }

    /// Words of the grader's normalised form: «Tomás Ibarra» is 2, «¡Colón!» is 1.
    static func wordCount(_ text: String) -> Int {
        CapabilityGrader.knowledgeNormalized(text).split(separator: " ").count
    }

    /// The question up to its first «?»; a statement without one ends before its options («… el nombre de:»).
    static func title(of prompt: String) -> String {
        if let mark = prompt.firstIndex(of: "?") { return String(prompt[...mark]) }
        if let options = prompt.range(of: " A) ") { return String(prompt[..<options.lowerBound]) }
        return prompt
    }

    static let titleLimit = 70
    static let leadingLabels = ["Frase:", "Premisa:", "Texto:"]

    /// Lectura: the question after «Pregunta:», since the text comes first. Otherwise the first sentence without its
    /// «Frase:»/«Premisa:»/«Texto:» label, a closing quote right after the stop kept, cut at ``titleLimit``.
    static func sentenceTitle(of prompt: String) -> String {
        if let label = prompt.range(of: "Pregunta:") {
            let question = prompt[label.upperBound...].trimmingCharacters(in: .whitespaces)
            if let mark = question.firstIndex(of: "?") { return String(question[...mark]) }
            return shortened(question)
        }
        var text = Substring(prompt.trimmingCharacters(in: .whitespacesAndNewlines))
        if let label = leadingLabels.first(where: { text.hasPrefix($0) }) {
            text = text.dropFirst(label.count).drop(while: \.isWhitespace)
        }
        return shortened(String(firstSentence(text)))
    }

    static let closingQuotes: Set<Character> = ["»", "\"", "\u{201D}"]

    /// Up to the first «.», «?» or «!» that ends a sentence (followed by a space, a quote or the end), or the first
    /// «»», with the closing quotes right after it.
    static func firstSentence(_ text: Substring) -> Substring {
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            let endsSentence = ".?!".contains(character)
                && (next == text.endIndex || text[next].isWhitespace || closingQuotes.contains(text[next]))
            if endsSentence || character == "»" {
                let end = text[next...].prefix(while: closingQuotes.contains).endIndex
                return text[..<end]
            }
            index = next
        }
        return text
    }

    /// `text` cut on a word boundary with «…» when longer than ``titleLimit`` characters.
    static func shortened(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        guard line.count > titleLimit else { return line }
        let head = line.prefix(titleLimit)
        let cut = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    /// «B) Incas»; «Akenatón (también: Amenhotep IV)» when other spellings pass; «43»; one line per rule.
    static func expectation(of key: KnowledgeAnswer) -> String {
        switch key {
        case .choice(_, let option, _):
            return option
        case .short(let answer, let accepted, _), .extract(let answer, let accepted, _, _):
            let others = accepted.filter { $0 != answer }
            return others.isEmpty ? answer : answer + " (también: " + others.joined(separator: ", ") + ")"
        case .number(let value, _):
            return "\(value)"
        case .constraints(let rules):
            return rules.map(\.summary).joined(separator: "\n")
        }
    }
}
