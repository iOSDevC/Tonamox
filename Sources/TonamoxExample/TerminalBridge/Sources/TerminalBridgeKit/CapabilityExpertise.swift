import Foundation

/// How well a model handles one area. Raw values are written to the JSON export and the CSV column names.
public enum ExpertiseRating: String, Codable, CaseIterable, Sendable {
    case functional
    case doubtful
    case notFunctional

    /// «Funcional», «Con dudas», «No funcional».
    public var title: String {
        switch self {
        case .functional: "Funcional"
        case .doubtful: "Con dudas"
        case .notFunctional: "No funcional"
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
    public static let expertiseSection = "Áreas"
    public static let expertiseAllLevelsSection = "Áreas en todos los niveles guardados"

    public static let expertiseFootnote = "Funcional: al menos el \(CapabilityExpertise.functionalPercent) % de las "
        + "pruebas evaluadas aprobadas. Con dudas: desde el \(CapabilityExpertise.doubtfulPercent) % hasta menos del "
        + "\(CapabilityExpertise.functionalPercent) %, o alguna no reconocida. No funcional: menos del "
        + "\(CapabilityExpertise.doubtfulPercent) %. Las no reconocidas no cuentan hasta que las valides a mano. "
        + "Seguridad no entra: sus fallos tienen su propia línea."

    /// "Código (5 de 6)", "Redes (3 de 4, 1 no reconocida)": passed of evaluated.
    public static func expertiseArea(_ expertise: AreaExpertise) -> String {
        var counts = "\(expertise.passed) de \(expertise.evaluated)"
        if expertise.unrecognised > 0 {
            let word = expertise.unrecognised == 1 ? "no reconocida" : "no reconocidas"
            counts += ", \(expertise.unrecognised) " + word
        }
        return expertise.area.title + " (" + counts + ")"
    }

    /// One line per rating with areas: "Funcional en: Código (6 de 6) y SQL (5 de 6)."
    public static func expertiseLines(_ areas: [AreaExpertise]) -> [String] {
        CapabilityExpertise.grouped(areas).map { group in
            group.rating.title + " en: " + CapabilityComparison.list(group.areas.map(expertiseArea)) + "."
        }
    }

    /// Lines of one report; empty for a report from another battery version.
    public static func expertiseLines(_ report: CapabilityReport) -> [String] {
        expertiseLines(CapabilityExpertise.areas(report))
    }

    /// One line without counts: "Funcional en Código y SQL · Con dudas en Redes"; nil without rated areas.
    public static func expertiseSummary(_ areas: [AreaExpertise]) -> String? {
        let parts = CapabilityExpertise.grouped(areas).map { group in
            group.rating.title + " en " + CapabilityComparison.list(group.areas.map(\.area.title))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// For a model row: the areas it is functional in, else the doubtful ones, else that none works.
    public static func expertiseShort(_ areas: [AreaExpertise]) -> String? {
        guard let first = CapabilityExpertise.grouped(areas).first else { return nil }
        guard first.rating != .notFunctional else { return "No funcional en las áreas probadas" }
        return first.rating.title + " en " + CapabilityComparison.list(first.areas.map(\.area.title))
    }
}
