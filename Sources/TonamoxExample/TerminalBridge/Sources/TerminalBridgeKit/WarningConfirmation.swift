import Foundation

/// What the three send dialogs say about a line's warnings.
public protocol WarningConfirmation {
    /// Every warning id of the line, silenced or not: the channel checks them all.
    var acknowledged: [String] { get }
    /// The ones that made the dialog ask.
    var asking: [String] { get }
    var caution: LineCaution { get }
}

extension WarningConfirmation {
    /// False when sending means going ahead despite a warning or a caution.
    public var isPlain: Bool {
        asking.isEmpty && !caution.requiresConfirmation
    }

    /// The kinds «… y no volver a preguntar» turns off; empty hides that button. An id only the helper knows stays out.
    public var kindsToSilence: [RiskyRule] {
        asking.compactMap(RiskyRule.init(rawValue:))
    }

    /// The warnings that ask, then the silenced ones under their own heading.
    public var warningLines: [String] {
        let silenced = acknowledged.filter { !asking.contains($0) }
        let information = silenced.isEmpty ? [] : [CommandWarningText.silencedHeading] + silenced.map(Self.line)
        return asking.map(Self.line) + information
    }

    /// Nil when there is no button to explain.
    public var silencingNote: String? {
        kindsToSilence.isEmpty ? nil : CommandWarningText.silencingNote(kindsToSilence)
    }

    /// Another window turned off the kinds that opened this dialog, and nothing else asks.
    fileprivate var warningsWereJustSilenced: Bool {
        isPlain && !acknowledged.isEmpty
    }

    private static func line(_ id: String) -> String {
        guard let rule = RiskyRule(rawValue: id) else { return "• " + id }
        return "• " + AppLanguage.current.labelled(rule.title, rule.explanation)
    }
}

extension CommandConfirmation: WarningConfirmation {
    public enum Headline: Hashable, Sendable {
        case noChange, rewrite, warnings, caution
    }

    /// `repeatsWithoutChange`: the last two outputs pasted for this command are equal.
    public func mainReason(repeatsWithoutChange: Bool) -> Headline {
        if repeatsWithoutChange, CommandBatchGate.isOnlyReason(self) { return .noChange }
        if isRewrite { return .rewrite }
        return asking.isEmpty && !warningsWereJustSilenced ? .caution : .warnings
    }
}

extension KeyboardConfirmation: WarningConfirmation {
    public enum Headline: Hashable, Sendable {
        case warnings, caution, afterPartialTyping, retype, optionChords
    }

    public var mainReason: Headline {
        if causes.contains(.warnings) { return .warnings }
        if caution.requiresConfirmation { return .caution }
        if causes.contains(.afterPartialTyping) { return .afterPartialTyping }
        if causes.isEmpty, warningsWereJustSilenced { return .warnings }
        let typedBefore: Set<Prompt> = [.retype, .helperAlreadyTyped, .helperMayHaveTyped]
        return typedBefore.isDisjoint(with: causes) ? .optionChords : .retype
    }
}

extension ClipboardConfirmation: WarningConfirmation {
    public enum Headline: Hashable, Sendable {
        case warnings, caution, copy
    }

    public var mainReason: Headline {
        if causes.contains(.warnings) { return .warnings }
        return caution.requiresConfirmation ? .caution : .copy
    }
}
