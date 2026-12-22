import Foundation
import NaturalLanguage
import TonamoxCore

/// Cosine distance between a fixed-language sentence embedding of the query and each candidate. A seam so tests
/// can run without the OS embedding.
protocol SentenceDistance: Sendable {
    /// Nil when this Mac has no sentence embedding for `language`.
    func isAvailable(_ language: NLLanguage) -> Bool
    func distance(_ query: String, _ candidate: String, language: NLLanguage) -> Double?
}

struct NLSentenceDistance: SentenceDistance {
    func isAvailable(_ language: NLLanguage) -> Bool {
        NLEmbeddingTool().dimension(for: language) != nil
    }

    func distance(_ query: String, _ candidate: String, language: NLLanguage) -> Double? {
        NLEmbeddingTool().distance(query, candidate, language: language)
    }
}

/// `text_similarity`: ranks texts, or the text files under a path, by closeness to a query.
struct TextSimilarityTool: MCPTool {
    private struct Candidate {
        /// Root-relative path, or nil for an entry of `texts`.
        let path: SandboxPath?
        let index: Int
        let text: String
    }

    private enum Collected {
        case candidates([Candidate])
        case refused(ToolCallResult)
    }

    private struct Ranked {
        let entry: Candidate
        let distance: Double
    }

    static let snippetCharacters = 300

    let files: FileSandbox
    let limits: BatchLimits
    let embedding: any SentenceDistance
    let abandoned: AbandonedWork

    init(files: FileSandbox, limits: BatchLimits = .standard, embedding: any SentenceDistance = NLSentenceDistance(),
         abandoned: AbandonedWork = .shared) {
        self.files = files
        self.limits = limits
        self.embedding = embedding
        self.abandoned = abandoned
    }

    var descriptor: ToolDescriptor {
        ToolDescriptor(
            name: "text_similarity", title: "On-device text similarity",
            summary: "Rank texts, or the UTF-8 text files in a file or directory under the server's root, by "
                + "semantic closeness to a query, with Apple NaturalLanguage sentence embeddings on this Mac. "
                + "Pass exactly one of texts or path. Smaller distance means closer.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "query": .object(["type": .string("string"), "minLength": .int(1), "maxLength": .int(2_000)]),
                    "texts": .object(["type": .string("array"), "maxItems": .int(200),
                                      "items": .object(["type": .string("string")])]),
                    "path": .object(["type": .string("string"), "minLength": .int(1), "maxLength": .int(1_024)]),
                    "recursive": .object(["type": .string("boolean")]),
                    "language": .object(["type": .string("string"), "minLength": .int(2), "maxLength": .int(16),
                                         "description": .string("BCP-47 code; default en.")]),
                    "top_k": .object(["type": .string("integer"), "minimum": .int(1), "maximum": .int(50)]),
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false),
            ]))
    }

    func call(arguments: [String: JSONValue]) async -> ToolCallResult {
        guard !abandoned.isFull else { return AbandonedWork.busyResult }
        let query = arguments["query"]?.stringValue ?? ""
        let language = NLLanguage(rawValue: arguments["language"]?.stringValue ?? "en")
        let topK: Int
        if case .int(let value)? = arguments["top_k"] { topK = Int(value) } else { topK = 10 }
        guard (arguments["texts"] == nil) != (arguments["path"] == nil) else {
            return .failure("Pass exactly one of texts or path.")
        }
        guard embedding.isAvailable(language) else {
            return .failure("No sentence embedding is available on this Mac for the requested language.")
        }
        var output = BatchOutput(tool: descriptor.name, characterCap: limits.characterCap)
        let candidates: [Candidate]
        switch collect(arguments, output: &output) {
        case .candidates(let collected): candidates = collected
        case .refused(let failure): return failure
        }
        let progress = BatchProgress(output)
        let text = await DeadlineRace.run(
            limit: limits.hardDeadline, abandoned: abandoned,
            work: { await self.rank(candidates, query: query, language: language, topK: topK, progress: progress) },
            onTimeout: { progress.sealForHardDeadline() })
        return ToolCallResult(text: text)
    }

    private func collect(_ arguments: [String: JSONValue], output: inout BatchOutput)
        -> Collected {
        if case .array(let texts)? = arguments["texts"] {
            let strings = texts.compactMap(\.stringValue)
            guard strings.reduce(0, { $0 + $1.utf8.count }) <= limits.maxTextsBytes else {
                return .refused(.failure("texts are over \(limits.maxTextsBytes) bytes in total."))
            }
            return .candidates(strings.enumerated().map { Candidate(path: nil, index: $0.offset, text: $0.element) })
        }
        let targets: [SandboxPath]
        do throws(PathRefusal) {
            switch try files.resolve(arguments["path"]?.stringValue ?? "") {
            case .file(let file):
                targets = [file]
            case .directory(let directory):
                let listing = try files.list(directory, recursive: arguments["recursive"] == .bool(true),
                                             maxDepth: limits.maxDepth, maxEntries: limits.maxWalkEntries)
                listing.skipped.forEach { output.skip($0) }
                output.status["hidden_skipped"] = .int(Int64(listing.hiddenCount))
                if listing.truncated { output.status["walk_truncated"] = .bool(true) }
                targets = listing.files
            }
        } catch {
            return .refused(.failure("Refused: \(error.message)."))
        }
        if targets.count > limits.maxTextFiles { output.status["files_not_read"] = .int(Int64(targets.count - limits.maxTextFiles)) }
        return .candidates(targets.prefix(limits.maxTextFiles).enumerated().compactMap { offset, path in
            readText(path, index: offset, output: &output)
        })
    }

    private func readText(_ path: SandboxPath, index: Int, output: inout BatchOutput) -> Candidate? {
        do throws(PathRefusal) {
            let bytes = try files.read(path, cap: limits.maxTextFileBytes)
            guard let text = FileKind.plainText(bytes) else {
                output.skip(SkippedEntry(path: path, reason: "not UTF-8 text"))
                return nil
            }
            // Key files outside the name list (.p8 under another name, keys pasted into notes) are text too.
            guard !FileKind.holdsPrivateKey(text) else {
                output.skip(SkippedEntry(path: path, reason: "holds a private key"))
                return nil
            }
            return Candidate(path: path, index: index, text: text)
        } catch {
            output.skip(SkippedEntry(path: path, reason: error.message))
            return nil
        }
    }

    private func rank(_ candidates: [Candidate], query: String, language: NLLanguage, topK: Int,
                      progress: BatchProgress) async -> String {
        let clock = BatchClock(softDeadline: limits.softDeadline)
        var ranked: [Ranked] = []
        var truncatedCount = 0
        var compared = 0
        for candidate in candidates {
            if Task.isCancelled || clock.pastSoftDeadline { break }
            if candidate.text.count > limits.embeddedCharacters { truncatedCount += 1 }
            compared += 1
            if let scored = score(candidate, query: query, language: language) { ranked.append(scored) }
        }
        let best = ranked.sorted { ($0.distance, $0.entry.index) < ($1.distance, $1.entry.index) }.prefix(topK)
        let stoppedEarly = compared < candidates.count
        progress.update { output in
            for (rank, entry) in best.enumerated() {
                guard append(entry, rank: rank + 1, to: &output) else { break }
            }
            output.status["candidates"] = .int(Int64(candidates.count))
            output.status["compared"] = .int(Int64(compared))
            output.status["truncated_to_characters"] = .int(Int64(limits.embeddedCharacters))
            output.status["truncated_count"] = .int(Int64(truncatedCount))
            if stoppedEarly { output.status["stopped"] = .string("deadline") }
        }
        return progress.render()
    }

    private func score(_ candidate: Candidate, query: String, language: NLLanguage) -> Ranked? {
        let embedded = String(candidate.text.prefix(limits.embeddedCharacters))
        return embedding.distance(query, embedded, language: language).map { Ranked(entry: candidate, distance: $0) }
    }

    /// False once the output cap is reached.
    private func append(_ ranked: Ranked, rank: Int, to output: inout BatchOutput) -> Bool {
        let candidate = ranked.entry
        var extra = [(name: "rank", value: String(rank)), (name: "distance", value: String(format: "%.4f", ranked.distance))]
        if candidate.path == nil { extra.append((name: "index", value: String(candidate.index))) }
        let snippet = String(candidate.text.prefix(Self.snippetCharacters))
        return output.append(snippet, path: candidate.path?.display ?? "", extra: extra) != .full
    }
}
