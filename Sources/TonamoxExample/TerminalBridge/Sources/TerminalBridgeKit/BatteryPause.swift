/// Why a running battery holds with its current attempt interrupted.
public enum BatteryPauseCause: Sendable, Equatable {
    case thermalCritical
    /// Lifted by the return to the foreground, not by the owner; a critical state then turns it into a thermal pause.
    case appBackgrounded
}

/// The probe a paused run holds; on resume it runs from its start, ungraded and uncounted until then.
public struct InterruptedProbe: Sendable, Equatable {
    public let probeID: String
    public let rowIndex: Int
    /// The level's position in a «Todos» run; 0 for a single level or a generated set.
    public let levelPosition: Int
    /// False when the pause came before the attempt began: nothing was cut off, the probe is only pending.
    public let wasStarted: Bool

    public init(probeID: String, rowIndex: Int, levelPosition: Int, wasStarted: Bool = true) {
        self.probeID = probeID
        self.rowIndex = rowIndex
        self.levelPosition = levelPosition
        self.wasStarted = wasStarted
    }
}

/// When the battery pauses for the device's thermal state and when it may go on.
public enum ThermalPausePolicy {
    public static func requiresPause(_ state: ProbeThermalState?) -> Bool {
        state == .critical
    }

    /// Serious or cooler. An unknown state (nil) does not hold the owner back: nothing says it is critical.
    public static func allowsResume(_ state: ProbeThermalState?) -> Bool {
        !requiresPause(state)
    }
}

/// The pause of one battery run: at most one interrupted probe. A thermal pause is resumed only by the owner; a
/// background pause by the return to the foreground. Thermal wins when both apply.
public struct BatteryPauseGate: Sendable, Equatable {
    public private(set) var reason: BatteryPauseCause?
    public private(set) var interrupted: InterruptedProbe?

    public init() {}

    public var isPaused: Bool { reason != nil }
    public var isThermalPause: Bool { reason == .thermalCritical }

    /// Pauses on a critical state and keeps `probe` for the resume; true only when this call paused the run. A
    /// background pause becomes a thermal one and keeps the probe it already holds.
    public mutating func pauseIfNeeded(thermal: ProbeThermalState?, at probe: InterruptedProbe) -> Bool {
        guard reason != .thermalCritical, ThermalPausePolicy.requiresPause(thermal) else { return false }
        if reason == nil { interrupted = probe }
        reason = .thermalCritical
        return true
    }

    /// Holds `probe` until the app is active again; false while any pause already holds the run.
    public mutating func pauseForBackground(at probe: InterruptedProbe) -> Bool {
        guard !isPaused else { return false }
        reason = .appBackgrounded
        interrupted = probe
        return true
    }

    /// Back in the foreground: the held probe, or nil when no background pause held the run or a critical state
    /// turned it into a thermal pause, which waits for «Reanudar».
    public mutating func resumeFromBackground(thermal: ProbeThermalState?) -> InterruptedProbe? {
        guard reason == .appBackgrounded else { return nil }
        if ThermalPausePolicy.requiresPause(thermal) {
            reason = .thermalCritical
            return nil
        }
        defer { clear() }
        return interrupted
    }

    /// Whether «Reanudar» may lift the pause; never for a background pause, which lifts by itself.
    public func canResume(thermal: ProbeThermalState?) -> Bool {
        switch reason {
        case .thermalCritical: ThermalPausePolicy.allowsResume(thermal)
        case .appBackgrounded, nil: false
        }
    }

    /// The probe to run again from its start; nil, and still paused, while resuming is not allowed.
    public mutating func resume(thermal: ProbeThermalState?) -> InterruptedProbe? {
        guard canResume(thermal: thermal) else { return nil }
        defer { clear() }
        return interrupted
    }

    /// A stop or the end of the run: nothing is resumed.
    public mutating func clear() {
        reason = nil
        interrupted = nil
    }
}

/// Copy of the thermal pause. «Temperatura» is the sampling temperature in this app, so it never appears here.
public enum ThermalPauseText {
    public static let bannerIdentifier = "probes.thermalPause"
    public static let resumeIdentifier = "probes.thermalPause.resume"
    public static let stopIdentifier = "probes.thermalPause.stop"
    public static var title: String {
        AppLanguage.current.pick(es: "Dispositivo en estado térmico crítico",
                                 en: "Device in critical thermal state",
                                 ko: "기기 발열 상태: 위험", zh: "设备发热状态：危险")
    }
    public static var status: String {
        AppLanguage.current.pick(es: "En pausa por el estado térmico del dispositivo",
                                 en: "Paused because of the device's thermal state",
                                 ko: "기기 발열로 일시 정지됨", zh: "因设备过热暂停")
    }
    public static var pausedBody: String {
        AppLanguage.current.pick(es: "Las pruebas están en pausa para que el dispositivo se enfríe.",
                                 en: "The tests are paused so the device can cool down.",
                                 ko: "기기의 열을 식히기 위해 테스트를 일시 정지했습니다.", zh: "测试已暂停，以便设备降温。")
    }
    /// VoiceOver announcement when the state drops below critical during the pause.
    public static var resumeAvailable: String {
        AppLanguage.current.pick(es: "El estado térmico bajó de crítico; ya puedes reanudar.",
                                 en: "The thermal state dropped below critical; you can resume now.",
                                 ko: "발열 상태가 ‘위험’보다 낮아졌습니다. 이제 재개할 수 있습니다.",
                                 zh: "发热状态已低于“危险”；现在可以继续。")
    }
    public static var waitNote: String {
        AppLanguage.current.pick(es: "\(resume) se activa cuando el estado térmico baje de crítico.",
                                 en: "\(resume) becomes available when the thermal state drops below critical.",
                                 ko: "발열 상태가 ‘위험’보다 낮아지면 ‘\(resume)’ 버튼을 사용할 수 있습니다.",
                                 zh: "发热状态低于“危险”后，即可使用“\(resume)”。")
    }
    public static var resume: String {
        AppLanguage.current.pick(es: "Reanudar", en: "Resume", ko: "재개", zh: "继续")
    }
    public static var stop: String {
        AppLanguage.current.pick(es: "Detener", en: "Stop", ko: "중단", zh: "停止")
    }
    public static var stopHint: String {
        let cancel = CapabilityText.cancel
        return AppLanguage.current.pick(
            es: "Termina la ejecución como «\(cancel)»: los resultados obtenidos se conservan.",
            en: "Ends the run, as “\(cancel)” does: the results so far are kept.",
            ko: "‘\(cancel)’ 버튼처럼 실행을 종료합니다. 지금까지의 결과는 유지됩니다.",
            zh: "与“\(cancel)”一样结束运行：已得到的结果会保留。")
    }

    /// The banner's body: a cut-off probe repeats from its start, one not yet started simply runs.
    public static func body(wasStarted: Bool) -> String {
        let next = switch (AppLanguage.current, wasStarted) {
        case (.es, true): "Al reanudar, la prueba interrumpida se repite desde el principio; no cuenta como fallida."
        case (.es, false): "Al reanudar, se ejecuta la prueba pendiente."
        case (.en, true): "On resume, the interrupted test starts over; it does not count as failed."
        case (.en, false): "On resume, the pending test runs."
        case (.ko, true): "재개하면 중단된 테스트를 처음부터 다시 실행합니다. 미통과로 계산되지 않습니다."
        case (.ko, false): "재개하면 대기 중인 테스트를 실행합니다."
        case (.zhHans, true): "继续后，被中断的测试会从头重新运行；不会计为未通过。"
        case (.zhHans, false): "继续后，将运行等待中的测试。"
        }
        return AppLanguage.current.sentences([pausedBody, next])
    }

    /// VoiceOver announcement when the run pauses.
    public static func announcement(probeTitle: String, wasStarted: Bool) -> String {
        switch (AppLanguage.current, wasStarted) {
        case (.es, true): "\(status). Se interrumpió «\(probeTitle)»; se repetirá al reanudar."
        case (.es, false): "\(status). «\(probeTitle)» se ejecutará al reanudar."
        case (.en, true): "\(status). “\(probeTitle)” was interrupted; it will run again on resume."
        case (.en, false): "\(status). “\(probeTitle)” will run on resume."
        case (.ko, true): "\(status). ‘\(probeTitle)’ 테스트가 중단되었습니다. 재개하면 다시 실행합니다."
        case (.ko, false): "\(status). 재개하면 ‘\(probeTitle)’ 테스트를 실행합니다."
        case (.zhHans, true): "\(status)。“\(probeTitle)”测试已中断；继续后会重新运行。"
        case (.zhHans, false): "\(status)。继续后将运行“\(probeTitle)”测试。"
        }
    }

    /// The banner's line about the held probe.
    public static func interruptedLine(number: Int, probeTitle: String, wasStarted: Bool) -> String {
        switch (AppLanguage.current, wasStarted) {
        case (.es, true): "Interrumpida: \(number). \(probeTitle)"
        case (.es, false): "Pendiente: \(number). \(probeTitle)"
        case (.en, true): "Interrupted: \(number). \(probeTitle)"
        case (.en, false): "Pending: \(number). \(probeTitle)"
        case (.ko, true): "중단됨: \(number). \(probeTitle)"
        case (.ko, false): "대기 중: \(number). \(probeTitle)"
        case (.zhHans, true): "已中断：\(number). \(probeTitle)"
        case (.zhHans, false): "等待中：\(number). \(probeTitle)"
        }
    }
}
