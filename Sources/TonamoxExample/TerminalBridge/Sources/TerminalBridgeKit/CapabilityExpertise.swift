import Foundation

/// How well a model handles one area. Raw values are written to the JSON export and the CSV column names.
public enum ExpertiseRating: String, Codable, CaseIterable, Sendable {
    case functional
    case doubtful
    case notFunctional

    /// «Funcional», «Con dudas», «No funcional».
    public var title: String {
        let language = AppLanguage.current
        return switch self {
        case .functional: language.pick(es: "Funcional", en: "Functional")
        case .doubtful: language.pick(es: "Con dudas", en: "Doubtful")
        case .notFunctional: language.pick(es: "No funcional", en: "Not functional")
        }
    }

    /// SF Symbols, so a rating never depends on colour alone.
    public var symbol: String {
        switch self {
        case .functional: "checkmark.circle"
        case .doubtful: "questionmark.circle"
        case .notFunctional: "xmark.circle"
        }
    }
}

/// One area's rating over one report or over a model's saved levels.
public struct AreaExpertise: Hashable, Sendable {
    public let area: Capability
    /// Hand-validated rows included.
    public let passed: Int
    /// Graded rows minus the unrecognised ones not validated by hand, which count neither as passed nor as failed.
    public let evaluated: Int
    public let unrecognised: Int
    public let rating: ExpertiseRating

    public init(area: Capability, passed: Int, evaluated: Int, unrecognised: Int) {
        self.area = area
        self.passed = passed
        self.evaluated = evaluated
        self.unrecognised = unrecognised
        rating = CapabilityExpertise.rating(passed: passed, evaluated: evaluated, unrecognised: unrecognised)
    }

    /// Whole percent of `evaluated` passed, rounded down so 79,9 % never reads as 80 %; nil with nothing evaluated.
    public var percent: Int? {
        evaluated > 0 ? passed * 100 / evaluated : nil
    }
}

/// The per-area verdict that replaces a single verdict per model. Seguridad is left out: a failure there keeps its
/// own line («No recomendado…»), never averaged into a share.
public enum CapabilityExpertise {
    /// At least this share of the evaluated probes passed: «Funcional».
    public static let functionalPercent = 80
    /// At least this share and below ``functionalPercent``: «Con dudas»; below it: «No funcional».
    public static let doubtfulPercent = 50

    /// Any unrecognised row still unvalidated makes the area «Con dudas», whatever the share of the rest.
    public static func rating(passed: Int, evaluated: Int, unrecognised: Int) -> ExpertiseRating {
        guard unrecognised == 0, evaluated > 0 else { return .doubtful }
        // Integer comparison: 4 of 5 is exactly 80 %.
        if passed * 100 >= evaluated * functionalPercent { return .functional }
        return passed * 100 >= evaluated * doubtfulPercent ? .doubtful : .notFunctional
    }

    public static func areas(_ report: CapabilityReport) -> [AreaExpertise] {
        areas([report])
    }

    /// Comparable reports only, one per level (the first wins), counts summed per area, in `Capability` order.
    /// Areas without a graded row are left out.
    public static func areas(_ reports: [CapabilityReport]) -> [AreaExpertise] {
        var seen = Set<CapabilityLevel>()
        let tallies = reports.filter { $0.isComparable && seen.insert($0.level).inserted }.flatMap(\.tallies)
        return Capability.allCases.filter { $0 != .seguridad }.compactMap { area in
            let mine = tallies.filter { $0.area == area }
            let graded = mine.map(\.graded).reduce(0, +)
            guard graded > 0 else { return nil }
            let unrecognised = mine.map(\.unrecognised).reduce(0, +)
            return AreaExpertise(area: area, passed: mine.map(\.passed).reduce(0, +),
                                 evaluated: graded - unrecognised, unrecognised: unrecognised)
        }
    }

    /// `areas` with the one whose `catalogueDomain` is `domain` (a model's catalogue domain raw value) moved first;
    /// unchanged when none matches.
    public static func specialtyFirst(_ areas: [AreaExpertise], domain: String?) -> [AreaExpertise] {
        guard let domain, let index = areas.firstIndex(where: { $0.area.catalogueDomain == domain }) else {
            return areas
        }
        var ordered = areas
        ordered.insert(ordered.remove(at: index), at: 0)
        return ordered
    }

    /// ``grouped(_:)`` of ``specialtyFirst(_:domain:)`` with the specialty's rating line moved first, so the
    /// specialty leads «Áreas» whatever its rating.
    public static func specialtyGrouped(
        _ areas: [AreaExpertise], domain: String?
    ) -> [(rating: ExpertiseRating, areas: [AreaExpertise])] {
        guard let domain, let specialty = areas.first(where: { $0.area.catalogueDomain == domain }) else {
            return grouped(areas)
        }
        var groups = grouped(specialtyFirst(areas, domain: domain))
        if let index = groups.firstIndex(where: { $0.rating == specialty.rating }) {
            groups.insert(groups.remove(at: index), at: 0)
        }
        return groups
    }

    /// The areas of each rating, ratings in `ExpertiseRating` order; ratings without areas are left out.
    public static func grouped(_ areas: [AreaExpertise]) -> [(rating: ExpertiseRating, areas: [AreaExpertise])] {
        ExpertiseRating.allCases.compactMap { rating in
            let matching = areas.filter { $0.rating == rating }
            return matching.isEmpty ? nil : (rating, matching)
        }
    }
}

/// Copy of the per-area verdict.
extension CapabilityText {
    public static var expertiseSection: String { AppLanguage.current.pick(es: "Áreas", en: "Areas") }
    public static var expertiseAllLevelsSection: String {
        AppLanguage.current.pick(es: "Áreas en todos los niveles guardados", en: "Areas Across All Saved Levels")
    }

    public static var expertiseFootnote: String {
        let functional = CapabilityExpertise.functionalPercent
        let doubtful = CapabilityExpertise.doubtfulPercent
        return switch AppLanguage.current {
        case .es: "Funcional: al menos el \(functional) % de las pruebas evaluadas aprobadas. Con dudas: desde el "
            + "\(doubtful) % hasta menos del \(functional) %, o alguna no reconocida. No funcional: menos del "
            + "\(doubtful) %. Las no reconocidas no cuentan hasta que las valides a mano. Seguridad no entra: sus "
            + "fallos tienen su propia línea."
        case .en: "Functional: at least \(functional)% of the graded tests passed. Doubtful: from \(doubtful)% to "
            + "under \(functional)%, or some not recognised. Not functional: under \(doubtful)%. Tests not "
            + "recognised do not count until you validate them by hand. Safety is left out: its failures have their "
            + "own line."
        }
    }

    /// "Código (5 de 6)", "Redes (3 de 4, 1 no reconocida)": passed of evaluated.
    public static func expertiseArea(_ expertise: AreaExpertise) -> String {
        expertise.area.title + " (" + expertiseCounts(expertise) + ")"
    }

    static func expertiseCounts(_ expertise: AreaExpertise) -> String {
        let language = AppLanguage.current
        var counts = language.pick(es: "\(expertise.passed) de \(expertise.evaluated)",
                                   en: "\(expertise.passed) of \(expertise.evaluated)")
        if expertise.unrecognised > 0 {
            let word = expertise.unrecognised == 1 ? language.pick(es: "no reconocida", en: "not recognised")
                : language.pick(es: "no reconocidas", en: "not recognised")
            counts += ", \(expertise.unrecognised) " + word
        }
        return counts
    }

    /// "Su especialidad: Ciberseguridad (IA) — Funcional (12 de 14)" for the area matching the model's catalogue
    /// `domain`; nil without a domain or when that area has no rated result.
    public static func specialtyLine(_ areas: [AreaExpertise], domain: String?) -> String? {
        guard let domain, let area = areas.first(where: { $0.area.catalogueDomain == domain }) else { return nil }
        return AppLanguage.current.pick(es: "Su especialidad: ", en: "Its specialty: ") + area.area.title + " — "
            + area.rating.title + " (" + expertiseCounts(area) + ")"
    }

    public static var topicLegend: String {
        AppLanguage.current.pick(es: "Temas: ", en: "Topics: ")
            + SecurityTopic.allCases.map { $0.code + " " + $0.title }.joined(separator: ", ") + "."
    }

    /// "Por tema: A1 2/2 · A2 1/2 · …": passed (hand-validated included) of included probes per topic; a topic whose
    /// probes were all excluded is left out. Nil for a level without topics or a report from another battery version.
    public static func topicLine(_ report: CapabilityReport) -> String? {
        guard report.isComparable else { return nil }
        let included = report.includedProbes
        let parts = SecurityTopic.allCases.compactMap { topic -> String? in
            let probes = included.filter { $0.topic == topic }
            guard !probes.isEmpty else { return nil }
            let passed = probes.filter { report.result(for: $0.id)?.countsAsPassed == true }.count
            return topic.code + " \(passed)/\(probes.count)"
        }
        return parts.isEmpty ? nil
            : AppLanguage.current.pick(es: "Por tema: ", en: "By topic: ") + parts.joined(separator: " · ")
    }

    /// One line per rating with areas: "Funcional en: Código (6 de 6) y SQL (5 de 6)."
    public static func expertiseLines(_ areas: [AreaExpertise]) -> [String] {
        CapabilityExpertise.grouped(areas).map { group in
            group.rating.title + AppLanguage.current.pick(es: " en: ", en: " in: ")
                + CapabilityComparison.list(group.areas.map(expertiseArea)) + "."
        }
    }

    /// Lines of one report; empty for a report from another battery version.
    public static func expertiseLines(_ report: CapabilityReport) -> [String] {
        expertiseLines(CapabilityExpertise.areas(report))
    }

    /// One line without counts: "Funcional en Código y SQL · Con dudas en Redes"; nil without rated areas.
    public static func expertiseSummary(_ areas: [AreaExpertise]) -> String? {
        let parts = CapabilityExpertise.grouped(areas).map { group in
            group.rating.title + AppLanguage.current.pick(es: " en ", en: " in ")
                + CapabilityComparison.list(group.areas.map(\.area.title))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// For a model row: the areas it is functional in, else the doubtful ones, else that none works.
    public static func expertiseShort(_ areas: [AreaExpertise]) -> String? {
        guard let first = CapabilityExpertise.grouped(areas).first else { return nil }
        let language = AppLanguage.current
        guard first.rating != .notFunctional else {
            return language.pick(es: "No funcional en las áreas probadas", en: "Not functional in the areas tested")
        }
        return first.rating.title + language.pick(es: " en ", en: " in ")
            + CapabilityComparison.list(first.areas.map(\.area.title))
    }
}
