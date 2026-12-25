import Foundation

// MARK: - HistorySupport

/// What sending earlier turns with every message costs on a model.
public enum HistorySupport: Sendable, Equatable {
    /// The model keeps most of what it already read, so a message mostly costs its own text.
    case reusesPrompt
    /// The model reads the whole conversation again with every message, or it is not known whether it does.
    case rereadsPrompt
    /// It would read it again with its experts read from storage, which takes minutes.
    case tooSlow
}

extension Model {
    /// What conversation history costs on this model with `profile`.
    ///
    /// Arithmetic on the model's stored figures: it reads no file, so a view body may call it. A file outside the
    /// catalogue has no figures until ``withLocalHeaderMetadata()`` reads its header, which does read the disk: pass
    /// the model that returned and keep it. Without them the answer is ``HistorySupport/rereadsPrompt``, even for a
    /// mixture of experts that would be ``HistorySupport/tooSlow``.
    public func historySupport(profile: HardwareProfile = .current()) -> HistorySupport {
        if HardwareAnalyzer.assess(self, profile: profile).expertOffload != nil { return .tooSlow }
        guard recurrentStateIsPresent == false else { return .rereadsPrompt }
        // MLX keeps a prompt cache for text models only, and a sliding layer past its window cannot be cut back.
        if format == .mlx, category != .text || (kvLayers?.slidingWindow ?? 0) > 0 { return .rereadsPrompt }
        return .reusesPrompt
    }

    /// Whether part of the cache is a recurrent state, which cannot be cut back to an earlier turn; `nil` = unknown.
    var recurrentStateIsPresent: Bool? {
        if let kvLayers, kvLayers.recurrentLayers > 0 || kvLayers.recurrentStateBytes > 0 { return true }
        if let headerRecurrentState { return headerRecurrentState }
        // Only a catalogue entry says "every layer keeps the whole context" by having no layout.
        guard kvHeads > 0, kvLayers != nil || !isUserSupplied else { return nil }
        return false
    }
}

extension GGUFHeader {
    /// Whether llama.cpp gives the file's architecture a recurrent state; `nil` when the header names none.
    var hasRecurrentState: Bool? {
        architecture.map(PinnedRuntimes.llamaCppRecurrentStateArchitectures.contains)
    }
}
