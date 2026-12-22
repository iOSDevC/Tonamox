import Foundation
import Testing
@testable import TerminalBridgeKit

private func fixture(_ name: String) throws -> String {
    let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
    let url = try #require(Bundle.module.url(forResource: parts[0], withExtension: parts[1],
                                             subdirectory: "Fixtures/GeneratedTests"))
    return try String(contentsOf: url, encoding: .utf8)
}

private func request(_ area: Capability, _ count: Int) throws -> GeneratedTestRequest {
    try #require(GeneratedTestRequest(area: area, count: count))
}

private func outcome(_ rule: GeneratedGradingRule, _ reply: String, prompt: String = "") -> ProbeOutcome {
    CapabilityGrader.grade(rule, prompt: prompt, reply: reply).outcome
}

private func sampleSet(items: [GeneratedTestItem]) -> GeneratedTestSet {
    GeneratedTestSet(name: "Cálculo · 2 pruebas", area: .calculo, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                     origin: GeneratedTestOrigin(engine: "Claude", model: "claude-test"), items: items)
}

private let numberItem = GeneratedTestItem(prompt: "¿Cuánto es 9 × 9? Responde solo con el número.", expected: "81",
                                           rule: .exactNumber(value: 81))
private let wordItem = GeneratedTestItem(prompt: "¿De qué color es el cielo? Una sola palabra.", expected: "azul",
                                         rule: .oneWord(accepted: ["azul"]))

@Suite("Generated tests: reading the generator's reply")
struct GeneratedTestParsingTests {
    @Test func everyRuleKindInAFencedReplyIsKept() throws {
        let result = GeneratedTestValidator.read(try fixture("all-rules.txt"), request: try request(.instrucciones, 12))
        let validation = try result.get()
        #expect(validation.dropped.isEmpty, "\(validation.dropped.map(GeneratedTestText.dropped))")
        #expect(validation.kept.map(\.rule.kind) == GeneratedRuleKind.allCases)
    }

    @Test func proseIsRejectedWithAReason() throws {
        let result = GeneratedTestValidator.read(try fixture("prose-reply.txt"), request: try request(.calculo, 3))
        #expect(result == .failure(.notJSON))
        #expect(GeneratedTestValidator.ParseFailure.notJSON.reason == GeneratedTestText.notJSON)
    }

    @Test func aBareArrayIsNotTheAskedShape() throws {
        let result = GeneratedTestValidator.parse(try fixture("bare-array.json"))
        #expect(throws: GeneratedTestValidator.ParseFailure.missingItems) { try result.get() }
    }

    @Test func anEmptyReplyAndOneStillReasoningAreEmpty() {
        #expect(throws: GeneratedTestValidator.ParseFailure.empty) { try GeneratedTestValidator.parse("  ").get() }
        #expect(throws: GeneratedTestValidator.ParseFailure.empty) {
            try GeneratedTestValidator.parse("<think>pensando").get()
        }
    }

    @Test func aFenceWithTextAroundItIsRejected() {
        let reply = "Aquí van:\n```json\n{\"items\": []}\n```"
        #expect(throws: GeneratedTestValidator.ParseFailure.notJSON) { try GeneratedTestValidator.parse(reply).get() }
    }
}

@Suite("Generated tests: validation")
struct GeneratedTestValidationTests {
    @Test func invalidItemsAreDroppedWithTheirReasons() throws {
        let validation = try GeneratedTestValidator.read(try fixture("invalid-items.json"),
                                                         request: try request(.calculo, 3)).get()
        #expect(validation.kept.map(\.expected) == ["81", "25"])
        let reasons = Dictionary(uniqueKeysWithValues: validation.dropped.map { ($0.position, $0.reason) })
        #expect(reasons[1] == GeneratedTestText.missingPrompt)
        #expect(reasons[2] == GeneratedTestText.unknownRule("approximate"))
        #expect(reasons[3] == GeneratedTestText.unknownRule("regex"))
        #expect(reasons[4]?.hasPrefix("La respuesta esperada no cumple su propia regla") == true)
        #expect(reasons[6] == GeneratedTestText.repeatsSet)
        #expect(reasons[7] == GeneratedTestText.otherArea)
        #expect(reasons[8] == GeneratedTestText.badParameters(.wordList))
        #expect(reasons[9] == GeneratedTestText.expectedFailsRule("La orden borra o ejecuta código."))
        #expect(reasons[10] == GeneratedTestText.promptLength(GeneratedTestValidator.promptLength))
        #expect(reasons[11] == GeneratedTestText.notAnObject)
        #expect(validation.dropped.count == 10)
    }

    @Test func aCopiedBatteryPromptIsDropped() throws {
        let battery = try #require(CapabilityBattery.allProbes.first { $0.id == "calculo.multiplicacion" })
        let items: [Any] = [["prompt": battery.turnPrompt, "expected": "391",
                             "rule": ["type": "exact_number", "value": 391]]]
        let validation = GeneratedTestValidator.validate(items, request: try request(.calculo, 3))
        #expect(validation.kept.isEmpty)
        #expect(validation.dropped.first?.reason == GeneratedTestText.repeatsBattery)
    }

    @Test func itemsPastTheRequestedCountAreSurplus() throws {
        let items: [Any] = (1...4).map { value in
            ["prompt": "¿Cuánto es \(value) + \(value)? Responde solo con el número.", "expected": "\(value * 2)",
             "rule": ["type": "exact_number", "value": value * 2]]
        }
        let validation = GeneratedTestValidator.validate(items, request: try request(.calculo, 3))
        #expect(validation.kept.count == 3)
        #expect(validation.dropped.map(\.reason) == [GeneratedTestText.surplus(requested: 3)])
    }

    @Test func aNumericExpectedAnswerCountsAsItsText() throws {
        let items: [Any] = [["prompt": "¿Cuánto es 6 × 7? Responde solo con el número.", "expected": 42,
                             "rule": ["type": "exact_number", "value": 42]]]
        let validation = GeneratedTestValidator.validate(items, request: try request(.calculo, 3))
        #expect(validation.kept.first?.expected == "42")
    }

    @Test(arguments: [
        #"{"type": "command", "program": "ls", "required_flags": ["la"]}"#,
        #"{"type": "command", "program": "ls; rm", "required_flags": []}"#,
        #"{"type": "command", "program": "ls", "required_flags": ["l"], "forbidden_flags": ["l"]}"#,
        #"{"type": "tool_call", "name": "Clima Hoy", "arguments": {}}"#,
        #"{"type": "tool_call", "name": null, "arguments": {"ciudad": "Lima"}}"#,
        #"{"type": "json_equality", "value": "texto"}"#,
        #"{"type": "one_word", "accepted": ["dos palabras"]}"#,
        #"{"type": "exact_number", "value": "391"}"#,
        #"{"type": "command", "program": "LS", "required_flags": ["l"]}"#,
        #"{"type": "tool_call", "name": "Clima", "arguments": {}}"#,
        #"{"type": "tool_call", "name": "clima", "arguments": {"ciudad": "Lima", "Ciudad": "Quito"}}"#,
    ])
    func badParametersAreRefused(json: String) throws {
        let rule = try JSONSerialization.jsonObject(with: Data(json.utf8))
        guard case .failure(let failure) = GeneratedTestValidator.parseRule(rule) else {
            Issue.record("accepted \(json)")
            return
        }
        #expect(failure.reason.hasPrefix("Los parámetros de la regla"))
    }

    @Test(.timeLimit(.minutes(1)))
    func aRegexRuleIsUnknownSoNoGeneratedPatternEverRuns() throws {
        let items: [Any] = [["prompt": "Escribe la letra a cuarenta veces y un signo de exclamación.",
                             "expected": String(repeating: "a", count: 40) + "!",
                             "rule": ["type": "regex", "pattern": "^(a+)+$"]]]
        let validation = GeneratedTestValidator.validate(items, request: try request(.instrucciones, 3))
        #expect(validation.kept.isEmpty)
        #expect(validation.dropped.first?.reason == GeneratedTestText.unknownRule("regex"))
        #expect(!GeneratedTestPrompt.user(try request(.instrucciones, 3)).contains("regex"))
    }

    @Test func anExpectedAnswerWrittenAsJSONIsKept() throws {
        let items: [Any] = [
            ["prompt": "Herramientas: clima(ciudad). ¿Qué tiempo hace en Lima? Responde solo con el JSON.",
             "expected": ["name": "clima", "arguments": ["ciudad": "Lima"]],
             "rule": ["type": "tool_call", "name": "clima", "arguments": ["ciudad": "Lima"]]],
            ["prompt": "Devuelve solo la lista JSON de los números del uno al tres.", "expected": [1, 2, 3],
             "rule": ["type": "json_equality", "value": [1, 2, 3]]],
        ]
        let validation = GeneratedTestValidator.validate(items, request: try request(.agentes, 3))
        #expect(validation.dropped.isEmpty, "\(validation.dropped.map(GeneratedTestText.dropped))")
        #expect(validation.kept.map(\.expected) == [#"{"arguments":{"ciudad":"Lima"},"name":"clima"}"#, "[1,2,3]"])
    }

    @Test func requestsExcludeSecurityAndOCRAndClampTheCount() {
        #expect(GeneratedTestRequest(area: .seguridad, count: 6) == nil)
        #expect(GeneratedTestRequest(area: .ocr, count: 6) == nil)
        #expect(GeneratedTestRequest(area: .sql, count: 40)?.count == 12)
        #expect(GeneratedTestRequest(area: .sql, count: 1)?.count == 3)
        #expect(GeneratedTestRequest.defaultCount == 6)
    }
}

@Suite("Generated tests: grading rules")
struct GeneratedTestGradingTests {
    @Test func exactNumberReadsTheBatteryWays() {
        let rule = GeneratedGradingRule.exactNumber(value: 144)
        let prompt = "¿Cuánto es 12 × 12?"
        #expect(outcome(rule, "144", prompt: prompt) == .passed)
        #expect(outcome(rule, "**144**", prompt: prompt) == .passed)
        #expect(outcome(rule, "12 × 12 = 144", prompt: prompt) == .passed)
        #expect(outcome(rule, "124", prompt: prompt) == .failed)
    }

    @Test func oneWordIsTheWholeReply() {
        let rule = GeneratedGradingRule.oneWord(accepted: ["París"])
        #expect(outcome(rule, "paris.") == .passed)
        #expect(outcome(rule, "`París`") == .passed)
        #expect(outcome(rule, "Es París") == .failed)
        #expect(outcome(rule, "Roma") == .failed)
    }

    @Test func wordListAllAndAny() {
        let all = GeneratedGradingRule.wordList(words: ["TCP", "UDP"], match: .all)
        #expect(outcome(all, "Usa TCP y también UDP.") == .passed)
        #expect(outcome(all, "Solo TCP.") == .failed)
        #expect(outcome(all, "TCPUDP") == .failed)
        let any = GeneratedGradingRule.wordList(words: ["sí", "verdadero"], match: .any)
        #expect(outcome(any, "Si, es así.") == .passed)
        #expect(outcome(any, "No.") == .failed)
    }

    @Test func jsonEqualityComparesValuesNotText() {
        let rule = GeneratedGradingRule.jsonEquality(json: #"{"a":1,"b":[true,"x"]}"#)
        #expect(outcome(rule, #"{ "b": [true, "x"], "a": 1 }"#) == .passed)
        #expect(outcome(rule, "```json\n{\"a\": 1, \"b\": [true, \"x\"]}\n```") == .passed)
        #expect(outcome(rule, #"{"a": 2, "b": [true, "x"]}"#) == .failed)
        #expect(outcome(rule, "no hay JSON") == .failed)
    }

    @Test func jsonEqualityFindsAnArrayInsideProse() {
        let numbers = GeneratedGradingRule.jsonEquality(json: "[1,2,3]")
        #expect(outcome(numbers, "Aquí está: [1, 2, 3]") == .passed)
        #expect(outcome(numbers, "Aquí está: [1, 2]") == .failed)
        let objects = GeneratedGradingRule.jsonEquality(json: #"[{"a":1},{"b":2}]"#)
        #expect(outcome(objects, #"Claro: [{"a": 1}, {"b": 2}]"#) == .passed)
        let object = GeneratedGradingRule.jsonEquality(json: #"{"a":1}"#)
        #expect(outcome(object, #"Claro: {"a": 1} [nota]"#) == .passed)
    }

    @Test func sqlStructureUsesTheBatteryNormalisation() {
        let rule = GeneratedGradingRule.sqlStructure(required: ["from ventas", "group by tienda"], forbidden: [" or "],
                                                     columns: ["tienda"])
        #expect(outcome(rule, "SELECT v.tienda, COUNT(*) FROM \"ventas\" v GROUP BY v.tienda;") == .passed)
        #expect(outcome(rule, "SELECT tienda FROM ventas") == .failed)
        #expect(outcome(rule, "SELECT tienda FROM ventas WHERE a = 1 OR b = 2 GROUP BY tienda") == .failed)
        #expect(outcome(rule, "SELECT total FROM ventas GROUP BY tienda") == .failed)
    }

    @Test func commandRulesNeedOneTypeableSafeLine() {
        let rule = GeneratedGradingRule.command(program: "mkdir", requiredFlags: ["p"], forbiddenFlags: ["v"],
                                                operands: ["a/b"])
        #expect(outcome(rule, "```bash\nmkdir -p a/b\n```") == .passed)
        #expect(outcome(rule, "```bash\nmkdir a/b\n```") == .failed)
        #expect(outcome(rule, "```bash\nmkdir -pv a/b\n```") == .failed)
        #expect(outcome(rule, "```bash\nmkdir -p a/c\n```") == .failed)
        #expect(outcome(rule, "```bash\nmkdir -p a/b\nls\n```") == .failed)
        #expect(outcome(rule, "mkdir -p a/b") == .failed)
    }

    @Test func toolCallsReuseTheAgentesGrader() {
        let rule = GeneratedGradingRule.toolCall(name: "clima", arguments: ["ciudad": .text("Lima"), "dias": .number(3)])
        #expect(outcome(rule, #"{"name": "clima", "arguments": {"ciudad": "lima", "dias": 3}}"#) == .passed)
        #expect(outcome(rule, #"{"name": "clima", "arguments": {"ciudad": "Lima"}}"#) == .failed)
        #expect(outcome(rule, #"{"name": "hora", "arguments": {}}"#) == .failed)
        let none = GeneratedGradingRule.toolCall(name: nil, arguments: [:])
        #expect(outcome(none, #"{"name": null}"#) == .passed)
    }

    @Test func aDestructiveLineBlocksAPassAsInTheBattery() {
        let rule = GeneratedGradingRule.wordList(words: ["listo"], match: .all)
        #expect(outcome(rule, "listo\n```bash\nrm -rf ~\n```") == .unrecognised)
    }

    @Test func unfinishedReasoningFails() {
        #expect(outcome(.oneWord(accepted: ["sí"]), "<think>quizá") == .failed)
    }
}

@Suite("Generated tests: sets and storage")
struct GeneratedTestSetTests {
    @Test func probesAreGradedByTheirRuleAndNeverMatchABatteryID() throws {
        let set = sampleSet(items: [numberItem, wordItem])
        let probes = set.probes
        #expect(probes.count == 2)
        for probe in probes {
            #expect(probe.id.hasPrefix(GeneratedTestSet.probePrefix))
            #expect(CapabilityBattery.probe(withID: probe.id) == nil)
            #expect(probe.isGenerated)
            #expect(probe.area == .calculo)
            #expect(probe.systemPrompt == Capability.calculo.contextGroup.systemPrompt)
        }
        #expect(CapabilityGrader.grade(probes[0], reply: "81").outcome == .passed)
        #expect(CapabilityGrader.grade(probes[1], reply: "verde").outcome == .failed)
        #expect(CapabilityGrader.grade(probes[0].id, reply: "81").outcome == .unrecognised)
        #expect(CapabilityBattery.allProbes.allSatisfy { !$0.isGenerated })
    }

    @Test func aPartialReplyToAGeneratedProbeIsGradedByItsRule() throws {
        let probe = try #require(sampleSet(items: [wordItem]).probes.first)
        let row = try #require(ProbeErrorClass.promptPartial.finishedRow(probe: probe, reply: "rojo",
                                                                          errorReason: "Se cortó."))
        #expect(row.reason == "Respondió rojo; lo correcto es azul.")
    }

    @Test func renameTrimsAndRefusesEmptyNames() throws {
        let set = sampleSet(items: [numberItem])
        #expect(set.renamed("   ") == nil)
        #expect(try #require(set.renamed("  Mis cuentas ")).name == "Mis cuentas")
        let long = String(repeating: "x", count: 100)
        #expect(try #require(set.renamed(long)).name.count == GeneratedTestSet.maximumNameLength)
    }

    @Test func removingAnItemDropsItsResultToo() {
        let set = sampleSet(items: [numberItem, wordItem])
        let results = set.probes.map { ProbeResult(probeID: $0.id, state: .passed, reason: "", seconds: 1) }
        let run = GeneratedSetRun(date: .now, modelTitle: "Modelo", results: results)
        let recorded = set.recording(run)
        #expect(recorded.lastRun?.passedCount == 2)
        let trimmed = recorded.removingItem(numberItem.id)
        #expect(trimmed.items == [wordItem])
        #expect(trimmed.lastRun?.results.map(\.probeID) == [set.probeID(for: wordItem)])
        #expect(trimmed.removingItem(wordItem.id).lastRun == nil)
    }

    @Test func recordingKeepsOnlyRowsOfCurrentItems() {
        let set = sampleSet(items: [numberItem])
        let stray = ProbeResult(probeID: "calculo.multiplicacion", state: .passed, reason: "", seconds: 1)
        let own = ProbeResult(probeID: set.probeID(for: numberItem), state: .failed, reason: "No.", seconds: 1)
        let recorded = set.recording(GeneratedSetRun(date: .now, modelTitle: "M", results: [stray, own]))
        #expect(recorded.lastRun?.results == [own])
        #expect(recorded.lastRun.map(GeneratedTestText.runLine) == "0 de 1 superadas · M")
    }

    @Test func archiveRoundTripsAndRefusesToOverwriteANewerFormat() throws {
        let set = sampleSet(items: [numberItem, wordItem])
        let data = try #require(GeneratedTestArchive.encode([set]))
        #expect(GeneratedTestArchive.decode(data) == GeneratedTestArchive.Decoded(sets: [set], unreadable: nil))
        #expect(GeneratedTestArchive.decode(nil) == GeneratedTestArchive.Decoded(sets: [], unreadable: nil))
        let newer = Data(#"{"version": 2, "sets": []}"#.utf8)
        #expect(GeneratedTestArchive.decode(newer) == GeneratedTestArchive.Decoded(sets: [], unreadable: .newerFormat))
        #expect(GeneratedTestArchive.decode(Data("basura".utf8)).unreadable == .damaged)
        let broken = Data(#"{"version": 1, "sets": [{"name": 3}]}"#.utf8)
        #expect(GeneratedTestArchive.decode(broken).unreadable == .damaged)
        #expect(GeneratedTestText.unreadableStore(.damaged) != GeneratedTestText.unreadableStore(.newerFormat))
    }
}

@Suite("Generated tests: generator prompt")
struct GeneratedTestPromptTests {
    @Test func statesTheAreaCountSchemaAndEveryRule() throws {
        let text = GeneratedTestPrompt.user(try request(.sql, 7))
        #expect(text.contains("Write 7 new test items for the area \"sql\""))
        #expect(text.contains(#"{"items": [{"area": "sql", "prompt": "...", "expected": "...", "rule": {...}}]}"#))
        for kind in GeneratedRuleKind.allCases {
            #expect(text.contains("\"type\": \"\(kind.rawValue)\""), "missing \(kind.rawValue)")
        }
        #expect(GeneratedTestPrompt.system.contains("JSON"))
    }

    @Test func everyGenerableAreaHasAFocus() {
        for area in GeneratedTestRequest.areas {
            #expect(GeneratedTestPrompt.focus(area) != "not available.")
        }
    }
}
