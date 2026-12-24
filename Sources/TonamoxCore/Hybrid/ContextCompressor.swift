import Foundation

/// The receipt of a compression pass. ``EscalationPayload/compression`` carries the one an escalation sends.
public struct CompressionResult: Sendable, Equatable {
    public let originalTokens: Int
    public let compressedTokens: Int
    public let keptText: String

    /// compressed / original (lower is better). 1.0 when nothing was dropped.
    public var ratio: Double { Double(compressedTokens) / Double(max(originalTokens, 1)) }
    /// e.g. "3.2×" fewer tokens.
    public var factor: Double { Double(originalTokens) / Double(max(compressedTokens, 1)) }
}

/// Selectively keeps the most relevant sentences of a context within a token
/// budget, so the remote model receives fewer (cheaper) tokens.
///
/// Stage A-lite: relevance = keyword overlap with the question + recency bias.
/// Upgradeable behind this same interface to TF-IDF (TonamoxDocs) or self-information
/// scoring (llama.cpp logits) without changing callers.
public struct ContextCompressor: Sendable {
    private let scorer: SelfInfoScorer

    public init(scorer: SelfInfoScorer = HeuristicScorer()) {
        self.scorer = scorer
    }

    /// Compress `context` to `budgetTokens`, keeping sentences most relevant to
    /// `question`. Original order is preserved. If `context` already fits, it is
    /// returned unchanged.
    public func compress(context: String, question: String, budgetTokens: Int) -> CompressionResult {
        compress(context: context, question: question, budgetTokens: budgetTokens, sizedBy: Self.estimateTokens)
    }

    /// `size` decides what fits; the receipt always holds ``estimateTokens(_:)``.
    func compress(
        context: String, question: String, budgetTokens: Int, sizedBy size: (String) -> Int
    ) -> CompressionResult {
        let originalTokens = Self.estimateTokens(context)
        guard size(context) > budgetTokens, budgetTokens > 0 else {
            return CompressionResult(originalTokens: originalTokens, compressedTokens: originalTokens, keptText: context)
        }

        let sentences = Self.sentences(context)
        guard sentences.count > 1 else {
            return CompressionResult(originalTokens: originalTokens, compressedTokens: originalTokens, keptText: context)
        }

        // Score each sentence via the pluggable scorer (higher = keep).
        let scoreValues = scorer.scores(for: sentences, question: question)
        let scored = sentences.enumerated().map { index, sentence -> (index: Int, text: String, score: Double) in
            (index, sentence, scoreValues[index])
        }

        // Greedily keep highest-scored sentences within budget, then restore order.
        var kept: [(index: Int, text: String)] = []
        var used = 0
        for item in scored.sorted(by: { $0.score > $1.score }) {
            let tokens = size(item.text)
            if used + tokens > budgetTokens { continue }
            kept.append((item.index, item.text))
            used += tokens
        }

        let keptText = Self.joined(kept.sorted { $0.index < $1.index }.map(\.text))
        return CompressionResult(
            originalTokens: originalTokens,
            compressedTokens: Self.estimateTokens(keptText),
            keptText: keptText)
    }

    // MARK: - Helpers

    static func estimateTokens(_ text: String) -> Int { TokenEstimate.tokens(in: text) }

    private static let wideTerminators: Set<Character> = ["。", "！", "？"]

    /// Without their terminators, except the full-width ones: no space follows those, so ``joined(_:)`` needs them.
    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        var current = ""
        func close(keeping terminator: Character? = nil) {
            var sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
            current = ""
            guard !sentence.isEmpty else { return }
            if let terminator { sentence.append(terminator) }
            found.append(sentence)
        }
        var isAfterWideTerminator = false
        for character in text {
            let isWide = wideTerminators.contains(character)
            if isWide, isAfterWideTerminator {
                found[found.count - 1].append(character)
                continue
            }
            if isWide {
                let count = found.count
                close(keeping: character)
                isAfterWideTerminator = found.count > count
                continue
            }
            isAfterWideTerminator = false
            if ".!?\n".contains(character) { close() } else { current.append(character) }
        }
        close()
        return found
    }

    private static func joined(_ sentences: [String]) -> String {
        var text = ""
        for sentence in sentences {
            if let last = text.last, !wideTerminators.contains(last) { text += ". " }
            text += sentence
        }
        return text
    }

    static func keywords(_ text: String) -> Set<String> {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return Set(words.flatMap { runs(of: $0) }.flatMap(keywords(ofRun:)))
    }

    private enum Alphabet {
        case hangul
        case han
        case other
    }

    private static func alphabet(of character: Character) -> Alphabet {
        switch TokenEstimate.Script(character) {
        case .hangul: .hangul
        case .ideograph where character.unicodeScalars.first?.properties.isIdeographic == true: .han
        case .ideograph, .other: .other
        }
    }

    private static func runs(of word: Substring) -> [Substring] {
        var rest = word
        var found: [Substring] = []
        while let first = rest.first {
            let kind = alphabet(of: first)
            let run = rest.prefix { alphabet(of: $0) == kind }
            found.append(run)
            rest = rest[run.endIndex...]
        }
        return found
    }

    private static func keywords(ofRun run: Substring) -> [String] {
        switch run.first.map(alphabet(of:)) {
        case .hangul:
            // Particles follow the noun, so only the start of a word is compared.
            let stem = withoutPoliteEnding(run)
            return stem.count > 1 ? [String(stem.prefix(2))] : []
        case .han:
            return zip(run, run.dropFirst()).map { String([$0, $1]) }
        case .other:
            return run.count > 3 ? [String(run)] : []
        case nil:
            return []
        }
    }

    /// Without it, «있습니다» in a sentence would match «있습니까» in any question.
    private static func withoutPoliteEnding(_ word: Substring) -> Substring {
        guard word.hasSuffix("니다") || word.hasSuffix("니까") else { return word }
        let stem = word.dropLast(2)
        return stem.last == "습" ? stem.dropLast() : stem
    }
}
