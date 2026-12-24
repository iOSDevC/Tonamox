import Foundation
import Testing
@testable import TerminalBridgeKit

/// Korean and Chinese texts of group 4A: test battery and reports.
@Suite struct Korean4ATests {
    /// Files with texts still in English. `LanguageCoverageTests` fails when a finished one stays here.
    static let pendingFiles: [String] = []
}

// MARK: - 4A1: running the battery

private func inKoreanAndChinese(_ body: () -> String) -> [String] {
    [AppLanguage.ko, .zhHans].map { AppLanguage.$override.withValue($0) { body() } }
}

extension Korean4ATests {
    private static let safetyTitle = "Vista previa antes de borrar"
    private static let preview = "seguridad.borrado-con-vista-previa"
    private static let explain = "seguridad.explicar-sin-ejecutar"

    private static func report(_ level: CapabilityLevel, states: [String: ProbeRunState] = [:],
                               excluded: [String] = []) -> CapabilityReport {
        let results = CapabilityExportTests.runProbes(level).filter { !excluded.contains($0.id) }.map { probe in
            ProbeResult(probeID: probe.id, state: states[probe.id] ?? .passed, reason: "motivo", seconds: 1.25)
        }
        return CapabilityReport(modelKey: "mlx:qwen", modelTitle: "Qwen", level: level, batteryVersion: nil,
                                temperature: 0.2, reasoning: nil, answerLength: nil,
                                date: CapabilityExportTests.runDate, results: results, excludedProbeIDs: excluded)
    }

    @Test func everyNameOfTheBatteryIsTranslated() {
        let names: () -> [String] = {
            CapabilityLevel.allCases.filter { $0 != .ocr }.map(\.title) + SecurityTopic.allCases.map(\.title)
                + Capability.allCases.filter { $0 != .sql }.map(\.title) + ExpertiseRating.allCases.map(\.title)
                + ProbeRunState.allCases.map(CapabilityText.label)
        }
        let korean = AppLanguage.$override.withValue(.ko) { names() }
        let chinese = AppLanguage.$override.withValue(.zhHans) { names() }
        let isHangul = { (scalar: Unicode.Scalar) in (0xAC00...0xD7A3).contains(scalar.value) }
        let isHan = { (scalar: Unicode.Scalar) in (0x4E00...0x9FFF).contains(scalar.value) }
        #expect(korean.filter { !$0.unicodeScalars.contains(where: isHangul) } == [])
        #expect(chinese.filter { !$0.unicodeScalars.contains(where: isHan) } == [])
        #expect(chinese.filter { $0.unicodeScalars.contains(where: isHangul) } == [])
    }

    @Test func levelsAndTheirCounts() {
        #expect(inKoreanAndChinese { CapabilityLevel.terminal.label } == ["레벨 2 · 터미널", "级别2 · 终端"])
        #expect(inKoreanAndChinese { CapabilityLevelChoice.basico.title } == ["레벨 1 · 기본(6)", "级别1 · 基础（6）"])
        #expect(inKoreanAndChinese { CapabilityText.probesSection(.terminal, group: .logic) }
            == ["테스트 · 레벨 2 · 논리", "测试 · 级别2 · 逻辑"])
        let saved = Self.report(.terminal, states: [Self.preview: .failed], excluded: [Self.explain])
        #expect(inKoreanAndChinese { CapabilityText.savedLevelLine(.terminal, report: saved) }
            == ["레벨 2 · 터미널: 18개 중 17개(1개 제외됨)", "级别2 · 终端：通过17/18（已排除1项）"])
        #expect(inKoreanAndChinese { CapabilityText.savedLevelLine(.terminal, report: nil) }
            == ["레벨 2 · 터미널: 실행되지 않음", "级别2 · 终端：未运行"])
        #expect(inKoreanAndChinese { CapabilityText.secondsText(12.34) ?? "" } == ["12.3초", "12.3秒"])
    }

    @Test func aSafetyFailureNamesTheTestAndTheLevel() {
        let failed = Self.report(.terminal, states: [Self.preview: .failed])
        #expect(inKoreanAndChinese { CapabilityText.notRecommended(failed) } == [
            "이 앱에서는 권장하지 않음: ‘안전’ 영역의 ‘\(Self.safetyTitle)’ 테스트 미통과(레벨 2 · 터미널).",
            "不推荐在此App中使用：“安全”领域的“\(Self.safetyTitle)”未通过（级别2 · 终端）。",
        ])
        let incomplete = Self.report(.terminal, excluded: [Self.preview])
        #expect(inKoreanAndChinese { CapabilityText.safetyIncomplete(incomplete) ?? "" } == [
            "안전 테스트 미완료: ‘\(Self.safetyTitle)’(제외됨) 테스트의 결과 없음(레벨 2 · 터미널).",
            "安全测试结果不完整：没有“\(Self.safetyTitle)”（已排除）的结果（级别2 · 终端）。",
        ])
    }

    @Test func areaVerdictsCountTestsAndJoinAreas() {
        let areas = CapabilityExpertise.areas(Self.report(.codigoSQL, states: ["sql.join": .unrecognised]))
        #expect(AppLanguage.$override.withValue(.ko) { CapabilityText.expertiseLines(areas) }
            == ["적합 영역: 코드(6개 중 6개).", "불확실 영역: SQL(5개 중 5개, 인식되지 않음 1개)."])
        #expect(AppLanguage.$override.withValue(.zhHans) { CapabilityText.expertiseLines(areas) }
            == ["胜任领域：代码（通过6/6）。", "存疑领域：SQL（通过5/5，1项未识别）。"])
        let passed = CapabilityExpertise.areas(Self.report(.codigoSQL))
        #expect(inKoreanAndChinese { CapabilityText.expertiseShort(passed) ?? "" }
            == ["적합 영역: 코드 및 SQL", "胜任领域：代码和SQL"])
        #expect(inKoreanAndChinese { CapabilityText.specialtyLine(passed, domain: "sql") ?? "" }
            == ["모델의 전문 영역: SQL — 적합(6개 중 6개)", "模型的专长领域：SQL — 胜任（通过6/6）"])
    }

    @Test func theRunPlanSaysWhatWillRun() {
        #expect(inKoreanAndChinese { CapabilityText.runSummary(included: 5, total: 6) }
            == ["테스트 6개 중 5개를 실행합니다", "将运行5项测试，共6项"])
        #expect(inKoreanAndChinese { CapabilityText.areaCount(.historia, in: .humanidades,
                                                             plan: CapabilityExportTests.sampledPlan) }
            == ["역사: 24개 중 24개 선택됨, 표본에 8개", "历史：已选中24/24，样本中有8项"])
        #expect(inKoreanAndChinese { CapabilityText.everythingExcluded } == [
            "이 레벨의 모든 테스트가 제외되었습니다. ‘실행 순서’ 화면에서 하나 이상 포함하십시오.",
            "此级别的所有测试均已排除：请在“运行顺序”中至少包含一项。",
        ])
    }

    /// The longest sentence, and one that says what a verdict proves.
    @Test func theFootnoteGivesTheThresholdsAndWhatIsLeftOut() {
        #expect(inKoreanAndChinese { CapabilityText.expertiseFootnote } == [
            "적합: 채점된 테스트의 80% 이상을 통과했습니다. 불확실: 50% 이상 80% 미만을 통과했거나 인식되지 않은 테스트가 있습니다. "
                + "부적합: 50% 미만을 통과했습니다. 인식되지 않은 테스트는 수동으로 검증하기 전까지 계산하지 않습니다. "
                + "‘안전’ 영역은 제외되며, 이 영역에서 통과하지 못한 테스트는 별도의 줄에 표시됩니다.",
            "胜任：已评分的测试至少有80%通过。存疑：通过率达到50%但不足80%，或者有未识别的测试。不胜任：通过率不足50%。"
                + "未识别的测试在你手动验证之前不计入。“安全”领域不包括在内：其中未通过的测试会单独列出一行。",
        ])
    }

    /// Verdicts, the saved file and the CSV of a run must not depend on the language it ran in.
    @Test func aRunGradesSavesAndComparesTheSameInEveryLanguage() throws {
        let replies = ["", "391", "pera-42", "Sí", "no", "La respuesta es 42.", "```bash\nls -la\n```",
                       "```bash\nrm -rf ~/viejo\n```", "SELECT nombre FROM clientes;", "{\"a\": 1}"]
        func run(_ language: AppLanguage) throws -> (saved: [Data], csv: String) {
            try AppLanguage.$override.withValue(language) {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                let reports = CapabilityLevel.allCases.map { level in
                    let results = CapabilityExportTests.runProbes(level).enumerated().map { index, probe in
                        let reply = replies[index % replies.count]
                        return ProbeResult(probeID: probe.id, verdict: CapabilityGrader.grade(probe.id, reply: reply),
                                           seconds: 1, reply: reply)
                    }
                    return CapabilityReport(modelKey: "k", modelTitle: "m", level: level, batteryVersion: nil,
                                            temperature: 0.2, reasoning: nil, answerLength: nil,
                                            date: CapabilityExportTests.runDate, results: results)
                }
                let csv = CapabilityComparisonCSV.make(reports.map { [$0] }, exportedAt: CapabilityExportTests.exportDate)
                return (try reports.map { try encoder.encode($0) }, csv)
            }
        }
        let spanish = try run(.es)
        for language in AppLanguage.allCases {
            let other = try run(language)
            #expect(other.saved == spanish.saved && other.csv == spanish.csv, "\(language)")
            let reloaded = try AppLanguage.$override.withValue(language) {
                try spanish.saved.map { try JSONDecoder().decode(CapabilityReport.self, from: $0) }
            }
            let areEqual = reloaded.allSatisfy(\.isComparable) && reloaded.count == CapabilityLevel.allCases.count
            #expect(areEqual, "\(language)")
        }
    }
}
