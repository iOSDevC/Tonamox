import Foundation
import LocalLLMClientLlama

// MARK: - GGUFResumableCache

/// The parts of a llama.cpp `Context` that resuming a prompt needs; tests use a scripted one.
protocol GGUFResumableCache: AnyObject {
    /// Tokens in the KV cache.
    var position: Int32 { get }
    /// Drops the cache from `start` on; `false` with nothing changed when the memory cannot.
    func removeCache(from start: Int32) -> Bool
    func decode(text: String) throws
}

/// What a turn core needs from a llama.cpp `Context`: the resumable cache, its resets, and its sampled pieces.
protocol GGUFTurnCache: GGUFResumableCache {
    associatedtype Pieces: AsyncIteratorProtocol where Pieces.Element == String
    /// Empties the KV cache; a token still queued in the batch stays queued.
    func clear()
    /// Decodes the tokens queued in the batch.
    @discardableResult func decode() throws -> Int32
    /// Starts the sampler over: no penalties, a grammar at its root, a fixed seed from its start.
    func resetSampling()
    /// The values the next samples use. Throws, with the old ones in place, when it cannot change them.
    func setSampling(temperature: Float, topP: Float) throws
    /// Samples from the last logits; each piece's token is queued at ``position`` until the next call decodes it.
    func pieces() -> Pieces
}

extension LocalLLMClientLlama.Context: GGUFTurnCache {
    func pieces() -> LocalLLMClientLlama.TokenGenerator {
        LocalLLMClientLlama.Generator(context: self).makeAsyncIterator()
    }
}

// MARK: - GGUFResidentTrack

/// The KV cache's text as the engine decodes it: where the next text starts, and the marks
/// (``GGUFResidentLayout``) that let a later prompt keep part of the cache (``GGUFPromptReuse/resume(of:after:layout:)``).
struct GGUFResidentTrack: Sendable {
    let reuse: GGUFPromptReuse
    private(set) var layout = GGUFResidentLayout()
    /// UTF-8 bytes of resident text decoded so far.
    private(set) var byte = 0
    private let boundaryPieces: Set<String>
    /// Whether marks are kept, and prompts split for them. Off for a memory that cannot be cut: there each split costs
    /// a decode and no mark is ever used. It outlives ``reset()``, since every context of the model has that memory.
    private(set) var keepsMarks: Bool

    /// Special tokens marked per decoded text, counted from its end. Each mark splits the decode, and so costs one
    /// more `llama_decode`; the end of a prompt is where a regenerated or edited turn diverges. A text that starts
    /// with a special token also gets that start marked, which costs no split.
    static let markedTail = 8

    init(reuse: GGUFPromptReuse) {
        self.reuse = reuse
        boundaryPieces = Set(reuse.boundaries)
        keepsMarks = reuse.tail != .fixed
    }

    /// The cache was emptied.
    mutating func reset() {
        layout.removeAll()
        byte = 0
    }

    /// Decodes `text` after what the cache holds. `marking` splits it before each of its last ``markedTail`` special
    /// tokens so their KV positions can be marked; otherwise, or without ``keepsMarks``, it is one decode, as llama.cpp
    /// batches a whole prompt.
    /// A throw leaves the cache and the track out of step: reset both.
    mutating func decode(_ text: String, into cache: some GGUFResumableCache, marking: Bool = true) throws {
        let bytes = Array(text.utf8)
        var from = 0
        for start in marking && keepsMarks ? markedStarts(in: text) : [] {
            if start > from { try cache.decode(text: Self.text(bytes[from..<start])) }
            layout.mark(byte: byte + start, position: cache.position)
            from = start
        }
        if from < bytes.count { try cache.decode(text: Self.text(bytes[from...])) }
        byte += bytes.count
    }

    /// A sampled piece; its token sits at KV `position`. Only a piece that is exactly a special token's text is
    /// marked: a piece that also holds bytes left over from an earlier token does not start at its token.
    mutating func sampled(_ piece: String, at position: Int32) {
        if keepsMarks, boundaryPieces.contains(piece) { layout.mark(byte: byte, position: position) }
        byte += piece.utf8.count
    }

    /// Keeps as much of the cache as `prompt` shares with `resident` (``GGUFPromptReuse/resume(of:after:layout:)``)
    /// and decodes the rest. Returns the prompt bytes kept; `nil` when nothing could be kept or a step failed, and
    /// then the cache must be reset.
    mutating func resumed(_ prompt: String, after resident: String, in cache: some GGUFResumableCache) -> Int? {
        // A track that did not follow every byte of `resident` has marks that may not match it.
        guard byte == resident.utf8.count,
              let resume = reuse.resume(of: prompt, after: resident, layout: layout) else { return nil }
        if let dropFrom = resume.dropFrom {
            guard cache.removeCache(from: dropFrom) else {
                if reuse.tail == .removable { keepsMarks = false }
                return nil
            }
            layout.truncate(before: resume.keptBytes)
        }
        byte = resume.keptBytes
        do {
            try decode(resume.suffix, into: cache)
        } catch {
            return nil
        }
        return resume.keptBytes
    }

    /// The last ``markedTail`` special-token starts, after the text's own start when it is one. Vocabularies that
    /// mark ordinary pieces as user-defined can put all of the last ones inside the newest message.
    private func markedStarts(in text: String) -> [Int] {
        let starts = reuse.boundaryStarts(in: text)
        let tail = Array(starts.suffix(Self.markedTail))
        guard starts.first == 0, tail.first != 0 else { return tail }
        return [0] + tail
    }

    private static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes, as: UTF8.self)
    }
}
