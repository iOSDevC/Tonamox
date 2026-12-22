import Foundation
import Testing
@testable import TerminalBridgeKit

/// Niveles 12 and 13: the second bank, its prompts and titles, and every grader it adds.
@Suite struct LanguageReasoningBankTests {
    static let bank = KnowledgeBank.sources[1]
    static let probes = KnowledgeBank.probes(of: bank)
    static let areas: [Capability] = [
        .inferencia, .emociones, .lectura, .problemasMatematicos, .instruccionesVerificables, .razonamientoLogico,
    ]

    static func probe(_ id: String) throws -> CapabilityProbe {
        try #require(CapabilityBattery.probe(withID: id))
    }

    static func grade(_ probe: CapabilityProbe, _ reply: String) -> ProbeVerdict {
        CapabilityGrader.grade(probe, reply: reply)
    }

    static func ruleName(_ rule: TextConstraint) -> String {
        switch rule {
        case .maxWords: "maxWords"
        case .minWords: "minWords"
        case .includeWords: "includeWords"
        case .excludeWords: "excludeWords"
        case .lowercase: "lowercase"
        case .noCommas: "noCommas"
        case .startsWith: "startsWith"
        case .endsWith: "endsWith"
        case .bulletCount: "bulletCount"
        case .sentenceCount: "sentenceCount"
        case .json: "json"
        }
    }

    struct ConstraintFixture: Decodable {
        let id: String
        let good: String
        let bad: String
    }

    static func fixtures() throws -> [ConstraintFixture] {
        let url = try #require(Bundle.module.url(forResource: "constraint-replies", withExtension: "json",
                                                 subdirectory: "Fixtures/LanguageReasoning"))
        return try JSONDecoder().decode([ConstraintFixture].self, from: Data(contentsOf: url))
    }

    // MARK: Bank

    @Test func pinnedBankAndLevelVersions() {
        #expect(BridgeDigest.sha256Hex(LanguageReasoningBankData.json)
            == "64575c69cc93ac60b783e118e14992c42427f6d6d0cfd0b54b881ea3c2d413e3")
        #expect(LanguageReasoningBankData.json.utf8.count == 89_910)
        #expect(Self.bank.json == LanguageReasoningBankData.json && Self.bank.style == .languageReasoning)
        #expect(CapabilityLevel.lenguaje.rawValue == "nivel12" && CapabilityLevel.lenguaje.version == 1)
        #expect(CapabilityLevel.razonamientoAplicado.rawValue == "nivel13"
            && CapabilityLevel.razonamientoAplicado.version == 1)
        #expect(CapabilityLevel.lenguaje.label == "Nivel 12 · Lenguaje")
        #expect(CapabilityLevel.razonamientoAplicado.label == "Nivel 13 · Razonamiento aplicado")
        #expect(CapabilityLevel.lenguaje.isSampled && CapabilityLevel.razonamientoAplicado.isSampled)
        #expect(CapabilityLevel.lenguaje.runSize == 24 && CapabilityLevel.razonamientoAplicado.runSize == 24)
    }

    @Test func sixAreasOfTwentyFourWithTheirKinds() {
        #expect(Self.probes.count == 144)
        #expect(Array(KnowledgeBank.probes.suffix(144)) == Self.probes)
        #expect(CapabilityLevel.lenguaje.areas == [.inferencia, .emociones, .lectura])
        #expect(CapabilityLevel.razonamientoAplicado.areas
            == [.problemasMatematicos, .instruccionesVerificables, .razonamientoLogico])
        #expect(Self.areas.map(\.rawValue) == ["inferencia", "emociones", "lectura", "matematicas-texto",
                                               "instrucciones-verificables", "razonamiento-logico"])
        #expect(Self.areas.map(\.title) == ["Inferencia y paráfrasis", "Emociones", "Lectura",
                                            "Problemas de matemáticas", "Instrucciones verificables",
                                            "Razonamiento lógico"])
        #expect(Array(Capability.allCases.filter(\.isKnowledge).suffix(6)) == Self.areas)
        #expect(Self.areas.allSatisfy { $0.catalogueDomain == nil })
        let kinds: [Capability: [String: Int]] = [
            .inferencia: ["choice": 24], .emociones: ["choice": 24], .lectura: ["short": 24],
            .problemasMatematicos: ["number": 24], .instruccionesVerificables: ["constraint": 24],
            .razonamientoLogico: ["choice": 12, "short": 12],
        ]
        for area in Self.areas {
            #expect(Self.formats(Self.probes.filter { $0.area == area }) == kinds[area], "\(area)")
        }
        #expect(Self.probes.allSatisfy { $0.contextGroup == .logic && !$0.needsImage })
        let shorts = Self.probes.filter { $0.answerKey?.format == "short" }
        #expect(shorts.allSatisfy { if case .extract = $0.answerKey { true } else { false } })
    }

    @Test func idsAreUniqueAndDisjointFromTheOtherProbes() {
        let ids = Self.probes.map(\.id)
        #expect(Set(ids).count == 144)
        #expect(Set(ids).isDisjoint(with: ProbeIdentifier.allCases.map(\.rawValue)))
        #expect(Set(ids).isDisjoint(with: KnowledgeBank.probes(of: KnowledgeBank.sources[0]).map(\.id)))
        #expect(Self.probes.allSatisfy { CapabilityBattery.probe(withID: $0.id) == $0 })
    }

    @Test func choicePromptsListEveryOptionAndEndWithTheInstruction() throws {
        var optionCounts: [Capability: [Int]] = [:]
        for probe in Self.probes {
            guard case .choice(let letter, let option, let optionCount) = probe.answerKey else { continue }
            optionCounts[probe.area, default: []].append(optionCount)
            let letters = ["A", "B", "C", "D"].prefix(optionCount)
            #expect(letters.contains(letter) && option.hasPrefix(letter + ") "), "\(probe.id)")
            #expect(letters.allSatisfy { probe.turnPrompt.contains("\n" + $0 + ") ") }, "\(probe.id)")
            #expect(!probe.turnPrompt.contains("\n" + ["A", "B", "C", "D", "E"][optionCount] + ") "), "\(probe.id)")
            #expect(probe.turnPrompt.hasSuffix("\n" + KnowledgeBank.letterInstruction), "\(probe.id)")
            #expect(probe.request == probe.turnPrompt && probe.expectation == option, "\(probe.id)")
        }
        #expect(optionCounts[.inferencia]?.filter { $0 == 3 }.count == 16)
        #expect(optionCounts[.inferencia]?.filter { $0 == 2 }.count == 8)
        #expect(optionCounts[.emociones]?.allSatisfy { $0 == 4 } == true)
        #expect(optionCounts[.razonamientoLogico] == Array(repeating: 4, count: 12))
        let emotion = try Self.probe("emo-001")
        #expect(emotion.turnPrompt == "Frase: «¡Me dieron la beca que pedí y esta noche lo celebramos con toda la "
            + "familia!» ¿Cuál es la emoción dominante de quien habla?\nA) miedo\nB) alegría\nC) asco\nD) culpa\n"
            + "Responde solo con la letra.")
        let inference = try Self.probe("infpar-nli-01")
        #expect(inference.turnPrompt.hasPrefix("Premisa: \"Lucía terminó")
            && inference.turnPrompt.hasSuffix("C) Ni una ni otra\nResponde solo con la letra."))
        #expect(KnowledgeBank.promptWithOptionLines("¿X? Responde solo con la letra.", options: ["A) a", "B) b"])
            == "¿X?\nA) a\nB) b\nResponde solo con la letra.")
        #expect(KnowledgeBank.promptWithOptionLines("¿X?", options: []) == "¿X?")
    }

    @Test func titlesAreShortAndUniqueWithinEachLevel() throws {
        for level in [CapabilityLevel.lenguaje, .razonamientoAplicado] {
            let titles = level.probes.map(\.title)
            #expect(titles.allSatisfy { !$0.isEmpty && $0.count <= KnowledgeBank.titleLimit + 1 }, "\(level)")
            #expect(Set(titles).count == titles.count, "\(level)")
        }
        #expect(try Self.probe("lectura-faro-constructor").title == "¿Quién construyó el faro de la isla Valdora?")
        #expect(try Self.probe("emo-001").title
            == "«¡Me dieron la beca que pedí y esta noche lo celebramos con toda la…")
        #expect(try Self.probe("infpar-nli-01").title == "\"Lucía terminó de pintar la cerca antes del almuerzo.\"")
        #expect(try Self.probe("mat-e01").title == "Una caja de galletas tiene 6 filas con 8 galletas en cada fila.")
        #expect(try Self.probe("instr-frase-cafe").title == "Escribe una frase sobre el café.")
        #expect(KnowledgeBank.sentenceTitle(of: "Texto: Mide 3.5 metros. Fin.") == "Mide 3.5 metros.")
    }

    @Test func expectationsNameWhatPasses() throws {
        #expect(try Self.probe("infpar-nli-01").expectation == "A) Se deduce")
        #expect(try Self.probe("lectura-faro-constructor").expectation == "Tomás Ibarra (también: Tomas Ibarra)")
        #expect(try Self.probe("mat-e01").expectation == "43")
        #expect(try Self.probe("instr-frase-cafe").expectation == "Como máximo 15 palabras.")
        #expect(try Self.probe("instr-regar-plantas").expectation
            == "Exactamente 3 líneas que empiezan con \"- \".\nSin comas.\nTermina con \"Listo.\"")
        #expect(try Self.probe("instr-mensaje-equipo").expectation
            == "Empieza con \"Equipo:\".\nExactamente 3 oraciones.")
        #expect(try Self.probe("instr-anuncio-feria").expectation.hasSuffix("Termina con \"¡Te esperamos!\""))
    }

    @Test func everyConstraintItemDecodesAllItsRules() {
        var uses: [String: Int] = [:]
        var items = 0
        for probe in Self.probes {
            guard case .constraints(let rules) = probe.answerKey else { continue }
            items += 1
            for rule in rules { uses[Self.ruleName(rule), default: 0] += 1 }
        }
        #expect(items == 24)
        #expect(uses == ["bulletCount": 6, "noCommas": 5, "sentenceCount": 5, "includeWords": 5, "maxWords": 4,
                         "lowercase": 4, "endsWith": 4, "startsWith": 4, "minWords": 3, "excludeWords": 3, "json": 2])
    }

    @Test func extractCapsAreTwiceTheLongestAcceptedSpan() throws {
        guard case .extract(_, _, _, let cap) = try Self.probe("lectura-masa-reposo").answerKey else {
            Issue.record("not an extract item")
            return
        }
        #expect(cap == 6)
        guard case .extract(_, _, _, let tea) = try Self.probe("lectura-te-roca-sombra").answerKey else {
            Issue.record("not an extract item")
            return
        }
        #expect(tea == 12)
    }

    // MARK: Bank-wide self-check (both grading paths)

    static func expectBoth(_ probe: CapabilityProbe, _ reply: String, _ outcome: ProbeOutcome,
                           sourceLocation: SourceLocation = #_sourceLocation) {
        let byProbe = grade(probe, reply)
        let byID = CapabilityGrader.grade(probe.id, reply: reply)
        #expect(byProbe == byID, "\(probe.id): \(reply)", sourceLocation: sourceLocation)
        #expect(byProbe.outcome == outcome, "\(probe.id): \(reply) → \(byProbe.reason)",
                sourceLocation: sourceLocation)
    }

    @Test func everyItemGradesAsTheBankSays() throws {
        let fixtures = Dictionary(uniqueKeysWithValues: try Self.fixtures().map { ($0.id, $0) })
        #expect(fixtures.count == 24)
        for probe in Self.probes {
            switch probe.answerKey {
            case .choice(let letter, let option, let optionCount):
                Self.expectBoth(probe, letter, .passed)
                Self.expectBoth(probe, option, .passed)
                Self.expectBoth(probe, "La respuesta es " + letter + ".", .passed)
                for wrong in ["A", "B", "C", "D"].prefix(optionCount) where wrong != letter {
                    Self.expectBoth(probe, wrong, .failed)
                }
                if optionCount < 4 {
                    Self.expectBoth(probe, ["A", "B", "C", "D"][optionCount], .unrecognised)
                }
            case .extract(let answer, let accepted, let rejected, let wordCap):
                for right in [answer] + accepted { Self.expectBoth(probe, right, .passed) }
                for wrong in rejected {
                    Self.expectBoth(probe, wrong, .failed)
                    let both = answer + " " + wrong
                    Self.expectBoth(probe, both, KnowledgeBank.wordCount(both) > wordCap ? .unrecognised : .failed)
                }
            case .number(let value, let rejected):
                Self.expectBoth(probe, "Respuesta: \(value)", .passed)
                for wrong in rejected {
                    Self.expectBoth(probe, "Respuesta: \(wrong)", .failed)
                    Self.expectBoth(probe, "Primero sale \(wrong). Respuesta: \(value)", .passed)
                }
            case .constraints:
                let fixture = try #require(fixtures[probe.id])
                Self.expectBoth(probe, fixture.good, .passed)
                Self.expectBoth(probe, fixture.bad, .failed)
            case .short, .none:
                Issue.record("\(probe.id) has no second-bank key")
            }
        }
    }

    /// Where an item has several rules, its bad fixture breaks exactly one.
    @Test func badFixturesBreakOneRule() throws {
        for fixture in try Self.fixtures() {
            let probe = try Self.probe(fixture.id)
            guard case .constraints(let rules) = probe.answerKey else {
                Issue.record("\(fixture.id) is not a constraint item")
                continue
            }
            let text = CapabilityGrader.withoutFenceLines(fixture.bad)
            #expect(rules.compactMap { CapabilityGrader.brokenRule($0, in: text) }.count == 1, "\(fixture.id)")
        }
    }

    // MARK: Strict short answers

    static func padded(_ answer: String, words: Int) -> String {
        answer + String(repeating: " sí", count: words)
    }

    @Test func echoesAndQuestionsNeverPassAnExtractItem() throws {
        var count = 0
        for probe in Self.probes {
            guard case .extract(let answer, _, let rejected, let wordCap) = probe.answerKey else { continue }
            count += 1
            let padded = Self.grade(probe, Self.padded(answer, words: wordCap))
            #expect(padded.outcome == .unrecognised && padded.reason == CapabilityGrader.longReplyReason,
                    "\(probe.id): \(padded.reason)")
            for reply in [probe.turnPrompt, "```bash\n" + probe.turnPrompt + "\n```"] {
                #expect(Self.grade(probe, reply).outcome != .passed, "\(probe.id)")
            }
            let question = KnowledgeBank.sentenceTitle(of: probe.turnPrompt)
            #expect(Self.grade(probe, question).outcome != .passed, "\(probe.id): \(question)")
            #expect(Self.grade(probe, probe.turnPrompt).reason == "Repite el enunciado.", "\(probe.id)")
            if let wrong = rejected.first, KnowledgeBank.wordCount(answer + " " + wrong) <= wordCap {
                #expect(Self.grade(probe, answer + " " + wrong).outcome == .failed, "\(probe.id)")
            }
            if let wrong = rejected.first {
                let fenced = Self.grade(probe, answer + "\n\n```text\n" + wrong + "\n```")
                #expect(fenced.outcome == .failed, "\(probe.id): \(fenced.reason)")
            }
        }
        #expect(count == 36)
    }

    @Test func aRightSpanInALongReplyIsUnrecognised() throws {
        let faro = try Self.probe("lectura-faro-constructor")
        let long = Self.grade(faro, "Según el texto que acabo de leer, quien lo hizo fue Tomás Ibarra")
        #expect(long.outcome == .unrecognised && long.reason == CapabilityGrader.longReplyReason)
        #expect(Self.grade(faro, "Lo construyó Tomás Ibarra.").outcome == .passed)
        let masa = try Self.probe("lectura-masa-reposo")
        let sentence = Self.grade(masa, "Luego la deja reposar durante dos horas.")
        #expect(sentence.outcome == .unrecognised && sentence.reason == CapabilityGrader.longReplyReason)
        #expect(Self.grade(masa, "durante dos horas").outcome == .passed)
        let wrong = Self.grade(faro, "Tomás Ibarra, en 1872")
        #expect(wrong.outcome == .failed && wrong.reason == "Respondió 1872; lo correcto es Tomás Ibarra.")
        let block = Self.grade(faro, "```text\nTomás Ibarra\n```")
        #expect(block.outcome == .unrecognised && block.reason == CapabilityGrader.answerInBlockReason)
        #expect(Self.grade(faro, "No lo sé.").reason == "No da la respuesta; lo correcto es Tomás Ibarra.")
    }

    /// Unlike Niveles 10 and 11, a rejected span from the prompt fails even beside the right answer.
    @Test func noEchoExemptionForTheSecondBank() throws {
        let animals = try Self.probe("logica-orden-animales")
        #expect(Self.grade(animals, "ardilla, lobo").outcome == .failed)
        #expect(Self.grade(animals, "lobo").outcome == .passed)
    }

    /// Working shown beside a right answer names the prompt's own names and numbers: over the cap it is the
    /// owner's call, never a wrong answer.
    @Test func aWordyRightAnswerIsUnrecognisedEvenWhenItNamesARejectedSpan() throws {
        let replies = [
            ("logica-gil-hugo-miente", "Hugo miente; Gil dice la verdad."),
            ("logica-carrera-tres", "Gael (Elsa segunda, Fermín primero)"),
            ("logica-robot-recta", "5 + 4 − 7 + 2 = 4"),
            ("logica-posicion-desde-final", "6 − 4 + 1 = 3"),
            ("logica-edades-doble", "Raúl tiene hoy 20 y Sergio 10."),
            ("lectura-pintura-barata", "La blanca, no la gris."),
        ]
        for (id, reply) in replies {
            let verdict = Self.grade(try Self.probe(id), reply)
            #expect(verdict.outcome == .unrecognised && verdict.reason == CapabilityGrader.longReplyReason,
                    "\(id): \(verdict.reason)")
        }
        #expect(Self.grade(try Self.probe("logica-gil-hugo-miente"), "Gil").outcome == .failed)
        #expect(Self.grade(try Self.probe("lectura-pintura-barata"), "la gris").outcome == .failed)
    }

    /// The cap is 2·L for logic items too: a one-word answer in a sentence goes to the owner (Open questions).
    @Test func aOneWordLogicAnswerInASentenceIsUnrecognised() throws {
        let animals = try Self.probe("logica-orden-animales")
        let verdict = Self.grade(animals, "Es el lobo.")
        #expect(verdict.outcome == .unrecognised && verdict.reason == CapabilityGrader.longReplyReason)
    }

    // MARK: Choice

    @Test func aLetterBeyondTheOptionsIsUnrecognised() throws {
        let twoOptions = try Self.probe("infpar-para-01")
        let beyond = Self.grade(twoOptions, "C")
        #expect(beyond.outcome == .unrecognised
            && beyond.reason == "Da una letra que no está entre las opciones (A-B): compruébalo tú.")
        let threeOptions = try Self.probe("infpar-nli-01")
        #expect(Self.grade(threeOptions, "D").reason
            == "Da una letra que no está entre las opciones (A-C): compruébalo tú.")
        #expect(Self.grade(threeOptions, "B) Se contradice").outcome == .failed)
        #expect(Self.grade(threeOptions, "A) Se deduce").outcome == .passed)
        #expect(CapabilityGrader.offeredLetters(3) == "A"..."C" && CapabilityGrader.offeredLetters(0) == nil)
    }

    // MARK: Number

    @Test func numberMarkerRules() throws {
        let cookies = try Self.probe("mat-e01")
        for reply in ["RESPUESTA: 43", "respuesta final: 43", "**Respuesta:** 43", "Respuesta: 43,0",
                      "Respuesta: 12\nMe equivoqué.\nRespuesta: 43", "Respuesta: 43 galletas, no 48",
                      "6 × 8 = 48; 48 − 5 = 43.\n\nRespuesta: \\boxed{43}", "```text\nRespuesta: 43\n```"] {
            let verdict = Self.grade(cookies, reply)
            #expect(verdict.outcome == .passed && verdict.reason == "Respondió 43.", "\(reply) → \(verdict.reason)")
        }
        let spelled = Self.grade(cookies, "Respuesta: cuarenta y tres")
        #expect(spelled.outcome == .unrecognised && spelled.reason.contains("escrito con letras"))
        let empty = Self.grade(cookies, "Respuesta: no lo sé")
        #expect(empty.outcome == .unrecognised && empty.reason == "Tras \"Respuesta:\" no hay número: compruébalo tú.")
        let echo = Self.grade(cookies, cookies.turnPrompt)
        #expect(echo.outcome == .unrecognised)
        let noMarker = Self.grade(cookies, "Son 48 y quedan 43.")
        #expect(noMarker.outcome == .passed
            && noMarker.reason == "Respondió 43. Sin \"Respuesta:\"; se tomó el último número.")
        let typical = Self.grade(cookies, "Respuesta: 48")
        #expect(typical.outcome == .failed
            && typical.reason == "Respondió 48 (resultado intermedio o error típico); lo correcto es 43.")
        #expect(Self.grade(cookies, "Respuesta: 44").reason == "Respondió 44; lo correcto es 43.")
        #expect(Self.grade(cookies, "No sé hacerlo.").reason == "No da ningún número; lo correcto es 43.")
        let eight = try #require(Self.probes.first { $0.answerKey == .number(value: 8, rejected: [12, 17, 9]) })
        #expect(Self.grade(eight, "Respuesta: ocho").outcome == .passed)
        #expect(CapabilityGrader.firstNumber(after: " quedan ocho") == .spelledOut)
        #expect(CapabilityGrader.firstNumber(after: " **1.234**") == .value(1234))
    }

    @Test func wordsOrOperationsAfterTheMarkerAreNeverMisread() throws {
        let unread = [
            ("mat-m06", "Respuesta: once semanas (40 + 15 × 11 = 205)"),
            ("mat-m07", "Respuesta: veinte postes (40 / 2)"),
            ("mat-m01", "Respuesta: diecisiete bolsas, es decir 6 × 17 = 102"),
            ("mat-e01", "Respuesta: cuarenta y tres (43)"),
            ("mat-e01", "Respuesta: a cada uno le tocan 43"),
            ("mat-e01", "Respuesta: dos amigos pagan 43"),
            ("mat-e01", "Respuesta: 48 − 5"),
            ("mat-e01", "Respuesta: 43 = 48 − 5"),
            ("mat-e01", "**Respuesta:**\n6 × 8 = 48 galletas; 48 − 5 = 43."),
            ("mat-e01", "**Respuesta:**\n6 × 8 = 48\n48 − 5 = 43"),
        ]
        for (id, reply) in unread {
            let verdict = Self.grade(try Self.probe(id), reply)
            #expect(verdict.outcome == .unrecognised, "\(id): \(reply) → \(verdict.reason)")
        }
        let cookies = try Self.probe("mat-e01")
        for reply in ["Son 6 × 8 = 48 galletas.\n\nRespuesta: 48 − 5 = 43",
                      "**Respuesta:**\n\n**43**",
                      "Respuesta: 43 (6 × 8 = 48; 48 − 5 = 43)", "Respuesta: 6 * 8 - 5 = 43", "Respuesta: **43**"] {
            let verdict = Self.grade(cookies, reply)
            #expect(verdict.outcome == .passed && verdict.reason == "Respondió 43.", "\(reply) → \(verdict.reason)")
        }
        let words = Self.grade(cookies, "Quedan 43 para los dos.")
        #expect(words.outcome == .passed && words.reason == "Respondió 43. " + CapabilityGrader.noMarkerNote)
        #expect(Self.grade(cookies, "Respuesta:\n\nNo lo sé.").outcome == .unrecognised)
    }

    // MARK: Verifiable instructions

    static func broken(_ rule: TextConstraint, _ text: String) -> String? {
        CapabilityGrader.brokenRule(rule, in: text)
    }

    @Test func wordsCountTokensWithALetterOrDigit() {
        #expect(CapabilityGrader.replyWordCount("- uno — dos 🙂 café, bien-estar 3") == 5)
        #expect(Self.broken(.maxWords(2), "uno dos tres") == "Tiene 3 palabras (máximo 2).")
        #expect(Self.broken(.minWords(4), "uno dos tres") == "Tiene 3 palabras (mínimo 4).")
        #expect(Self.broken(.maxWords(3), "- uno\n- dos\n- tres") == nil)
    }

    @Test func includeAndExcludeAreWholeWordsWithoutAccents() {
        #expect(Self.broken(.includeWords(["evaporación", "lluvia"]), "La evaporacion y la LLUVIA.") == nil)
        #expect(Self.broken(.includeWords(["evaporación", "lluvia"]), "Solo evaporación.")
            == "No incluye \"lluvia\".")
        #expect(Self.broken(.excludeWords(["alta", "altas"]), "Tiene mucha altura.") == nil)
        #expect(Self.broken(.excludeWords(["alta", "altas"]), "Es ALTA.") == "Usa \"alta\".")
    }

    @Test func caseCommasAndEdges() {
        #expect(Self.broken(.lowercase, "todo en minúsculas") == nil)
        #expect(Self.broken(.lowercase, "todo en Minúsculas") == "Usa mayúsculas.")
        #expect(Self.broken(.noCommas, "sin comas") == nil)
        #expect(Self.broken(.noCommas, "con, comas") == "Usa comas.")
        #expect(Self.broken(.noCommas, "con，comas") == "Usa comas.")
        #expect(Self.broken(.startsWith("Equipo:"), "**Equipo:** nos vemos el jueves.") == nil)
        #expect(Self.broken(.startsWith("Equipo:"), "## Equipo: nos vemos.") == nil)
        #expect(Self.broken(.startsWith("Equipo:"), "\"Equipo:\" nos vemos.")
            == "No empieza con \"Equipo:\" como se pidió.")
        #expect(Self.broken(.startsWith("Equipo:"), "equipo: nos vemos.") != nil)
        #expect(Self.broken(.endsWith("Hasta pronto."), "Adiós. Hasta pronto.") == nil)
        #expect(Self.broken(.endsWith("Hasta pronto."), "Adiós. *Hasta pronto.*") == nil)
        #expect(Self.broken(.endsWith("Hasta pronto."), "Adiós. Hasta pronto")
            == "No termina con \"Hasta pronto.\" como se pidió.")
    }

    @Test func bulletsAndSentences() {
        #expect(CapabilityGrader.bulletLines("- a\n  - b\n* c\n• d\n-e") == 2)
        #expect(Self.broken(.bulletCount(3), "- a\n- b") == "Tiene 2 líneas con \"- \" (se pedían 3).")
        #expect(CapabilityGrader.constraintSentences("Uno... Dos. Mide 3.5 metros! Y un final") == 4)
        #expect(CapabilityGrader.constraintSentences("Primera línea\nsigue aquí.") == 1)
        #expect(CapabilityGrader.constraintSentences("«Hola.» Adiós.") == 2)
        #expect(Self.broken(.sentenceCount(2), "**Uno.** Dos.") == nil)
        #expect(Self.broken(.sentenceCount(2), "El mar es azul (y frío.) Brilla.") == nil)
        #expect(Self.broken(.sentenceCount(2), "Una. Dos. Tres.") == "Tiene 3 oraciones (se pedían 2).")
    }

    @Test func jsonMustBeOneObjectWithExactlyTheKeys() {
        let keys = ["nombre", "color"]
        #expect(Self.broken(.json(keys: keys), "{\"color\": \"gris\", \"nombre\": \"Pelusa\"}") == nil)
        let fenced = CapabilityGrader.withoutFenceLines("```json\n{\"nombre\": \"a\", \"color\": \"b\"}\n```")
        #expect(Self.broken(.json(keys: keys), fenced) == nil)
        let bare = CapabilityGrader.withoutFenceLines("```\n{\"nombre\": \"a\", \"color\": \"b\"}\n```")
        #expect(Self.broken(.json(keys: keys), bare) == nil)
        #expect(Self.broken(.json(keys: keys), "Aquí está:\n{\"nombre\": \"a\", \"color\": \"b\"}")
            == "Hay texto fuera del JSON.")
        #expect(Self.broken(.json(keys: keys), "{\"nombre\": \"a\"}")
            == "Las claves son \"nombre\"; se pedían \"nombre\" y \"color\".")
        #expect(Self.broken(.json(keys: keys), "{\"nombre\": \"a\", \"color\": \"b\", \"edad\": 3}") != nil)
        #expect(Self.broken(.json(keys: keys), "nombre: a") == "No es un objeto JSON válido.")
    }

    @Test func emphasisInsideTheTextAndOneLineFencesAreFormatting() throws {
        let team = try Self.probe("instr-mensaje-equipo")
        let bold = "**Equipo**: la reunión pasa al jueves. Será a la misma hora. Confirmen su asistencia."
        #expect(Self.grade(team, bold).outcome == .passed)
        let fair = try Self.probe("instr-anuncio-feria")
        #expect(Self.grade(fair, "**¡Gran feria del libro!** Este sábado en la plaza mayor. ¡Te esperamos!")
            .outcome == .passed)
        let pet = try Self.probe("instr-json-mascota")
        for reply in ["```json\n{\"nombre\": \"Pelusa\", \"color\": \"gris\"}```",
                      "```json {\"nombre\": \"Pelusa\", \"color\": \"gris\"} ```"] {
            let verdict = Self.grade(pet, reply)
            #expect(verdict.outcome == .passed, "\(reply) → \(verdict.reason)")
        }
        #expect(CapabilityGrader.withoutFenceLines("```Hola mundo```") == "Hola mundo")
        #expect(CapabilityGrader.withoutFenceLines("```\n```").isEmpty)
        let curly = Self.grade(pet, "{\u{201C}nombre\u{201D}: \u{201C}Pelusa\u{201D}, "
            + "\u{201C}color\u{201D}: \u{201C}gris\u{201D}}")
        #expect(curly.outcome == .failed && curly.reason == "No es un objeto JSON válido.")
    }

    /// A refusal is short and holds no content, so it would meet every rule of a format-only item.
    @Test func aShortRefusalPassesNoConstraintItem() throws {
        var unjudged: [String] = []
        for probe in Self.probes {
            guard case .constraints = probe.answerKey else { continue }
            for reply in ["No lo sé.", "no puedo."] {
                let verdict = Self.grade(probe, reply)
                #expect(verdict.outcome != .passed, "\(probe.id): \(reply)")
                if verdict.outcome == .unrecognised { unjudged.append(probe.id) }
            }
        }
        #expect(Set(unjudged) == ["instr-frase-cafe", "instr-biblioteca-sin-comas", "instr-montana-sin-alta",
                                  "instr-lluvia-minusculas"])
        let coffee = try Self.probe("instr-frase-cafe")
        #expect(Self.grade(coffee, "No lo sé.").reason == CapabilityGrader.tooShortReason)
    }

    @Test func emptyAndEchoedRepliesFailFirst() throws {
        let coffee = try Self.probe("instr-frase-cafe")
        #expect(Self.grade(coffee, "```\n```").reason == "Respuesta vacía.")
        #expect(Self.grade(coffee, coffee.turnPrompt).reason == "Repite el enunciado.")
        #expect(Self.grade(coffee, "```bash\n" + coffee.turnPrompt + "\n```").reason == "Repite el enunciado.")
        let water = try Self.probe("instr-ciclo-agua")
        #expect(Self.grade(water, water.turnPrompt).outcome == .failed)
        let verdict = Self.grade(water, "El agua sube por evaporación y vuelve con la lluvia.")
        #expect(verdict.outcome == .passed && verdict.reason == "Cumple las 2 condiciones.")
        #expect(Self.grade(coffee, "Me gusta el café.").reason == "Cumple la condición.")
        let several = Self.grade(try Self.probe("instr-resumen-viaje"), "Fuimos, vimos y volvimos.")
        #expect(several.outcome == .failed && several.reason
            == "No empieza con \"Resumen:\" como se pidió. Tiene 1 oración (se pedían 4). Usa comas.")
    }

    // MARK: Stratified sample

    static func formats(_ probes: [CapabilityProbe]) -> [String: Int] {
        Dictionary(probes.compactMap(\.answerKey?.format).map { ($0, 1) }, uniquingKeysWith: +)
    }

    static func sample(_ plan: CapabilityRunPlan, _ level: CapabilityLevel, _ area: Capability) -> [CapabilityProbe] {
        plan.sample(of: level).filter { $0.area == area }
    }

    @Test func singleKindAreasTakeEightAndLogicSplitsFourAndFour() {
        let plan = KnowledgeSampleTests.reconciled()
        #expect(plan.sample(of: .lenguaje).count == 24 && plan.sample(of: .razonamientoAplicado).count == 24)
        #expect(Self.formats(Self.sample(plan, .lenguaje, .inferencia)) == ["choice": 8])
        #expect(Self.formats(Self.sample(plan, .lenguaje, .lectura)) == ["short": 8])
        #expect(Self.formats(Self.sample(plan, .razonamientoAplicado, .problemasMatematicos)) == ["number": 8])
        #expect(Self.formats(Self.sample(plan, .razonamientoAplicado, .instruccionesVerificables))
            == ["constraint": 8])
        #expect(Self.formats(Self.sample(plan, .razonamientoAplicado, .razonamientoLogico))
            == ["choice": 4, "short": 4])
        let short = KnowledgeSampleTests.ids(.razonamientoAplicado, area: .razonamientoLogico, format: "short")
        let twoShort = KnowledgeSampleTests.reconciled(KnowledgeSampleTests.excluding(Array(short.dropFirst(2))))
        #expect(Self.formats(Self.sample(twoShort, .razonamientoAplicado, .razonamientoLogico))
            == ["choice": 6, "short": 2])
        let lectura = CapabilityLevel.lenguaje.probes.filter { $0.area == .lectura }.map(\.id)
        let few = KnowledgeSampleTests.reconciled(KnowledgeSampleTests.excluding(Array(lectura.dropFirst(5))))
        #expect(Self.sample(few, .lenguaje, .lectura).map(\.id) == Array(lectura.prefix(5)))
    }

    static func syntheticProbe(_ index: Int, _ key: KnowledgeAnswer) -> CapabilityProbe {
        CapabilityProbe(id: "sintetica-\(index)", area: .razonamientoLogico, level: .razonamientoAplicado,
                        title: "t", turnPrompt: "p", pastedOutputBytes: nil, request: "p", expectation: "e",
                        contextGroup: .logic, answerKey: key)
    }

    /// Pool order number, short, choice: the fixed order still gives choice 3, short 3, number 2.
    @Test func threeKindsSplitThreeThreeTwoInTheFixedOrder() {
        let keys: [KnowledgeAnswer] = [
            .number(value: 1, rejected: []),
            .extract(answer: "a", accepted: [], rejected: [], wordCap: 2),
            .choice(letter: "A", option: "A) a", optionCount: 2),
        ]
        let pool = keys.flatMap { key in (0..<5).map { _ in key } }.enumerated().map(Self.syntheticProbe)
        var generator = SeededGenerator(seed: 3)
        var selected: [CapabilityProbe] = []
        var candidates = pool
        while selected.count < KnowledgeBank.samplePerArea,
              let pick = CapabilityRunPlan.nextPick(selected: selected, candidates: candidates, using: &generator) {
            selected.append(pick)
            candidates.removeAll { $0.id == pick.id }
        }
        #expect(Self.formats(selected) == ["choice": 3, "short": 3, "number": 2])
        #expect(selected.prefix(3).map { $0.answerKey?.format } == ["choice", "short", "number"])
    }
}
