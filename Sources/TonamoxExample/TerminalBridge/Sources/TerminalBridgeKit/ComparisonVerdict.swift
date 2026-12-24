import Foundation

/// What a comparison has to show before its option is worth keeping. A value, so another option can ask for less.
public struct ComparisonRules: Hashable, Sendable {
    public let minimumGain: Double
    /// The most the two loads without the option may differ.
    public let noiseLimit: Double

    public static let expertCache = ComparisonRules(minimumGain: 1.25, noiseLimit: 0.10)

    public init(minimumGain: Double, noiseLimit: Double) {
        self.minimumGain = minimumGain
        self.noiseLimit = noiseLimit
    }
}

/// The figures of four loads that count, as ratios of reply speed.
public struct ComparisonFigures: Sendable, Equatable {
    /// The second sending of the medium message is left out: the engine may reuse it.
    static let judgedPrompts: [FixedPrompt] = [.short, .medium, .long]

    /// With the option against without it, over the four loads.
    public let gain: Double
    /// How much the two loads without the option differ.
    public let noise: Double
    /// The second load against the first.
    public let firstHalf: Double
    /// The third load against the fourth.
    public let secondHalf: Double
    /// Seconds more until the first word of the long message; negative when it comes sooner.
    public let longDelay: Double
    /// The most the two loads without the option differ in that.
    public let longDelayLimit: Double

    /// Nil without four loads that count, all of them with speeds.
    public init?(_ session: ComparisonSession) {
        guard let runs = Runs(session) else { return nil }
        let speeds = Self.judgedPrompts.compactMap { runs.values(for: $0) { $0.decodeTokensPerSecond } }
        guard speeds.count == Self.judgedPrompts.count,
              speeds.allSatisfy({ $0.firstOff > 0 && $0.lastOff > 0 }),
              let firstWord = runs.values(for: .long, { $0.timeToFirstToken }),
              let gain = CapabilityPerfSummary.median(speeds.map {
                  ($0.firstOn + $0.lastOn) / ($0.firstOff + $0.lastOff)
              }),
              let noise = CapabilityPerfSummary.median(speeds.map {
                  max($0.firstOff, $0.lastOff) / min($0.firstOff, $0.lastOff) - 1
              }),
              let firstHalf = CapabilityPerfSummary.median(speeds.map { $0.firstOn / $0.firstOff }),
              let secondHalf = CapabilityPerfSummary.median(speeds.map { $0.lastOn / $0.lastOff }) else { return nil }
        self.gain = gain
        self.noise = noise
        self.firstHalf = firstHalf
        self.secondHalf = secondHalf
        longDelay = (firstWord.firstOn + firstWord.lastOn - firstWord.firstOff - firstWord.lastOff) / 2
        longDelayLimit = abs(firstWord.firstOff - firstWord.lastOff)
    }
}

/// The four loads that count, by what they ran with and not by their place.
struct Runs {
    struct Values {
        let firstOff, firstOn, lastOn, lastOff: Double
    }

    let firstOff, firstOn, lastOn, lastOff: ComparisonArm

    init?(_ session: ComparisonSession) {
        let (off, on) = (session.countingArms.filter { !$0.isOn }, session.countingArms.filter(\.isOn))
        guard off.count == 2, on.count == 2 else { return nil }
        (firstOff, lastOff, firstOn, lastOn) = (off[0], off[1], on[0], on[1])
    }

    func values(for prompt: FixedPrompt, _ figure: (ProbePerf) -> Double?) -> Values? {
        func value(_ arm: ComparisonArm) -> Double? { arm.reply(to: prompt)?.perf.flatMap(figure) }
        guard let first = value(firstOff), let second = value(firstOn), let third = value(lastOn),
              let fourth = value(lastOff) else { return nil }
        return Values(firstOff: first, firstOn: second, lastOn: third, lastOff: fourth)
    }
}

/// Where two replies stop being the same.
public struct TextDifference: Codable, Hashable, Sendable {
    private static let excerpt = 40

    /// Counted from 1.
    public let character: Int
    /// Up to 40 characters of each from there.
    public let first: String
    public let other: String

    /// Nil when both are the same.
    public init?(_ first: String, _ other: String) {
        guard first != other else { return nil }
        let shared = zip(first, other).prefix { $0 == $1 }.count
        character = shared + 1
        self.first = String(first.dropFirst(shared).prefix(Self.excerpt))
        self.other = String(other.dropFirst(shared).prefix(Self.excerpt))
    }
}

/// The first difference of one reply from the same message's in the first load that counts.
public struct ReplyDifference: Codable, Hashable, Sendable {
    public let prompt: FixedPrompt
    /// Counted from 1, as the screen names it.
    public let load: Int
    public let isOn: Bool
    public let found: TextDifference

    /// By message, then by load; replies with the same text are left out.
    public static func all(in session: ComparisonSession) -> [ReplyDifference] {
        guard let first = session.countingArms.first else { return [] }
        return FixedPrompt.allCases.flatMap { prompt in
            session.countingArms.dropFirst().compactMap { arm in
                guard let expected = first.reply(to: prompt)?.text, let text = arm.reply(to: prompt)?.text,
                      let found = TextDifference(expected, text) else { return nil }
                return ReplyDifference(prompt: prompt, load: arm.position + 1, isOn: arm.isOn, found: found)
            }
        }
    }
}

public enum TextOutcome: Sendable, Equatable {
    case same, withOption
    /// The two loads without the option differ too, so the option cannot be blamed.
    case engineVaries

    /// Nil without four loads that count.
    public init?(_ session: ComparisonSession) {
        guard let runs = Runs(session) else { return nil }
        func differs(_ arm: ComparisonArm) -> Bool {
            FixedPrompt.allCases.contains { runs.firstOff.reply(to: $0)?.text != arm.reply(to: $0)?.text }
        }
        self = if differs(runs.lastOff) {
            .engineVaries
        } else {
            differs(runs.firstOn) || differs(runs.lastOn) ? .withOption : .same
        }
    }
}

/// The plan's rule, not statistics: four loads and three messages are few. The app changes no setting for any of them.
public enum ComparisonVerdict: String, Codable, Sendable, CaseIterable {
    case incomplete, unclear, noResult, firstWordLater, textDiffers, keep

    /// Below any figure a phone can give; only for the rounding of the divisions.
    private static let rounding = 1e-9

    public init(_ session: ComparisonSession, rules: ComparisonRules = .expertCache) {
        guard session.ending == .finished, let figures = ComparisonFigures(session),
              let text = TextOutcome(session) else {
            self = .incomplete
            return
        }
        self = if figures.noise > rules.noiseLimit + Self.rounding {
            .unclear
        } else if figures.gain < rules.minimumGain - Self.rounding || min(figures.firstHalf, figures.secondHalf) <= 1
            || figures.gain - 1 <= figures.noise {
            .noResult
        } else if figures.longDelay > figures.longDelayLimit + Self.rounding {
            .firstWordLater
        } else {
            text == .same ? .keep : .textDiffers
        }
    }
}
