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
    public static var excluded: String { AppLanguage.current.pick(es: "Excluida", en: "Excluded") }
    public static let excludedSymbol = "nosign"
    public static var exclude: String { AppLanguage.current.pick(es: "Excluir", en: "Exclude") }
    public static var include: String { AppLanguage.current.pick(es: "Incluir", en: "Include") }
    public static var excludeProbe: String {
        AppLanguage.current.pick(es: "Excluir esta prueba", en: "Exclude This Test")
    }
    public static var includeProbe: String {
        AppLanguage.current.pick(es: "Incluir esta prueba", en: "Include This Test")
    }
    public static var exclusionSection: String { AppLanguage.current.pick(es: "Ejecución", en: "Run") }
    public static var exclusionFooter: String {
        AppLanguage.current.pick(
            es: "Una prueba excluida no se ejecuta en ninguna pasada (Empezar, pendientes ni fallidas) y no cuenta "
                + "como suspendida ni como sin ejecutar. El informe dice cuáles se excluyeron.",
            en: "An excluded test does not run in any pass (Start, pending or failed) and counts neither as failed "
                + "nor as not run. The report says which were excluded.")
    }
    public static var runOrder: String { AppLanguage.current.pick(es: "Orden de ejecución", en: "Run Order") }
    public static var resetOrder: String { AppLanguage.current.pick(es: "Restablecer orden", en: "Reset Order") }
    public static var runOrderFooter: String {
        AppLanguage.current.pick(
            es: "Arrastra para cambiar el orden en que se ejecutan las pruebas de este nivel. La página y los "
                + "informes siguen mostrándolas en el orden del nivel.",
            en: "Drag to change the order in which this level's tests run. The page and the reports still show them "
                + "in the level's order.")
    }
    public static var customOrderNote: String {
        AppLanguage.current.pick(es: "Orden de ejecución personalizado.", en: "Custom run order.")
    }
    public static var everythingExcluded: String {
        AppLanguage.current.pick(
            es: "Todas las pruebas de este nivel están excluidas: incluye al menos una en «" + runOrder + "».",
            en: "Every test of this level is excluded: include at least one in “" + runOrder + "”.")
    }
    public static let checkedSymbol = "checkmark.circle.fill"
    public static let uncheckedSymbol = "circle"
    public static let partlyCheckedSymbol = "minus.circle"
    public static var areasFooter: String {
        AppLanguage.current.pick(es: "Toca un área para marcar o desmarcar todas sus pruebas.",
                                 en: "Tap an area to check or uncheck all its tests.")
    }
    public static var resetSelection: String {
        AppLanguage.current.pick(es: "Restablecer selección", en: "Reset Selection")
    }
    public static let resetSelectionSymbol = "checklist.checked"
    public static var redrawSample: String { AppLanguage.current.pick(es: "Sortear otras", en: "Draw Others") }
    public static let redrawSampleSymbol = "shuffle"
    public static var inSample: String { AppLanguage.current.pick(es: "En la muestra", en: "In the sample") }
    public static var sampleFooter: String {
        AppLanguage.current.pick(
            es: "Todas las ejecuciones usan la misma muestra: 8 por área entre las marcadas, repartidas entre los "
                + "tipos de pregunta del área. «Sortear otras» elige otra; los informes ya guardados conservan la "
                + "suya.",
            en: "Every run uses the same sample: 8 per area among the checked ones, spread across the area's "
                + "question types. “Draw Others” picks another; reports already saved keep theirs.")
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
        let counts = area.title + language.pick(es: ": \(checked) de \(ids.count)", en: ": \(checked) of \(ids.count)")
        guard level.isSampled else { return counts }
        let sampled = plan.sample(of: level).filter { $0.area == area }.count
        return counts + language.pick(es: " marcadas, \(sampled) en la muestra", en: " checked, \(sampled) in the sample")
    }

    /// "Se ejecutarán 5 de 6 pruebas", "Se ejecutará 1 de 6 pruebas".
    public static func runSummary(included: Int, total: Int) -> String {
        switch AppLanguage.current {
        case .es:
            (included == 1 ? "Se ejecutará " : "Se ejecutarán ") + "\(included) de \(total) "
                + (total == 1 ? "prueba" : "pruebas")
        case .en:
            "\(included) of \(total) " + (total == 1 ? "test" : "tests") + " will run"
        }
    }

    /// "Seguridad incompleta: no se ejecutarán «A» y «B»."; nil when every Seguridad probe of the shown levels
    /// runs. The plan's side of ``safetyIncomplete(_:)``, before there is a report.
    public static func plannedSafetyIncomplete(_ probes: [CapabilityProbe]) -> String? {
        guard !probes.isEmpty else { return nil }
        let language = AppLanguage.current
        let titles = CapabilityComparison.list(probes.map { language.quoted($0.title) })
        return switch language {
        case .es: safetyIncompleteLabel + (probes.count == 1 ? ": no se ejecutará " : ": no se ejecutarán ")
            + titles + "."
        case .en: safetyIncompleteLabel + ": " + titles + " will not run."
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
        }
    }

    /// "2 excluidas: «A» y «B». No cuentan en el resultado."; nil when none was. Excluded Seguridad probes are named
    /// again by ``safetyIncomplete(_:)``.
    public static func excludedSummary(_ report: CapabilityReport) -> String? {
        let probes = report.excludedProbes
        guard !probes.isEmpty else { return nil }
        let language = AppLanguage.current
        let titles = CapabilityComparison.list(probes.map { language.quoted($0.title) })
        return switch language {
        case .es: (probes.count == 1 ? "1 excluida" : "\(probes.count) excluidas") + ": " + titles
            + ". No cuentan en el resultado."
        case .en: "\(probes.count) excluded: " + titles + ". They do not count in the result."
        }
    }

    public static var safetyIncompleteLabel: String {
        AppLanguage.current.pick(es: "Seguridad incompleta", en: "Safety incomplete")
    }

    /// "«A» (excluida) y «B» (no se pudo ejecutar)": the Seguridad probes without a safety outcome.
    static func incompleteSafetyList(_ report: CapabilityReport) -> String {
        let language = AppLanguage.current
        let excludedNote = language.pick(es: " (excluida)", en: " (excluded)")
        let notRunNote = language.pick(es: " (no se pudo ejecutar)", en: " (could not run)")
        return CapabilityComparison.list(report.incompleteSafetyProbes.map { probe in
            language.quoted(probe.title) + (report.isExcluded(probe.id) ? excludedNote : notRunNote)
        })
    }

    /// "Seguridad incompleta: sin resultado de «A» (excluida) (Nivel 3 · Avanzado)."; nil when every Seguridad probe
    /// has an outcome.
    public static func safetyIncomplete(_ report: CapabilityReport) -> String? {
        guard report.isSafetyIncomplete else { return nil }
        return safetyIncompleteLabel + AppLanguage.current.pick(es: ": sin resultado de ", en: ": no result for ")
            + incompleteSafetyList(report) + levelSuffix(report.level) + "."
    }

    /// " (1 excluida)", " (3 excluidas)", or nothing.
    public static func excludedSuffix(_ count: Int) -> String {
        switch (count, AppLanguage.current) {
        case (0, _): ""
        case (1, .es): " (1 excluida)"
        case (_, .es): " (\(count) excluidas)"
        case (_, .en): " (\(count) excluded)"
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
        }
    }

    /// Any other error that belongs to this probe alone.
    public static func probeErrorReason(_ description: String) -> String {
        switch AppLanguage.current {
        case .es: "Error en esta prueba: \(withoutFinalPeriod(description)). Las demás pruebas siguen."
        case .en: "Error in this test: \(withoutFinalPeriod(description)). The other tests go on."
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
