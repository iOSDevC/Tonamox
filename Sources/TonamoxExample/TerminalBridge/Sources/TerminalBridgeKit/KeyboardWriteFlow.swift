import Foundation

/// Whether the Bluetooth keyboard can type right now, derived from peripheral facts.
public enum KeyboardReadiness: Hashable, Sendable {
    case ready
    /// The user has not activated the keyboard.
    case off
    /// poweredOff / unauthorized / unsupported, text in the app language.
    case bluetoothUnavailable(String)
    /// Advertising, no central subscribed.
    case waitingForHost
    /// More than one central subscribed: refuse, never fan out.
    case multipleHosts(Int)
    /// The last host LED report has Caps Lock set.
    case capsLockOn
    /// Another line is being typed.
    case busy

    /// Nil for `.ready`.
    public var message: String? {
        switch (self, AppLanguage.current) {
        case (.ready, _): nil
        case (.off, .es): "El teclado Bluetooth no está activado."
        case (.off, .en): "The Bluetooth keyboard is not turned on."
        case (.off, .ko): "Bluetooth 키보드가 켜져 있지 않습니다."
        case (.off, .zhHans): "蓝牙键盘未打开。"
        case (.bluetoothUnavailable(let problem), _): problem
        case (.waitingForHost, .es): "Ningún ordenador conectado al teclado Bluetooth."
        case (.waitingForHost, .en): "No computer connected to the Bluetooth keyboard."
        case (.waitingForHost, .ko): "Bluetooth 키보드에 연결된 컴퓨터가 없습니다."
        case (.waitingForHost, .zhHans): "没有电脑连接到蓝牙键盘。"
        case (.multipleHosts(let count), .es):
            "Hay más de un ordenador conectado (\(count)); deja conectado solo el que debe recibir la orden."
        case (.multipleHosts(let count), .en):
            "More than one computer is connected (\(count)); leave connected only the one that should receive the "
                + "command."
        case (.multipleHosts(let count), .ko):
            "컴퓨터가 두 대 이상 연결되어 있습니다(\(count)대). 명령어를 받을 컴퓨터만 연결된 상태로 두십시오."
        case (.multipleHosts(let count), .zhHans): "已连接多台电脑（\(count)台）；请只保留应接收命令的那一台。"
        case (.capsLockOn, .es): "Bloq Mayús está activado en el ordenador; desactívalo antes de teclear."
        case (.capsLockOn, .en): "The computer has Caps Lock on; turn it off before typing."
        case (.capsLockOn, .ko): "컴퓨터에 Caps Lock이 켜져 있습니다. 입력하기 전에 끄십시오."
        case (.capsLockOn, .zhHans): "电脑的大写锁定已打开；输入前请将其关闭。"
        case (.busy, .es): "Ya se está tecleando otra línea."
        case (.busy, .en): "Another line is already being typed."
        case (.busy, .ko): "이미 다른 줄을 입력하고 있습니다."
        case (.busy, .zhHans): "正在输入另一行。"
        }
    }

    /// Precedence: off, bluetoothUnavailable, waitingForHost, multipleHosts, capsLockOn, busy, ready.
    /// `leds == nil` (host never wrote the LED report) does not block.
    public static func evaluate(
        isActive: Bool,
        bluetoothProblem: String?,
        subscriberCount: Int,
        leds: HIDKeyboardLEDs?,
        isBusy: Bool
    ) -> KeyboardReadiness {
        guard isActive else { return .off }
        if let bluetoothProblem { return .bluetoothUnavailable(bluetoothProblem) }
        guard subscriberCount > 0 else { return .waitingForHost }
        guard subscriberCount == 1 else { return .multipleHosts(subscriberCount) }
        if leds?.contains(.capsLock) == true { return .capsLockOn }
        return isBusy ? .busy : .ready
    }
}

/// Where an "Escribir por Bluetooth" line stands.
public indirect enum KeyboardSendState: Hashable, Sendable {
    case idle
    case confirming(jobID: UUID, layoutID: HostKeyboardLayoutID, returningTo: KeyboardSendState)
    case typing(jobID: UUID, sentReports: Int, totalReports: Int)
    case typed(jobID: UUID, layoutID: HostKeyboardLayoutID, keystrokes: Int, unverified: String)
    case failed(jobID: UUID, reason: String, sentReports: Int)
}

/// An open keyboard confirmation dialog.
public struct KeyboardConfirmation: Hashable, Sendable {
    public enum Prompt: Hashable, Sendable {
        case warnings
        case retype
        case afterPartialTyping
        case helperAlreadyTyped
        case helperMayHaveTyped
        case optionChords
        /// The line comes from a reply with web results.
        case webOrigin
        /// The line sends data, opens a connection, installs software or reads secrets.
        case egress
    }

    public let jobID: UUID
    /// Typing refuses with `.layoutChanged` if it differs.
    public let layoutID: HostKeyboardLayoutID
    /// Every reason that applies, shown together in one dialog.
    public let causes: [Prompt]
    /// RiskyRule wire ids, as for the helper.
    public let acknowledged: [String]
    /// The part of `acknowledged` that was not silenced.
    public let asking: [String]
    /// Passed back to the typing plan as confirmed.
    public let caution: LineCaution

    /// Every warning asks unless `asking` says otherwise.
    public init(
        jobID: UUID,
        layoutID: HostKeyboardLayoutID,
        causes: [Prompt],
        acknowledged: [String],
        asking: [String]? = nil,
        caution: LineCaution
    ) {
        self.jobID = jobID
        self.layoutID = layoutID
        self.causes = causes
        self.acknowledged = acknowledged
        self.asking = asking ?? acknowledged
        self.caution = caution
    }
}

/// What the keyboard flow needs to know about the same line's helper path (read-only; the helper flow
/// itself is unchanged).
public enum HelperLineActivity: Hashable, Sendable {
    case none
    case inProgress
    case typed
    /// The helper write failed; a timeout or a cut connection may still have typed the line.
    case mayHaveTyped

    public init(_ state: CommandSendState) {
        switch state {
        case .idle: self = .none
        case .confirming, .sending: self = .inProgress
        case .sent: self = .typed
        case .failed: self = .mayHaveTyped
        }
    }
}

/// The keyboard's write decisions as pure functions. Reuses `CommandWriteStep` and the helper's
/// acknowledgement rule; a keyboard has no write-ID dedupe, so every retype asks.
public enum KeyboardWriteFlow {
    public static var helperBusyReason: String {
        AppLanguage.current.pick(es: "El ayudante de la Mac está escribiendo esta línea.",
                                 en: "The Mac helper is typing this line.",
                                 ko: "Mac 도우미가 이 줄을 입력하고 있습니다.", zh: "Mac助手正在输入此行。")
    }
    public static var possiblyTruncatedReason: String {
        AppLanguage.current.pick(es: "La respuesta terminó dentro del bloque: esta línea puede estar cortada.",
                                 en: "The reply ended inside the block: this line may be cut off.",
                                 ko: "답변이 블록 안에서 끝났습니다. 이 줄이 잘렸을 수 있습니다.",
                                 zh: "回答在代码块内结束：此行可能被截断。")
    }

    /// The line-level gates the view also applies, re-checked before a plan is built. Nil when the line may be typed.
    public static func lineRefusal(_ candidate: CommandCandidate, isPossiblyTruncated: Bool) -> String? {
        let reason = candidate.isPartOfMultilineCommand ? CommandCandidate.multilineNote
            : isPossiblyTruncated ? possiblyTruncatedReason : nil
        return reason.map { AppLanguage.current.sentences([$0, KeyboardTypingRefusal.nothingSentNote]) }
    }

    /// Asks when any of these hold: local warnings that are not silenced; the line was typed by keyboard before or
    /// failed after a partial typing; the helper typed it or its write failed; the plan uses Option chords on macOS and
    /// the notice was not accepted since the keyboard was activated; a caution (every tap). confirming/typing, or
    /// helper inProgress: nothing. A direct write carries the silenced ids: the plan refuses the line without them.
    public static func step(
        for state: KeyboardSendState,
        helper: HelperLineActivity,
        localWarnings: [String],
        caution: LineCaution,
        needsOptionNotice: Bool,
        silenced: WarningPreferences = .nothingSilenced,
        newID: () -> UUID
    ) -> CommandWriteStep {
        guard helper != .inProgress else { return .nothing }
        switch state {
        case .confirming, .typing:
            return .nothing
        case .idle, .typed, .failed:
            let causes = causes(
                previous: state, helper: helper, asking: silenced.asking(among: localWarnings), caution: caution,
                needsOptionNotice: needsOptionNotice
            )
            let jobID = newID()
            return causes.isEmpty ? .write(writeID: jobID, acknowledged: localWarnings) : .confirm(writeID: jobID)
        }
    }

    public static func beginConfirmation(
        _ state: KeyboardSendState,
        jobID: UUID,
        layoutID: HostKeyboardLayoutID
    ) -> KeyboardSendState {
        .confirming(jobID: jobID, layoutID: layoutID, returningTo: state)
    }

    /// Cancelling restores whatever the line showed before the dialog opened.
    public static func cancelConfirmation(_ state: KeyboardSendState) -> KeyboardSendState {
        guard case .confirming(_, _, let previous) = state else { return state }
        return previous
    }

    public static func confirmation(
        for state: KeyboardSendState,
        helper: HelperLineActivity,
        localWarnings: [String],
        caution: LineCaution,
        needsOptionNotice: Bool,
        silenced: WarningPreferences = .nothingSilenced
    ) -> KeyboardConfirmation? {
        guard case .confirming(let jobID, let layoutID, let previous) = state else { return nil }
        let asking = silenced.asking(among: localWarnings)
        return KeyboardConfirmation(
            jobID: jobID,
            layoutID: layoutID,
            causes: causes(
                previous: previous, helper: helper, asking: asking, caution: caution,
                needsOptionNotice: needsOptionNotice
            ),
            acknowledged: CommandWriteFlow.acknowledgements(local: localWarnings, helper: []),
            asking: asking,
            caution: caution
        )
    }

    /// `isTypeable` is false for lines the policy rejects, multi-line commands and possibly cut lines.
    public static func canTap(
        _ state: KeyboardSendState,
        helper: HelperLineActivity,
        isTypeable: Bool,
        readiness: KeyboardReadiness
    ) -> Bool {
        guard isTypeable, helper != .inProgress, !isBusy(state) else { return false }
        return readiness == .ready
    }

    /// The visible reason a typeable line's button is off; nil when it is on or this line is busy.
    public static func blockedReason(
        _ state: KeyboardSendState,
        helper: HelperLineActivity,
        isTypeable: Bool,
        readiness: KeyboardReadiness
    ) -> String? {
        guard isTypeable, !isBusy(state) else { return nil }
        if helper == .inProgress { return helperBusyReason }
        return readiness.message
    }

    private static func isBusy(_ state: KeyboardSendState) -> Bool {
        switch state {
        case .confirming, .typing: true
        case .idle, .typed, .failed: false
        }
    }

    private static func causes(
        previous: KeyboardSendState,
        helper: HelperLineActivity,
        asking: [String],
        caution: LineCaution,
        needsOptionNotice: Bool
    ) -> [KeyboardConfirmation.Prompt] {
        var causes: [KeyboardConfirmation.Prompt] = []
        if caution.fromWebTurn { causes.append(.webOrigin) }
        if !caution.egress.isEmpty { causes.append(.egress) }
        if !asking.isEmpty { causes.append(.warnings) }
        switch previous {
        case .typed:
            causes.append(.retype)
        case .failed(_, _, let sentReports) where sentReports > 0:
            causes.append(.afterPartialTyping)
        case .idle, .failed, .confirming, .typing:
            break
        }
        switch helper {
        case .typed: causes.append(.helperAlreadyTyped)
        case .mayHaveTyped: causes.append(.helperMayHaveTyped)
        case .none, .inProgress: break
        }
        if needsOptionNotice { causes.append(.optionChords) }
        return causes
    }
}
