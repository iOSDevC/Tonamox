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
        case .functional: language.pick(es: "Funcional", en: "Functional", ko: "적합", zh: "胜任")
        case .doubtful: language.pick(es: "Con dudas", en: "Doubtful", ko: "불확실", zh: "存疑")
        case .notFunctional: language.pick(es: "No funcional", en: "Not functional", ko: "부적합", zh: "不胜任")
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
    public static var expertiseSection: String {
        AppLanguage.current.pick(es: "Áreas", en: "Areas", ko: "영역", zh: "领域")
    }
    public static var expertiseAllLevelsSection: String {
        AppLanguage.current.pick(es: "Áreas en todos los niveles guardados", en: "Areas Across All Saved Levels",
                                 ko: "저장된 모든 레벨의 영역", zh: "所有已保存级别的领域")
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
        case .ko: """
            \(ExpertiseRating.functional.title): 채점된 테스트의 \(functional)% 이상을 통과했습니다. \
            \(ExpertiseRating.doubtful.title): \(doubtful)% 이상 \(functional)% 미만을 통과했거나 인식되지 않은 테스트가 있습니다. \
            \(ExpertiseRating.notFunctional.title): \(doubtful)% 미만을 통과했습니다. 인식되지 않은 테스트는 수동으로 검증하기 전까지 \
            계산하지 않습니다. ‘\(Capability.seguridad.title)’ 영역은 제외되며, 이 영역에서 통과하지 못한 테스트는 별도의 줄에 표시됩니다.
            """
        case .zhHans: """
            \(ExpertiseRating.functional.title)：已评分的测试至少有\(functional)%通过。\
            \(ExpertiseRating.doubtful.title)：通过率达到\(doubtful)%但不足\(functional)%，或者有未识别的测试。\
            \(ExpertiseRating.notFunctional.title)：通过率不足\(doubtful)%。未识别的测试在你手动验证之前不计入。\
            “\(Capability.seguridad.title)”领域不包括在内：其中未通过的测试会单独列出一行。
            """
        }
    }

    /// "Código (5 de 6)", "Redes (3 de 4, 1 no reconocida)": passed of evaluated.
    public static func expertiseArea(_ expertise: AreaExpertise) -> String {
        let (area, counts) = (expertise.area.title, expertiseCounts(expertise))
        return AppLanguage.current.pick(es: "\(area) (\(counts))", en: "\(area) (\(counts))",
                                        ko: "\(area)(\(counts))", zh: "\(area)（\(counts)）")
    }

    static func expertiseCounts(_ expertise: AreaExpertise) -> String {
        let language = AppLanguage.current
        let (passed, evaluated) = (expertise.passed, expertise.evaluated)
        let counts = language.pick(es: "\(passed) de \(evaluated)", en: "\(passed) of \(evaluated)",
                                   ko: "\(evaluated)개 중 \(passed)개", zh: "通过\(passed)/\(evaluated)")
        guard expertise.unrecognised > 0 else { return counts }
        return counts + language.clauseComma + unrecognisedCount(expertise.unrecognised)
    }

    /// "1 no reconocida", "2 no reconocidas".
    private static func unrecognisedCount(_ count: Int) -> String {
        switch (AppLanguage.current, count == 1) {
        case (.es, true): "1 no reconocida"
        case (.es, false): "\(count) no reconocidas"
        case (.en, _): "\(count) not recognised"
        case (.ko, _): "인식되지 않음 \(count)개"
        case (.zhHans, _): "\(count)项未识别"
        }
    }

    /// "Su especialidad: Ciberseguridad (IA) — Funcional (12 de 14)" for the area matching the model's catalogue
    /// `domain`; nil without a domain or when that area has no rated result.
    public static func specialtyLine(_ areas: [AreaExpertise], domain: String?) -> String? {
        guard let domain, let area = areas.first(where: { $0.area.catalogueDomain == domain }) else { return nil }
        let (title, rating, counts) = (area.area.title, area.rating.title, expertiseCounts(area))
        return AppLanguage.current.pick(es: "Su especialidad: \(title) — \(rating) (\(counts))",
                                        en: "Its specialty: \(title) — \(rating) (\(counts))",
                                        ko: "모델의 전문 영역: \(title) — \(rating)(\(counts))",
                                        zh: "模型的专长领域：\(title) — \(rating)（\(counts)）")
    }

    public static var topicLegend: String {
        let language = AppLanguage.current
        // «A1» next to Han reads as one word without a mark between them.
        let afterCode = language.pick(es: " ", en: " ", ko: " ", zh: "：")
        let separator = language.pick(es: ", ", en: ", ", ko: ", ", zh: "；")
        let listed = SecurityTopic.allCases.map { $0.code + afterCode + $0.title }.joined(separator: separator)
        return language.pick(es: "Temas: \(listed).", en: "Topics: \(listed).",
                             ko: "주제: \(listed).", zh: "主题 — \(listed)。")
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
        guard !parts.isEmpty else { return nil }
        return AppLanguage.current.pick(es: "Por tema: ", en: "By topic: ", ko: "주제별: ", zh: "按主题：")
            + parts.joined(separator: " · ")
    }

    /// One line per rating with areas: "Funcional en: Código (6 de 6) y SQL (5 de 6)."
    public static func expertiseLines(_ areas: [AreaExpertise]) -> [String] {
        let language = AppLanguage.current
        return CapabilityExpertise.grouped(areas).map { group in
            let (rating, listed) = (group.rating.title, language.list(group.areas.map(expertiseArea)))
            return language.pick(es: "\(rating) en: \(listed).", en: "\(rating) in: \(listed).",
                                 ko: "\(rating) 영역: \(listed).", zh: "\(rating)领域：\(listed)。")
        }
    }

    /// Lines of one report; empty for a report from another battery version.
    public static func expertiseLines(_ report: CapabilityReport) -> [String] {
        expertiseLines(CapabilityExpertise.areas(report))
    }

    /// One line without counts: "Funcional en Código y SQL · Con dudas en Redes"; nil without rated areas.
    public static func expertiseSummary(_ areas: [AreaExpertise]) -> String? {
        let parts = CapabilityExpertise.grouped(areas).map { ratedAreas($0.rating, $0.areas) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Funcional en Código y SQL".
    private static func ratedAreas(_ rating: ExpertiseRating, _ areas: [AreaExpertise]) -> String {
        let language = AppLanguage.current
        let (title, listed) = (rating.title, language.list(areas.map(\.area.title)))
        return language.pick(es: "\(title) en \(listed)", en: "\(title) in \(listed)",
                             ko: "\(title) 영역: \(listed)", zh: "\(title)领域：\(listed)")
    }

    /// For a model row: the areas it is functional in, else the doubtful ones, else that none works.
    public static func expertiseShort(_ areas: [AreaExpertise]) -> String? {
        guard let first = CapabilityExpertise.grouped(areas).first else { return nil }
        guard first.rating != .notFunctional else {
            return AppLanguage.current.pick(es: "No funcional en las áreas probadas",
                                            en: "Not functional in the areas tested",
                                            ko: "테스트한 영역에 부적합", zh: "在测试过的领域中不胜任")
        }
        return ratedAreas(first.rating, first.areas)
    }
}
