import Foundation

// MARK: - PromptText
//
// Styles and prompt helpers are words added to the prompt, not model features: the model only ever sees `final`.

nonisolated struct PromptText: Equatable, Sendable {
    var typed: String
    var style = StylePreset.plain
    var chips: Set<PromptChip> = []

    init(typed: String, style: StylePreset = .plain, chips: Set<PromptChip> = []) {
        self.typed = typed
        self.style = style
        self.chips = chips
    }

    /// Reads the helpers back out of a history record, which keeps only the typed and the final text. `nil` when the
    /// final text holds words this version does not know.
    init?(typed: String, styleID: String?, final: String) {
        guard let style = styleID.map(StylePreset.init(rawValue:)) ?? .plain else { return nil }
        self.init(typed: typed, style: style)
        guard final.hasPrefix(self.final) else { return nil }
        var rest = final.dropFirst(self.final.count)
        for chip in PromptChip.allCases where rest.hasPrefix(Self.separator + chip.words) {
            rest = rest.dropFirst(Self.separator.count + chip.words.count)
            chips.insert(chip)
        }
        guard self.final == final else { return nil }
    }

    /// The typed text, the style's words, then the helpers in vocabulary order. Empty without a typed text.
    var final: String {
        let base = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return "" }
        let added = [style.words] + PromptChip.allCases.filter(chips.contains).map(\.words)
        return ([base] + added.filter { !$0.isEmpty }).joined(separator: Self.separator)
    }

    var addsWords: Bool {
        style != .plain || !chips.isEmpty
    }

    private static let separator = ", "
}

// MARK: - Styles

/// The raw value is stored in the history.
nonisolated enum StylePreset: String, CaseIterable, Identifiable, Sendable {
    case plain, photo, illustration, watercolor, sketch, pixelArt

    var id: Self { self }

    var title: String {
        switch self {
        case .plain: "None"
        case .photo: "Photo"
        case .illustration: "Illustration"
        case .watercolor: "Watercolor"
        case .sketch: "Sketch"
        case .pixelArt: "Pixel art"
        }
    }

    var words: String {
        switch self {
        case .plain: ""
        case .photo: "professional photograph, natural light, sharp focus, high detail"
        case .illustration: "digital illustration, clean lines, vibrant colors"
        case .watercolor: "watercolor painting, soft washes, paper texture"
        case .sketch: "pencil sketch, graphite, cross-hatching, monochrome"
        case .pixelArt: "pixel art, 16-bit, limited palette"
        }
    }
}

// MARK: - Helpers

/// Optional words about light, framing, lens and mood. The case order is the order in the final text.
nonisolated enum PromptChip: CaseIterable, Identifiable, Sendable {
    case windowLight, lowSun, overcast, streetLamps, backlight
    case closeUp, wholeScene, fromAbove, groundLevel, centered
    case blurredBackground, allInFocus, macro, telephoto
    case calm, tense, playful, foggy

    enum Topic: String, CaseIterable, Identifiable {
        case light = "Light"
        case framing = "Framing"
        case lens = "Lens and depth"
        case mood = "Mood"

        var id: Self { self }

        var chips: [PromptChip] {
            PromptChip.allCases.filter { $0.group == self }
        }
    }

    var id: Self { self }

    var group: Topic {
        switch self {
        case .windowLight, .lowSun, .overcast, .streetLamps, .backlight: .light
        case .closeUp, .wholeScene, .fromAbove, .groundLevel, .centered: .framing
        case .blurredBackground, .allInFocus, .macro, .telephoto: .lens
        case .calm, .tense, .playful, .foggy: .mood
        }
    }

    var title: String {
        switch self {
        case .windowLight: "Window light"
        case .lowSun: "Low sun"
        case .overcast: "Overcast"
        case .streetLamps: "Street lamps"
        case .backlight: "Lit from behind"
        case .closeUp: "Close-up"
        case .wholeScene: "Whole scene"
        case .fromAbove: "From above"
        case .groundLevel: "Ground level"
        case .centered: "Centered"
        case .blurredBackground: "Blurred background"
        case .allInFocus: "All in focus"
        case .macro: "Tiny details"
        case .telephoto: "From far away"
        case .calm: "Calm"
        case .tense: "Tense"
        case .playful: "Playful"
        case .foggy: "Foggy"
        }
    }

    var words: String {
        switch self {
        case .windowLight: "soft light from a window"
        case .lowSun: "warm light of a low sun"
        case .overcast: "even light of an overcast day"
        case .streetLamps: "lit by street lamps at night"
        case .backlight: "lit from behind"
        case .closeUp: "close-up view"
        case .wholeScene: "wide view of the whole scene"
        case .fromAbove: "seen from above"
        case .groundLevel: "seen from ground level"
        case .centered: "subject in the center"
        case .blurredBackground: "blurred background"
        case .allInFocus: "everything in focus"
        case .macro: "macro photo of tiny details"
        case .telephoto: "telephoto view from far away"
        case .calm: "calm mood"
        case .tense: "tense mood"
        case .playful: "playful mood"
        case .foggy: "foggy air"
        }
    }
}
