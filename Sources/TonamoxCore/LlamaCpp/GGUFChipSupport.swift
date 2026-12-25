import Foundation
import LocalLLMClientLlama

// MARK: - UnsupportedGGUFChipError

/// The device's chip cannot run the bundled llama.cpp, so no GGUF model loads or downloads on it: every iPhone
/// or iPad chip before the A13. Thrown before anything is downloaded or loaded. A separate type rather than a
/// ``TonamoxError`` case, like ``IncompatibleGGUFError``, so exhaustive switches over ``TonamoxError`` keep compiling.
public struct UnsupportedGGUFChipError: LocalizedError, Equatable, Sendable {
    public init() {}

    public var errorDescription: String? { FindingFact.ggufNeedsNewerChipDetail }
}

// MARK: - GGUFChipSupport

/// Whether this device's chip runs GGUF models: the one place Core decides it, as ``HardwareProfile/runsGGUF``.
package enum GGUFChipSupport {
    /// Replaces the chip's reading for the current task (tests stand in for an older chip).
    @TaskLocal package static var isAvailableOverride: Bool?

    package static var isAvailable: Bool { isAvailableOverride ?? DotProductInstruction.current.isAvailable }

    /// Throws ``UnsupportedGGUFChipError`` for a GGUF `model` on a chip that cannot run it.
    package static func require(for model: Model) throws {
        guard model.format != .gguf || isAvailable else { throw UnsupportedGGUFChipError() }
    }
}
