import Foundation

/// Whether a catalogue model belongs in a list of suggestions for a device, from ``HardwareAnalyzer/assess(_:profile:)``.
public enum SuggestionEligibility: String, Sendable, Equatable {
    /// More than 20 % memory headroom (``ModelFitLevel/excellent`` or ``ModelFitLevel/good``).
    case suggested
    /// Runs, but barely: under 20 % headroom, expert offload, or Mac layer streaming.
    case tight
    /// The GGUF sits in a repository subfolder; never suggested.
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

// MARK: - One card per model

/// The versions of one general model in a list of suggestions, to show them as one card.
public struct SuggestionGroup: Sendable, Equatable, Identifiable {
    /// ``Model/baseName``, or the file of a model that has no other version in the list.
    public let id: String
    /// The grouped entries, the leading ones first and the rest in the list's order; never empty.
    public let entries: [Model]
    /// The version that downloads now; `nil` when none does.
    public let runningID: String?
    /// The versions the caller put in front, the running one first.
    public let leadingIDs: [String]

    init(id: String, running: [Model], stopped: [Model], others: [Model]) {
        self.id = id
        entries = running + stopped + others
        runningID = running.first?.id
        leadingIDs = Self.versions(of: running + stopped).map(\.id)
    }

    /// The first of ``leadingIDs``.
    public var leadingID: String? { leadingIDs.first }

    /// One entry per download: two entries of the same file are a single version.
    public var versions: [Model] { Self.versions(of: entries) }

    private static func versions(of entries: [Model]) -> [Model] {
        var seen: Set<String> = []
        return entries.filter { seen.insert(DownloadRecords.key(for: $0)).inserted }
    }

    /// The entries that share `version`'s file, itself included: the catalogue may list one download under two names.
    public func entries(sharingDownloadWith version: Model) -> [Model] {
        let file = DownloadRecords.key(for: version)
        return entries.filter { DownloadRecords.key(for: $0) == file }
    }

    /// `version`'s specialty, or the one another entry of the same file is listed under.
    public func domain(of version: Model) -> Model.Domain? {
        version.domain ?? entries(sharingDownloadWith: version).lazy.compactMap(\.domain).first
    }

    /// A pick on the card, to pass to ``shownVersion(picked:matching:)``.
    public func pick(_ version: Model) -> VersionPick {
        VersionPick(versionID: version.id, runningID: runningID, leadingIDs: leadingIDs)
    }

    /// `current`, or a pick of the running version when it started after `current` was made. Store it while a download
    /// runs: once paused or failed, it would otherwise give the card back to an earlier version in front.
    public func pickFollowingDownload(_ current: VersionPick?) -> VersionPick? {
        guard let runningID, current?.runningID != runningID else { return current }
        return VersionPick(versionID: runningID, runningID: runningID, leadingIDs: leadingIDs)
    }

    /// `current` after the list's filter changed: dropped when only other versions pass `matching`, so that the card
    /// shows the one the filter found.
    public func pick(_ current: VersionPick?, afterFilteringBy matching: (Model) -> Bool) -> VersionPick? {
        let passing = versions.filter(matching)
        return passing.isEmpty || passing.contains { $0.id == current?.versionID } ? current : nil
    }

    /// The version the card shows: the picked one, else the leading one, else the first that passes `matching` (the
    /// list's filter), else the first. A pick lapses when another version starts a download, or appears in front,
    /// after it was made, so that a new download is never left out of sight.
    public func shownVersion(picked: VersionPick?, matching: (Model) -> Bool = { _ in true }) -> Model {
        let offered = versions
        if let picked, !hasLapsed(picked), let version = offered.first(where: { $0.id == picked.versionID }) {
            return version
        }
        if leadingID != nil { return offered[0] }
        return offered.first(where: matching) ?? offered[0]
    }

    private func hasLapsed(_ pick: VersionPick) -> Bool {
        if let runningID, runningID != pick.runningID, runningID != pick.versionID { return true }
        return leadingIDs.contains { $0 != pick.versionID && !pick.leadingIDs.contains($0) }
    }
}

/// The version someone picked on a ``SuggestionGroup``, and which ones had a download at that moment.
public struct VersionPick: Sendable, Equatable {
    public let versionID: String
    let runningID: String?
    let leadingIDs: [String]
}

public extension Array where Element == Model {
    /// The entries grouped by ``Model/baseName``, each group in the place of its first entry. A model without one (a
    /// fine-tune) and an uncensored one keep their own group. Entries `leading` returns `true` for go first in theirs:
    /// use it for downloads whose controls must stay in sight. The `running` one goes before them.
    func groupedByBase(leading: (Model) -> Bool = { _ in false },
                       running: (Model) -> Bool = { _ in false }) -> [SuggestionGroup] {
        let key = { (entry: Model) in
            entry.isUncensored ? DownloadRecords.key(for: entry) : entry.baseName ?? DownloadRecords.key(for: entry)
        }
        let members = Dictionary(grouping: self, by: key)
        var seen: Set<String> = []
        return map(key).filter { seen.insert($0).inserted }.map { id in
            let entries = members[id] ?? []
            let active = entries.filter(running)
            let stopped = entries.filter { !active.contains($0) && leading($0) }
            return SuggestionGroup(id: id, running: active, stopped: stopped,
                                   others: entries.filter { !active.contains($0) && !stopped.contains($0) })
        }
    }
}

// MARK: - An alternative that fits

/// A catalogue model to offer in place of one that does not fit, and what it has in common with it.
public struct FittingAlternative: Sendable, Equatable {
    public enum Likeness: String, Sendable, CaseIterable {
        /// Another version of the same general model.
        case base
        /// Another size of the same generation, such as Qwen3.5 4B for Qwen3.5 27B.
        case family
        /// Only the specialty is the same.
        case domain
        /// Nothing in common: the first general suggestion.
        case general
    }

    public let entry: Model
    public let likeness: Likeness

    /// Whether an interface may call it similar.
    public var isSimilar: Bool { likeness == .base || likeness == .family }
}

public extension Array where Element == Model {
    /// The model to offer when memory alone keeps `report`'s repo from running on its device: a version of the same
    /// base, else one of the same family (the largest that fits in both cases), else the first of the same domain,
    /// else the first general one. `nil` for any other report and when nothing fits.
    ///
    /// Only text models that are ``SuggestionEligibility/suggested`` on the report's device, never one from the same
    /// repo, and uncensored ones only with `includeUncensored`. Base, family and domain are read from names (the repo's
    /// and the base models its card declares), so they are hints. Reads no network.
    func alternative(to report: CompatibilityReport, includeUncensored: Bool = false,
                     allowsMLX: Bool = true) -> FittingAlternative? {
        guard report.isBlockedOnlyByMemory else { return nil }
        let isSameRepo = { (entry: Model) in entry.repoID.caseInsensitiveCompare(report.repoID) == .orderedSame }
        let offers = textCandidates(includeUncensored: includeUncensored)
            .filter { !isSameRepo($0) && (allowsMLX || $0.format != .mlx) }
            .suggestions(profile: report.target.memoryProfile, platform: report.target.platform, includeTight: false)
        let names = ([report.repoID] + report.baseModels).map(ModelNameWords.init(name:))

        let relatives = offers.compactMap { entry in entry.baseName.map { (entry, ModelNameWords(name: $0)) } }
        let sameBase = relatives.filter { relative in names.contains { $0.contains(relative.1) } }.map(\.0)
        if let entry = sameBase.largest { return FittingAlternative(entry: entry, likeness: .base) }
        let sameFamily = relatives.filter { relative in names.contains { $0.contains(relative.1.family) } }.map(\.0)
        if let entry = sameFamily.largest { return FittingAlternative(entry: entry, likeness: .family) }

        let specialty = first(where: isSameRepo)?.domain ?? names.lazy.compactMap(\.domain).first
        if let specialty, let entry = offers.first(where: { $0.domain == specialty }) {
            return FittingAlternative(entry: entry, likeness: .domain)
        }
        return offers.first { $0.domain == nil }.map { FittingAlternative(entry: $0, likeness: .general) }
    }

    /// The first of the largest ones.
    private var largest: Model? { self.max { $0.approximateSizeMB < $1.approximateSizeMB } }
}
