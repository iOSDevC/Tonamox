import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ComparisonVerdictTests {
    private typealias Script = ScriptedComparison

    /// Reply speeds of the four loads, in the order they ran.
    private static func session(_ speeds: [Double], longFirstWord: [Double] = [2, 2, 2, 2],
                                text: @escaping (Int, Bool) -> String = { _, _ in "igual" }) throws
        -> ComparisonSession {
        try Script.finished { load, isOn, prompt in
            Script.reply(prompt, speed: speeds[load], firstWord: prompt == .long ? longFirstWord[load] : 1,
                         text: text(load, isOn))
        }
    }

    private static func verdict(_ speeds: [Double], longFirstWord: [Double] = [2, 2, 2, 2],
                                text: @escaping (Int, Bool) -> String = { _, _ in "igual" }) throws
        -> ComparisonVerdict {
        ComparisonVerdict(try session(speeds, longFirstWord: longFirstWord, text: text))
    }

    /// The option does nothing here; the phone just slows down from load to load.
    @Test func aPhoneThatSlowsDownIsNotADifference() throws {
        let session = try Self.session([10, 9.7, 9.4, 9.1])
        #expect(abs(try #require(ComparisonFigures(session)).gain - 1) < 1e-9)
        #expect(ComparisonVerdict(session) == .noResult)
        #expect(try Self.verdict([10, 9, 8, 7]) == .unclear)
    }

    @Test func theMinimumIsAQuarterMore() throws {
        #expect(try Self.verdict([10, 12.5, 12.5, 10]) == .keep)
        #expect(try Self.verdict([10, 12.4, 12.4, 10]) == .noResult)
        #expect(ComparisonVerdict(try Self.session([10, 11.5, 11.5, 10]),
                                  rules: ComparisonRules(minimumGain: 1.1, noiseLimit: 0.1)) == .keep)
    }

    @Test func bothHalvesMustGain() throws {
        let session = try Self.session([10, 20, 10, 10])
        #expect(ComparisonVerdict(session) == .noResult)
        let texts = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) { MeasurementText.verdict(.noResult, session: session) }
        }
        #expect(zip(texts, ["una de las dos cargas con caché no fue más rápida",
                            "one of the two loads with the cache was not faster",
                            "두 번의 로드 중 하나가 더 빠르지 않았으므로", "有一次并未更快"]).allSatisfy { $0.contains($1) })
    }

    @Test func theNoiseHasALimit() throws {
        #expect(try Self.verdict([11, 20, 20, 10]) == .keep)
        #expect(try Self.verdict([11.02, 20, 20, 10]) == .unclear)
    }

    /// The gain must be larger than the noise even when the rules ask for less.
    @Test func aGainInsideTheNoiseIsNoResult() throws {
        let rules = ComparisonRules(minimumGain: 1.01, noiseLimit: 0.10)
        #expect(ComparisonVerdict(try Self.session([10.8, 11, 11, 10]), rules: rules) == .noResult)
    }

    @Test func theFirstWordOfTheLongMessageMayNotComeLater() throws {
        let speeds = [10, 13, 13, 10.0]
        #expect(try Self.verdict(speeds, longFirstWord: [2, 2.5, 2.5, 2.5]) == .keep)
        #expect(try Self.verdict(speeds, longFirstWord: [2, 2.8, 2.8, 2.5]) == .firstWordLater)
    }

    @Test func anotherTextIsForTheUserToAccept() throws {
        let speeds = [10, 13, 13, 10.0]
        let changed = try Self.session(speeds) { _, isOn in isOn ? "otro" : "igual" }
        #expect(TextOutcome(changed) == .withOption && ComparisonVerdict(changed) == .textDiffers)
        let varies = try Self.session(speeds) { load, _ in load == 3 ? "otro" : "igual" }
        #expect(TextOutcome(varies) == .engineVaries && ComparisonVerdict(varies) == .textDiffers)
        #expect(TextOutcome(try Self.session(speeds)) == .same)
    }

    @Test func eachDifferenceIsFoundAgainstTheFirstLoad() throws {
        let session = try Script.finished { load, _, prompt in
            Script.reply(prompt, text: load == 2 && prompt == .medium ? "igual y más" : "igual")
        }
        let found = ReplyDifference.all(in: session)
        #expect(found.count == 1)
        let only = try #require(found.first)
        #expect(only.prompt == .medium && only.load == 3 && only.isOn && only.found.character == 6)
        #expect(MeasurementText.difference(only)
                == "Medio · Carga 3 · con caché · Primera diferencia: carácter 6, «» / « y más»")
        #expect(ReplyDifference.all(in: Script.session(try Script.plan())).isEmpty)
    }

    @Test func theSecondSendingIsNotInTheFigures() throws {
        let session = try Script.finished { _, isOn, prompt in
            Script.reply(prompt, speed: prompt == .mediumAgain && isOn ? 100 : 10)
        }
        #expect(try #require(ComparisonFigures(session)).gain == 1)
    }

    @Test func withoutFourLoadsThereIsNoVerdict() throws {
        var session = Script.session(try Script.plan())
        #expect(ComparisonVerdict(session) == .incomplete && TextOutcome(session) == nil)
        session.end(.stopped, at: Script.start)
        #expect(ComparisonVerdict(session) == .incomplete)
        #expect(MeasurementText.verdict(.incomplete, session: session) == "Sin terminar: la detuviste.")
    }

    @Test func theDifferenceCountsCharacters() throws {
        #expect(TextDifference("igual", "igual") == nil)
        let emoji = try #require(TextDifference("👩‍👩‍👧é uno", "👩‍👩‍👧é dos"))
        #expect(emoji.character == 4 && emoji.first == "uno" && emoji.other == "dos")
        let shorter = try #require(TextDifference("uno", "uno dos"))
        #expect(shorter.character == 4 && shorter.first.isEmpty && shorter.other == " dos")
        let long = try #require(TextDifference("a" + String(repeating: "b", count: 90), "c"))
        #expect(long.character == 1 && long.first.count == 40)
    }
}
