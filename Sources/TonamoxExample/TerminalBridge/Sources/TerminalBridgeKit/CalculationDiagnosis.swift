import Foundation

/// How one expected intermediate value is computed from its two operands.
enum CalculationOperation: Sendable {
    case sum, difference, product, quotient

    func apply(_ left: Double, _ right: Double) -> Double {
        switch self {
        case .sum: left + right
        case .difference: left - right
        case .product: left * right
        case .quotient: left / right
        }
    }

    var symbol: String {
        switch self {
        case .sum: "+"
        case .difference: "−"
        case .product: "×"
        case .quotient: "/"
        }
    }

    /// The written operators that mean this operation.
    var spellings: Set<String> {
        switch self {
        case .sum: ["+"]
        case .difference: ["-", "−"]
        case .product: ["×", "x", "*", "·"]
        case .quotient: ["/", "÷"]
        }
    }

    var isCommutative: Bool { self == .sum || self == .product }
}

/// One expected intermediate value of a calculation probe.
struct CalculationStep: Sendable {
    let label: String
    let value: Double
    let operands: (Double, Double)
    let operation: CalculationOperation
}

/// The quantity of the problem a given answer implies, worded «Implica <phrase> X <unit>»; Korean and Chinese
/// phrases are nouns.
struct ImpliedQuantity: Sendable {
    enum Relation: Sendable {
        case subtractedFrom(Double)
        case multipliedBy(Double)
        case offsetBy(Double)
    }

    let phrase: String
    let derivation: Relation
    let unit: String

    func value(for answer: Double) -> Double {
        switch derivation {
        case .subtractedFrom(let whole): whole - answer
        case .multipliedBy(let factor): answer * factor
        case .offsetBy(let offset): answer - offset
        }
    }
}

/// A wrong value a known slip produces; worded as a coincidence, never as the cause.
struct KnownSlip: Sendable {
    let value: Double
    let explanation: String
}

/// Per-probe data of the diagnosis; `answer` equals the grader's.
struct CalculationTrace: Sendable {
    let answer: Double
    let unit: String
    let steps: [CalculationStep]
    let implied: ImpliedQuantity?
    let knownSlips: [KnownSlip]
    /// Euro amounts: non-integers show two decimals.
    var isMoney: Bool { unit == "€" }
}

/// What a failed calculation or maths reply says about where it went wrong. Derived on display from the saved
/// answer and reasoning, never stored, never changes the grade. Empty `lines` means nothing to show.
public struct CalculationDiagnosis: Hashable, Sendable {
    public let lines: [String]

    static let hidden = CalculationDiagnosis(lines: [])
    static let tolerance = 0.005

    /// Only a comparable report: the traces describe the current prompts. A cut answer may end before the number
    /// the grade read, so it shows nothing.
    public static func make(_ result: ProbeResult, comparable: Bool) -> CalculationDiagnosis {
        guard comparable, !result.isBlockedBeforeReply, let saved = result.savedReply, !saved.answerTruncated else {
            return hidden
        }
        return make(probeID: result.probeID, state: result.state, answer: saved.answer, reasoning: saved.reasoning,
                    reasoningTruncated: saved.reasoningTruncated)
    }

    public static func make(probeID: String, state: ProbeRunState, answer: String, reasoning: String?,
                            reasoningTruncated: Bool) -> CalculationDiagnosis {
        guard [.failed, .unrecognised, .timedOut].contains(state), let trace = trace(probeID),
              let value = CapabilityGrader.answeredValue(probeID, reply: answer),
              abs(value - trace.answer) > tolerance else { return hidden }
        let language = AppLanguage.current
        var lines = [quantityLine(value, trace)]
        if let slip = trace.knownSlips.first(where: { abs($0.value - value) <= tolerance }) {
            let (shown, explanation) = (number(slip.value, trace), slip.explanation)
            lines.append(language.pick(es: "\(shown) coincide con \(explanation).",
                                       en: "\(shown) matches \(explanation).",
                                       ko: "\(shown)은(는) 다음 값과 일치합니다: \(explanation).",
                                       zh: "\(shown)与以下结果吻合：\(explanation)。"))
        }
        // A step equal to the answered value is the answer itself, already in the first line.
        let answerStatuses = statuses(of: trace.steps.filter { abs($0.value - value) > tolerance }, in: answer)
        if answerStatuses.contains(where: { !$0.isMissing }) {
            lines.append(stepsLine(language.pick(es: "En la respuesta: ", en: "In the reply: ", ko: "답변 내용: ",
                                                 zh: "回答中："),
                                   answerStatuses, trace, truncated: false))
        }
        if let reasoning, !reasoning.isEmpty, !trace.steps.isEmpty {
            lines.append(stepsLine(language.pick(es: "En el razonamiento: ", en: "In the reasoning: ",
                                                 ko: "추론 내용: ", zh: "推理中："),
                                   statuses(of: trace.steps, in: reasoning), trace, truncated: reasoningTruncated))
        }
        return CalculationDiagnosis(lines: lines)
    }

    // MARK: Lines

    private static func quantityLine(_ value: Double, _ trace: CalculationTrace) -> String {
        let language = AppLanguage.current
        guard let implied = trace.implied else {
            let off = amount(abs(value - trace.answer), trace)
            let right = amount(trace.answer, trace)
            return language.pick(es: "Difiere en \(off) del resultado correcto (\(right)).",
                                 en: "It is \(off) off the correct result (\(right)).",
                                 ko: "올바른 결과(\(right))와의 차이: \(off).", zh: "与正确结果（\(right)）相差\(off)。")
        }
        let given = amount(implied.value(for: value), trace, unit: implied.unit)
        let expected = amount(implied.value(for: trace.answer), trace, unit: implied.unit)
        let gap = amount(abs(implied.value(for: value) - implied.value(for: trace.answer)), trace, unit: implied.unit)
        return language.pick(es: "Implica \(implied.phrase) \(given) (debía ser \(expected)): \(gap) de diferencia.",
                             en: "It implies \(implied.phrase) \(given) (it should be \(expected)): \(gap) apart.",
                             ko: "이 답변에 따른 \(implied.phrase): \(given)(올바른 값: \(expected)), 차이: \(gap).",
                             zh: "按此答案推算，\(implied.phrase)为\(given)（应为\(expected)），相差\(gap)。")
    }

    private enum StepStatus {
        case present(CalculationStep)
        case otherValue(CalculationStep, found: Double)
        case missing(CalculationStep)

        var isMissing: Bool {
            if case .missing = self { return true }
            return false
        }
    }

    private static func stepsLine(_ prefix: String, _ statuses: [StepStatus], _ trace: CalculationTrace,
                                  truncated: Bool) -> String {
        let language = AppLanguage.current
        var present: [String] = []
        var other: [String] = []
        var missing: [String] = []
        for status in statuses {
            switch status {
            case .present(let step):
                present.append(labelled(step, trace))
            case .otherValue(let step, let found):
                let (written, right) = (equation(step, result: found, trace), number(step.value, trace))
                other.append(language.pick(es: "aparece \(written) (debía ser \(right))",
                                           en: "shows \(written) (it should be \(right))",
                                           ko: "적힌 식: \(written)(올바른 값: \(right))",
                                           zh: "出现\(written)（应为\(right)）"))
            case .missing(let step):
                missing.append(labelled(step, trace))
            }
        }
        var pieces: [String] = []
        if !present.isEmpty {
            let values = language.list(present)
            pieces.append(present.count == 1
                ? language.pick(es: "aparece \(values)", en: "shows \(values)", ko: "나온 값: \(values)",
                                zh: "出现\(values)")
                : language.pick(es: "aparecen \(values)", en: "show \(values)", ko: "나온 값: \(values)",
                                zh: "出现\(values)"))
        }
        pieces += other
        if !missing.isEmpty {
            let values = language.list(missing)
            pieces.append(missing.count == 1
                ? language.pick(es: "falta \(values)", en: "missing: \(values)", ko: "빠진 값: \(values)",
                                zh: "缺少\(values)")
                : language.pick(es: "faltan \(values)", en: "missing: \(values)", ko: "빠진 값: \(values)",
                                zh: "缺少\(values)"))
        }
        let found = prefix + pieces.joined(separator: language.pick(es: "; ", en: "; ", ko: "; ", zh: "；"))
        return truncated
            ? language.pick(es: "\(found) (razonamiento recortado).", en: "\(found) (reasoning truncated).",
                            ko: "\(found)(추론이 잘림).", zh: "\(found)（推理已截断）。")
            : language.pick(es: "\(found).", en: "\(found).", ko: "\(found).", zh: "\(found)。")
    }

    /// "7,50 (3 cuadernos)".
    private static func labelled(_ step: CalculationStep, _ trace: CalculationTrace) -> String {
        let (value, label) = (number(step.value, trace), step.label)
        return AppLanguage.current.pick(es: "\(value) (\(label))", en: "\(value) (\(label))",
                                        ko: "\(value)(\(label))", zh: "\(value)（\(label)）")
    }

    private static func equation(_ step: CalculationStep, result: Double, _ trace: CalculationTrace) -> String {
        number(step.operands.0, trace) + " " + step.operation.symbol + " " + number(step.operands.1, trace) + " = "
            + number(result, trace)
    }

    // MARK: Matching

    private static func statuses(of steps: [CalculationStep], in text: String) -> [StepStatus] {
        guard !steps.isEmpty else { return [] }
        let found = equations(in: text)
        let values = CapabilityGrader.numbers(in: CapabilityGrader.normalized(text))
        return steps.map { step in
            let same = found.filter { matches($0, step) }
            if same.contains(where: { abs($0.result - step.value) <= tolerance }) { return .present(step) }
            if let wrong = same.first { return .otherValue(step, found: wrong.result) }
            return values.contains { abs($0 - step.value) <= tolerance } ? .present(step) : .missing(step)
        }
    }

    private struct WrittenEquation {
        let left: Double
        let symbol: String
        let right: Double
        let result: Double
    }

    private static func matches(_ written: WrittenEquation, _ step: CalculationStep) -> Bool {
        guard step.operation.spellings.contains(written.symbol) else { return false }
        let close = { (lhs: Double, rhs: Double) in abs(lhs - rhs) <= tolerance }
        let (left, right) = step.operands
        if close(written.left, left) && close(written.right, right) { return true }
        return step.operation.isCommutative && close(written.left, right) && close(written.right, left)
    }

    private static let unitPattern = #"(?:\s*(?:€|euros?|eur|kb|mb|gb|km/h|km|min|m|s|%))?"#
    private static let equationRegex: NSRegularExpression? = {
        let number = #"(?<![\d.])(\d+(?:\.\d+)?)"#
        let pattern = number + unitPattern + #"\s*([×x*·+\-−/÷])\s*"# + number + unitPattern + #"\s*=\s*"# + number
        return try? NSRegularExpression(pattern: pattern)
    }()

    /// `a op b = c` in N2 text; a chain «a + b = c + d = e» yields both, since each search restarts at the result.
    private static func equations(in text: String) -> [WrittenEquation] {
        guard let regex = equationRegex else { return [] }
        let ungrouped = CapabilityGrader.removingGroupSeparators(
            CapabilityGrader.folded(CapabilityGrader.normalized(text)))
        let decimal = ungrouped.replacingOccurrences(of: "(?<=\\d),(?=\\d)", with: ".", options: .regularExpression)
        let whole = decimal as NSString
        var found: [WrittenEquation] = []
        var location = 0
        while location < whole.length, let match = nextMatch(of: regex, in: decimal, from: location) {
            if let equation = writtenEquation(match, in: whole) { found.append(equation) }
            location = match.range(at: 4).location
        }
        return found
    }

    private static func nextMatch(of regex: NSRegularExpression, in text: String,
                                  from location: Int) -> NSTextCheckingResult? {
        let length = (text as NSString).length
        return regex.firstMatch(in: text, range: NSRange(location: location, length: length - location))
    }

    private static func writtenEquation(_ match: NSTextCheckingResult, in text: NSString) -> WrittenEquation? {
        let groups = (1...4).map { text.substring(with: match.range(at: $0)) }
        guard let left = Double(groups[0]), let right = Double(groups[2]), let result = Double(groups[3]) else {
            return nil
        }
        return WrittenEquation(left: left, symbol: groups[1], right: right, result: result)
    }

    // MARK: Numbers

    /// `value` without float noise: two decimals for a non-integer euro amount, otherwise as few as needed.
    static func number(_ value: Double, _ trace: CalculationTrace) -> String {
        let rounded = (value * 10_000).rounded() / 10_000
        if trace.isMoney, rounded.rounded() != rounded {
            return String(format: "%.2f", rounded).replacingOccurrences(of: ".", with: AppLanguage.current.decimalMark)
        }
        // The grader's display writes a decimal comma; English diagnosis lines take a point.
        return CapabilityGrader.display(rounded == 0 ? 0 : rounded)
            .replacingOccurrences(of: ",", with: AppLanguage.current.decimalMark)
    }

    private static func amount(_ value: Double, _ trace: CalculationTrace, unit: String? = nil) -> String {
        let shownUnit = unit ?? trace.unit
        return number(value, trace) + (shownUnit.isEmpty ? "" : " " + shownUnit)
    }
}
