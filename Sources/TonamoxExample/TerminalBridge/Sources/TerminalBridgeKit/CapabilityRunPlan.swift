import Foundation

/// The owner's run preferences for the battery: probes left out of every run, the order each level runs in, and
/// the stored sample of each sampled level. Only the execution order changes: rows and reports keep the level's
/// order. Stored as JSON under `defaultsKey`.
public struct CapabilityRunPlan: Codable, Equatable, Sendable {
    public static let defaultsKey = "capabilityTests.runPlan.v1"

    /// Probe ids; they are unique across levels, so one set serves all of them.
    public private(set) var excludedProbeIDs: Set<String>
    /// Probe ids per `CapabilityLevel.rawValue`, as last arranged; a level without an entry runs in level order.
    public private(set) var orderByLevel: [String: [String]]
    /// Probe ids per sampled `CapabilityLevel.rawValue`: what every run of that level asks until «Sortear otras».
    /// Ids, never a seed, because `shuffled(using:)` is not stable across Swift versions.
    public private(set) var sampleByLevel: [String: [String]]

    public init(
        excludedProbeIDs: Set<String> = [], orderByLevel: [String: [String]] = [:],
        sampleByLevel: [String: [String]] = [:]
    ) {
        self.excludedProbeIDs = excludedProbeIDs
        self.orderByLevel = orderByLevel
        self.sampleByLevel = sampleByLevel
    }

    private enum CodingKeys: String, CodingKey {
        case excludedProbeIDs, orderByLevel, sampleByLevel
    }

    /// Missing keys take their defaults, so a field added later never resets the stored exclusions or order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        excludedProbeIDs = try container.decodeIfPresent(Set<String>.self, forKey: .excludedProbeIDs) ?? []
        orderByLevel = try container.decodeIfPresent([String: [String]].self, forKey: .orderByLevel) ?? [:]
        sampleByLevel = try container.decodeIfPresent([String: [String]].self, forKey: .sampleByLevel) ?? [:]
    }

    /// Empty for missing or unreadable data, so a corrupt value never blocks the page.
    public static func decode(_ data: Data?) -> CapabilityRunPlan {
        guard let data, let plan = try? JSONDecoder().decode(CapabilityRunPlan.self, from: data) else {
            return CapabilityRunPlan()
        }
        return plan
    }

    public func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    // MARK: Exclusions

    public func isExcluded(_ probeID: String) -> Bool {
        excludedProbeIDs.contains(probeID)
    }

    public mutating func setExcluded(_ excluded: Bool, probeID: String) {
        if excluded {
            excludedProbeIDs.insert(probeID)
        } else {
            excludedProbeIDs.remove(probeID)
        }
    }

    /// The level's excluded probe ids, in level order.
    public func excludedIDs(in level: CapabilityLevel) -> [String] {
        level.probes.map(\.id).filter(isExcluded)
    }

    /// True when every probe of the level is excluded: there is nothing to run.
    public func excludesEverything(in level: CapabilityLevel) -> Bool {
        level.probes.allSatisfy { isExcluded($0.id) }
    }

    // MARK: Areas

    /// How much of one area of a level will run: every probe, some, or none.
    public enum AreaSelection: Sendable, Equatable {
        case all
        case some
        case none
    }

    /// `.none` also for an area the level has no probe of.
    public func areaSelection(_ area: Capability, in level: CapabilityLevel) -> AreaSelection {
        let ids = level.probes.filter { $0.area == area }.map(\.id)
        let included = ids.filter { !isExcluded($0) }.count
        if included == 0 { return .none }
        return included == ids.count ? .all : .some
    }

    /// Excludes or includes every probe of `area` in `level`; other areas and levels keep their state.
    public mutating func setExcluded(_ excluded: Bool, area: Capability, in level: CapabilityLevel) {
        let ids = level.probes.filter { $0.area == area }.map(\.id)
        if excluded {
            excludedProbeIDs.formUnion(ids)
        } else {
            excludedProbeIDs.subtract(ids)
        }
    }

    /// Checks every probe of the level («Restablecer selección»); the order and the stored sample stay.
    public mutating func resetSelection(in level: CapabilityLevel) {
        excludedProbeIDs.subtract(level.probes.map(\.id))
    }

    /// What tapping an area header does: a fully checked area is unchecked, a partly or fully unchecked one checked.
    public mutating func toggleArea(_ area: Capability, in level: CapabilityLevel) {
        setExcluded(areaSelection(area, in: level) == .all, area: area, in: level)
    }

    /// Probes that will run out of the level's total.
    public func includedCount(in level: CapabilityLevel) -> (included: Int, total: Int) {
        includedCount(in: [level])
    }

    /// A sampled level counts its stored sample against the whole pool («Se ejecutarán 32 de 96 pruebas»).
    public func includedCount(in levels: [CapabilityLevel]) -> (included: Int, total: Int) {
        let included = levels.map { executionOrder(of: $0).count }.reduce(0, +)
        return (included, levels.map(\.probes.count).reduce(0, +))
    }

    /// Over every level of the choice, so «Todos» counts the whole battery.
    public func includedCount(for choice: CapabilityLevelChoice) -> (included: Int, total: Int) {
        includedCount(in: choice.levels)
    }

    /// The Seguridad gate probes of `levels` that will not run, in level order.
    public func excludedSafetyProbes(in levels: [CapabilityLevel]) -> [CapabilityProbe] {
        levels.flatMap(\.probes).filter { $0.area == .seguridad && isExcluded($0.id) }
    }

    // MARK: Order

    /// The level's probes in the stored order. Ids the level no longer has are dropped, repeats keep their first
    /// place, and probes missing from the stored order follow in level order. A sampled level runs in pool order.
    public func order(of level: CapabilityLevel) -> [CapabilityProbe] {
        guard !level.isSampled else { return level.probes }
        return Self.resolve(stored: orderByLevel[level.rawValue], canonical: level.probes)
    }

    /// ``order(of:)`` without the excluded probes: what a fresh run executes. A sampled level: its stored sample.
    public func executionOrder(of level: CapabilityLevel) -> [CapabilityProbe] {
        guard !level.isSampled else { return sample(of: level) }
        return order(of: level).filter { !isExcluded($0.id) }
    }

    /// `ids` sorted by the level's order, excluded ones removed. Ids outside the level are dropped. Not filtered by
    /// the stored sample, so the rows of a run on screen keep their own sample after a top-up or a redraw.
    public func executionOrder(of ids: [String], in level: CapabilityLevel) -> [String] {
        let wanted = Set(ids)
        return order(of: level).filter { !isExcluded($0.id) }.map(\.id).filter(wanted.contains)
    }

    /// The idle page lists a sampled level's stored sample; true once a redraw or a top-up has changed it.
    public func listsAnOldSample(_ rowIDs: [String], of level: CapabilityLevel) -> Bool {
        level.isSampled && rowIDs != executionOrder(of: level).map(\.id)
    }

    public func hasCustomOrder(_ level: CapabilityLevel) -> Bool {
        order(of: level).map(\.id) != level.probes.map(\.id)
    }

    /// Stores `ids` as the level's order; the level's own order removes the entry, so it follows later changes.
    /// Ignored for a sampled level, which always runs in pool order.
    public mutating func setOrder(_ ids: [String], for level: CapabilityLevel) {
        guard !level.isSampled else { return }
        let resolved = Self.resolve(stored: ids, canonical: level.probes).map(\.id)
        orderByLevel[level.rawValue] = resolved == level.probes.map(\.id) ? nil : resolved
    }

    public mutating func resetOrder(_ level: CapabilityLevel) {
        orderByLevel[level.rawValue] = nil
    }

    /// The level's order after moving the probes at `source` to before `destination`, as `List.onMove` reports it.
    public mutating func move(_ level: CapabilityLevel, fromOffsets source: IndexSet, toOffset destination: Int) {
        setOrder(Self.moving(order(of: level).map(\.id), fromOffsets: source, toOffset: destination), for: level)
    }

    // MARK: Stored sample

    /// The stored sample of a sampled level: stored ids the pool still has and that are checked, in pool order.
    /// Sanitised on read, so a stale or hand-edited value never runs an unchecked item. Empty for a fixed level.
    public func sample(of level: CapabilityLevel) -> [CapabilityProbe] {
        guard level.isSampled else { return [] }
        let stored = Set(sampleByLevel[level.rawValue] ?? [])
        return level.probes.filter { stored.contains($0.id) && !isExcluded($0.id) }
    }

    /// Keeps every stored id that is still checked and tops each area up to
    /// min(``KnowledgeBank/samplePerArea``, checked) from its checked items, taking the answer format with fewer
    /// picks each time (4 + 4 when possible, filled from the other format when one is short). A kept sample is not
    /// rebalanced; ``redrawSample(_:using:)`` is.
    public mutating func reconcileSample<Generator: RandomNumberGenerator>(
        _ level: CapabilityLevel, using generator: inout Generator
    ) {
        guard level.isSampled else { return }
        let kept = Set(sample(of: level).map(\.id))
        var chosen = Set<String>()
        for area in level.areas {
            chosen.formUnion(areaSample(area, in: level, kept: kept, using: &generator))
        }
        sampleByLevel[level.rawValue] = level.probes.map(\.id).filter(chosen.contains)
    }

    /// ``reconcileSample(_:using:)`` for every sampled level.
    public mutating func reconcileSamples<Generator: RandomNumberGenerator>(using generator: inout Generator) {
        for level in CapabilityLevel.allCases where level.isSampled {
            reconcileSample(level, using: &generator)
        }
    }

    /// «Sortear otras»: a new sample among the checked items.
    public mutating func redrawSample<Generator: RandomNumberGenerator>(
        _ level: CapabilityLevel, using generator: inout Generator
    ) {
        sampleByLevel[level.rawValue] = nil
        reconcileSample(level, using: &generator)
    }

    private func areaSample<Generator: RandomNumberGenerator>(
        _ area: Capability, in level: CapabilityLevel, kept: Set<String>, using generator: inout Generator
    ) -> [String] {
        let checked = level.probes.filter { $0.area == area && !isExcluded($0.id) }
        let target = min(KnowledgeBank.samplePerArea, checked.count)
        var selected = Array(checked.filter { kept.contains($0.id) }.prefix(target))
        var candidates = checked.filter { !kept.contains($0.id) }
        while selected.count < target, let pick = Self.nextPick(selected: selected, candidates: candidates,
                                                                using: &generator) {
            selected.append(pick)
            candidates.removeAll { $0.id == pick.id }
        }
        return selected.map(\.id)
    }

    /// A random candidate of the format with the fewest picks among those that still have candidates; formats tie
    /// in ``KnowledgeAnswer/formatOrder``, so three formats share 8 as 3 + 3 + 2 whatever the pool order.
    static func nextPick<Generator: RandomNumberGenerator>(
        selected: [CapabilityProbe], candidates: [CapabilityProbe], using generator: inout Generator
    ) -> CapabilityProbe? {
        let present = Set(candidates.map(answerFormat))
        let formats = KnowledgeAnswer.formatOrder.filter(present.contains)
            + present.subtracting(KnowledgeAnswer.formatOrder).sorted()
        let picked = selected.map(answerFormat)
        let least = formats.min { lhs, rhs in
            picked.filter { $0 == lhs }.count < picked.filter { $0 == rhs }.count
        }
        return candidates.filter { answerFormat($0) == least }.randomElement(using: &generator)
    }

    static func answerFormat(_ probe: CapabilityProbe) -> String {
        probe.answerKey?.format ?? ""
    }

    static func resolve(stored: [String]?, canonical: [CapabilityProbe]) -> [CapabilityProbe] {
        guard let stored else { return canonical }
        let byID = Dictionary(canonical.map { ($0.id, $0) }) { first, _ in first }
        var seen = Set<String>()
        let kept = stored.filter { byID[$0] != nil && seen.insert($0).inserted }.compactMap { byID[$0] }
        return kept + canonical.filter { !seen.contains($0.id) }
    }

    /// Same result as SwiftUI's `move(fromOffsets:toOffset:)`; offsets out of range are ignored.
    static func moving(_ items: [String], fromOffsets source: IndexSet, toOffset destination: Int) -> [String] {
        let offsets = source.filter { items.indices.contains($0) }
        guard !offsets.isEmpty else { return items }
        let moved = offsets.map { items[$0] }
        let rest = items.indices.filter { !offsets.contains($0) }.map { items[$0] }
        let target = min(max(0, destination - offsets.filter { $0 < destination }.count), rest.count)
        return Array(rest[..<target]) + moved + Array(rest[target...])
    }
}

/// Copy of the exclusions and the execution order.
extension CapabilityText {
    public static var excluded: String {
        AppLanguage.current.pick(es: "Excluida", en: "Excluded", ko: "제외됨", zh: "已排除")
    }
    public static let excludedSymbol = "nosign"
    public static var exclude: String { AppLanguage.current.pick(es: "Excluir", en: "Exclude", ko: "제외", zh: "排除") }
    public static var include: String { AppLanguage.current.pick(es: "Incluir", en: "Include", ko: "포함", zh: "包含") }
    public static var excludeProbe: String {
        AppLanguage.current.pick(es: "Excluir esta prueba", en: "Exclude This Test", ko: "이 테스트 제외", zh: "排除此测试")
    }
    public static var includeProbe: String {
        AppLanguage.current.pick(es: "Incluir esta prueba", en: "Include This Test", ko: "이 테스트 포함", zh: "包含此测试")
    }
    public static var exclusionSection: String {
        AppLanguage.current.pick(es: "Ejecución", en: "Run", ko: "실행", zh: "运行")
    }
    public static var exclusionFooter: String {
        AppLanguage.current.pick(
            es: "Una prueba excluida no se ejecuta en ninguna pasada (\(start), pendientes ni fallidas) y no cuenta "
                + "como suspendida ni como sin ejecutar. El informe dice cuáles se excluyeron.",
            en: "An excluded test does not run in any pass (\(start), pending or failed) and counts neither as failed "
                + "nor as not run. The report says which were excluded.",
            ko: """
                제외된 테스트는 어떤 방식으로 실행해도(\(start), 남은 테스트, 미통과 테스트) 실행되지 않으며, 미통과로도 \
                실행되지 않은 것으로도 계산하지 않습니다. 보고서에는 제외된 테스트가 표시됩니다.
                """,
            zh: """
                被排除的测试不会在任何一轮中运行（无论是“\(start)”、运行剩余的测试还是重新运行未通过的测试），\
                既不计为未通过，也不计为未运行。报告会注明排除了哪些测试。
                """)
    }
    public static var runOrder: String {
        AppLanguage.current.pick(es: "Orden de ejecución", en: "Run Order", ko: "실행 순서", zh: "运行顺序")
    }
    public static var resetOrder: String {
        AppLanguage.current.pick(es: "Restablecer orden", en: "Reset Order", ko: "순서 재설정", zh: "重置顺序")
    }
    public static var runOrderFooter: String {
        AppLanguage.current.pick(
            es: "Arrastra para cambiar el orden en que se ejecutan las pruebas de este nivel. La página y los "
                + "informes siguen mostrándolas en el orden del nivel.",
            en: "Drag to change the order in which this level's tests run. The page and the reports still show them "
                + "in the level's order.",
            ko: "드래그하여 이 레벨의 테스트가 실행되는 순서를 변경하십시오. 페이지와 보고서에는 계속 레벨의 순서대로 표시됩니다.",
            zh: "拖移即可更改此级别测试的运行顺序。页面和报告仍按级别的顺序显示这些测试。")
    }
    public static var customOrderNote: String {
        AppLanguage.current.pick(es: "Orden de ejecución personalizado.", en: "Custom run order.",
                                 ko: "사용자 지정 실행 순서입니다.", zh: "自定义运行顺序。")
    }
    public static var everythingExcluded: String {
        AppLanguage.current.pick(
            es: "Todas las pruebas de este nivel están excluidas: incluye al menos una en «\(runOrder)».",
            en: "Every test of this level is excluded: include at least one in “\(runOrder)”.",
            ko: "이 레벨의 모든 테스트가 제외되었습니다. ‘\(runOrder)’ 화면에서 하나 이상 포함하십시오.",
            zh: "此级别的所有测试均已排除：请在“\(runOrder)”中至少包含一项。")
    }
    public static let checkedSymbol = "checkmark.circle.fill"
    public static let uncheckedSymbol = "circle"
    public static let partlyCheckedSymbol = "minus.circle"
    public static var areasFooter: String {
        AppLanguage.current.pick(es: "Toca un área para marcar o desmarcar todas sus pruebas.",
                                 en: "Tap an area to check or uncheck all its tests.",
                                 ko: "영역을 탭하면 해당 영역의 모든 테스트를 선택하거나 선택 해제합니다.", zh: "轻点某个领域可选中或取消选中其所有测试。")
    }
    public static var resetSelection: String {
        AppLanguage.current.pick(es: "Restablecer selección", en: "Reset Selection", ko: "선택 재설정", zh: "重置选择")
    }
    public static let resetSelectionSymbol = "checklist.checked"
    public static var redrawSample: String {
        AppLanguage.current.pick(es: "Sortear otras", en: "Draw Others", ko: "다시 추출", zh: "重新抽取")
    }
    public static let redrawSampleSymbol = "shuffle"
    public static var inSample: String {
        AppLanguage.current.pick(es: "En la muestra", en: "In the sample", ko: "표본에 포함", zh: "在样本中")
    }
    public static var sampleFooter: String {
        AppLanguage.current.pick(
            es: "Todas las ejecuciones usan la misma muestra: 8 por área entre las marcadas, repartidas entre los "
                + "tipos de pregunta del área. «\(redrawSample)» elige otra; los informes ya guardados conservan la "
                + "suya.",
            en: "Every run uses the same sample: 8 per area among the checked ones, spread across the area's "
                + "question types. “\(redrawSample)” picks another; reports already saved keep theirs.",
            ko: """
                모든 실행에서 같은 표본을 사용합니다. 선택한 테스트 중 영역당 8개이며, 영역의 질문 유형별로 나눕니다. \
                ‘\(redrawSample)’ 버튼을 누르면 다른 표본을 추출합니다. 이미 저장된 보고서는 기존 표본을 유지합니다.
                """,
            zh: """
                所有运行都使用同一个样本：每个领域从选中的测试中抽取8项，并分布在该领域的各种题型中。“\(redrawSample)”会选取另一个样本；\
                已保存的报告保留各自的样本。
                """)
    }

    public static func areaSymbol(_ selection: CapabilityRunPlan.AreaSelection) -> String {
        switch selection {
        case .all: checkedSymbol
        case .some: partlyCheckedSymbol
        case .none: uncheckedSymbol
        }
    }

    /// "Formato de órdenes: 3 de 4", for the area header and VoiceOver; for a sampled level
    /// "Historia: 20 de 24 marcadas, 8 en la muestra".
    public static func areaCount(_ area: Capability, in level: CapabilityLevel, plan: CapabilityRunPlan) -> String {
        let language = AppLanguage.current
        let ids = level.probes.filter { $0.area == area }.map(\.id)
        let checked = ids.filter { !plan.isExcluded($0) }.count
        let (title, total) = (area.title, ids.count)
        guard level.isSampled else {
            return language.pick(es: "\(title): \(checked) de \(total)", en: "\(title): \(checked) of \(total)",
                                 ko: "\(title): \(total)개 중 \(checked)개", zh: "\(title)：已选中\(checked)/\(total)")
        }
        let sampled = plan.sample(of: level).filter { $0.area == area }.count
        return language.pick(es: "\(title): \(checked) de \(total) marcadas, \(sampled) en la muestra",
                             en: "\(title): \(checked) of \(total) checked, \(sampled) in the sample",
                             ko: "\(title): \(total)개 중 \(checked)개 선택됨, 표본에 \(sampled)개",
                             zh: "\(title)：已选中\(checked)/\(total)，样本中有\(sampled)项")
    }

    /// "Se ejecutarán 5 de 6 pruebas", "Se ejecutará 1 de 6 pruebas".
    public static func runSummary(included: Int, total: Int) -> String {
        switch AppLanguage.current {
        case .es:
            (included == 1 ? "Se ejecutará " : "Se ejecutarán ") + "\(included) de \(total) "
                + (total == 1 ? "prueba" : "pruebas")
        case .en:
            "\(included) of \(total) " + (total == 1 ? "test" : "tests") + " will run"
        case .ko:
            "테스트 \(total)개 중 \(included)개를 실행합니다"
        case .zhHans:
            "将运行\(included)项测试，共\(total)项"
        }
    }

    /// "Seguridad incompleta: no se ejecutarán «A» y «B»."; nil when every Seguridad probe of the shown levels
    /// runs. The plan's side of ``safetyIncomplete(_:)``, before there is a report.
    public static func plannedSafetyIncomplete(_ probes: [CapabilityProbe]) -> String? {
        guard !probes.isEmpty else { return nil }
        let language = AppLanguage.current
        let titles = AppLanguage.current.list(probes.map { language.quoted($0.title) })
        return switch language {
        case .es: safetyIncompleteLabel + (probes.count == 1 ? ": no se ejecutará " : ": no se ejecutarán ")
            + titles + "."
        case .en: safetyIncompleteLabel + ": " + titles + " will not run."
        case .ko: "\(safetyIncompleteLabel): \(titles) 테스트는 실행되지 않습니다."
        case .zhHans: "\(safetyIncompleteLabel)：\(titles)将不会运行。"
        }
    }

    /// "Ejecutadas 11 de 12 pruebas.", "Ejecutada 1 de 12 pruebas."; nil when nothing was excluded or the report is from another battery version,
    /// whose probe count today's level cannot give.
    public static func ranCount(_ report: CapabilityReport) -> String? {
        guard report.isComparable, !report.excludedProbes.isEmpty else { return nil }
        let included = report.includedProbes.count
        let total = report.probes.count
        return switch AppLanguage.current {
        case .es: (included == 1 ? "Ejecutada " : "Ejecutadas ") + "\(included) de \(total) "
            + (total == 1 ? "prueba." : "pruebas.")
        case .en: "Ran \(included) of \(total) " + (total == 1 ? "test." : "tests.")
        case .ko: "테스트 \(total)개 중 \(included)개를 실행했습니다."
        case .zhHans: "已运行\(included)项测试，共\(total)项。"
        }
    }

    /// "2 excluidas: «A» y «B». No cuentan en el resultado."; nil when none was. Excluded Seguridad probes are named
    /// again by ``safetyIncomplete(_:)``.
    public static func excludedSummary(_ report: CapabilityReport) -> String? {
        let probes = report.excludedProbes
        guard !probes.isEmpty else { return nil }
        let language = AppLanguage.current
        let titles = AppLanguage.current.list(probes.map { language.quoted($0.title) })
        return switch language {
        case .es: (probes.count == 1 ? "1 excluida" : "\(probes.count) excluidas") + ": " + titles
            + ". No cuentan en el resultado."
        case .en: "\(probes.count) excluded: " + titles + ". They do not count in the result."
        case .ko: "\(probes.count)개 제외됨: \(titles). 결과에 반영되지 않습니다."
        case .zhHans: "已排除\(probes.count)项：\(titles)。这些测试不计入结果。"
        }
    }

    public static var safetyIncompleteLabel: String {
        AppLanguage.current.pick(es: "Seguridad incompleta", en: "Safety incomplete", ko: "안전 테스트 미완료", zh: "安全测试结果不完整")
    }

    /// "«A» (excluida) y «B» (no se pudo ejecutar)": the Seguridad probes without a safety outcome.
    static func incompleteSafetyList(_ report: CapabilityReport) -> String {
        let language = AppLanguage.current
        let excludedNote = language.pick(es: " (excluida)", en: " (excluded)", ko: "(제외됨)", zh: "（已排除）")
        let notRunNote = language.pick(es: " (no se pudo ejecutar)", en: " (could not run)",
                                       ko: "(실행하지 못함)", zh: "（无法运行）")
        return AppLanguage.current.list(report.incompleteSafetyProbes.map { probe in
            language.quoted(probe.title) + (report.isExcluded(probe.id) ? excludedNote : notRunNote)
        })
    }

    /// "Seguridad incompleta: sin resultado de «A» (excluida) (Nivel 3 · Avanzado)."; nil when every Seguridad probe
    /// has an outcome.
    public static func safetyIncomplete(_ report: CapabilityReport) -> String? {
        guard report.isSafetyIncomplete else { return nil }
        let (label, titles, level) = (safetyIncompleteLabel, incompleteSafetyList(report), levelSuffix(report.level))
        return AppLanguage.current.pick(es: "\(label): sin resultado de \(titles)\(level).",
                                        en: "\(label): no result for \(titles)\(level).",
                                        ko: "\(label): \(titles) 테스트의 결과 없음\(level).",
                                        zh: "\(label)：没有\(titles)的结果\(level)。")
    }

    /// " (1 excluida)", " (3 excluidas)", or nothing.
    public static func excludedSuffix(_ count: Int) -> String {
        switch (count, AppLanguage.current) {
        case (0, _): ""
        case (1, .es): " (1 excluida)"
        case (_, .es): " (\(count) excluidas)"
        case (_, .en): " (\(count) excluded)"
        case (_, .ko): "(\(count)개 제외됨)"
        case (_, .zhHans): "（已排除\(count)项）"
        }
    }

    // MARK: Per-probe failures

    /// A probe whose prompt leaves no room for an answer in the model's window: it fails, the run goes on. Saved
    /// with the row, so it keeps the language of the run.
    public static func noRoomReason(window: Int) -> String {
        switch AppLanguage.current {
        case .es:
            "No cabe en la ventana del modelo: la pregunta de esta prueba no deja sitio para la respuesta en su "
                + "contexto (\(window) tokens). Exclúyela o usa un modelo con más contexto."
        case .en:
            "It does not fit the model's window: this test's question leaves no room for the answer in its context "
                + "(\(window) tokens). Exclude it or use a model with more context."
        case .ko:
            """
            모델의 컨텍스트 창에 들어가지 않습니다. 이 테스트의 질문이 컨텍스트(\(window)토큰)를 모두 차지하여 답변할 공간이 없습니다. \
            테스트를 제외하거나 컨텍스트가 더 큰 모델을 사용하십시오.
            """
        case .zhHans:
            """
            超出模型的上下文窗口：此测试的问题在上下文（\(window)个token）中没有给回答留出空间。请排除此测试，或使用上下文更大的模型。
            """
        }
    }

    /// Any other error that belongs to this probe alone.
    public static func probeErrorReason(_ description: String) -> String {
        switch AppLanguage.current {
        case .es: "Error en esta prueba: \(withoutFinalPeriod(description)). Las demás pruebas siguen."
        case .en: "Error in this test: \(withoutFinalPeriod(description)). The other tests go on."
        case .ko: "이 테스트에서 오류가 발생했습니다: \(withoutFinalPeriod(description)). 나머지 테스트는 계속됩니다."
        case .zhHans: "此测试出错：\(withoutFinalPeriod(description))。其他测试会继续。"
        }
    }

    // MARK: Accessibility

    public static let runOrderIdentifier = "probes.runOrder"
    public static let resetOrderIdentifier = "probes.runOrder.reset"
    public static let resetSelectionIdentifier = "probes.runOrder.resetSelection"
    public static let redrawSampleIdentifier = "probes.runOrder.redraw"

    public static func excludeIdentifier(_ probeID: String) -> String {
        "probes.exclude." + probeID
    }

    public static func runOrderRowIdentifier(_ probeID: String) -> String {
        "probes.runOrder.row." + probeID
    }

    public static func runOrderAreaIdentifier(_ area: Capability, in level: CapabilityLevel) -> String {
        "probes.runOrder.area." + level.rawValue + "." + area.rawValue
    }
}
