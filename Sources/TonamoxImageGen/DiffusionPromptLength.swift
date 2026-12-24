import Foundation
import Synchronization
#if canImport(StableDiffusion)
@preconcurrency import StableDiffusion
#endif

/// How much of a prompt the text encoder reads. Both counts include the start and end tokens.
public struct DiffusionPromptLength: Sendable, Equatable {
    /// What the whole prompt takes.
    public let tokens: Int
    /// CLIP's input length: 77.
    public let limit: Int

    /// The end of the prompt is ignored.
    public var isTruncated: Bool { tokens > limit }

    /// A length measured elsewhere, for example for a preview.
    public init(tokens: Int, limit: Int) {
        self.tokens = tokens
        self.limit = limit
    }
}

extension CoreMLDiffusionModel {
    static let promptTokenLimit = 77

    /// Counts `prompt` with this model's own vocabulary, exactly as the pipeline does. `nil` while the vocabulary is
    /// not on disk or can't be read, and on visionOS.
    ///
    /// Blocks: the first call for a model parses its vocabulary, which takes a noticeable fraction of a second, and
    /// later ones reuse it. While the user types, call it from a detached task, not on the main actor.
    public func promptLength(of prompt: String) -> DiffusionPromptLength? {
        promptLength(of: prompt, at: resourcesDirectory)
    }

    func promptLength(of prompt: String, at directory: URL) -> DiffusionPromptLength? {
        #if canImport(StableDiffusion)
        guard let vocabulary = PromptVocabulary.cached(at: directory, revision: revision) else { return nil }
        return DiffusionPromptLength(tokens: vocabulary.tokenCount(of: prompt), limit: Self.promptTokenLimit)
        #else
        return nil
        #endif
    }
}

#if canImport(StableDiffusion)
/// A model's tokenizer. Unchecked because `BPETokenizer` only holds constant dictionaries but is not marked Sendable.
struct PromptVocabulary: @unchecked Sendable {
    private struct Entry {
        let source: String
        let vocabulary: PromptVocabulary
    }

    /// Only the last model used: a vocabulary is a few megabytes in memory.
    private static let last = Mutex<Entry?>(nil)

    private let tokenizer: BPETokenizer

    /// `nil` when a file is missing or damaged.
    init?(directory: URL) {
        let vocabularyFile = directory.appending(path: "vocab.json")
        // BPETokenizer force-unwraps this read, so a damaged file would end the process.
        guard let data = try? Data(contentsOf: vocabularyFile),
              (try? JSONDecoder().decode([String: Int].self, from: data)) != nil,
              let loaded = try? BPETokenizer(mergesAt: directory.appending(path: "merges.txt"),
                                             vocabularyAt: vocabularyFile) else { return nil }
        tokenizer = loaded
    }

    /// The vocabulary in `directory`, read once per folder and revision while its files are there.
    static func cached(at directory: URL, revision: String) -> PromptVocabulary? {
        guard CoreMLDiffusionLayout.tokenizerFiles.allSatisfy({
            FileManager.default.fileExists(atPath: directory.appending(path: $0).path)
        }) else { return nil }
        let source = "\(revision) \(directory.standardizedFileURL.path)"
        return last.withLock { entry in
            if let entry, entry.source == source { return entry.vocabulary }
            guard let vocabulary = PromptVocabulary(directory: directory) else { return nil }
            entry = Entry(source: source, vocabulary: vocabulary)
            return vocabulary
        }
    }

    /// Start and end tokens included.
    func tokenCount(of prompt: String) -> Int {
        tokenizer.tokenize(input: prompt).tokens.count
    }
}
#endif
