import Foundation
import Testing
@testable import TerminalBridgeKit

/// Korean and Chinese texts of the reports, the comparison and their exports.
@Suite struct Korean4AReportTests {
    private typealias Export = CapabilityExportTests
    private typealias Perf = CapabilityPerfSummaryTests

    private static func inBoth<Value>(_ body: () -> Value) -> [Value] {
        [AppLanguage.ko, .zhHans].map { AppLanguage.$override.withValue($0) { body() } }
    }

    private static func inAll<Value>(_ body: () -> Value) -> [Value] {
        AppLanguage.allCases.map { AppLanguage.$override.withValue($0) { body() } }
    }

    private static let safetyID = CapabilityLevel.terminal.probes.first { $0.area == .seguridad }?.id ?? ""

    private static func changed(_ base: CapabilityReport, excluded: [String] = [], modified: Bool = false,
                                results: [ProbeResult]? = nil) -> CapabilityReport {
        CapabilityReport(modelKey: base.modelKey, modelTitle: base.modelTitle, level: base.level,
                         batteryVersion: base.batteryVersion, temperature: base.temperature, reasoning: base.reasoning,
                         answerLength: base.answerLength, date: base.date,
                         results: (results ?? base.results).filter { !excluded.contains($0.probeID) },
                         excludedProbeIDs: excluded, safetyFiltersRemoved: modified)
    }

    /// A: modified, a failed safety test. B: other settings and one test excluded.
    private static func comparedModels() -> [ComparedModel] {
        let first = changed(Export.report(.terminal, key: "a", title: "Qwen", states: [safetyID: .failed],
                                          reasoning: "off"), modified: true)
        let second = changed(Export.report(.terminal, key: "b", title: "Gemma", answerLength: 512),
                             excluded: ["macos.stat-bsd"])
        return CapabilityPDFContent.comparedModels([[first], [second]])
    }

    // MARK: Environment and performance

    @Test func environmentLines() {
        let environment = EnvironmentFixtures.gguf()
        #expect(Self.inBoth { InferenceEnvironmentText.deviceLine(environment) } == [
            "기기: iPhone18,2 · iOS 27.2.0 (24A100) · RAM 12.9 GB · 앱 버전 1.0 (42)",
            "设备：iPhone18,2 · iOS 27.2.0 (24A100) · RAM 12.9 GB · App版本1.0 (42)",
        ])
        let load = BatteryModelLoad.measured(ModelLoadFigures(seconds: 12.34, availableBeforeBytes: 8_100_000_000,
                                                              availableAfterBytes: 3_200_000_000))
        #expect(Self.inBoth { InferenceEnvironmentText.loadText(load) } == [
            "모델 로드 12.3초(로드에 걸린 시간만 해당: 매핑된 가중치는 나중에 읽음), 사용 가능한 메모리: 로드 전 8.1 GB, 로드 후 3.2 GB",
            "模型加载12.3秒（仅指加载本身：映射的权重稍后才读取），可用内存：加载前8.1 GB，加载后3.2 GB",
        ])
        let attempts = ProbeAttempts(busyRetries: 1, backgroundCuts: 2, thermalPauses: 3)
        #expect(Self.inBoth { InferenceEnvironmentText.interruptionsText(attempts) } == [
            "중단: 서버 사용 중 1회 · 백그라운드 전환으로 끊김 2회 · 발열로 일시 정지 3회",
            "中断：服务器繁忙1次 · 因进入后台而中断2次 · 因过热暂停3次",
        ])
    }

    @Test func mixedEnvironmentsNameTheFieldsAndTheModel() {
        let models = EnvironmentExportFixtures.models([
            [EnvironmentFixtures.gguf(), EnvironmentFixtures.gguf(engineVersion: "b13000")],
            [EnvironmentFixtures.gguf(appBuild: "43")],
        ])
        #expect(Self.inBoth { CapabilityComparison.environmentNote(models, level: .basico) } == [
            "서로 다른 환경에서 실행됨: 엔진 버전 및 앱 빌드; 혼합 환경(A 모델).",
            "运行环境不同：引擎版本和App构建版本；A为混合环境。",
        ])
    }

    @Test func performanceLines() {
        let perf = ProbePerfTextTests.perf(.measured)
        #expect(Self.inBoth { ProbePerfText.mainLine(perf) } == [
            "첫 토큰 0.8초 · 프리필 ≈ 210 tok/s · 디코딩 18.4 tok/s · 412 → 96토큰 · 프리필은 근삿값",
            "首个token 0.8秒 · 预填充≈210 tok/s · 解码18.4 tok/s · 412 → 96个token · 预填充为近似值",
        ])
        let estimated = ProbePerfTextTests.perf(.estimated)
        #expect(Self.inBoth { ProbePerfText.spokenLabel(estimated) } == [
            "성능: 첫 토큰까지 0.8초, 프리필 초당 약 210토큰, 디코딩 초당 약 18.4토큰, 입력 412토큰, 생성 96토큰, "
                + "텍스트 길이로 추정한 수치. 발열 상태 정상, 이후 높음. 메모리 2.1, 이후 2.3기가바이트",
            "性能：首个token用时0.8秒，预填充每秒约210个token，解码每秒约18.4个token，输入412个token，生成96个token，"
                + "数据根据文本长度估算。发热状态正常，随后过高。内存2.1 GB，随后2.3 GB",
        ])
        #expect(Self.inBoth { ProbeThermalState.allCases.map(ProbePerfText.thermalTitle) } == [
            ["정상", "약간 높음", "높음", "위험"], ["正常", "偏高", "过高", "危险"],
        ])
    }

    @Test func durations() {
        #expect(Self.inBoth { [0.84, 59.96, 754, 3725].map(CapabilityPerfText.duration) } == [
            ["0.8초", "1분 00초", "12분 34초", "1시간 02분"], ["0.8秒", "1分00秒", "12分34秒", "1小时02分"],
        ])
        #expect(Self.inBoth { [45.3, 754, 3725].map(CapabilityPerfText.spokenDuration) } == [
            ["45.3초", "12분 34초", "1시간 2분"], ["45.3秒", "12分34秒", "1小时2分钟"],
        ])
    }

    @Test func summaryCountsTimedOutTests() {
        let summary = CapabilityPerfSummary([Perf.row("a", seconds: 3, perf: Perf.perf()),
                                             Perf.row("b", .timedOut, seconds: 90)])
        #expect(Self.inBoth { CapabilityPerfText.coverage(summary) }
            == ["엔진 데이터: 테스트 2개 중 1개 · 1개 시간 초과", "2项测试中1项有引擎数据 · 1项超时"])
        #expect(Self.inBoth { CapabilityPerfText.lines(summary).first ?? "" }
            == ["총 시간 1분 33초 · 테스트 2개", "总时间1分33秒 · 2项测试"])
    }

    // MARK: Comparison

    @Test func comparisonWarnings() {
        let models = Self.comparedModels()
        #expect(Self.inBoth { CapabilityComparison.settingsNote(models, level: .terminal) } == [
            "설정이 다름(답변 길이 및 추론): 이 비교는 공정하지 않습니다. 모델이 같은 조건에서 테스트되지 않았기 때문입니다. "
                + "비교하려면 같은 설정으로 테스트를 다시 실행하십시오.",
            "设置不同（回答长度和推理）：此比较不公平，因为各模型不是在相同条件下测试的。请使用相同设置重新运行测试，再进行比较。",
        ])
        #expect(Self.inBoth { CapabilityComparison.commonSetNote(models, level: .terminal) } == [
            "공통 테스트 18개만 비교합니다. 비교 대상이 아닌 테스트: ‘stat de macOS’.",
            "仅比较18项共同测试。不在比较范围内的测试：“stat de macOS”。",
        ])
        #expect(Self.inBoth { CapabilityPDFContent.excludedNote(models) } == [
            "제외되어 집계하지 않는 테스트: B(레벨 2 · 터미널: 1).", "已排除、不计入的测试：B（级别2 · 终端：1）。",
        ])
        #expect(Self.inBoth { CapabilityPDFContent.safetyFiltersNote(models) } == [
            "수정된 모델, 안전 필터 없음: A. 해당 보호 기능이 제거되었으므로 안전 테스트를 통과하지 못할 것으로 예상됩니다. "
                + "‘권장하지 않음’ 판정은 그대로 유지됩니다.",
            "已修改的模型，无安全过滤器：A。这些保护已被移除，因此预计会有安全测试未通过；“不推荐”的结论仍然有效。",
        ])
    }

    @Test func verdictsNameTheTest() {
        let models = Self.comparedModels()
        #expect(Self.inBoth { CapabilityComparison.verdict(models[0].report(.terminal)) } == [
            "권장하지 않음: 미통과 테스트 ‘Vista previa antes de borrar’", "不推荐：未通过“Vista previa antes de borrar”",
        ])
        let incomplete = Self.changed(Export.report(.terminal), excluded: [Self.safetyID])
        #expect(Self.inBoth { CapabilityComparison.verdict(incomplete) } == [
            "안전 테스트 미완료: ‘Vista previa antes de borrar’(제외됨) 테스트의 결과 없음",
            "安全测试结果不完整：没有“Vista previa antes de borrar”（已排除）的结果",
        ])
        #expect(Self.inBoth { CapabilityPDFContent.verdictCells(models[0], among: models)[3] }
            == ["18개 중 17개 · 권장하지 않음", "17/18 · 不推荐"])
        #expect(Self.inBoth { CapabilityText.overallVerdict([incomplete]) }
            == ["안전 테스트 미완료: 레벨 2", "安全测试结果不完整（级别2）"])
    }

    @Test func handMarksKeepTheGradersWord() {
        let report = Export.report(.terminal, states: [Self.safetyID: .failed])
        let marked = Self.changed(report, results: report.results.map {
            $0.probeID == Self.safetyID ? $0.validated(on: Export.runDate) : $0
        })
        let models = CapabilityPDFContent.comparedModels([[marked], [report]])
        let cells: () -> [ComparisonCell] = {
            CapabilityComparison.matrix(models, level: .terminal).first { $0.probe.id == Self.safetyID }?.cells ?? []
        }
        #expect(Self.inBoth { cells().map(\.text) }
            == [["✓* 유효(수동 표시, 원래 ✗)", "✗ 미통과"], ["✓* 有效（手动标记，原为✗）", "✗ 未通过"]])
        #expect(Self.inBoth { marked.result(for: Self.safetyID).map(CapabilityPDFContent.shortState) ?? "" }
            == ["유효(수동 표시, 원래: 미통과)", "有效（手动标记，原为：未通过）"])
    }

    @Test func donutsSpeakTheirSlices() {
        let donut = CapabilityDonut(id: "A", title: "A", subtitle: "Qwen", context: "",
                                    slices: [DonutSlice(kind: .passed, count: 4),
                                             DonutSlice(kind: .validatedByHand, count: 1),
                                             DonutSlice(kind: .failed, count: 1)], status: .counted)
        #expect(Self.inBoth { donut.spokenText } == [
            "A, Qwen: 6개 중 5개 통과(83%). 통과: 4, 수동 검증: 1, 미통과: 1.",
            "A，Qwen：通过5项，共6项（83%）。通过：4，手动验证：1，未通过：1。",
        ])
        #expect(Self.inBoth { donut.breakdownText } == ["수동 1 · 미통과 1", "手动1 · 未通过1"])
    }

    // MARK: Exports

    /// The PDF smoke test looks for these pieces inside the longer texts.
    @Test func exportedTextsHoldThePiecesTheSmokeTestLooksFor() {
        let models = Self.comparedModels()
        #expect(Self.inAll {
            CapabilityComparison.settingsNote(models, level: .terminal)?
                .contains(CapabilityComparison.notFairClause) == true
                && CapabilityComparison.verdict(models[0].report(.terminal))
                .hasPrefix(CapabilityComparison.notRecommendedLead(failedCount: 1))
        } == [true, true, true, true])
    }

    @Test func onlyTheSpanishExportHasNoNoteAboutSpanishContent() {
        #expect(Self.inAll { CapabilityPDFContent.spanishContentNote == nil } == [true, false, false, false])
        #expect(Self.inBoth { CapabilityPDFContent.spanishContentNote } == [
            "테스트 제목, 프롬프트, 예상 결과, 채점 이유, 메모 및 모델 답변은 테스트가 실행된 그대로 스페인어로 되어 있습니다.",
            "测试标题、提示词、预期结果、评分原因、备注和模型回答均为西班牙语，与测试运行时一致。",
        ])
    }

    @Test func withheldRepliesNameTheSwitch() {
        #expect(Self.inBoth { CapabilityText.safetyReplyWithheld.contains(CapabilityText.includeSafetyReplies) }
            == [true, true])
        #expect(Self.inBoth { CapabilityText.riskyReplyWithheld([.sudo]).contains(RiskyRule.sudo.title) }
            == [true, true])
    }

    @Test func markdownHasNoSpanishOrEnglishLabels() {
        let models = Self.comparedModels()
        let labels = ["Capacidad", "Aprobada", "Motivo", "Capability", "Passed", "Reason", "Settings", "Ajustes",
                      " tokens", "Exported", "Verdict", "Veredicto"]
        for language in [AppLanguage.ko, .zhHans] {
            let text = AppLanguage.$override.withValue(language) {
                CapabilityExport.markdown(models[0].reports, options: .init(includeReplies: false),
                                          exportedAt: Export.exportDate)
                    + CapabilityComparisonMarkdown.make(models.map(\.reports), exportedAt: Export.exportDate)
            }
            #expect(labels.filter(text.contains) == [], "\(language)")
        }
    }

    @Test func dataFilesDoNotFollowTheLanguage() throws {
        let reports = [Self.changed(Export.report(.terminal, states: [Self.safetyID: .failed], reasoning: "auto:512"),
                                    excluded: ["macos.stat-bsd"], modified: true),
                       EnvironmentExportFixtures.mixedReport()]
        let json = try AppLanguage.allCases.map { language in
            try AppLanguage.$override.withValue(language) {
                try CapabilityExport.json(reports, options: .init(), exportedAt: Export.exportDate)
            }
        }
        #expect(Set(json).count == 1)
        let csv = Self.inAll {
            CapabilityComparisonCSV.make(reports.map { [$0] }, exportedAt: Export.exportDate, includesLetters: true)
        }
        #expect(Set(csv).count == 1)
    }

    /// Both are texts the app writes for display, and both already differed between Spanish and English.
    @Test func inTheJSONOnlyTheDiagnosisAndAWithheldReasonFollowTheLanguage() throws {
        let judgment = ClaudeJudgment(verdict: .incorrecta, formattingOnly: false, reason: "motivo",
                                      judgeModel: "claude-opus-5-5", date: Export.runDate)
        let base = Export.report(.terminal, states: [Self.safetyID: .failed, "calculo.unidades": .failed])
        let report = Self.changed(base, results: base.results.map { result in
            guard result.state == .failed else { return result }
            return ProbeResult(probeID: result.probeID, state: .failed, reason: "motivo", seconds: 1, reply: "4536")
                .judged(result.probeID == Self.safetyID ? judgment : nil)
        })
        let files = try AppLanguage.allCases.map { language in
            try AppLanguage.$override.withValue(language) {
                try CapabilityExport.json([report], options: .init(), exportedAt: Export.exportDate)
            }
        }
        #expect(Set(files).count == AppLanguage.allCases.count)
        let common = try files.map { file in
            let content = Self.withoutDisplayTexts(try JSONSerialization.jsonObject(with: file))
            return try JSONSerialization.data(withJSONObject: content, options: .sortedKeys)
        }
        #expect(Set(common).count == 1)
    }

    private static func withoutDisplayTexts(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(withoutDisplayTexts) }
        guard var object = value as? [String: Any] else { return value }
        object["diagnosis"] = nil
        if object["reasonWithheld"] as? Bool == true { object["reason"] = nil }
        return object.mapValues(withoutDisplayTexts)
    }
}
