import Foundation

/// The file llama.cpp writes with the experts each reply looks up.
public enum ExpertTraceRules {
    /// The engine sets no limit of its own.
    public static let limitBytes = 64 << 20
    private static let mark = Data("MCT1".utf8)

    public static func isTrace(_ head: Data) -> Bool {
        head.prefix(mark.count) == mark
    }

    /// False when the file shrank between two replies: the engine started it again and lost what came before.
    public static func isIntact(sizes: [Int]) -> Bool {
        zip(sizes, sizes.dropFirst()).allSatisfy { $0 <= $1 }
    }
}

/// Whether unloading for a memory warning gives the iPhone enough back.
public enum MemoryDropRule {
    /// 0.3 GiB.
    public static let limitBytes = 3 * (1 << 30) / 10
    /// llama.cpp can keep GPU memory wired for 3 minutes after its last use.
    static let delay: Duration = .seconds(240)

    /// Nil without both figures.
    public static func isReached(_ entry: MemoryEventEntry) -> Bool? {
        entry.wiredDropBytes(after: delay).map { $0 >= limitBytes }
    }
}
