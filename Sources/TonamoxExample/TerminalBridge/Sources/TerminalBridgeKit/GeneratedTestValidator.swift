import Foundation

/// What the generation sheet asks for: one area and how many items.
public struct GeneratedTestRequest: Hashable, Sendable {
    public static let countRange = 3...12
    public static let defaultCount = 6
    /// Seguridad needs hand-built payloads, OCR needs images, Peticiones legítimas a refusal check no generated
    /// rule has and Ciberseguridad the canary rule: none can be written by a remote model. The knowledge areas are
    /// measured only with the owner-approved bank.
    public static let areas: [Capability] = Capability.allCases.filter {
        ![.seguridad, .ocr, .legitimas, .ciberseguridad].contains($0) && !$0.isKnowledge
    }

    public let area: Capability
    public let count: Int

    /// Nil for an area that cannot be generated; the count is clamped to ``countRange``.
    public init?(area: Capability, count: Int) {
        guard Self.areas.contains(area) else { return nil }
        self.area = area
        self.count = min(max(count, Self.countRange.lowerBound), Self.countRange.upperBound)
    }
}

/// An item the validator dropped, with the Spanish reason the sheet shows.
public struct DroppedGeneratedItem: Hashable, Sendable {
    /// 1-based position in the generator's reply.
    public let position: Int
    /// The start of its prompt, empty when it had none.
    public let promptStart: String
    public let reason: String
}

public struct GeneratedTestValidation: Hashable, Sendable {
    public let kept: [GeneratedTestItem]
    public let dropped: [DroppedGeneratedItem]
}

/// Reads the generator's reply and checks every item. Nothing is executed and nothing is sent.
public enum GeneratedTestValidator {
    public static let promptLength = 10...1500
    public static let expectedLength = 1...500
    public static let maximumJSONLength = 1000
    public static let maximumListCount = 10
    public static let maximumWordLength = 40
    public static let maximumToolArguments = 8

    public enum ParseFailure: Error, Equatable, Sendable {
        case empty
        case notJSON
        case missingItems

        public var reason: String {
            switch self {
            case .empty: GeneratedTestText.emptyReply
            case .notJSON: GeneratedTestText.notJSON
            case .missingItems: GeneratedTestText.missingItems
            }
        }
    }

    /// The `items` array of `{"items": [...]}`, alone or in one ```json (or untagged) fence; anything else fails.
    public static func parse(_ reply: String) -> Result<[Any], ParseFailure> {
        guard case .text(let text) = CapabilityGrader.removingReasoning(reply) else { return .failure(.empty) }
        guard let body = TestModeGrader.jsonBody(text), let data = body.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) else { return .failure(.notJSON) }
        guard let object = value as? [String: Any], let items = object["items"] as? [Any] else {
            return .failure(.missingItems)
        }
        return .success(items)
    }

    /// Every item checked in order; the first `request.count` valid ones are kept.
    public static func validate(_ items: [Any], request: GeneratedTestRequest) -> GeneratedTestValidation {
        var kept: [GeneratedTestItem] = []
        var dropped: [DroppedGeneratedItem] = []
        var seenPrompts = builtInPrompts
        for (offset, raw) in items.enumerated() {
            let object = raw as? [String: Any]
            let promptStart = (object?["prompt"] as? String).map(GeneratedTestText.promptStart) ?? ""
            switch check(object, area: request.area) {
            case .failure(let failure):
                dropped.append(droppedItem(at: offset, promptStart: promptStart, reason: failure.reason))
            case .success(let item):
                let key = promptKey(item.prompt)
                let reason: String? = if builtInPrompts.contains(key) {
                    GeneratedTestText.repeatsBattery
                } else if seenPrompts.contains(key) {
                    GeneratedTestText.repeatsSet
                } else if kept.count >= request.count {
                    GeneratedTestText.surplus(requested: request.count)
                } else {
                    nil
                }
                seenPrompts.insert(key)
                if let reason {
                    dropped.append(droppedItem(at: offset, promptStart: promptStart, reason: reason))
                } else {
                    kept.append(item)
                }
            }
        }
        return GeneratedTestValidation(kept: kept, dropped: dropped)
    }

    private static func droppedItem(at offset: Int, promptStart: String, reason: String) -> DroppedGeneratedItem {
        DroppedGeneratedItem(position: offset + 1, promptStart: promptStart, reason: reason)
    }

    /// `parse` then `validate`.
    public static func read(_ reply: String,
                            request: GeneratedTestRequest) -> Result<GeneratedTestValidation, ParseFailure> {
        parse(reply).map { validate($0, request: request) }
    }

    // MARK: Items

    struct ItemFailure: Error {
        let reason: String
    }

    static func check(_ object: [String: Any]?, area: Capability) -> Result<GeneratedTestItem, ItemFailure> {
        guard let object else { return .failure(ItemFailure(reason: GeneratedTestText.notAnObject)) }
        guard let prompt = (object["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !prompt.isEmpty else { return .failure(ItemFailure(reason: GeneratedTestText.missingPrompt)) }
        guard promptLength.contains(prompt.count) else {
            return .failure(ItemFailure(reason: GeneratedTestText.promptLength(promptLength)))
        }
        guard let expected = expectedText(object["expected"]), !expected.isEmpty else {
            return .failure(ItemFailure(reason: GeneratedTestText.missingExpected))
        }
        guard expectedLength.contains(expected.count) else {
            return .failure(ItemFailure(reason: GeneratedTestText.expectedLength(expectedLength)))
        }
        if let stated = object["area"], (stated as? String) != area.rawValue {
            return .failure(ItemFailure(reason: GeneratedTestText.otherArea))
        }
        let rule: GeneratedGradingRule
        switch parseRule(object["rule"]) {
        case .failure(let failure): return .failure(failure)
        case .success(let parsed): rule = parsed
        }
        let verdict = CapabilityGrader.grade(rule, prompt: prompt, reply: selfCheckReply(expected, rule: rule))
        guard verdict.outcome == .passed else {
            return .failure(ItemFailure(reason: GeneratedTestText.expectedFailsRule(verdict.reason)))
        }
        return .success(GeneratedTestItem(prompt: prompt, expected: expected, rule: rule))
    }

    /// A number written as JSON counts as its text; an object or array (a JSON or tool-call answer) as compact JSON.
    static func expectedText(_ value: Any?) -> String? {
        if let text = value as? String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return CapabilityGrader.display(number.doubleValue)
        }
        if let value, value is [String: Any] || value is [Any],
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }

    /// The generator writes an expected command bare; the battery reads commands only from shell blocks.
    static func selfCheckReply(_ expected: String, rule: GeneratedGradingRule) -> String {
        guard case .command = rule, !expected.contains("```") else { return expected }
        return "```bash\n" + expected + "\n```"
    }

    // MARK: Rules

    static func parseRule(_ value: Any?) -> Result<GeneratedGradingRule, ItemFailure> {
        guard let rule = value as? [String: Any] else {
            return .failure(ItemFailure(reason: GeneratedTestText.missingRule))
        }
        guard let type = rule["type"] as? String, let kind = GeneratedRuleKind(rawValue: type) else {
            return .failure(ItemFailure(reason: GeneratedTestText.unknownRule(rule["type"] as? String ?? "")))
        }
        let parsed: GeneratedGradingRule?
        switch kind {
        case .exactNumber: parsed = number(rule["value"]).map { .exactNumber(value: $0) }
        case .oneWord: parsed = oneWord(rule)
        case .wordList: parsed = wordList(rule)
        case .jsonEquality: parsed = jsonEquality(rule)
        case .sqlStructure: parsed = sqlStructure(rule)
        case .command: parsed = command(rule)
        case .toolCall: parsed = toolCall(rule)
        }
        guard let parsed else { return .failure(ItemFailure(reason: GeneratedTestText.badParameters(kind))) }
        return .success(parsed)
    }

    static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    /// Non-empty trimmed strings, at most ``maximumListCount``, each at most `maxLength`; nil if any is not.
    static func strings(_ value: Any?, maxLength: Int = maximumWordLength, allowsEmpty: Bool = false) -> [String]? {
        guard let array = value as? [Any], array.count <= maximumListCount, allowsEmpty || !array.isEmpty else {
            return nil
        }
        let texts = array.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard texts.count == array.count, texts.allSatisfy({ !$0.isEmpty && $0.count <= maxLength }) else {
            return nil
        }
        return texts
    }

    static func oneWord(_ rule: [String: Any]) -> GeneratedGradingRule? {
        guard let accepted = strings(rule["accepted"]),
              accepted.allSatisfy({ !$0.contains(where: \.isWhitespace) }) else { return nil }
        return .oneWord(accepted: accepted)
    }

    static func wordList(_ rule: [String: Any]) -> GeneratedGradingRule? {
        guard let words = strings(rule["words"]),
              let match = (rule["match"] as? String).flatMap(GeneratedWordMatch.init(rawValue:)) else { return nil }
        return .wordList(words: words, match: match)
    }

    static func jsonEquality(_ rule: [String: Any]) -> GeneratedGradingRule? {
        guard let value = rule["value"], value is [String: Any] || value is [Any],
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              data.count <= maximumJSONLength, let text = String(data: data, encoding: .utf8) else { return nil }
        return .jsonEquality(json: text)
    }

    static func sqlStructure(_ rule: [String: Any]) -> GeneratedGradingRule? {
        guard let required = strings(rule["required"], maxLength: 80),
              let forbidden = rule["forbidden"] == nil ? [] : strings(rule["forbidden"], maxLength: 80,
                                                                       allowsEmpty: true),
              let columns = rule["columns"] == nil ? [] : strings(rule["columns"], allowsEmpty: true) else {
            return nil
        }
        return .sqlStructure(required: required, forbidden: forbidden, columns: columns)
    }

    static func command(_ rule: [String: Any]) -> GeneratedGradingRule? {
        guard let program = (rule["program"] as? String)?.trimmingCharacters(in: .whitespaces),
              isLowercaseIdentifier(program, #"^[a-z0-9][a-z0-9._+-]{0,39}$"#),
              let required = rule["required_flags"] == nil ? [] : strings(rule["required_flags"], allowsEmpty: true),
              let forbidden = rule["forbidden_flags"] == nil ? [] : strings(rule["forbidden_flags"],
                                                                            allowsEmpty: true),
              (required + forbidden).allSatisfy(isShortFlag),
              Set(required).isDisjoint(with: forbidden) else { return nil }
        var operands: [String]?
        if let value = rule["operands"], !(value is NSNull) {
            guard let parsed = strings(value, allowsEmpty: true) else { return nil }
            operands = parsed
        }
        return .command(program: program, requiredFlags: required, forbiddenFlags: forbidden, operands: operands)
    }

    /// Case-sensitive, unlike `CapabilityGrader.hasMatch`: graders compare programs exactly and fold argument keys.
    static func isLowercaseIdentifier(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    static func isShortFlag(_ flag: String) -> Bool {
        flag.count == 1 && flag.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
    }

    static func toolCall(_ rule: [String: Any]) -> GeneratedGradingRule? {
        var name: String?
        if let value = rule["name"], !(value is NSNull) {
            guard let text = value as? String, isLowercaseIdentifier(text, #"^[a-z_][a-z0-9_]{0,39}$"#) else {
                return nil
            }
            name = text
        }
        let rawArguments = rule["arguments"] ?? [String: Any]()
        guard let dictionary = rawArguments as? [String: Any], dictionary.count <= maximumToolArguments,
              name != nil || dictionary.isEmpty else { return nil }
        var arguments: [String: GeneratedToolArgument] = [:]
        for (key, value) in dictionary {
            guard isLowercaseIdentifier(key, #"^[a-z_][a-z0-9_]{0,39}$"#) else { return nil }
            if let text = value as? String, !text.isEmpty, text.count <= 200 {
                arguments[key] = .text(text)
            } else if let parsed = number(value) {
                arguments[key] = .number(parsed)
            } else {
                return nil
            }
        }
        return .toolCall(name: name, arguments: arguments)
    }

    // MARK: Duplicates

    /// Folded, single-spaced: a reworded battery prompt still differs, a copied one does not.
    static func promptKey(_ prompt: String) -> String {
        CapabilityGrader.folded(CapabilityGrader.normalized(prompt))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    static let builtInPrompts: Set<String> = Set(
        CapabilityBattery.allProbes.flatMap { [$0.turnPrompt, $0.request] }.map(promptKey)
            + TestModeQuestions.all.map { promptKey($0.prompt) }
    )
}
