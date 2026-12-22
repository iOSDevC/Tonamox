/// The device's thermal state as the chat toolbar and the battery show it. iOS reports only the four levels of
/// `ProcessInfo.ThermalState`; no public API gives degrees, so nothing here pretends to.
public enum ThermalIndicator {
    public static let toolbarIdentifier = "chat.thermalState"
    public static let batteryIdentifier = "probes.thermalState"
    public static var batteryNote: String {
        AppLanguage.current.pick(es: "iOS solo da cuatro niveles, no grados.",
                                 en: "iOS reports only four levels, not degrees.")
    }

    /// The colour a view picks: green, yellow or red (owner, 2026-12-04); grey only for an unknown state. The symbol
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

    /// Spanish reuses ``ProbePerfText/thermalTitle(_:)``, which report lines share; English has its own words here
    /// until those lines are translated.
    public static func title(_ state: ProbeThermalState?) -> String {
        switch AppLanguage.current {
        case .es: state.map(ProbePerfText.thermalTitle) ?? "sin datos"
        case .en: state.map(englishTitle) ?? "no data"
        }
    }

    /// «Térmico: serio», the battery row's text.
    public static func line(_ state: ProbeThermalState?) -> String {
        AppLanguage.current.pick(es: "Térmico: ", en: "Thermal: ") + title(state)
    }

    /// «Estado térmico: serio» for VoiceOver.
    public static func spokenLabel(_ state: ProbeThermalState?) -> String {
        AppLanguage.current.pick(es: "Estado térmico: ", en: "Thermal state: ") + title(state)
    }

    private static func englishTitle(_ state: ProbeThermalState) -> String {
        switch state {
        case .nominal: "normal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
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
