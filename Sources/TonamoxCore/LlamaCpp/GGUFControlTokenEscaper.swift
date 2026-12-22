import Foundation

/// Breaks the model's special-token texts in untrusted text, so llama.cpp's tokenizer (which parses specials in the
/// whole prompt) reads them as plain text: `<|im_start|>` becomes `< |im_start|>`. Replaces, never deletes, and
/// repeats until no listed text remains, so nested input such as `<|im_<|im_start|>start|>` cannot re-form one.
/// Matching is by Unicode scalar, as the tokenizer matches bytes. The same input always gives the same output.
struct GGUFControlTokenEscaper: Sendable, Equatable {
    static let breakScalar: Unicode.Scalar = " "
    /// Written over a token's first scalar when inserting breaks did not converge (a token text holding a space).
    static let fallbackScalar: Unicode.Scalar = "\u{FFFD}"
    static let maxPasses = 8

    /// The texts escaped, longest first; texts under two scalars or made of whitespace only are left out (one scalar
    /// cannot be broken, and whitespace tokens match ordinary text).
    let tokens: [String]
    private let candidates: [Unicode.Scalar: [[Unicode.Scalar]]]

    init(tokens: [String]) {
        let usable = Set(tokens.filter { text in
            text.unicodeScalars.count >= 2 && !text.unicodeScalars.allSatisfy(\.properties.isWhitespace)
        })
        let ordered = usable.sorted { lhs, rhs in
            let left = lhs.unicodeScalars.count
            let right = rhs.unicodeScalars.count
            return left != right ? left > right : lhs < rhs
        }
        self.tokens = ordered
        candidates = Dictionary(grouping: ordered.map { Array($0.unicodeScalars) }, by: { $0[0] })
    }

    static let none = GGUFControlTokenEscaper(tokens: [])

    var isEmpty: Bool { tokens.isEmpty }

    func escape(_ text: String) -> String {
        guard !candidates.isEmpty else { return text }
        var scalars = Array(text.unicodeScalars)
        var changed = false
        for _ in 0..<Self.maxPasses {
            guard let next = pass(scalars, replacingFirst: false) else { return changed ? Self.string(scalars) : text }
            scalars = next
            changed = true
        }
        for _ in 0..<Self.maxPasses {
            guard let next = pass(scalars, replacingFirst: true) else { break }
            scalars = next
        }
        return Self.string(scalars)
    }

    /// One left-to-right scan; nil when nothing matched. A match keeps scanning from its second scalar, so a token
    /// nested inside another one is broken in the same pass.
    private func pass(_ scalars: [Unicode.Scalar], replacingFirst: Bool) -> [Unicode.Scalar]? {
        var output: [Unicode.Scalar] = []
        output.reserveCapacity(scalars.count + 8)
        var matched = false
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if let options = candidates[scalar], options.contains(where: { Self.matches($0, in: scalars, at: index) }) {
                matched = true
                if replacingFirst {
                    output.append(Self.fallbackScalar)
                } else {
                    output.append(scalar)
                    output.append(Self.breakScalar)
                }
            } else {
                output.append(scalar)
            }
            index += 1
        }
        return matched ? output : nil
    }

    private static func matches(_ token: [Unicode.Scalar], in scalars: [Unicode.Scalar], at start: Int) -> Bool {
        guard scalars.count - start >= token.count else { return false }
        for offset in 1..<token.count where scalars[start + offset] != token[offset] {
            return false
        }
        return true
    }

    private static func string(_ scalars: [Unicode.Scalar]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }
}
