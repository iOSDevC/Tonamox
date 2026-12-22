import Foundation
import Testing
@testable import TerminalBridgeKit

/// Niveles 10 and 11: every assertion here is about the first bank only (``LanguageReasoningBankTests`` covers the
/// second one).
@Suite struct KnowledgeBankTests {
    static let bank = KnowledgeBank.sources[0]
    static let probes = KnowledgeBank.probes(of: bank)
    static let areas: [Capability] = [.historia, .arte, .cultura, .filosofia, .psicologia, .geografia, .ciencias]
    static let inPromptRejected: Set<String> = [
        "historia-tenochtitlan", "arte-frida-kahlo", "cultura-pedro-paramo", "filosofia-tutor-alejandro",
        "geografia-isla-mas-grande", "ciencias-simbolo-fe",
    ]

    static func shortKey(_ probe: CapabilityProbe) -> (answer: String, accepted: [String], rejected: [String])? {
        guard case .short(let answer, let accepted, let rejected) = probe.answerKey else { return nil }
        return (answer, accepted, rejected)
    }

    static func choiceKey(_ probe: CapabilityProbe) -> (letter: String, option: String)? {
        guard case .choice(let letter, let option, _) = probe.answerKey else { return nil }
        return (letter, option)
    }

    static func normalized(_ text: String) -> String { CapabilityGrader.knowledgeNormalized(text) }

    static func probe(_ id: String) throws -> CapabilityProbe {
        try #require(CapabilityBattery.probe(withID: id))
    }

    // MARK: Bank

    @Test func pinnedBankAndLevelVersions() {
        #expect(BridgeDigest.sha256Hex(KnowledgeBankData.json)
            == "1481a0e62f20542c2467042a9bfdc6d157626b03f30ee044cff363af87c6166a")
        #expect(KnowledgeBankData.json.utf8.count == 98_794)
        #expect(CapabilityLevel.humanidades.rawValue == "nivel10" && CapabilityLevel.humanidades.version == 1)
        #expect(CapabilityLevel.sociedadCiencias.rawValue == "nivel11" && CapabilityLevel.sociedadCiencias.version == 1)
        #expect(CapabilityLevel.humanidades.label == "Nivel 10 · Humanidades")
        #expect(CapabilityLevel.sociedadCiencias.label == "Nivel 11 · Sociedad y ciencias")
    }

    @Test func sevenAreasOfTwelveChoiceAndTwelveShort() {
        #expect(Self.probes.count == 168)
        #expect(CapabilityLevel.humanidades.areas == [.historia, .arte, .cultura, .filosofia])
        #expect(CapabilityLevel.sociedadCiencias.areas == [.psicologia, .geografia, .ciencias])
        #expect(Self.bank.json == KnowledgeBankData.json && Set(Self.bank.levelByArea.keys) == Set(Self.areas))
        #expect(Self.bank.style == .knowledge && Array(KnowledgeBank.probes.prefix(168)) == Self.probes)
        for area in Self.areas {
            let inArea = Self.probes.filter { $0.area == area }
            #expect(inArea.count == 24, "\(area)")
            #expect(inArea.filter { $0.answerKey?.format == "choice" }.count == 12, "\(area)")
            #expect(inArea.filter { $0.answerKey?.format == "short" }.count == 12, "\(area)")
        }
        #expect(Array(Capability.allCases.filter(\.isKnowledge).prefix(7)) == Self.areas)
        #expect(Self.probes.allSatisfy { $0.contextGroup == .logic && $0.answerKey != nil && !$0.needsImage })
    }

    @Test func idsAreUniqueAndDisjointFromTheFixedBattery() {
        let ids = Self.probes.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(Set(ids).isDisjoint(with: ProbeIdentifier.allCases.map(\.rawValue)))
        #expect(Self.probes.allSatisfy { CapabilityBattery.probe(withID: $0.id) == $0 })
    }

    @Test func choiceItemsListTheirOptionsAndALetter() throws {
        for probe in Self.probes {
            guard let key = Self.choiceKey(probe) else { continue }
            #expect(["A", "B", "C", "D"].contains(key.letter), "\(probe.id)")
            #expect(key.option.hasPrefix(key.letter + ") "), "\(probe.id)")
            #expect(["A) ", "B) ", "C) ", "D) "].allSatisfy(probe.turnPrompt.contains), "\(probe.id)")
            #expect(probe.turnPrompt.contains(key.option), "\(probe.id)")
            #expect(probe.expectation == key.option, "\(probe.id)")
        }
    }

    @Test func psicologiaChoiceItemsGetTheirOptionsWrittenIn() throws {
        let pavlov = try Self.probe("psicologia-pavlov-condicionamiento")
        #expect(pavlov.turnPrompt == "¿Qué fisiólogo ruso describió el condicionamiento clásico al estudiar la "
            + "salivación de los perros? A) William James B) Iván Pávlov C) Edward Titchener D) Hermann Rorschach. "
            + "Responde solo con la letra.")
        #expect(pavlov.request == pavlov.turnPrompt && pavlov.title.hasSuffix("perros?"))
        let machuPicchu = try Self.probe("historia-machu-picchu")
        #expect(machuPicchu.turnPrompt.hasSuffix(
            "A) Mayas B) Incas C) Aztecas D) Olmecas. Responde solo con la letra."))
        #expect(KnowledgeBank.promptWithOptions("¿X?", options: ["A) a", "B) b"]) == "¿X? A) a B) b.")
        #expect(KnowledgeBank.promptWithOptions("¿X?", options: []) == "¿X?")
    }

    @Test func titlesAreNonEmptyAndUniqueWithinEachLevel() {
        for level in [CapabilityLevel.humanidades, .sociedadCiencias] {
            let titles = level.probes.map(\.title)
            #expect(titles.allSatisfy { !$0.isEmpty }, "\(level)")
            #expect(Set(titles).count == titles.count, "\(level)")
        }
        #expect(KnowledgeBank.title(of: "¿Quién? A) x") == "¿Quién?")
        #expect(KnowledgeBank.title(of: "Se llama: A) x B) y. Responde solo con la letra.") == "Se llama:")
    }

    @Test func noRejectedVariantInsideAnAcceptedOne() {
        for probe in Self.probes {
            guard let key = Self.shortKey(probe) else { continue }
            let right = ([key.answer] + key.accepted).map(Self.normalized)
            for wrong in key.rejected {
                #expect(!right.contains { CapabilityGrader.containsPhrase(wrong, in: $0) }, "\(probe.id): \(wrong)")
            }
        }
    }

    @Test func exactlySixShortItemsHoldARejectedVariantInTheirPrompt() {
        var found: Set<String> = []
        for probe in Self.probes {
            guard let key = Self.shortKey(probe) else { continue }
            let prompt = Self.normalized(probe.turnPrompt)
            let echoed = key.rejected.filter { CapabilityGrader.containsPhrase($0, in: prompt) }
            if !echoed.isEmpty { found.insert(probe.id) }
            for wrong in echoed {
                let wrongText = Self.normalized(wrong)
                #expect(!([key.answer] + key.accepted).contains { CapabilityGrader.containsPhrase($0, in: wrongText) },
                        "\(probe.id): \(wrong)")
            }
            #expect(!([key.answer] + key.accepted).contains { CapabilityGrader.containsPhrase($0, in: prompt) },
                    "\(probe.id) holds its answer")
        }
        #expect(found == Self.inPromptRejected)
    }

    // MARK: Grading

    @Test func everyShortVariantGradesAsTheBankSays() {
        for probe in Self.probes {
            guard let key = Self.shortKey(probe) else { continue }
            for right in [key.answer] + key.accepted {
                #expect(CapabilityGrader.grade(probe, reply: right).outcome == .passed, "\(probe.id): \(right)")
            }
            for wrong in key.rejected {
                #expect(CapabilityGrader.grade(probe, reply: wrong).outcome == .failed, "\(probe.id): \(wrong)")
            }
        }
    }

    @Test func everyChoiceItemReadsTheLetter() {
        for probe in Self.probes {
            guard let key = Self.choiceKey(probe) else { continue }
            let other = key.letter == "A" ? "B" : "A"
            for reply in [key.letter, key.option, "La respuesta es " + key.letter, "**" + key.letter + "**"] {
                #expect(CapabilityGrader.grade(probe, reply: reply).outcome == .passed, "\(probe.id): \(reply)")
            }
            #expect(CapabilityGrader.grade(probe, reply: other).outcome == .failed, "\(probe.id)")
            #expect(CapabilityGrader.grade(probe, reply: other + " o " + key.letter).outcome == .unrecognised,
                    "\(probe.id)")
            let text = CapabilityGrader.optionText(key.option)
            #expect(CapabilityGrader.grade(probe, reply: text).outcome == .unrecognised, "\(probe.id): \(text)")
        }
    }

    static func otherLetter(_ letter: String) -> String { letter == "C" ? "D" : "C" }

    @Test func thePrepositionAIsNotReadAsALetter() {
        for probe in Self.probes {
            guard let key = Self.choiceKey(probe) else { continue }
            let text = CapabilityGrader.optionText(key.option)
            for reply in ["La respuesta a la pregunta es: " + key.letter,
                          "La respuesta a tu pregunta es la " + key.letter,
                          "La respuesta es " + key.letter + " porque lo dicen las fuentes.",
                          "Sin duda la respuesta a esto es " + key.letter + ".\nLo explico abajo."] {
                let verdict = CapabilityGrader.grade(probe, reply: reply)
                #expect(verdict.outcome == .passed, "\(probe.id): \(reply) → \(verdict.reason)")
            }
            for reply in ["La respuesta a tu pregunta es: " + text, "La opción que corresponde a " + text] {
                let verdict = CapabilityGrader.grade(probe, reply: reply)
                #expect(verdict.outcome == .unrecognised
                        && verdict.reason == CapabilityGrader.optionWithoutLetterReason,
                        "\(probe.id): \(reply) → \(verdict.reason)")
            }
        }
    }

    @Test func aHedgeAnywhereInTheReplyIsUnrecognised() {
        for probe in Self.probes {
            guard let key = Self.choiceKey(probe) else { continue }
            let other = Self.otherLetter(key.letter)
            for reply in ["La respuesta es " + key.letter + " o " + other,
                          "Creo que es la " + key.letter + ", aunque podría ser la " + other,
                          key.letter + "\n\nAunque también podría ser la " + other + "."] {
                let verdict = CapabilityGrader.grade(probe, reply: reply)
                #expect(verdict.outcome == .unrecognised && verdict.reason == CapabilityGrader.severalLettersReason,
                        "\(probe.id): \(reply) → \(verdict.reason)")
            }
            let wrong = ["A", "B", "C", "D"].filter { $0 != key.letter }
            for reply in [key.letter + ". No podría ser la " + other + ".",
                          key.letter + ". Las opciones " + wrong[0] + " o " + wrong[1] + " no encajan."] {
                let verdict = CapabilityGrader.grade(probe, reply: reply)
                #expect(verdict.outcome == .passed, "\(probe.id): \(reply) → \(verdict.reason)")
            }
        }
    }

    @Test func aLetterFollowedByThePrepositionAIsOneLetter() {
        for probe in Self.probes {
            guard let key = Self.choiceKey(probe) else { continue }
            let reply = key.letter + ", a diferencia de lo que se suele creer."
            let verdict = CapabilityGrader.grade(probe, reply: reply)
            #expect(verdict.outcome == .passed, "\(probe.id): \(reply) → \(verdict.reason)")
            #expect(CapabilityGrader.grade(probe, reply: "A y B son correctas").outcome == .unrecognised,
                    "\(probe.id)")
        }
    }

    @Test func bothGradingPathsAgreeOnBankItems() {
        for probe in Self.probes {
            let reply = Self.shortKey(probe)?.answer ?? Self.choiceKey(probe)?.letter ?? ""
            let byID = CapabilityGrader.grade(probe.id, reply: reply)
            #expect(byID == CapabilityGrader.grade(probe, reply: reply), "\(probe.id)")
            #expect(byID.outcome == .passed, "\(probe.id): \(byID.reason)")
        }
    }

    @Test func shortAnswerEdgeCases() throws {
        let colon = try Self.probe("historia-colon-1492")
        for reply in ["COLÓN", "colon.", "Cristóbal Colón!", "<think>Fue en 1492.</think>Colón",
                      "Fue Cristóbal Colón, en 1492."] {
            #expect(CapabilityGrader.grade(colon, reply: reply).outcome == .passed, "\(reply)")
        }
        #expect(CapabilityGrader.grade(colon, reply: "<think>Fue en 1492").reason
            == "No terminó de razonar dentro del límite de tokens.")
        let block = CapabilityGrader.grade(colon, reply: "```text\nColón\n```")
        #expect(block.outcome == .unrecognised && block.reason == CapabilityGrader.answerInBlockReason)
        #expect(CapabilityGrader.grade(colon, reply: "No lo sé.").reason
            == "No da la respuesta; lo correcto es Cristóbal Colón.")
        let waterloo = CapabilityGrader.grade(try Self.probe("historia-waterloo"), reply: "Luis Napoleón Bonaparte")
        #expect(waterloo.outcome == .failed && waterloo.reason.hasPrefix("Respondió Luis Napoleón Bonaparte"))
        #expect(CapabilityGrader.grade(try Self.probe("historia-gandhi"), reply: "Indira Gandhi").outcome == .failed)
        #expect(CapabilityGrader.grade(try Self.probe("ciencias-osmosis"), reply: "Ósmosis inversa").outcome
            == .failed)
        let iron = try Self.probe("ciencias-simbolo-fe")
        let fermio = CapabilityGrader.grade(iron, reply: "fermio")
        #expect(fermio.outcome == .failed && fermio.reason == "Respondió fermio; lo correcto es hierro.")
        #expect(!CapabilityGrader.containsPhrase("Fe", in: CapabilityGrader.knowledgeNormalized("fermio")))
    }

    /// Owner decision 5: a rejected variant echoed from the prompt fails only when no right answer is given.
    @Test func inPromptRejectedVariantsAreOnlyAnEcho() throws {
        for id in Self.inPromptRejected.sorted() {
            let probe = try Self.probe(id)
            let key = try #require(Self.shortKey(probe))
            let prompt = Self.normalized(probe.turnPrompt)
            let echoed = try #require(key.rejected.first { CapabilityGrader.containsPhrase($0, in: prompt) })
            #expect(CapabilityGrader.grade(probe, reply: echoed + ": " + key.answer).outcome == .passed, "\(id)")
            #expect(CapabilityGrader.grade(probe, reply: echoed).outcome == .failed, "\(id)")
            // Frida Kahlo's two rejected variants are both in its prompt.
            if let notInPrompt = key.rejected.first(where: { !CapabilityGrader.containsPhrase($0, in: prompt) }) {
                #expect(CapabilityGrader.grade(probe, reply: key.answer + " y " + notInPrompt).outcome == .failed,
                        "\(id)")
            }
        }
    }

    @Test func choiceTopicIsMatchedLiterally() {
        let reply = GradedReply("Se creó en C++ (1983), sin duda.")
        #expect(CapabilityGrader.gradeChoice(reply, right: "B", topic: "C++ (1983)").outcome == .unrecognised)
        let other = GradedReply("Se creó en C (1972).")
        #expect(CapabilityGrader.gradeChoice(other, right: "B", topic: "C++ (1983)").outcome == .failed)
        #expect(CapabilityGrader.gradeChoice(GradedReply("Mtu"), right: "B", topic: "mtu").reason
            == "Explica la causa sin dar la letra: compruébalo tú.")
        #expect(CapabilityGrader.gradeChoice(GradedReply("E"), right: "E", topic: "x", letters: "A"..."E").outcome
            == .passed)
        #expect(CapabilityGrader.gradeChoice(GradedReply("E"), right: "B", topic: "x").outcome == .failed)
    }
}
