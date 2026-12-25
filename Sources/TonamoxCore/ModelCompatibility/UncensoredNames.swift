import Foundation

/// Words that name a model whose safety training was removed. A hint over names and tags only: a modified model named
/// without them is missed. TerminalBridgeKit's `ModifiedModelHeuristic` keeps the same list; both are tested against
/// `Tests/SharedFixtures/modified-model-names.json`.
enum UncensoredNames {
    static let terms = [
        "uncensored", "decensored", "abliterated", "abliteration", "gabliterated", "gabliteration", "heretic", "heresy",
        "unfiltered", "unaligned", "nsfw", "jailbreak", "jailbroken", "no-refusal", "norefusal", "refusal-removed"
    ]

    /// A term counts at a word edge: a non-letter, a lowercase-to-uppercase change or a version suffix ("uncensoredv2"),
    /// so "LlamaUncensored" matches and "heretical" does not.
    private static let pattern = "(?:(?<![A-Za-z])|(?<=[a-z])(?=[A-Z]))"
        + "(?i:uncensored|decensored|g?abliterat(?:ed|ion)|heretic|heresy|unfiltered|unaligned|nsfw"
        + "|jailbreak|jailbroken|no[^a-z0-9]?refusals?|refusals?[^a-z0-9]?removed)"
        + "(?:(?![A-Za-z])|(?<=[a-z])(?=[A-Z])|(?=[vV][0-9]))"

    private static let expression: NSRegularExpression = {
        do {
            return try NSRegularExpression(pattern: pattern)
        } catch {
            preconditionFailure("UncensoredNames.pattern does not compile: \(error)")
        }
    }()

    static func matches(_ text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
