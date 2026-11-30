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

    public var number: Int {
        switch self {
        case .basico: 1
        case .terminal: 2
        case .avanzado: 3
        case .codigoSQL: 4
        case .redesAgentes: 5
        case .comprensionMatematicas: 6
        case .ocr: 7
        }
    }

    public var title: String {
        switch self {
        case .basico: "Básico"
        case .terminal: "Terminal"
        case .avanzado: "Avanzado"
        case .codigoSQL: "Código y SQL"
        case .redesAgentes: "Redes y agentes"
        case .comprensionMatematicas: "Comprensión y matemáticas"
        case .ocr: "OCR"
        }
    }

    /// "Nivel 2 · Terminal".
    public var label: String { "Nivel \(number) · \(title)" }

    /// Bump a level when, in that level, a prompt, fixture or grader, the area or level of a probe, or the order of
    /// its probes changes: reports do not store the area, so older ones would change without notice. Levels 1 and 2
    /// went up when their logic probes stopped getting the terminal system prompt, level 3 when its terminal probes
    /// stopped following the chat's «Contexto de terminal» setting.
    public var version: Int {
        switch self {
        case .basico: 2
        case .terminal: 3
        case .avanzado: 3
        case .codigoSQL, .redesAgentes, .comprensionMatematicas, .ocr: 1
        }
    }

    /// The level's probes in `ProbeIdentifier` order.
    public var probes: [CapabilityProbe] { CapabilityBattery.probesByLevel[self] ?? [] }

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
        case .all: CapabilityLevel.allCases
        }
    }

    public var probeCount: Int { levels.map(\.probes.count).reduce(0, +) }

    /// "Nivel 1 · Básico (6)", "Todos (37)".
    public var title: String {
        guard self != .all, let level = levels.first else { return CapabilityText.allLevels(count: probeCount) }
        return "\(level.label) (\(probeCount))"
    }
}
