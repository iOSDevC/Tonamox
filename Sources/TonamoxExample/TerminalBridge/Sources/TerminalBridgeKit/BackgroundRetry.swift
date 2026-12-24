/// How a battery attempt cut off by the app going to the background is handled: discarded and run again on return.
public enum BackgroundRetryPolicy {
    /// Background cuts of one probe that are retried; the next one ends the run as «en segundo plano».
    public static let maxRetries = 3

    public enum Decision: Sendable, Equatable {
        /// Discard the attempt and run the same probe again once the app is active.
        case retry
        /// End the run the way it ended before retries existed.
        case stop
    }

    /// `cuts` counts this probe's background cuts, the one being decided included.
    public static func decision(cuts: Int, limit: Int = maxRetries) -> Decision {
        cuts <= limit ? .retry : .stop
    }
}

/// Copy of the background retry.
public enum BackgroundRetryText {
    public static let identifier = "probes.backgroundRetry"
    public static var line: String {
        AppLanguage.current.pick(es: "La app pasó a segundo plano; la prueba se repetirá.",
                                 en: "The app went to the background; the test will run again.",
                                 ko: "앱이 백그라운드로 전환되었습니다. 테스트를 다시 실행합니다.",
                                 zh: "App已进入后台；将重新运行此测试。")
    }

    /// The status line while the cut probe runs again.
    public static func retryLine(number: Int, probeTitle: String) -> String {
        AppLanguage.current.sentences([line, "\(number). \(probeTitle)"])
    }

    /// VoiceOver announcement on the return to the foreground.
    public static func announcement(probeTitle: String) -> String {
        AppLanguage.current.pick(es: "La app pasó a segundo plano; «\(probeTitle)» se repetirá.",
                                 en: "The app went to the background; “\(probeTitle)” will run again.",
                                 ko: "앱이 백그라운드로 전환되었습니다. ‘\(probeTitle)’ 테스트를 다시 실행합니다.",
                                 zh: "App已进入后台；将重新运行“\(probeTitle)”。")
    }
}
