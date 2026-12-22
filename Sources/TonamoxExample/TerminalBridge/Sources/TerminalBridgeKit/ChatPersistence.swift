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
    /// The MLX path writes a temporary JPEG, so a temporary chat takes no image.
    public var allowsImageAttach: Bool { self != .temporary }
    /// An export is a file under the temporary directory.
    public var allowsExport: Bool { self != .temporary }
}
