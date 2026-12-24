import Foundation

/// Whether a chat session is written to the device, and what it may do because of that.
public enum ChatPersistence: Hashable, Sendable {
    case persistent
    /// Never written: no file, no index row, no image temp file, no export.
    case temporary
    /// Test Mode turns are graded practice, never history.
    case testMode

    /// A temporary chat stays temporary when Test Mode is on.
    public init(isTemporary: Bool, isTestModeOn: Bool) {
        if isTemporary {
            self = .temporary
        } else {
            self = isTestModeOn ? .testMode : .persistent
        }
    }

    public var allowsSaving: Bool { self == .persistent }
    /// A temporary chat takes no image yet; the engines keep it in memory.
    public var allowsImageAttach: Bool { self != .temporary }
    /// An export is a file under the temporary directory.
    public var allowsExport: Bool { self != .temporary }
}
