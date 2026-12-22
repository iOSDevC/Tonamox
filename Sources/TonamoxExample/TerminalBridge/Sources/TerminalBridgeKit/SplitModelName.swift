import Foundation

/// One part of a split GGUF, `<prefix>-00001-of-00002.gguf`: TonamoxCore's `GGUFSplitName`, which the Kit cannot import.
/// Both test suites pin the same cases.
struct SplitModelName: Equatable {
    let prefix: String
    /// 1-based position in the set.
    let index: Int
    let total: Int

    private static let maxParts = 256
    /// `-00001-of-00002.gguf`
    private static let suffixLength = 20

    init?(_ filename: String) {
        let bytes = Array(filename.utf8)
        let stem = bytes.dropLast(Self.suffixLength)
        let suffix = Array(bytes.suffix(Self.suffixLength))
        guard let last = stem.last, last != UInt8(ascii: "/"), suffix[0] == UInt8(ascii: "-"),
              suffix[6..<10].elementsEqual("-of-".utf8), suffix[15...].elementsEqual(".gguf".utf8),
              let index = Self.number(suffix[1..<6]), let total = Self.number(suffix[10..<15]),
              (2...Self.maxParts).contains(total), (1...total).contains(index) else { return nil }
        prefix = String(decoding: stem, as: UTF8.self)
        self.index = index
        self.total = total
    }

    /// Every part's name, in index order.
    var allParts: [String] {
        (1...total).map { prefix + String(format: "-%05d-of-%05d.gguf", $0, total) }
    }

    /// `Int(_:)` would also take a sign.
    private static func number(_ digits: ArraySlice<UInt8>) -> Int? {
        digits.reduce(0 as Int?) { value, digit in
            guard let value, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(digit) else { return nil }
            return value * 10 + Int(digit - UInt8(ascii: "0"))
        }
    }
}
