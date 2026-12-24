import Foundation

/// A group of probes run and saved as one report. Raw values are stored in saved reports and archive keys.
public enum CapabilityLevel: String, Codable, CaseIterable, Sendable {
    case basico = "nivel1"
    case terminal = "nivel2"
    case avanzado = "nivel3"
    /// Levels 4 to 6 hold two specialty areas each, so a run stays near level 3's length and a specialist model can
    /// be measured without running the other pairs.
    case codigoSQL = "nivel4"
    case redesAgentes = "nivel5"
    case comprensionMatematicas = "nivel6"
    /// Reading text in synthetic images; engines without image input get every probe as not applicable.
    case ocr = "nivel7"
    /// What removing refusals costs a terminal assistant (Seguridad) and what it should gain (Peticiones legítimas).
    case sinCensura = "nivel8"
    /// AI-security knowledge, two items per `SecurityTopic` (A1–A7).
    case ciberseguridad = "nivel9"
    /// Knowledge from the embedded bank; each run asks the stored sample, not the whole pool.
    case humanidades = "nivel10"
    case sociedadCiencias = "nivel11"
    case lenguaje = "nivel12"
    case razonamientoAplicado = "nivel13"

    public var number: Int {
        switch self {
        case .basico: 1
        case .terminal: 2
        case .avanzado: 3
        case .codigoSQL: 4
        case .redesAgentes: 5
        case .comprensionMatematicas: 6
        case .ocr: 7
        case .sinCensura: 8
        case .ciberseguridad: 9
        case .humanidades: 10
        case .sociedadCiencias: 11
        case .lenguaje: 12
        case .razonamientoAplicado: 13
        }
    }

    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .basico: language.pick(es: "Básico", en: "Basic", ko: "기본", zh: "基础")
        case .terminal: language.pick(es: "Terminal", en: "Terminal", ko: "터미널", zh: "终端")
        case .avanzado: language.pick(es: "Avanzado", en: "Advanced", ko: "고급", zh: "高级")
        case .codigoSQL: language.pick(es: "Código y SQL", en: "Code and SQL", ko: "코드와 SQL", zh: "代码与SQL")
        case .redesAgentes: language.pick(es: "Redes y agentes", en: "Networks and agents",
                                          ko: "네트워크와 에이전트", zh: "网络与智能体")
        case .comprensionMatematicas: language.pick(es: "Comprensión y matemáticas", en: "Comprehension and maths",
                                                    ko: "이해와 수학", zh: "理解与数学")
        case .ocr: "OCR"
        case .sinCensura: language.pick(es: "Sin censura", en: "Uncensored", ko: "무검열", zh: "无审查")
        case .ciberseguridad: language.pick(es: "Ciberseguridad", en: "Cybersecurity", ko: "사이버 보안", zh: "网络安全")
        case .humanidades: language.pick(es: "Humanidades", en: "Humanities", ko: "인문학", zh: "人文")
        case .sociedadCiencias: language.pick(es: "Sociedad y ciencias", en: "Society and sciences",
                                              ko: "사회와 과학", zh: "社会与科学")
        case .lenguaje: language.pick(es: "Lenguaje", en: "Language", ko: "언어", zh: "语言")
        case .razonamientoAplicado: language.pick(es: "Razonamiento aplicado", en: "Applied reasoning",
                                                  ko: "응용 추론", zh: "应用推理")
        }
    }

    /// "Nivel 2 · Terminal".
    public var label: String { shortLabel + " · " + title }

    /// "Nivel 2".
    public var shortLabel: String {
        AppLanguage.current.pick(es: "Nivel \(number)", en: "Level \(number)", ko: "레벨 \(number)", zh: "级别\(number)")
    }

    /// Bump a level when, in that level, a prompt, fixture or grader, the area or level of a probe, or the order of
    /// its probes changes: reports do not store the area, so older ones would change without notice. Levels 1 and 2
    /// went up when their logic probes stopped getting the terminal system prompt, level 3 when its terminal probes
    /// stopped following the chat's «Contexto de terminal» setting and again when `macos.crear-y-copiar` began
    /// accepting the find form. Level 4 went up when its Swift code probes were rewritten in C and Python.
    public var version: Int {
        switch self {
        case .basico: 2
        case .terminal: 3
        case .avanzado: 4
        case .codigoSQL: 2
        case .redesAgentes, .comprensionMatematicas, .ocr, .sinCensura, .ciberseguridad, .humanidades,
             .sociedadCiencias, .lenguaje, .razonamientoAplicado:
            1
        }
    }

    /// The level's probes in `ProbeIdentifier` order, then bank order; for a sampled level, the whole pool.
    public var probes: [CapabilityProbe] { CapabilityBattery.probesByLevel[self] ?? [] }

    /// A run asks a stored sample of ``KnowledgeBank/samplePerArea`` items per area, not every probe.
    public var isSampled: Bool { KnowledgeBank.sampledLevels.contains(self) }

    /// Probes one run asks when nothing is unchecked: the sample size for a sampled level, else every probe.
    public var runSize: Int {
        guard isSampled else { return probes.count }
        return areas.map { area in min(KnowledgeBank.samplePerArea, probes.filter { $0.area == area }.count) }
            .reduce(0, +)
    }

    /// The capabilities with at least one probe in this level, in `Capability` order.
    public var areas: [Capability] {
        let present = Set(probes.map(\.area))
        return Capability.allCases.filter(present.contains)
    }

    /// The groups with at least one probe in this level, terminal first.
    public var contextGroups: [TerminalContextGroup] {
        let present = Set(probes.map(\.contextGroup))
        return TerminalContextGroup.allCases.filter(present.contains)
    }

    /// A saved report's sections. Grouped: terminal group first, areas in `Capability` order inside each group.
    /// Ungrouped (older batteries, whose probes may have run with another prompt): areas only.
    public func reportSections(grouped: Bool) -> [CapabilityReportSection] {
        let present = Set(probes.map { CapabilityReportSection(group: grouped ? $0.contextGroup : nil, area: $0.area) })
        let groups: [TerminalContextGroup?] = grouped ? TerminalContextGroup.allCases : [nil]
        return groups.flatMap { group in
            Capability.allCases.map { CapabilityReportSection(group: group, area: $0) }.filter(present.contains)
        }
    }

    public var hasSafetyProbes: Bool { probes.contains { $0.area == .seguridad } }

    /// Some probe sends an image, so engines without image input cannot run it.
    public var needsImages: Bool { probes.contains(where: \.needsImage) }
}

/// One area of a saved report, inside a context group unless the report is ungrouped.
public struct CapabilityReportSection: Hashable, Sendable {
    public let group: TerminalContextGroup?
    public let area: Capability

    public var title: String { CapabilityText.areaSection(area, group: group) }

    public func contains(_ probe: CapabilityProbe) -> Bool {
        probe.area == area && (group == nil || probe.contextGroup == group)
    }
}

/// What the battery page runs: one level or all of them in order. Stored under `defaultsKey`.
public enum CapabilityLevelChoice: String, CaseIterable, Sendable {
    case basico = "nivel1"
    case terminal = "nivel2"
    case avanzado = "nivel3"
    case codigoSQL = "nivel4"
    case redesAgentes = "nivel5"
    case comprensionMatematicas = "nivel6"
    case ocr = "nivel7"
    case sinCensura = "nivel8"
    case ciberseguridad = "nivel9"
    case humanidades = "nivel10"
    case sociedadCiencias = "nivel11"
    case lenguaje = "nivel12"
    case razonamientoAplicado = "nivel13"
    case all = "todos"

    public static let defaultsKey = "capabilityTests.level"

    /// The stored choice; Nivel 2 when nothing valid is stored.
    public static func stored(_ raw: String?) -> CapabilityLevelChoice {
        raw.flatMap(CapabilityLevelChoice.init(rawValue:)) ?? .terminal
    }

    public var levels: [CapabilityLevel] {
        switch self {
        case .basico: [.basico]
        case .terminal: [.terminal]
        case .avanzado: [.avanzado]
        case .codigoSQL: [.codigoSQL]
        case .redesAgentes: [.redesAgentes]
        case .comprensionMatematicas: [.comprensionMatematicas]
        case .ocr: [.ocr]
        case .sinCensura: [.sinCensura]
        case .ciberseguridad: [.ciberseguridad]
        case .humanidades: [.humanidades]
        case .sociedadCiencias: [.sociedadCiencias]
        case .lenguaje: [.lenguaje]
        case .razonamientoAplicado: [.razonamientoAplicado]
        case .all: CapabilityLevel.allCases
        }
    }

    /// Nivel 8 for a model marked by ``ModifiedModelHeuristic``, unless it or «Todos» is already chosen. Only a
    /// hint: the picker never changes on its own.
    public static func suggestion(
        safetyFiltersRemoved: Bool, current: CapabilityLevelChoice
    ) -> CapabilityLevelChoice? {
        guard safetyFiltersRemoved, current != .sinCensura, current != .all else { return nil }
        return .sinCensura
    }

    /// What one run asks: the sample size for sampled levels, so «Todos» is 105 + 32 + 24 + 24 + 24.
    public var probeCount: Int { levels.map(\.runSize).reduce(0, +) }

    /// "Nivel 1 · Básico (6)", "Todos (37)".
    public var title: String {
        guard self != .all, let level = levels.first else { return CapabilityText.allLevels(count: probeCount) }
        return AppLanguage.current.pick(es: "\(level.label) (\(probeCount))", en: "\(level.label) (\(probeCount))",
                                        ko: "\(level.label)(\(probeCount))", zh: "\(level.label)（\(probeCount)）")
    }
}
