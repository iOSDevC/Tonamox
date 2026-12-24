import Foundation

// MARK: - GGUFCacheTail

/// Whether a model's llama.cpp memory can drop the end of its cache (``GGUFResumableCache/removeCache(from:)``).
enum GGUFCacheTail: Sendable, Equatable {
    /// Attention only: it always can, so a refusal means recurrent state in an architecture not listed as such.
    case removable
    /// A sliding window refuses a cut it has moved past and can accept the next one. Also an unlisted architecture
    /// with both a window and recurrent state, and an unknown one: their refusals cannot be told apart.
    case windowed
    /// Recurrent state, alone or beside attention: it never can.
    case fixed

    init(architecture: String?, slidingWindow: Int?) {
        guard let architecture else {
            self = .windowed
            return
        }
        if PinnedRuntimes.llamaCppRecurrentStateArchitectures.contains(architecture) {
            self = .fixed
        } else if let slidingWindow {
            self = slidingWindow > 0 ? .windowed : .removable
        } else {
            let hasDefault = PinnedRuntimes.llamaCppDefaultWindowArchitectures.contains(architecture)
            self = hasDefault ? .windowed : .removable
        }
    }
}

// MARK: - GGUFPromptReuse

/// Whether a turn can keep the KV cache the turn before left: its prompt must start with exactly the text the cache
/// holds, byte for byte, and go on with a special token.
///
/// llama.cpp's tokenizer splits the text on special tokens before anything else, so text that starts with one
/// tokenizes the same on its own as at the end of the whole prompt. The cache holds the tokens the model sampled for
/// its reply, which can differ from a fresh tokenization of the same text: a reused turn continues from the model's
/// own generation, which a full prefill would re-tokenize.
struct GGUFPromptReuse: Sendable, Equatable {
    /// Texts of the vocabulary's special tokens (``GGUFChatMetadata/controlTokenTexts``); empty never reuses.
    let boundaries: [String]
    let tail: GGUFCacheTail

    init(boundaries: [String], tail: GGUFCacheTail = .removable) {
        self.boundaries = boundaries.filter { !$0.isEmpty }
        self.tail = tail
    }

    /// `nil` metadata, a header that could not be read, never reuses.
    init(metadata: GGUFChatMetadata?) {
        self.init(boundaries: metadata?.controlTokenTexts ?? [],
                  tail: GGUFCacheTail(architecture: metadata?.architecture, slidingWindow: metadata?.slidingWindow))
    }

    /// The part of `prompt` still to decode when the cache holds `resident`; `nil` when the cache cannot be kept.
    func suffix(of prompt: String, after resident: String) -> String? {
        let held = resident.utf8
        let full = prompt.utf8
        guard !held.isEmpty, full.count > held.count, full.starts(with: held) else { return nil }
        let rest = full.dropFirst(held.count)
        guard boundaries.contains(where: { rest.starts(with: $0.utf8) }) else { return nil }
        return String(decoding: rest, as: UTF8.self)
    }
}

// MARK: - Resume from the first change

extension GGUFPromptReuse {
    /// What to keep of the cache and what to decode after it.
    struct Resume: Sendable, Equatable {
        /// UTF-8 bytes of the prompt the kept cache already holds.
        let keptBytes: Int
        /// KV position to drop the cache from before decoding; `nil` keeps the whole cache.
        let dropFrom: Int32?
        /// The part of the prompt still to decode; it starts with a special token.
        let suffix: String
    }

    /// The longest part of the cache that `prompt` can keep. An exact continuation of `resident` keeps it whole
    /// (``suffix(of:after:)``); otherwise the cache is cut at the last marked special token both texts share, so the
    /// tokens before the cut are the ones the cache holds and the rest tokenizes on its own. `nil` keeps nothing.
    func resume(of prompt: String, after resident: String, layout: GGUFResidentLayout) -> Resume? {
        if let suffix = suffix(of: prompt, after: resident) {
            return Resume(keptBytes: resident.utf8.count, dropFrom: nil, suffix: suffix)
        }
        let full = Array(prompt.utf8)
        let shared = zip(full, resident.utf8).prefix { $0 == $1 }.count
        let cut = layout.marks.last { mark in
            mark.byte > 0 && mark.byte <= shared && startsWithBoundary(full[mark.byte...])
        }
        guard let cut else { return nil }
        return Resume(keptBytes: cut.byte, dropFrom: cut.position,
                      suffix: String(decoding: full[cut.byte...], as: UTF8.self))
    }

    /// UTF-8 offsets where llama.cpp's tokenizer finds a special token in `text`, ascending. It splits on the longest
    /// texts first, so a shorter text inside a longer one's match is not a start.
    func boundaryStarts(in text: String) -> [Int] {
        let bytes = Array(text.utf8)
        // Priority order of llama.cpp's split: longest first, ties in the order given.
        let ordered = boundaries.enumerated().sorted {
            ($1.element.utf8.count, $0.offset) < ($0.element.utf8.count, $1.offset)
        }
        var seen = Set<[UInt8]>()
        let needles = ordered.map { Array($0.element.utf8) }.filter { seen.insert($0).inserted }
        let lexical = needles.indices.sorted { needles[$0].lexicographicallyPrecedes(needles[$1]) }
        var matches: [(priority: Int, start: Int)] = []
        for start in bytes.indices {
            Self.collectMatches(at: start, in: bytes, needles: needles, lexical: lexical, into: &matches)
        }
        // Replaying the matches by priority and offset gives the same result as one split pass per needle: a match is
        // taken only if none of its bytes went to an earlier one.
        matches.sort { ($0.priority, $0.start) < ($1.priority, $1.start) }
        var taken = [Bool](repeating: false, count: bytes.count)
        var starts: [Int] = []
        for match in matches {
            let span = match.start..<(match.start + needles[match.priority].count)
            guard !taken[span].contains(true) else { continue }
            taken.replaceSubrange(span, with: repeatElement(true, count: span.count))
            starts.append(match.start)
        }
        return starts.sorted()
    }

    /// Every needle that starts at `start`, found by narrowing the lexically sorted needles one byte at a time.
    private static func collectMatches(at start: Int, in bytes: [UInt8], needles: [[UInt8]], lexical: [Int],
                                       into matches: inout [(priority: Int, start: Int)]) {
        var low = 0
        var high = lexical.count
        var depth = 0
        while low < high {
            // Needles in low..<high share `depth` bytes with the text; one of exactly that length sorts first.
            if needles[lexical[low]].count == depth {
                matches.append((priority: lexical[low], start: start))
                low += 1
            }
            guard start + depth < bytes.count else { return }
            let byte = bytes[start + depth]
            low = partition(low, high) { needles[lexical[$0]][depth] >= byte }
            high = partition(low, high) { needles[lexical[$0]][depth] > byte }
            depth += 1
        }
    }

    /// The first index in `low..<high` where `isAfter` holds; it must be false then true across the range.
    private static func partition(_ low: Int, _ high: Int, where isAfter: (Int) -> Bool) -> Int {
        var low = low
        var high = high
        while low < high {
            let middle = low + (high - low) / 2
            if isAfter(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    private func startsWithBoundary(_ bytes: ArraySlice<UInt8>) -> Bool {
        boundaries.contains { bytes.starts(with: $0.utf8) }
    }
}
