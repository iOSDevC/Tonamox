import Foundation

/// What one reply used: a plain mirror of TonamoxCore's `ProcessUsage` and `SystemMemoryReading`, which the Kit cannot
/// import. Sampled around the reply, never around the load.
public struct ProbeResources: Codable, Hashable, Sendable {
    /// Of the whole app.
    public var cpuSeconds: Double?
    /// Pages of mapped files, without the direct reads of an expert cache. Nil while iOS had counted none.
    public var mappedReadBytes: Int?
    /// The storage test's last answer to whether iOS counts those pages; nil when it was never run.
    public var pagesVerified: Bool?
    /// Prompt bytes that did not go through the model again.
    public var cachedPromptBytes: Int?
    public var availableBytesAtStart: Int?
    public var availableBytesAtEnd: Int?
    /// Of the whole iPhone.
    public var freeBytesAtStart: Int?
    /// Of the whole iPhone.
    public var freeBytesAtEnd: Int?
    /// Of the whole iPhone.
    public var wiredBytesAtStart: Int?
    /// Of the whole iPhone.
    public var wiredBytesAtEnd: Int?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case cpuSeconds, mappedReadBytes, pagesVerified, cachedPromptBytes, availableBytesAtStart, availableBytesAtEnd
        case freeBytesAtStart, freeBytesAtEnd, wiredBytesAtStart, wiredBytesAtEnd
    }

    /// A damaged figure is lost alone.
    public init(from decoder: any Decoder) throws {
        let field = LenientFields(container: try decoder.container(keyedBy: CodingKeys.self))
        cpuSeconds = field(.cpuSeconds)
        mappedReadBytes = field(.mappedReadBytes)
        pagesVerified = field(.pagesVerified)
        cachedPromptBytes = field(.cachedPromptBytes)
        availableBytesAtStart = field(.availableBytesAtStart)
        availableBytesAtEnd = field(.availableBytesAtEnd)
        freeBytesAtStart = field(.freeBytesAtStart)
        freeBytesAtEnd = field(.freeBytesAtEnd)
        wiredBytesAtStart = field(.wiredBytesAtStart)
        wiredBytesAtEnd = field(.wiredBytesAtEnd)
    }
}
