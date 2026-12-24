import Foundation

/// The chips above «Recomendados para este iPhone». No «Herramientas» chip: every offered text model runs the tool
/// loop, so it would match them all. «Sistemas» groups the computing domains; the cards keep their own domain tag.
public enum ModelBrowserFilter: String, CaseIterable, Hashable, Sendable {
    case all
    case light
    case agents
    case systems

    /// The domains «Sistemas» keeps.
    public static let systemsDomains: [ModelDomainTag] = [.code, .security, .networking, .sql]

    public var title: String {
        switch self {
        case .all: AppLanguage.current.pick(es: "Todos", en: "All", ko: "전체", zh: "全部")
        case .light: ModelCardTag.light.title
        case .agents: ModelDomainTag.agents.title
        case .systems: AppLanguage.current.pick(es: "Sistemas", en: "Systems", ko: "시스템", zh: "系统")
        }
    }

    /// The single card tag the chip filters by; nil for «Todos» and for «Sistemas», which spans several domains.
    public var tag: ModelCardTag? {
        switch self {
        case .all, .systems: nil
        case .light: .light
        case .agents: .domain(.agents)
        }
    }

    /// SF Symbol for a chip without a single tag; nil when the app uses the tag's own symbol.
    public var symbol: String? {
        switch self {
        case .systems: "cpu"
        case .all, .light, .agents: nil
        }
    }

    public func matches(_ tags: [ModelCardTag]) -> Bool {
        switch self {
        case .all: true
        case .light: tags.contains(.light)
        case .agents: tags.contains(.domain(.agents))
        case .systems: Self.systemsDomains.contains { tags.contains(.domain($0)) }
        }
    }

    /// Shown in place of the cards when the chip leaves none.
    public var emptyText: String {
        AppLanguage.current.pick(es: "Ningún modelo recomendado coincide con «\(title)».",
                                 en: "No recommended model matches “\(title)”.",
                                 ko: "‘\(title)’ 필터와 일치하는 추천 모델이 없습니다.", zh: "没有与“\(title)”匹配的推荐模型。")
    }
}
