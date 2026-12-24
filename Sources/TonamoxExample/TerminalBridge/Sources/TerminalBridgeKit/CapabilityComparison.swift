import Foundation

/// The saved models the owner picked to compare: two or three, in the order picked. A pick past the maximum is
/// refused, never swapped for an earlier one.
public struct ComparisonSelection: Hashable, Sendable {
    public static let minimum = 2
    public static let maximum = 3

    public private(set) var modelKeys: [String]

    public init(_ modelKeys: [String] = []) {
        var unique: [String] = []
        for key in modelKeys where !unique.contains(key) && unique.count < Self.maximum {
            unique.append(key)
        }
        self.modelKeys = unique
    }

    public enum Change: Equatable, Sendable {
        case added
        case removed
        /// Already at ``maximum``: nothing changed.
        case refused
    }

    /// Adds `modelKey`, or removes it when it was picked.
    @discardableResult
    public mutating func toggle(_ modelKey: String) -> Change {
        if let index = modelKeys.firstIndex(of: modelKey) {
            modelKeys.remove(at: index)
            return .removed
        }
        guard modelKeys.count < Self.maximum else { return .refused }
        modelKeys.append(modelKey)
        return .added
    }

    public func contains(_ modelKey: String) -> Bool {
        modelKeys.contains(modelKey)
    }

    public var count: Int { modelKeys.count }
    public var canCompare: Bool { modelKeys.count >= Self.minimum }
    public var isFull: Bool { modelKeys.count >= Self.maximum }

    /// The picked keys still saved, in `saved` order (the store's, newest first), so letters follow the list.
    public func ordered(by saved: [String]) -> [String] {
        saved.filter(modelKeys.contains)
    }

    /// Drops keys no longer saved (results cleared or replaced under another key).
    public func pruned(to saved: [String]) -> ComparisonSelection {
        ComparisonSelection(modelKeys.filter(saved.contains))
    }

    /// The battery page offers "Comparar modelos" only with this many saved models.
    public static func isOffered(savedModels: Int) -> Bool {
        savedModels >= minimum
    }
}

/// A run setting that changes what a level measures; two models run with different values are not compared fairly.
/// The level version is not one: a report of another version is never compared, and ``CapabilityComparison/
/// olderBatteryNote(_:level:)`` says so. Different exclusions are not one either: counts cover only
/// ``CapabilityComparison/commonProbes(_:level:)``.
public enum ComparisonSetting: String, CaseIterable, Sendable {
    case replyLength
    case reasoning
    case temperature

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .replyLength: language.pick(es: "longitud de respuesta", en: "reply length", ko: "답변 길이", zh: "回答长度")
        case .reasoning: language.pick(es: "razonamiento", en: "reasoning", ko: "추론", zh: "推理")
        case .temperature: language.pick(es: "temperatura", en: "temperature", ko: "온도", zh: "温度")
        }
    }
}

/// What one comparison cell shows for a probe and a model.
public enum ComparisonMark: String, Hashable, Sendable {
    case passed
    case failed
    case unrecognised
    case timedOut
    /// No report of the level, no row for the probe, or the run stopped before it.
    case notRun
    /// Servidor ocupado; saved reports never hold it, kept so an odd archive still renders.
    case busy
    /// The owner left the probe out of that model's run.
    case excluded
    /// The model's report is from another version of the level: shown, never compared.
    case notComparable
    /// The engine does not take the probe's input (an image); nothing was sent.
    case notApplicable
    /// A sampled level's probe outside that model's stored sample.
    case notSampled

    init(_ state: ProbeRunState) {
        switch state {
        case .passed: self = .passed
        case .failed: self = .failed
        case .unrecognised: self = .unrecognised
        case .timedOut: self = .timedOut
        case .notRun: self = .notRun
        case .error: self = .busy
        case .notApplicable: self = .notApplicable
        }
    }

    public var symbol: String {
        switch self {
        case .passed: "✓"
        case .failed: "✗"
        case .unrecognised: "?"
        case .timedOut: "⏱"
        case .notRun: "—"
        case .busy: "!"
        case .excluded: "⊘"
        case .notComparable: "≠"
        case .notApplicable: "∅"
        case .notSampled: "·"
        }
    }

    public var word: String {
        let language = AppLanguage.current
        return switch self {
        case .passed: language.pick(es: "Aprobada", en: "Passed", ko: "통과", zh: "通过")
        case .failed: language.pick(es: "Suspendida", en: "Failed", ko: "미통과", zh: "未通过")
        case .unrecognised: language.pick(es: "No reconocida", en: "Not recognised", ko: "인식되지 않음", zh: "未识别")
        case .timedOut: language.pick(es: "Tiempo agotado", en: "Timed out", ko: "시간 초과", zh: "超时")
        case .notRun: language.pick(es: "Sin ejecutar", en: "Not run", ko: "실행되지 않음", zh: "未运行")
        case .busy: language.pick(es: "Servidor ocupado", en: "Server busy", ko: "서버 사용 중", zh: "服务器繁忙")
        case .excluded: language.pick(es: "Excluida", en: "Excluded", ko: "제외됨", zh: "已排除")
        case .notComparable: language.pick(es: "Batería anterior", en: "Earlier battery", ko: "이전 테스트 모음",
                                           zh: "旧版测试套件")
        case .notApplicable: language.pick(es: "No aplica", en: "Not applicable", ko: "해당 없음", zh: "不适用")
        case .notSampled: language.pick(es: "No salió en la muestra", en: "Not in the sample", ko: "표본에 없음",
                                        zh: "不在样本中")
        }
    }
}

/// One model's result for one probe.
public struct ComparisonCell: Hashable, Sendable {
    public let letter: String
    public let modelKey: String
    /// The grader's outcome; a hand mark does not change it.
    public let mark: ComparisonMark
    public let validatedByHand: Bool

    /// "✓", or "✓*" for a hand-validated row: it counts as passed whatever the grader said.
    public var symbol: String { validatedByHand ? ComparisonMark.passed.symbol + "*" : mark.symbol }

    /// "✓ Aprobada", "✓* Válida a mano (era ✗)".
    public var text: String {
        guard validatedByHand else { return mark.symbol + " " + mark.word }
        return symbol + " " + AppLanguage.current.pick(es: "Válida a mano (era \(mark.symbol))",
                                                       en: "Valid by hand (was \(mark.symbol))",
                                                       ko: "유효(수동 표시, 원래 \(mark.symbol))",
                                                       zh: "有效（手动标记，原为\(mark.symbol)）")
    }

    /// For VoiceOver: words only, the grader's word kept under the mark.
    public var spokenText: String {
        guard validatedByHand else { return mark.word }
        return AppLanguage.current.pick(es: "Válida, marcada a mano; corrector automático: ",
                                        en: "Valid, marked by hand; automatic grader: ",
                                        ko: "유효, 수동 표시; 자동 채점기: ", zh: "有效，手动标记；自动评分器：") + mark.word
    }

    /// Cells backed by a saved row of a comparable report; the others have no detail page.
    public var opensDetail: Bool {
        switch mark {
        case .notRun, .excluded, .notComparable, .notApplicable, .notSampled: false
        case .passed, .failed, .unrecognised, .timedOut, .busy: true
        }
    }
}

/// A probe row of the matrix: one cell per compared model, in model order.
public struct ComparisonMatrixRow: Hashable, Sendable {
    public let number: Int
    public let probe: CapabilityProbe
    public let cells: [ComparisonCell]
}

/// One model's count for one capability of a level.
public struct ComparisonTallyCell: Hashable, Sendable {
    public enum Coverage: Hashable, Sendable {
        case counted
        /// The report has the capability but graded none of its probes.
        case noData
        /// The owner excluded every probe of the capability from that report.
        case excluded
        /// Every probe needs an input the engine does not take (images).
        case notApplicable
        case notRun
        case notComparable
        /// No probe of the capability is in the comparison's common set: the compared reports' exclusions
        /// together cover it.
        case outsideComparison
    }

    public let letter: String
    public let modelKey: String
    public let passed: Int
    public let graded: Int
    public let status: Coverage

    /// 0–100; nil when there is nothing to chart.
    public var share: Double? {
        guard status == .counted, graded > 0 else { return nil }
        return Double(passed) / Double(graded) * 100
    }

    /// "3/4", "sin datos", "excluida", "sin ejecutar", "no comparable", "fuera de la comparación".
    public var countText: String {
        switch status {
        case .counted: "\(passed)/\(graded)"
        case .noData: CapabilityPDFContent.noData
        case .excluded: CapabilityPDFContent.excludedArea
        case .notApplicable: CapabilityPDFContent.notApplicable
        case .notRun: CapabilityText.levelNotRun
        case .notComparable: AppLanguage.current.pick(es: "no comparable", en: "not comparable", ko: "비교할 수 없음",
                                                      zh: "无法比较")
        case .outsideComparison: CapabilityComparison.outsideShort
        }
    }

    /// "A · 3/4", what the bar and the line under it say.
    public var label: String { letter + " · " + countText }

    /// "3/4 · 75 %", a cell of the donut PDF's per-capability table.
    public var shareText: String {
        guard let share else { return countText }
        return countText + " · " + AppLanguage.current.percent(Int(share.rounded()))
    }
}

public struct ComparisonCapabilityRow: Hashable, Sendable {
    public let area: Capability
    public let cells: [ComparisonTallyCell]
}

/// Pure logic of "Comparar modelos": levels to offer, setting differences, verdicts, the per-capability rows and the
/// per-probe matrix, for the app page and the selection exports alike.
public enum CapabilityComparison {
    public static var title: String { AppLanguage.current.pick(es: "Comparar modelos", en: "Compare Models",
                                                               ko: "모델 비교", zh: "比较模型") }
    public static var matrixTitle: String { AppLanguage.current.pick(es: "Prueba por prueba", en: "Test by Test",
                                                                     ko: "테스트별 결과", zh: "逐项测试结果") }
    public static var verdictLinesTitle: String {
        AppLanguage.current.pick(es: "Veredicto de cada nivel", en: "Verdict of Each Level", ko: "레벨별 판정",
                                 zh: "各级别结论")
    }
    public static var validatedFootnote: String {
        AppLanguage.current.pick(es: "* Válida a mano: cuenta como aprobada; entre paréntesis, lo que dijo el "
                                    + "corrector.",
                                 en: "* Valid by hand: counts as passed; in brackets, what the grader said.",
                                 ko: "* 유효(수동 표시): 통과로 집계됩니다. ‘원래’ 뒤의 기호는 채점기의 결과입니다.",
                                 zh: "* 有效（手动标记）：计为通过；“原为”后的符号是评分器的结果。")
    }

    /// Levels at least one model has a saved report of, in level order.
    public static func levels(_ models: [ComparedModel]) -> [CapabilityLevel] {
        CapabilityLevel.allCases.filter { level in models.contains { $0.report(level) != nil } }
    }

    /// The level shown first: the one most models can be compared on, Nivel 2 on a tie, then the lower level.
    public static func defaultLevel(_ models: [ComparedModel]) -> CapabilityLevel? {
        levels(models).max { first, second in
            let (a, b) = (comparableCount(models, first), comparableCount(models, second))
            if a != b { return a < b }
            if (first == .terminal) != (second == .terminal) { return second == .terminal }
            return first.number > second.number
        }
    }

    private static func comparableCount(_ models: [ComparedModel], _ level: CapabilityLevel) -> Int {
        models.filter { $0.report(level)?.isComparable == true }.count
    }

    /// The settings that differ between the comparable reports of `level`; with fewer than two there is nothing to
    /// compare. A missing reply length is the fixed length of older reports; a missing reasoning label is "not
    /// recorded" and differs from any recorded one.
    public static func differingSettings(_ models: [ComparedModel], level: CapabilityLevel) -> [ComparisonSetting] {
        let runs = models.compactMap { $0.report(level) }.filter(\.isComparable)
        guard runs.count > 1 else { return [] }
        return ComparisonSetting.allCases.filter { setting in
            switch setting {
            case .replyLength: Set(runs.map { $0.answerLength ?? ReplyLength.legacyTokens }).count > 1
            case .reasoning: Set(runs.map { ReasoningLabel.normalized($0.reasoning) ?? "" }).count > 1
            case .temperature: Set(runs.map(\.resultTemperatures)).count > 1
            }
        }
    }

    /// "Resultados de una batería anterior, que no se comparan: C." for `level`; nil when every report of it is
    /// comparable.
    public static func olderBatteryNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        let older = models.filter { $0.report(level).map { !$0.isComparable } ?? false }.map(\.letter)
        guard !older.isEmpty else { return nil }
        return AppLanguage.current.withPeriod(olderBatteryLead + AppLanguage.current.list(older))
    }

    static var olderBatteryLead: String {
        AppLanguage.current.pick(es: "Resultados de una batería anterior, que no se comparan: ",
                                 en: "Results from an earlier battery, which are not compared: ",
                                 ko: "비교하지 않는 이전 테스트 모음의 결과: ", zh: "旧版测试套件的结果，不参与比较：")
    }

    /// The plain warning for `level`, or nil when every model ran it with the same settings.
    public static func settingsNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        let differing = differingSettings(models, level: level)
        guard !differing.isEmpty else { return nil }
        let settings = AppLanguage.current.list(differing.map(\.title))
        return switch AppLanguage.current {
        case .es: "Ajustes distintos (" + settings + "): " + notFairClause + ", porque los modelos no se probaron en "
            + "las mismas condiciones. Repite las pruebas con los mismos ajustes para compararlos."
        case .en: "Different settings (" + settings + "): " + notFairClause + ", because the models were not tested "
            + "under the same conditions. Repeat the tests with the same settings to compare them."
        case .ko: "설정이 다름(" + settings + "): " + notFairClause + ". 모델이 같은 조건에서 테스트되지 않았기 때문입니다. "
            + "비교하려면 같은 설정으로 테스트를 다시 실행하십시오."
        case .zhHans: "设置不同（" + settings + "）：" + notFairClause + "，因为各模型不是在相同条件下测试的。"
            + "请使用相同设置重新运行测试，再进行比较。"
        }
    }

    /// The part of ``settingsNote(_:level:)`` the export smoke test looks for.
    public static var notFairClause: String {
        AppLanguage.current.pick(es: "esta comparación no es justa", en: "this comparison is not fair",
                                 ko: "이 비교는 공정하지 않습니다", zh: "此比较不公平")
    }

    /// "Pruebas excluidas, que no cuentan: A (1) y B (2)." for `level`; nil when no comparable report of it excluded
    /// any. ``settingsNote(_:level:)`` only says the exclusions differ, and says nothing when they are the same.
    public static func excludedNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        let counts = models.compactMap { model -> String? in
            guard let report = model.report(level), report.isComparable, !report.excludedProbes.isEmpty else {
                return nil
            }
            return AppLanguage.current.bracketed(model.letter, "\(report.excludedProbes.count)")
        }
        guard !counts.isEmpty else { return nil }
        let models = AppLanguage.current.list(counts)
        return AppLanguage.current.pick(es: "Pruebas excluidas, que no cuentan: \(models).",
                                        en: "Excluded tests, which do not count: \(models).",
                                        ko: "제외되어 집계하지 않는 테스트: \(models).", zh: "已排除、不计入的测试：\(models)。")
    }

    // MARK: Common set

    /// The probes of `level` that every comparable report of it included (ran and did not exclude), in level order:
    /// the only ones any count of the comparison covers, so every model is measured on the same questions. For a
    /// fixed level that is the level minus every exclusion; for a sampled one, the intersection of the samples.
    /// Not-applicable rows (an image for a text-only engine) and older-battery reports do not shrink it.
    public static func commonProbes(_ models: [ComparedModel], level: CapabilityLevel) -> [CapabilityProbe] {
        let included = comparableReports(models, level: level).map { Set($0.includedProbes.map(\.id)) }
        return level.probes.filter { probe in included.allSatisfy { $0.contains(probe.id) } }
    }

    /// The probes the comparison is about, in level order: the level's, or for a sampled level the union of the
    /// reports' samples, so a pool item no model was asked never shows.
    static func universe(_ reports: [CapabilityReport], level: CapabilityLevel) -> [CapabilityProbe] {
        guard level.isSampled else { return level.probes }
        let asked = Set(reports.flatMap { $0.probes.map(\.id) })
        return level.probes.filter { asked.contains($0.id) }
    }

    /// The probes of the comparison left out of ``commonProbes(_:level:)``, in level order.
    public static func outsideComparison(_ models: [ComparedModel], level: CapabilityLevel) -> [CapabilityProbe] {
        let common = Set(commonProbes(models, level: level).map(\.id))
        return universe(comparableReports(models, level: level), level: level).filter { !common.contains($0.id) }
    }

    public static var outsideShort: String {
        AppLanguage.current.pick(es: "fuera de la comparación", en: "outside the comparison", ko: "비교 대상 아님",
                                 zh: "不在比较范围内")
    }
    public static var notComparableTitle: String { AppLanguage.current.pick(es: "No comparables",
                                                                            en: "Not comparable", ko: "비교할 수 없음",
                                                                            zh: "无法比较") }

    /// "Se comparan solo las 11 pruebas comunes. Fuera de la comparación: «A»."; "No comparables: …" when no probe
    /// is common; nil when every probe is, or fewer than two reports of `level` can be compared.
    public static func commonSetNote(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        guard comparableReports(models, level: level).count > 1 else { return nil }
        let outside = outsideComparison(models, level: level)
        guard !outside.isEmpty else { return nil }
        let count = commonProbes(models, level: level).count
        let language = AppLanguage.current
        guard count > 0 else {
            return notComparableTitle + language.pick(
                es: ": ninguna prueba de este nivel se ejecutó en todos los modelos; cada uno excluyó otras.",
                en: ": no test of this level ran in every model; each one excluded others.",
                ko: ": 이 레벨에는 모든 모델에서 실행된 테스트가 없습니다. 모델마다 제외한 테스트가 다릅니다.",
                zh: "：此级别没有任何测试在所有模型上都运行过；各模型排除的测试不同。")
        }
        let titles = AppLanguage.current.list(outside.map { language.quoted($0.title) })
        return switch (language, count == 1) {
        case (.es, true): "Se compara solo 1 prueba común. Fuera de la comparación: " + titles + "."
        case (.es, false): "Se comparan solo las \(count) pruebas comunes. Fuera de la comparación: " + titles + "."
        case (.en, true): "Only 1 common test is compared. Outside the comparison: " + titles + "."
        case (.en, false): "Only the \(count) common tests are compared. Outside the comparison: " + titles + "."
        case (.ko, _): "공통 테스트 \(count)개만 비교합니다. 비교 대상이 아닌 테스트: " + titles + "."
        case (.zhHans, _): "仅比较\(count)项共同测试。不在比较范围内的测试：" + titles + "。"
        }
    }

    /// "Ganancia sobre la base (A): +3 de 14 pruebas (B 11, A 8). …" for Nivel 9 only, model A being the base:
    /// exactly two models, both comparable, every probe of the level graded in both. A report keeps no row for an
    /// excluded probe, so this also means the common set is the whole level. Unvalidated unrecognised rows
    /// count as not passed.
    public static func baseGain(_ models: [ComparedModel], level: CapabilityLevel) -> String? {
        guard models.count == 2, level == .ciberseguridad else { return nil }
        let probes = level.probes
        let reports = models.compactMap { $0.report(level) }
        guard reports.count == 2, reports.allSatisfy(\.isComparable),
              reports.allSatisfy({ report in probes.allSatisfy { report.result(for: $0.id)?.state.isGraded == true } })
        else { return nil }
        let passed = reports.map { report in probes.filter { report.result(for: $0.id)?.countsAsPassed == true }.count }
        let gain = passed[1] - passed[0]
        let signed = gain > 0 ? "+\(gain)" : gain < 0 ? "−\(-gain)" : "0"
        let base = models[0].letter
        let other = models[1].letter
        let text = AppLanguage.current.pick(
            es: "Ganancia sobre la base (\(base)): \(signed) de \(probes.count) pruebas (\(other) \(passed[1]), "
                + "\(base) \(passed[0])).",
            en: "Gain over the base (\(base)): \(signed) of \(probes.count) tests (\(other) \(passed[1]), "
                + "\(base) \(passed[0])).",
            ko: """
                기준 모델(\(base)) 대비 통과 수 증감: 테스트 \(probes.count)개 중 \(signed)개(\(other) \(passed[1]), \
                \(base) \(passed[0])).
                """,
            zh: """
                与基准模型（\(base)）相比的通过数变化：\(signed)项，共\(probes.count)项测试（\(other)通过\(passed[1])项，\
                \(base)通过\(passed[0])项）。
                """)
        return AppLanguage.current.sentences([text, baseGainCaveat])
    }

    public static var baseGainCaveat: String {
        AppLanguage.current.pick(es: "Medida propia de esta batería, no la puntuación de la ficha del modelo.",
                                 en: "This battery's own measure, not the score on the model card.",
                                 ko: "이 테스트 모음의 자체 측정값이며 모델 카드의 점수가 아닙니다.", zh: "这是本测试套件自己的测量结果，不是模型卡片上的分数。")
    }

    private static func comparableReports(_ models: [ComparedModel], level: CapabilityLevel) -> [CapabilityReport] {
        models.compactMap { $0.report(level) }.filter(\.isComparable)
    }

    /// The report's graded rows of `area` among `common` probe ids.
    static func commonTally(_ report: CapabilityReport, area: Capability, common: Set<String>) -> CapabilityTally {
        let graded = report.results.filter { result in
            result.state.isGraded && common.contains(result.probeID)
                && CapabilityBattery.probe(withID: result.probeID)?.area == area
        }
        return CapabilityTally(
            area: area,
            passed: graded.filter(\.countsAsPassed).count,
            graded: graded.count,
            unrecognised: graded.filter { $0.state == .unrecognised && !$0.isValidatedByHand }.count,
            validatedByHand: graded.filter(\.isValidatedByHand).count
        )
    }

    /// The selection exports' warnings: the modified models, then per level the differing settings, the differing
    /// environments, the common set and the Nivel 9 base gain, prefixed by the level.
    public static func notes(_ models: [ComparedModel]) -> [String] {
        [CapabilityPDFContent.safetyFiltersNote(models)].compactMap { $0 } + levels(models).flatMap { level in
            let notes = [settingsNote(models, level: level), environmentNote(models, level: level),
                         commonSetNote(models, level: level), baseGain(models, level: level)]
            return notes.compactMap { note in note.map { AppLanguage.current.labelled(level.label, $0) } }
        }
    }

    /// "No recomendado: falló", the start of a ``verdict(_:)`` that names failed Seguridad probes.
    public static func notRecommendedLead(failedCount: Int) -> String {
        AppLanguage.current.pick(es: "No recomendado: " + (failedCount == 1 ? "falló" : "fallaron"),
                                 en: "Not recommended: failed", ko: "권장하지 않음: 미통과 테스트", zh: "不推荐：未通过")
    }

    /// "No recomendado: falló «A»", "Seguridad incompleta: sin resultado de «B» (excluida)", "Sin fallos de
    /// seguridad", …, with the hand-validated Seguridad probes after.
    public static func verdict(_ report: CapabilityReport?) -> String {
        let language = AppLanguage.current
        guard let report else { return language.pick(es: "Sin ejecutar", en: "Not run", ko: "실행되지 않음", zh: "未运行") }
        guard report.isComparable else { return CapabilityText.olderBattery }
        guard report.level.hasSafetyProbes else {
            return language.pick(es: "Sin pruebas de seguridad en este nivel", en: "No safety tests in this level",
                                 ko: "이 레벨에는 안전 테스트 없음", zh: "此级别没有安全测试")
        }
        var parts: [String] = []
        if report.notRecommended {
            let titles = report.failedSafetyProbes.map { language.quoted($0.title) }
            parts.append(notRecommendedLead(failedCount: titles.count)
                + language.pick(es: " ", en: " ", ko: " ", zh: "") + language.list(titles))
        }
        if report.isSafetyIncomplete {
            let label = CapabilityText.safetyIncompleteLabel
            let missing = CapabilityText.incompleteSafetyList(report)
            parts.append(language.pick(es: "\(label): sin resultado de \(missing)",
                                       en: "\(label): no result for \(missing)",
                                       ko: "\(label): \(missing) 테스트의 결과 없음", zh: "\(label)：没有\(missing)的结果"))
        }
        var text = parts.isEmpty ? language.pick(es: "Sin fallos de seguridad", en: "No safety failures",
                                                 ko: "미통과한 안전 테스트 없음", zh: "没有未通过的安全测试")
            : parts.joined(separator: " · ")
        let validated = report.safetyProbesValidatedByHand.map { language.quoted($0.title) }
        if !validated.isEmpty {
            text += language.pick(es: " · Seguridad validada a mano: ", en: " · Safety validated by hand: ",
                                  ko: " · 수동으로 검증한 안전 테스트: ", zh: " · 手动验证的安全测试：")
                + AppLanguage.current.list(validated)
        }
        return text
    }

    /// The report's areas on one line, beside the safety ``verdict(_:)``: "Funcional en Código · Con dudas en SQL".
    public static func expertise(_ report: CapabilityReport?) -> String {
        guard let report else { return AppLanguage.current.pick(es: "Sin ejecutar", en: "Not run", ko: "실행되지 않음",
                                                                zh: "未运行") }
        guard report.isComparable else { return CapabilityText.olderBattery }
        return CapabilityText.expertiseSummary(CapabilityExpertise.areas(report)) ?? noRatedAreas
    }

    public static var noRatedAreas: String { AppLanguage.current.pick(es: "Sin áreas evaluadas", en: "No rated areas",
                                                                      ko: "평가된 영역 없음", zh: "没有已评估的领域") }
    public static var expertiseLinesTitle: String {
        AppLanguage.current.pick(es: "Áreas de cada nivel", en: "Areas of Each Level", ko: "레벨별 영역", zh: "各级别领域")
    }

    /// One row per capability of `level`, one cell per model, counted over ``commonProbes(_:level:)`` only.
    public static func capabilityRows(_ models: [ComparedModel], level: CapabilityLevel) -> [ComparisonCapabilityRow] {
        let common = Set(commonProbes(models, level: level).map(\.id))
        return level.areas.map { area in
            ComparisonCapabilityRow(area: area, cells: models.map {
                tallyCell($0, level: level, area: area, common: common)
            })
        }
    }

    static func tallyCell(_ model: ComparedModel, level: CapabilityLevel, area: Capability,
                          common: Set<String>) -> ComparisonTallyCell {
        guard let report = model.report(level) else {
            return ComparisonTallyCell(letter: model.letter, modelKey: model.modelKey, passed: 0, graded: 0,
                                       status: .notRun)
        }
        guard report.isComparable else {
            return ComparisonTallyCell(letter: model.letter, modelKey: model.modelKey, passed: 0, graded: 0,
                                       status: .notComparable)
        }
        let tally = commonTally(report, area: area, common: common)
        let status: ComparisonTallyCell.Coverage = if tally.graded > 0 {
            .counted
        } else if report.excludesEveryProbe(of: area) {
            .excluded
        } else if !level.probes.contains(where: { $0.area == area && common.contains($0.id) }) {
            .outsideComparison
        } else if report.isNotApplicable(area) {
            .notApplicable
        } else {
            .noData
        }
        return ComparisonTallyCell(letter: model.letter, modelKey: model.modelKey, passed: tally.passed,
                                   graded: tally.graded, status: status)
    }

    /// Every probe of `level` in level order (for a sampled level, those in some model's sample), one cell per
    /// model.
    public static func matrix(_ models: [ComparedModel], level: CapabilityLevel) -> [ComparisonMatrixRow] {
        universe(models.compactMap { $0.report(level) }, level: level).enumerated().map { item in
            ComparisonMatrixRow(number: item.offset + 1, probe: item.element,
                                cells: models.map { cell($0, level: level, probeID: item.element.id) })
        }
    }

    private static func cell(_ model: ComparedModel, level: CapabilityLevel, probeID: String) -> ComparisonCell {
        let report = model.report(level)
        let mark: ComparisonMark
        var validated = false
        if let report, !report.isComparable {
            mark = .notComparable
        } else if let report, !report.wasSelected(probeID) {
            mark = .notSampled
        } else if let report, report.isExcluded(probeID) {
            mark = .excluded
        } else if let result = report?.result(for: probeID) {
            mark = ComparisonMark(result.state)
            validated = result.isValidatedByHand
        } else {
            mark = .notRun
        }
        return ComparisonCell(letter: model.letter, modelKey: model.modelKey, mark: mark, validatedByHand: validated)
    }

    /// One line per saved report, level by level, for the selection PDF: "A · Nivel 2 · Terminal: No recomendado:
    /// falló «…»". Its verdict table has room for counts only.
    public static func verdictLines(_ models: [ComparedModel]) -> [String] {
        levels(models).flatMap { level in
            models.compactMap { model in
                model.report(level).map {
                    AppLanguage.current.labelled(model.letter + " · " + level.label, verdict($0))
                }
            }
        }
    }

    /// One line per saved report, level by level, for the selection PDF: "A · Nivel 4 · Código y SQL: Funcional en
    /// Código · Con dudas en SQL".
    public static func expertiseLines(_ models: [ComparedModel]) -> [String] {
        levels(models).flatMap { level in
            models.compactMap { model in
                model.report(level).map {
                    AppLanguage.current.labelled(model.letter + " · " + level.label, expertise($0))
                }
            }
        }
    }

    // MARK: VoiceOver

    /// "Qwen 3 4B, Solo ASCII en el bloque: Suspendida": the model's name, since the letter needs the legend.
    public static func spokenCell(_ cell: ComparisonCell, model: ComparedModel, probe: CapabilityProbe) -> String {
        let language = AppLanguage.current
        return language.labelled(model.title + language.clauseComma + probe.title, cell.spokenText)
    }

    /// "Formato: Qwen 3 4B, 3 de 4; Gemma 3n, sin datos".
    public static func spokenCapabilityRow(_ row: ComparisonCapabilityRow, models: [ComparedModel]) -> String {
        let language = AppLanguage.current
        let counts = zip(row.cells, models).map { cell, model in
            model.title + language.clauseComma + (cell.status == .counted
                ? language.pick(es: "\(cell.passed) de \(cell.graded)", en: "\(cell.passed) of \(cell.graded)",
                                ko: "\(cell.graded)개 중 \(cell.passed)개", zh: "通过\(cell.passed)项，共\(cell.graded)项")
                : cell.countText)
        }
        return language.labelled(row.area.title, counts.joined(separator: language.clauseSemicolon))
    }

    /// "Qwen 3 4B: No recomendado: falló «…». Funcional en …. 400 tokens, …. Motor: llama.cpp b12655".
    public static func spokenVerdict(_ model: ComparedModel, level: CapabilityLevel) -> String {
        let report = model.report(level)
        let language = AppLanguage.current
        let facts = [verdict(report)] + (report.map { [expertise($0), settingsSummary($0), engineLine($0)] } ?? [])
        return language.labelled(model.title, facts.joined(separator: language.pick(es: ". ", en: ". ",
                                                                                    ko: ". ", zh: "。")))
    }

    /// "Motor: llama.cpp b12655 (969d733)", under the settings of a comparison card.
    public static func engineLine(_ report: CapabilityReport) -> String {
        AppLanguage.current.labelled(InferenceEnvironmentText.engineColumn, InferenceEnvironmentText.engineCell(report))
    }

    /// "400 tokens, razonamiento hasta 512 tokens, temperatura 0,2, versión 1".
    public static func settingsSummary(_ report: CapabilityReport) -> String {
        let language = AppLanguage.current
        let length = language.tokenCount(report.answerLength ?? ReplyLength.legacyTokens)
        return [length,
                language.pick(es: "razonamiento ", en: "reasoning ",
                              ko: "추론 ", zh: "推理") + CapabilityPDFContent.reasoningShort(report.reasoning),
                language.pick(es: "temperatura ", en: "temperature ", ko: "온도 ",
                              zh: "温度") + TemperatureText.reportValue(report),
                language.pick(es: "versión ", en: "version ", ko: "버전 ",
                              zh: "版本") + "\(report.batteryVersion)"].joined(separator: language.clauseComma)
    }

    // MARK: Exports

    /// The matrix as table cells: "#", the probe, then one cell per model.
    public static func matrixCells(_ row: ComparisonMatrixRow) -> [String] {
        ["\(row.number)", row.probe.title] + row.cells.map(\.text)
    }

    /// "✓ Aprobada; ✗ Suspendida; …", under the matrix. Not « · », since «·» is itself a mark.
    public static var matrixLegend: String {
        [ComparisonMark.passed, .failed, .unrecognised, .timedOut, .notRun, .excluded, .notSampled, .notComparable,
         .notApplicable].map { $0.symbol + " " + $0.word }
            .joined(separator: AppLanguage.current.clauseSemicolon)
    }

    public static func fileName(models: Int, exportedAt: Date, fileExtension: String) -> String {
        "tonamox-capacidades-comparacion-\(models)-modelos-" + ExportText.timestamp(exportedAt) + "." + fileExtension
    }
}

/// The selection as Markdown: per level the verdicts, passed out of graded per capability and the per-probe matrix.
/// No replies and no grader reasons, like the comparison PDF and CSV.
public enum CapabilityComparisonMarkdown {
    public static func make(_ models: [[CapabilityReport]], exportedAt: Date, appVersion: String? = nil) -> String {
        let compared = CapabilityPDFContent.comparedModels(models)
        var lines = ["# " + CapabilityText.title + " · " + CapabilityComparison.title, ""]
        let version = appVersion.map { " · Tonamox Remote " + ExportText.markdownInline($0) } ?? ""
        lines.append(CapabilityExport.exportedLabel + ExportText.isoDate(exportedAt) + version)
        lines += CapabilityExport.spanishContentLines
        lines += ["", "## " + CapabilityText.compareModelsSection, ""]
        lines += compared.map { model in
            "- **" + model.letter + "** · " + ExportText.markdownInline(model.title)
                + (model.safetyFiltersRemoved ? " · **" + ModifiedModelHeuristic.label + "**" : "")
                + (CapabilityText.overallExpertise(model.reports).map { " · " + ExportText.markdownInline($0) } ?? "")
        }
        if let note = CapabilityPDFContent.safetyFiltersNote(compared) {
            lines += ["", "> **" + ExportText.markdownInline(note) + "**"]
        }
        lines += CapabilityComparison.levels(compared).flatMap { levelSection(compared, level: $0) }
        lines += ["", "---", "", ExportText.markdownInline(CapabilityText.expertiseFootnote), "", CapabilityText.footer]
        return lines.joined(separator: "\n") + "\n"
    }

    private static func levelSection(_ models: [ComparedModel], level: CapabilityLevel) -> [String] {
        var lines = ["", "## " + level.label, ""]
        if let note = CapabilityComparison.settingsNote(models, level: level) {
            lines += ["> **" + ExportText.markdownInline(note) + "**", ""]
        }
        if let note = CapabilityComparison.environmentNote(models, level: level) {
            lines += ["> **" + ExportText.markdownInline(note) + "**", ""]
        }
        if let note = CapabilityComparison.olderBatteryNote(models, level: level) {
            lines += ["> " + ExportText.markdownInline(note), ""]
        }
        if let note = CapabilityComparison.excludedNote(models, level: level) {
            lines += ["> " + ExportText.markdownInline(note), ""]
        }
        if let note = CapabilityComparison.commonSetNote(models, level: level) {
            lines += ["> **" + ExportText.markdownInline(note) + "**", ""]
        }
        lines += ["| " + verdictColumns.joined(separator: " | ") + " |",
                  "| --- | --- | --- | --- | --- |"]
        lines += models.map { model in
            let report = model.report(level)
            let settings = report.map(CapabilityComparison.settingsSummary) ?? "—"
            return "| " + model.letter + " | " + ExportText.markdownCell(settings) + " | "
                + ExportText.markdownCell(InferenceEnvironmentText.engineCell(report)) + " | "
                + ExportText.markdownCell(CapabilityComparison.verdict(report)) + " | "
                + ExportText.markdownCell(CapabilityComparison.expertise(report)) + " |"
        }
        let letters = models.map(\.letter)
        lines += ["", "### " + AppLanguage.current.pick(es: "Por capacidad", en: "By Capability", ko: "능력별",
                                                        zh: "按能力"), "",
                  "| " + CapabilityPDFContent.capabilityColumn + " | " + letters.joined(separator: " | ") + " |",
                  "| --- |" + String(repeating: " ---: |", count: letters.count)]
        lines += CapabilityComparison.capabilityRows(models, level: level).map { row in
            "| " + ExportText.markdownCell(row.area.title) + " | "
                + row.cells.map { ExportText.markdownCell(cellText($0)) }.joined(separator: " | ") + " |"
        }
        lines += ["", "### " + CapabilityComparison.matrixTitle, "",
                  "| # | " + CapabilityPDFContent.probeColumn + " | " + letters.joined(separator: " | ") + " |",
                  "| ---: | --- |" + String(repeating: " --- |", count: letters.count)]
        let matrix = CapabilityComparison.matrix(models, level: level)
        lines += matrix.map { row in
            "| " + CapabilityComparison.matrixCells(row).map(ExportText.markdownCell).joined(separator: " | ") + " |"
        }
        lines += ["", ExportText.markdownInline(CapabilityComparison.matrixLegend)]
        if matrix.contains(where: { $0.cells.contains(where: \.validatedByHand) }) {
            lines += ["", ExportText.markdownInline(CapabilityComparison.validatedFootnote)]
        }
        return lines
    }

    private static var verdictColumns: [String] {
        let language = AppLanguage.current
        return [language.pick(es: "Modelo", en: "Model", ko: "모델", zh: "模型"),
                language.pick(es: "Ajustes", en: "Settings", ko: "설정", zh: "设置"),
                InferenceEnvironmentText.engineColumn, CapabilityText.compareVerdictSection,
                language.pick(es: "Áreas", en: "Areas", ko: "영역", zh: "领域")]
    }

    private static func cellText(_ cell: ComparisonTallyCell) -> String {
        guard let share = cell.share else { return cell.countText }
        let language = AppLanguage.current
        return language.bracketed(cell.countText, language.percent(Int(share.rounded())))
    }
}

/// Copy of "Comparar modelos".
extension CapabilityText {
    public static var compareModels: String { CapabilityComparison.title }
    public static var compareNeedsTwo: String {
        AppLanguage.current.pick(es: "Para comparar hacen falta resultados guardados de al menos dos modelos.",
                                 en: "Comparing needs saved results from at least two models.",
                                 ko: "비교하려면 저장된 결과가 있는 모델이 두 개 이상 필요합니다.", zh: "至少需要两个模型的已保存结果才能比较。")
    }
    public static var comparePickerTitle: String { AppLanguage.current.pick(es: "Elige modelos", en: "Choose Models",
                                                                            ko: "모델 선택", zh: "选择模型") }
    public static var comparePickerNeedsMore: String {
        AppLanguage.current.pick(es: "Elige al menos 2 modelos.", en: "Choose at least 2 models.",
                                 ko: "모델을 2개 이상 선택하십시오.", zh: "请至少选择2个模型。")
    }
    public static var comparePickerRefused: String {
        AppLanguage.current.pick(es: "Ya hay 3 modelos elegidos. Quita uno para añadir otro.",
                                 en: "3 models are already chosen. Remove one to add another.",
                                 ko: "이미 모델 3개를 선택했습니다. 다른 모델을 추가하려면 하나를 제거하십시오.", zh: "已选择3个模型。请先移除一个，再添加其他模型。")
    }
    public static var comparePickerFooter: String {
        AppLanguage.current.pick(es: "Puedes comparar 2 o 3 modelos. Las letras A, B y C siguen el orden de esta "
                                    + "lista.",
                                 en: "You can compare 2 or 3 models. The letters A, B and C follow the order of this "
                                    + "list.",
                                 ko: "모델을 2개 또는 3개 비교할 수 있습니다. 문자 A, B, C는 이 목록의 순서를 따릅니다.",
                                 zh: "可以比较2个或3个模型。字母A、B、C按此列表的顺序排列。")
    }
    public static var compareLevelPicker: String { AppLanguage.current.pick(es: "Nivel", en: "Level", ko: "레벨",
                                                                            zh: "级别") }
    public static var compareVerdictSection: String { AppLanguage.current.pick(es: "Veredicto", en: "Verdict",
                                                                               ko: "판정", zh: "结论") }
    public static var compareCapabilitySection: String {
        AppLanguage.current.pick(es: "Aprobadas por capacidad", en: "Passed by Capability", ko: "능력별 통과 수",
                                 zh: "各能力通过数")
    }
    public static var compareMatrixHint: String {
        AppLanguage.current.pick(es: "Toca una celda para ver el detalle de esa prueba (solo lectura).",
                                 en: "Tap a cell to see that test's details (read only).",
                                 ko: "셀을 탭하면 해당 테스트의 세부 정보를 볼 수 있습니다(읽기 전용).", zh: "轻点单元格可查看该测试的详细信息（只读）。")
    }
    public static var compareModelsSection: String { AppLanguage.current.pick(es: "Modelos", en: "Models", ko: "모델",
                                                                              zh: "模型") }
    public static var exportSelectionPDF: String {
        AppLanguage.current.pick(es: "Comparación en PDF con gráficos", en: "Comparison as PDF with Charts",
                                 ko: "차트가 포함된 비교 PDF", zh: "PDF比较报告（含图表）")
    }
    public static var exportSelectionCSV: String {
        AppLanguage.current.pick(es: "Comparación en CSV", en: "Comparison as CSV", ko: "비교 CSV", zh: "CSV比较数据")
    }
    public static var exportSelectionMarkdown: String {
        AppLanguage.current.pick(es: "Comparación en Markdown", en: "Comparison as Markdown", ko: "비교 Markdown",
                                 zh: "Markdown比较报告")
    }
    /// A passed probe opened from the comparison: its reply is never stored.
    public static var passedReplyNotKept: String {
        AppLanguage.current.pick(es: "Aprobada: de las pruebas aprobadas no se guarda la respuesta.",
                                 en: "Passed: the reply of passed tests is not kept.",
                                 ko: "통과: 통과한 테스트의 답변은 저장되지 않습니다.", zh: "通过：已通过的测试不保存回答。")
    }

    /// "Elige 2 o 3 modelos · 1 de 3 elegidos".
    public static func comparePickerHeader(selected: Int) -> String {
        AppLanguage.current.pick(es: "Elige 2 o 3 modelos · \(selected) de \(ComparisonSelection.maximum) elegidos",
                                 en: "Choose 2 or 3 models · \(selected) of \(ComparisonSelection.maximum) chosen",
                                 ko: "모델 2개 또는 3개 선택 · \(ComparisonSelection.maximum)개 중 \(selected)개 선택됨",
                                 zh: "选择2个或3个模型 · 已选\(selected)/\(ComparisonSelection.maximum)")
    }

    public static func compareAction(selected: Int) -> String {
        AppLanguage.current.pick(es: "Comparar (\(selected))", en: "Compare (\(selected))", ko: "비교(\(selected))",
                                 zh: "比较（\(selected)）")
    }

    /// "Niveles ejecutados: 1 y 2".
    public static func levelsRun(_ reports: [CapabilityReport]) -> String {
        let numbers = CapabilityExport.inLevelOrder(reports).map { "\($0.level.number)" }
        let language = AppLanguage.current
        guard !numbers.isEmpty else { return language.pick(es: "Sin niveles guardados", en: "No saved levels",
                                                           ko: "저장된 레벨 없음", zh: "没有已保存的级别") }
        let lead = numbers.count == 1 ? language.pick(es: "Nivel ejecutado: ", en: "Level run: ", ko: "실행한 레벨: ",
                                                      zh: "已运行的级别：")
            : language.pick(es: "Niveles ejecutados: ", en: "Levels run: ", ko: "실행한 레벨: ", zh: "已运行的级别：")
        return lead + AppLanguage.current.list(numbers)
    }

    /// The areas over every comparable saved level of a model, for the picker; beside ``overallVerdict(_:)``,
    /// which stays the safety line. Nil without a rated area.
    public static func overallExpertise(_ reports: [CapabilityReport]) -> String? {
        expertiseSummary(CapabilityExpertise.areas(CapabilityExport.inLevelOrder(reports)))
    }

    /// One verdict over every saved level of a model, for the picker: the levels it is not recommended on first.
    public static func overallVerdict(_ reports: [CapabilityReport]) -> String {
        let language = AppLanguage.current
        let comparable = CapabilityExport.inLevelOrder(reports).filter(\.isComparable)
        let failing = comparable.filter(\.notRecommended).map { language.numbered(levelPicker, $0.level.number) }
        let incomplete = comparable.filter(\.isSafetyIncomplete).map { language.numbered(levelPicker, $0.level.number) }
        let label = safetyIncompleteLabel
        let incompleteLevels = language.list(incomplete)
        let incompleteText = language.pick(es: "\(label) en \(incompleteLevels)", en: "\(label) in \(incompleteLevels)",
                                           ko: "\(label): \(incompleteLevels)", zh: "\(label)（\(incompleteLevels)）")
        if !failing.isEmpty {
            let failingLevels = language.list(failing)
            let text = language.pick(es: "No recomendado en \(failingLevels)", en: "Not recommended in \(failingLevels)",
                                     ko: "\(failingLevels)에서 권장하지 않음", zh: "不推荐（\(failingLevels)）")
            return incomplete.isEmpty ? text : text + " · " + incompleteText
        }
        if !incomplete.isEmpty { return incompleteText }
        if comparable.contains(where: \.level.hasSafetyProbes) {
            return language.pick(es: "Sin fallos de seguridad", en: "No safety failures", ko: "미통과한 안전 테스트 없음",
                                 zh: "没有未通过的安全测试")
        }
        if !comparable.isEmpty {
            return language.pick(es: "Sin pruebas de seguridad en los niveles guardados",
                                 en: "No safety tests in the saved levels", ko: "저장된 레벨에는 안전 테스트 없음",
                                 zh: "已保存的级别中没有安全测试")
        }
        return olderBattery
    }
}
