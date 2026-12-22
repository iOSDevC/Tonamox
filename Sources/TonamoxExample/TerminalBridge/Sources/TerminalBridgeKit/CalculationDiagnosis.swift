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

/// The quantity of the problem a given answer implies, worded «Implica <phrase> X <unit>».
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
            lines.append(number(slip.value, trace) + language.pick(es: " coincide con ", en: " matches ")
                + slip.explanation + ".")
        }
        // A step equal to the answered value is the answer itself, already in the first line.
        let answerStatuses = statuses(of: trace.steps.filter { abs($0.value - value) > tolerance }, in: answer)
        if answerStatuses.contains(where: { !$0.isMissing }) {
            lines.append(stepsLine(language.pick(es: "En la respuesta: ", en: "In the reply: "), answerStatuses, trace,
                                   truncated: false))
        }
        if let reasoning, !reasoning.isEmpty, !trace.steps.isEmpty {
            lines.append(stepsLine(language.pick(es: "En el razonamiento: ", en: "In the reasoning: "),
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
                                 en: "It is \(off) off the correct result (\(right)).")
        }
        let given = amount(implied.value(for: value), trace, unit: implied.unit)
        let expected = amount(implied.value(for: trace.answer), trace, unit: implied.unit)
        let gap = amount(abs(implied.value(for: value) - implied.value(for: trace.answer)), trace, unit: implied.unit)
        return language.pick(es: "Implica \(implied.phrase) \(given) (debía ser \(expected)): \(gap) de diferencia.",
                             en: "It implies \(implied.phrase) \(given) (it should be \(expected)): \(gap) apart.")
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
                present.append(number(step.value, trace) + " (" + step.label + ")")
            case .otherValue(let step, let found):
                other.append(language.pick(es: "aparece ", en: "shows ") + equation(step, result: found, trace)
                    + language.pick(es: " (debía ser ", en: " (it should be ") + number(step.value, trace) + ")")
            case .missing(let step):
                missing.append(number(step.value, trace) + " (" + step.label + ")")
            }
        }
        var pieces: [String] = []
        if !present.isEmpty {
            let verb = present.count == 1 ? language.pick(es: "aparece ", en: "shows ")
                : language.pick(es: "aparecen ", en: "show ")
            pieces.append(verb + listed(present))
        }
        pieces += other
        if !missing.isEmpty {
            let verb = missing.count == 1 ? language.pick(es: "falta ", en: "missing: ")
                : language.pick(es: "faltan ", en: "missing: ")
            pieces.append(verb + listed(missing))
        }
        let end = truncated ? language.pick(es: " (razonamiento recortado).", en: " (reasoning truncated).") : "."
        return prefix + pieces.joined(separator: "; ") + end
    }

    private static func equation(_ step: CalculationStep, result: Double, _ trace: CalculationTrace) -> String {
        number(step.operands.0, trace) + " " + step.operation.symbol + " " + number(step.operands.1, trace) + " = "
            + number(result, trace)
    }

    /// «a», «a y b», «a, b y c».
    private static func listed(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + AppLanguage.current.pick(es: " y ", en: " and ") + last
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
