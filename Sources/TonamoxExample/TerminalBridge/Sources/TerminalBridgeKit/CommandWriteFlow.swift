import Foundation

/// Where an "Escribir" line stands. `failed` keeps the write ID so a retry cannot type the line twice.
public indirect enum CommandSendState: Equatable, Sendable {
    case idle
    case confirming(writeID: UUID, returningTo: CommandSendState)
    case sending(writeID: UUID)
    case sent(writeID: UUID, ack: WriteAck, target: String)
    case failed(writeID: UUID, reason: String, helperWarnings: [String])
}

/// What a tap on a line's button leads to.
public enum CommandWriteStep: Equatable, Sendable {
    case write(writeID: UUID, acknowledged: [String])
    case confirm(writeID: UUID)
    case nothing
}

/// An open confirmation dialog: the write it would send and the warning ids it acknowledges.
public struct CommandConfirmation: Equatable, Sendable {
    public let writeID: UUID
    /// True when the line was already typed and is about to be typed again.
    public let isRewrite: Bool
    public let acknowledged: [String]
    /// The part of `acknowledged` that was not silenced.
    public let asking: [String]
    /// The web mark and network/install classes shown in the dialog; the write passes it back as confirmed.
    public let caution: LineCaution

    /// Every warning asks unless `asking` says otherwise.
    public init(writeID: UUID, isRewrite: Bool, acknowledged: [String], asking: [String]? = nil, caution: LineCaution) {
        self.writeID = writeID
        self.isRewrite = isRewrite
        self.acknowledged = acknowledged
        self.asking = asking ?? acknowledged
        self.caution = caution
    }
}

/// The phone's write decisions as pure functions, so the retry and confirmation rules are testable.
public enum CommandWriteFlow {
    public static var disconnectedReason: String {
        AppLanguage.current.pick(es: "Sin conexión con la Mac.", en: "Not connected to the Mac.",
                                 ko: "Mac에 연결되어 있지 않습니다.", zh: "未连接到Mac。")
    }

    /// Local warning ids first, then the extra ones the helper asked for.
    public static func acknowledgements(local: [String], helper: [String]) -> [String] {
        local + helper.filter { !local.contains($0) }
    }

    /// The ids to show next to a line: its own, and those the helper asked for or typed it with, which this app's rules
    /// may not find.
    public static func visibleWarnings(for state: CommandSendState, local: [String]) -> [String] {
        acknowledgements(local: local, helper: reportedWarnings(in: state))
    }

    private static func reportedWarnings(in state: CommandSendState) -> [String] {
        switch state {
        case .failed(_, _, let helperWarnings): helperWarnings
        case .sent(_, let ack, _): ack.warnings
        case .confirming(_, let previous): reportedWarnings(in: previous)
        case .idle, .sending: []
        }
    }

    /// A retry reuses the failed write's ID, so a first attempt that did get typed comes back as
    /// `alreadyTyped`; typing a sent line again asks first and uses a new ID. A caution asks on every tap. A silenced
    /// warning does not ask, but its id goes with the write: the Mac helper refuses the line without it.
    public static func step(
        for state: CommandSendState,
        localWarnings: [String],
        caution: LineCaution,
        silenced: WarningPreferences = .nothingSilenced,
        newID: () -> UUID
    ) -> CommandWriteStep {
        switch state {
        case .idle:
            return start(writeID: newID(), warnings: acknowledgements(local: localWarnings, helper: []),
                         caution: caution, silenced: silenced)
        case .failed(let writeID, _, let helperWarnings):
            return start(writeID: writeID, warnings: acknowledgements(local: localWarnings, helper: helperWarnings),
                         caution: caution, silenced: silenced)
        case .sent:
            return .confirm(writeID: newID())
        case .confirming, .sending:
            return .nothing
        }
    }

    public static func beginConfirmation(_ state: CommandSendState, writeID: UUID) -> CommandSendState {
        .confirming(writeID: writeID, returningTo: state)
    }

    /// Cancelling restores whatever the line showed before the dialog opened.
    public static func cancelConfirmation(_ state: CommandSendState) -> CommandSendState {
        guard case .confirming(_, let previous) = state else { return state }
        return previous
    }

    public static func confirmation(
        for state: CommandSendState,
        localWarnings: [String],
        caution: LineCaution,
        silenced: WarningPreferences = .nothingSilenced
    ) -> CommandConfirmation? {
        guard case .confirming(let writeID, let previous) = state else { return nil }
        var helperWarnings: [String] = []
        var isRewrite = false
        switch previous {
        case .failed(_, _, let warnings):
            helperWarnings = warnings
        case .sent:
            isRewrite = true
        case .idle, .confirming, .sending:
            break
        }
        let warnings = acknowledgements(local: localWarnings, helper: helperWarnings)
        return CommandConfirmation(
            writeID: writeID,
            isRewrite: isRewrite,
            acknowledged: warnings,
            asking: silenced.asking(among: warnings),
            caution: caution
        )
    }

    /// `isTypeable` is false for lines the policy rejects, multi-line commands and possibly cut lines.
    public static func canTap(_ state: CommandSendState, isTypeable: Bool, isConnected: Bool) -> Bool {
        guard isTypeable else { return false }
        switch state {
        case .idle, .failed, .sent:
            return isConnected
        case .confirming, .sending:
            return false
        }
    }

    /// The visible reason a typeable line's button is off; nil when it is on or busy.
    public static func blockedReason(_ state: CommandSendState, isTypeable: Bool, isConnected: Bool) -> String? {
        guard isTypeable else { return nil }
        switch state {
        case .idle, .failed, .sent:
            return isConnected ? nil : disconnectedReason
        case .confirming, .sending:
            return nil
        }
    }

    private static func start(
        writeID: UUID,
        warnings: [String],
        caution: LineCaution,
        silenced: WarningPreferences
    ) -> CommandWriteStep {
        guard silenced.asking(among: warnings).isEmpty, !caution.requiresConfirmation else {
            return .confirm(writeID: writeID)
        }
        return .write(writeID: writeID, acknowledged: warnings)
    }
}
