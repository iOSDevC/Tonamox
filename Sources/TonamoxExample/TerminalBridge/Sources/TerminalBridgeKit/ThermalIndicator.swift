/// The device's thermal state as the chat toolbar and the battery show it. iOS reports only the four levels of
/// `ProcessInfo.ThermalState`; no public API gives degrees, so nothing here pretends to.
public enum ThermalIndicator {
    public static let toolbarIdentifier = "chat.thermalState"
    public static let batteryIdentifier = "probes.thermalState"
    public static var batteryNote: String {
        AppLanguage.current.pick(es: "iOS solo da cuatro niveles, no grados.",
                                 en: "iOS reports only four levels, not degrees.",
                                 ko: "iOS는 온도가 아니라 네 가지 단계만 제공합니다.",
                                 zh: "iOS只提供四个级别，不提供具体温度。")
    }

    /// The colour a view picks: green, yellow or red; grey only for an unknown state. The symbol
    /// still differs per level, so serious and critical are told apart without colour.
    public enum Tint: Sendable, Equatable {
        case unknown, green, yellow, red
    }

    /// Nil is a state this build does not know (`@unknown default`).
    public static func symbol(_ state: ProbeThermalState?) -> String {
        switch state {
        case .nominal: "thermometer.low"
        case .fair: "thermometer.medium"
        case .serious: "thermometer.high"
        case .critical: "thermometer.sun.fill"
        case nil: "thermometer.medium.slash"
        }
    }

    public static func tint(_ state: ProbeThermalState?) -> Tint {
        switch state {
        case nil: .unknown
        case .nominal: .green
        case .fair: .yellow
        case .serious, .critical: .red
        }
    }

    /// Spanish reuses ``ProbePerfText/thermalTitle(_:)``, which report lines share; the others have their own words.
    public static func title(_ state: ProbeThermalState?) -> String {
        switch AppLanguage.current {
        case .es: state.map(ProbePerfText.thermalTitle) ?? "sin datos"
        case .en: state.map(englishTitle) ?? "no data"
        case .ko: state.map(koreanTitle) ?? "데이터 없음"
        case .zhHans: state.map(chineseTitle) ?? "无数据"
        }
    }

    /// «Térmico: serio», the battery row's text.
    public static func line(_ state: ProbeThermalState?) -> String {
        AppLanguage.current.pick(es: "Térmico: ", en: "Thermal: ", ko: "발열: ", zh: "发热：") + title(state)
    }

    /// «Estado térmico: serio» for VoiceOver.
    public static func spokenLabel(_ state: ProbeThermalState?) -> String {
        AppLanguage.current.pick(es: "Estado térmico: ", en: "Thermal state: ",
                                 ko: "발열 상태: ", zh: "发热状态：") + title(state)
    }

    private static func englishTitle(_ state: ProbeThermalState) -> String {
        switch state {
        case .nominal: "normal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        }
    }

    private static func koreanTitle(_ state: ProbeThermalState) -> String {
        switch state {
        case .nominal: "정상"
        case .fair: "약간 높음"
        case .serious: "높음"
        case .critical: "위험"
        }
    }

    private static func chineseTitle(_ state: ProbeThermalState) -> String {
        switch state {
        case .nominal: "正常"
        case .fair: "偏高"
        case .serious: "过高"
        case .critical: "危险"
        }
    }

    /// Declaration order of ``ProbeThermalState`` is severity order; the raw values would sort alphabetically.
    public static func isCooler(_ first: ProbeThermalState, than second: ProbeThermalState) -> Bool {
        let order = ProbeThermalState.allCases
        return (order.firstIndex(of: first) ?? 0) < (order.firstIndex(of: second) ?? 0)
    }
}

/// The worst thermal state recorded over a span, such as one probe attempt.
public struct ThermalPeakTracker: Sendable, Equatable {
    public private(set) var worst: ProbeThermalState?

    public init(_ first: ProbeThermalState? = nil) {
        worst = first
    }

    /// An unknown state (nil) leaves the peak as it was.
    public mutating func record(_ state: ProbeThermalState?) {
        guard let state else { return }
        if let worst, !ThermalIndicator.isCooler(worst, than: state) { return }
        worst = state
    }
}
