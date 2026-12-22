import Foundation

// MARK: - GGUFResidentLayout

/// The KV position of the first token at each special token of the text the cache holds.
///
/// The cache holds the tokens the model sampled for its replies, which can differ from a fresh tokenization of the
/// same text, so a byte offset cannot be turned into a KV position by tokenizing again. The engine records a mark
/// where it knows both: before each special token it prefills, and before each sampled token whose piece is a special
/// token's text.
struct GGUFResidentLayout: Sendable, Equatable {
    struct Mark: Sendable, Equatable {
        /// UTF-8 offset in the resident text.
        let byte: Int
        /// Tokens in the cache before that offset.
        let position: Int32
    }

    /// Ascending in both `byte` and `position`.
    private(set) var marks: [Mark] = []

    /// Records that the token at KV `position` starts at `byte`. A mark that does not move forward in both is ignored:
    /// a gap in the record only costs reuse, a wrong mark would corrupt the cache.
    mutating func mark(byte: Int, position: Int32) {
        guard byte >= 0, position >= 0 else { return }
        if let last = marks.last, byte <= last.byte || position <= last.position { return }
        marks.append(Mark(byte: byte, position: position))
    }

    /// The KV position recorded at `byte`, if any.
    func position(atByte byte: Int) -> Int32? {
        var low = 0
        var high = marks.count
        while low < high {
            let middle = (low + high) / 2
            if marks[middle].byte < byte { low = middle + 1 } else { high = middle }
        }
        return low < marks.count && marks[low].byte == byte ? marks[low].position : nil
    }

    /// Drops the marks at or after `byte`, once the cache has been cut there.
    mutating func truncate(before byte: Int) {
        marks.removeAll { $0.byte >= byte }
    }

    mutating func removeAll() {
        marks.removeAll()
    }
}
