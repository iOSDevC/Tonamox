import Foundation

/// The only text any channel (helper, Bluetooth, clipboard) may send for a line: the original, its capture
/// wrapper or the original with the network suffix, after the safeguards ran on both.
public struct OutgoingLine: Hashable, Sendable {
    public let candidateID: UUID
    /// The original, `CaptureLines.wrapped` or `NetworkOutputLine.line`.
    public let text: String
    public let capture: CaptureLines?
    public private(set) var network: NetworkOutputLine? = nil
    /// RiskyRule ids of the original, then any extra the final line adds, without duplicates.
    public let localWarnings: [String]
    /// From the original only, so the app's own capture or network suffix never adds to it.
    public private(set) var caution: LineCaution = .none

    /// `webOrigin` is the mark of the reply the candidate belongs to; required so no channel forgets it.
    public static func make(
        candidate: CommandCandidate,
        isPossiblyTruncated: Bool,
        capture: CaptureLines?,
        network: NetworkOutputLine? = nil,
        webOrigin: WebTurnMark?
    ) -> Result<OutgoingLine, OutgoingLineRefusal> {
        if let reason = KeyboardWriteFlow.lineRefusal(candidate, isPossiblyTruncated: isPossiblyTruncated) {
            return .failure(.line(reason))
        }
        if capture != nil, network != nil { return .failure(.captureAndNetwork) }
        if let capture, capture.original != candidate.text { return .failure(.captureMismatch) }
        if let network, network.original != candidate.text { return .failure(.networkMismatch) }
        let originalViolations = CommandTextPolicy.validate(candidate.text)
        guard originalViolations.isEmpty else { return .failure(.policy(originalViolations)) }
        let text = capture?.wrapped ?? network?.line ?? candidate.text
        let finalViolations = CommandTextPolicy.validate(text)
        guard finalViolations.isEmpty else { return .failure(.policy(finalViolations)) }
        let original = RiskyCommandRules.evaluate(candidate.text).map(\.id)
        let final = RiskyCommandRules.evaluate(text).map(\.id)
        return .success(OutgoingLine(
            candidateID: candidate.id,
            text: text,
            capture: capture,
            network: network,
            localWarnings: original + final.filter { !original.contains($0) },
            caution: LineCaution(original: candidate.text, webOrigin: webOrigin)
        ))
    }
}

public enum OutgoingLineRefusal: Error, Hashable, Sendable {
    /// `KeyboardWriteFlow.lineRefusal` text: multi-line command or possibly cut line.
    case line(String)
    /// The original or the final line fails `CommandTextPolicy`.
    case policy([CommandTextViolation])
    /// The capture was built for another text.
    case captureMismatch
    /// The network suffix was built for another text.
    case networkMismatch
    /// Capture and network suffix are exclusive: both put the command in a pipeline.
    case captureAndNetwork

    /// Always says nothing was sent.
    public var message: String {
        let language = AppLanguage.current
        let reason: String
        switch self {
        case .line(let refusal):
            return refusal
        case .policy(let violations):
            reason = CommandTextViolation.lineRulesReason(violations)
        case .captureMismatch:
            reason = language.pick(es: "La captura no corresponde a esta línea; vuelve a activarla.",
                                   en: "The capture does not match this line; turn it on again.",
                                   ko: "캡처가 이 줄과 일치하지 않습니다. 캡처를 다시 켜십시오.", zh: "捕获与此行不匹配；请重新打开捕获。")
        case .networkMismatch:
            reason = language.pick(es: "El envío por red no corresponde a esta línea; vuelve a activarlo.",
                                   en: "Network sending does not match this line; turn it on again.",
                                   ko: "네트워크 전송이 이 줄과 일치하지 않습니다. 네트워크 전송을 다시 켜십시오.",
                                   zh: "网络发送与此行不匹配；请重新打开网络发送。")
        case .captureAndNetwork:
            reason = language.pick(es: "La captura y el envío por red no se combinan: desactiva uno.",
                                   en: "Capture and network sending cannot be combined: turn one off.",
                                   ko: "캡처와 네트워크 전송은 함께 사용할 수 없습니다. 하나를 끄십시오.",
                                   zh: "捕获和网络发送不能同时使用：请关闭其中一项。")
        }
        return language.sentences([reason, KeyboardTypingRefusal.nothingSentNote])
    }
}

public enum CaptureToggle {
    /// The wrapper can change only while nothing of the line may have been typed and no dialog is open, so a
    /// retry never reuses a helper write ID or a confirmation for a different text. A helper failure counts only
    /// when the app refused before sending (`helperRefusedLocally`); the keyboard and clipboard take a new ID on
    /// every tap, so a keyboard failure before the first report and a finished copy do not lock the line.
    public static func canChange(
        helper: CommandSendState,
        helperRefusedLocally: Bool,
        keyboard: KeyboardSendState,
        clipboard: ClipboardCopyState
    ) -> Bool {
        let helperFree: Bool
        switch helper {
        case .idle: helperFree = true
        case .failed: helperFree = helperRefusedLocally
        case .confirming, .sending, .sent: helperFree = false
        }
        let keyboardFree: Bool
        switch keyboard {
        case .idle: keyboardFree = true
        case .failed(_, _, let sentReports): keyboardFree = sentReports == 0
        case .confirming, .typing, .typed: keyboardFree = false
        }
        let clipboardFree: Bool
        switch clipboard {
        case .confirming: clipboardFree = false
        case .idle, .copied, .failed: clipboardFree = true
        }
        return helperFree && keyboardFree && clipboardFree
    }

    /// The helper and Universal Clipboard only reach a Mac; nil when the channel may send this capture.
    public static func channelRefusal(capture: CaptureLines?, channelReachesOnlyMac: Bool) -> String? {
        guard let capture, channelReachesOnlyMac, capture.host != .macOS else { return nil }
        let system = capture.host.title
        return AppLanguage.current.pick(
            es: "Este canal solo llega a una Mac y la captura está preparada para \(system). Desactiva la captura o "
                + "elige macOS como sistema.",
            en: "This channel only reaches a Mac and the capture is set up for \(system). Turn off the capture or "
                + "choose macOS as the system.",
            ko: "이 전송 방식은 Mac에서만 사용할 수 있지만 캡처가 설정된 시스템은 다릅니다(\(system)). 캡처를 끄거나 시스템으로 macOS를 선택하십시오.",
            zh: "此发送方式只能用于Mac，但捕获是为其他系统（\(system)）设置的。请关闭捕获，或选择macOS作为系统。")
    }
}
