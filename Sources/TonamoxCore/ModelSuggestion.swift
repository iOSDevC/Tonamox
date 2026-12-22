import Foundation

/// Whether a catalogue model belongs in a list of suggestions for a device, from ``HardwareAnalyzer/assess(_:profile:)``.
public enum SuggestionEligibility: String, Sendable, Equatable {
    /// More than 20 % memory headroom (``ModelFitLevel/excellent`` or ``ModelFitLevel/good``).
    case suggested
    /// Runs, but barely: under 20 % headroom, expert offload, or Mac layer streaming.
    case tight
    /// The weights sit in a repository subfolder, which the downloader does not fetch.
    case manualDownload
    /// Does not run on this device and platform.
    case tooLarge
}

public extension Model {
    /// Where this model stands as a suggestion. A model that does not fit is ``SuggestionEligibility/tooLarge`` even
    /// when its file also sits in a subfolder.
    func suggestionEligibility(profile: HardwareProfile, platform: TargetOS) -> SuggestionEligibility {
        switch HardwareAnalyzer.assess(self, profile: profile).fitLevel.on(platform) {
        case .tooLarge:
            return .tooLarge
        case _ where ggufFilename?.contains("/") == true:
            return .manualDownload
        // Streaming (ratio above 1) is no better than a marginal fit, so it never ranks above one.
        case .marginal, .streamingRequired:
            return .tight
        case .excellent, .good:
            return .suggested
        }
    }
}

public extension Array where Element == Model {
    /// The chat models to run ``suggestions(profile:platform:includeTight:keeping:)`` on: text ones, uncensored
    /// ones last and only with `includeUncensored`, except those `keeping` returns `true` for.
    func textCandidates(includeUncensored: Bool, keeping: (Model) -> Bool = { _ in false }) -> [Model] {
        let text = filter { $0.category == .text }
        return text.filter { !$0.isUncensored }
            + text.filter { $0.isUncensored && (includeUncensored || keeping($0)) }
    }

    /// The models to suggest, general ones first: ``SuggestionEligibility/suggested`` ones, plus
    /// ``SuggestionEligibility/tight`` ones with `includeTight`. Never too-large or manual-download ones, except those
    /// `keeping` returns `true` for (a download running, paused or failed with bytes on disk, whose controls must stay
    /// reachable).
    func suggestions(profile: HardwareProfile, platform: TargetOS, includeTight: Bool,
                     keeping: (Model) -> Bool = { _ in false }) -> [Model] {
        let offered = filter { entry in
            if keeping(entry) { return true }
            switch entry.suggestionEligibility(profile: profile, platform: platform) {
            case .suggested: return true
            case .tight: return includeTight
            case .manualDownload, .tooLarge: return false
            }
        }
        return offered.filter { $0.domain == nil } + offered.filter { $0.domain != nil }
    }
}
