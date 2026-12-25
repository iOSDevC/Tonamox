import Foundation

/// Answers "will Tonamox, with its pinned runtimes, load and run this Hugging Face repo on this device — and if
/// not, why". It reads the repo listing, `config.json`, the safetensors weight map and, through HTTP Range reads,
/// the first megabytes of a GGUF file or a single safetensors file; nothing is downloaded in full.
///
/// ```swift
/// let checker = ModelCompatibilityChecker()
/// let report = await checker.check("mlx-community/Qwen3.5-27B-4bit", on: .mac32GB)
/// print(report.status.label, report.headline)
/// ```
///
/// Network failures, 401/403, 404 and 429 become findings (verdict ``CompatibilityVerdict/unknown``), never throws.
public struct ModelCompatibilityChecker: Sendable {
    public let transport: URLSession
    public let authorizer: any DownloadAuthorizing
    /// Bytes read from the start of a GGUF file. The architecture keys come first; the tokenizer that follows
    /// may not fit, which only marks the header incomplete.
    public let ggufHeaderBytes: Int
    /// Bytes read, at most, from the start of a mixture-of-experts GGUF whose first read stopped before the tensor
    /// table: the expert footprint needs it (``ExpertRouting/expertSizeMB``). The read grows in two steps up to
    /// this cap; 0 never reads past ``ggufHeaderBytes``.
    public let expertTableBytes: Int
    public let requestTimeout: TimeInterval
    /// Fresh for every snapshot (``snapshot(of:ggufFile:)``).
    private var latch = RateLimitLatch()

    /// Unreferenced safetensors files whose headers are read to count their tensors.
    static let maxExtraHeaders = 4
    /// Shards whose headers are read to size a mixture of experts' tensors; larger repos keep the dense estimate.
    static let maxExpertHeaders = 64
    static let safetensorsProbeBytes = 256 << 10
    /// Split quants whose last part is read for a lookup table, smallest first; the rest count in full.
    static let maxLookupTableReads = 16
    static let lookupTableProbeBytes = 64 << 10
    /// The default ``ggufHeaderBytes``; also what is read from a local GGUF that llama.cpp failed to load.
    public static let defaultGGUFHeaderBytes = 4 << 20
    /// The default ``expertTableBytes``.
    public static let defaultExpertTableBytes = 48 << 20

    public init(transport: URLSession = .shared,
                authorizer: any DownloadAuthorizing = KeychainDownloadAuth(),
                ggufHeaderBytes: Int = ModelCompatibilityChecker.defaultGGUFHeaderBytes,
                expertTableBytes: Int = ModelCompatibilityChecker.defaultExpertTableBytes,
                requestTimeout: TimeInterval = 60) {
        self.transport = transport
        self.authorizer = authorizer
        self.ggufHeaderBytes = ggufHeaderBytes
        self.expertTableBytes = expertTableBytes
        self.requestTimeout = requestTimeout
    }

    /// Fetch and evaluate in one go. `ggufFile` picks the GGUF whose header is read (see ``snapshot(of:ggufFile:)``).
    public func check(_ repo: String, on target: DevicePreset = .thisDevice(),
                      ggufFile: String? = nil) async -> CompatibilityReport {
        CompatibilityEvaluator.evaluate(await snapshot(of: repo, ggufFile: ggufFile), on: target)
    }

    /// Fetch everything the rules need. Cache this and re-run ``CompatibilityEvaluator/evaluate(_:on:)`` to
    /// judge another device. `ggufFile`, when listed, is the GGUF whose header is read; otherwise the smallest
    /// whole top-level quant.
    ///
    /// After an HTTP 429 the remaining reads are skipped and the snapshot carries ``RepoSnapshot/rateLimitProblem``:
    /// do not cache it.
    public func snapshot(of repo: String, ggufFile: String? = nil) async -> RepoSnapshot {
        var reader = self
        reader.latch = RateLimitLatch()
        var snapshot = await reader.readSnapshot(of: repo, ggufFile: ggufFile)
        // Several reads treat a failure as "not known"; a 429 must not pass for that.
        if let limited = reader.latch.problem, snapshot.rateLimitProblem == nil { snapshot.problems.append(limited) }
        return snapshot
    }

    private func readSnapshot(of repo: String, ggufFile: String?) async -> RepoSnapshot {
        guard let repoID = Self.repoID(from: repo), let listingURL = Self.listingURL(repoID) else {
            return RepoSnapshot(repoID: repo, problems: [
                FetchProblem(subject: .repository, statusCode: nil, message: "Not a Hugging Face repository id: \(repo)",
                             reason: .invalidRepositoryID(repo)),
            ])
        }
        var snapshot = RepoSnapshot(repoID: repoID)
        let listingData: Data
        switch await get(listingURL, subject: .repository) {
        case .failure(let problem):
            snapshot.problems.append(problem)
            return snapshot
        case .success(let data):
            listingData = data
        }
        guard let listing = HFRepoInfo.parse(listingData) else {
            snapshot.problems.append(FetchProblem(subject: .repository, statusCode: nil,
                                                  message: "Unexpected repository listing format",
                                                  reason: .unexpectedListing))
            return snapshot
        }
        snapshot.listing = listing

        let topLevel = Set(listing.files.filter(\.isTopLevel).map(\.path))
        let sample = Self.headerSamplePath(in: listing.files, requested: ggufFile)
        let shippedSafetensors = listing.files.filter { $0.isSafetensors && $0.isTopLevel }.map(\.path)

        async let config = fileIfListed("config.json", in: topLevel, repoID: repoID, subject: .config)
        async let index = fileIfListed("model.safetensors.index.json", in: topLevel, repoID: repoID, subject: .weightIndex)
        async let gguf = ggufHeader(repoID: repoID, path: sample)

        var problems: [FetchProblem] = []
        let indexResult = await index
        snapshot.weightMap = Self.unwrap(indexResult, into: &problems).flatMap(RepoSnapshot.weightMap(fromIndexJSON:))
        let readsShippedHeaders = indexResult == nil || snapshot.isWeightMapStale
        async let shipped = mergedSafetensorsHeader(
            repoID: repoID, paths: readsShippedHeaders ? Array(shippedSafetensors.prefix(Self.maxExtraHeaders)) : [])
        snapshot.configuration = Self.unwrap(await config, into: &problems).flatMap(ModelConfigFacts.parse)
        let firstShard = snapshot.liveWeightMap.flatMap { Set($0.values).min() }
        let needsShardMetadata = CompatibilityRules.verdictDependsOnWeightMetadata(snapshot)
        async let shard = safetensorsHeader(repoID: repoID, path: needsShardMetadata ? firstShard : nil)

        snapshot.ggufMetadata = Self.unwrap(await gguf, into: &problems)
        snapshot.ggufSamplePath = sample
        if ggufFile == nil { await skipDraftHeadSample(&snapshot, repoID: repoID, files: listing.files, problems: &problems) }
        await readExpertTable(&snapshot, repoID: repoID)
        snapshot.lookupTableBytes = await lookupTableBytes(snapshot, repoID: repoID)
        snapshot.singleFileHeader = Self.unwrap(await shipped, into: &problems)
        snapshot.weightMetadata = Self.unwrap(await shard, into: &problems)?.metadata
        if let weightMap = snapshot.liveWeightMap {
            snapshot.extraTensorCounts = await extraTensorCounts(repoID: repoID, files: listing.files, weightMap: weightMap)
        }
        if (snapshot.configuration?.routedExperts ?? 0) > 1 {
            snapshot.tensorBytes = await expertTensorBytes(repoID: repoID, snapshot: snapshot,
                                                           shipped: readsShippedHeaders ? shippedSafetensors : [])
        }
        snapshot.problems = problems
        return snapshot
    }

    /// A draft head whose name did not give it away describes no model: read the next candidate's header instead,
    /// once, and remember the draft so it is not offered as a version. Two draft headers in a row mean a draft-only
    /// repo: every unnamed GGUF is then a draft.
    private func skipDraftHeadSample(_ snapshot: inout RepoSnapshot, repoID: String, files: [RepoFile],
                                     problems: inout [FetchProblem]) async {
        guard let draft = snapshot.ggufSamplePath else { return }
        let draftFiles = GGUFSplitName(draft)?.allParts ?? [draft]
        guard ModelArtifactClassifier.isDraftHead(snapshot.ggufMetadata),
              let next = Self.headerSamplePath(in: files.filter { !draftFiles.contains($0.path) }),
              ModelArtifactClassifier.nameKind(of: next) == nil else { return }
        switch await ggufHeader(repoID: repoID, path: next) {
        case .success(let header)?:
            if ModelArtifactClassifier.isDraftHead(header) {
                snapshot.draftHeadPaths = files.filter { $0.isGGUF && ModelArtifactClassifier.nameKind(of: $0.path) == nil }
                    .map(\.path)
                return
            }
            snapshot.draftHeadPaths = draftFiles
            snapshot.ggufMetadata = header
            snapshot.ggufSamplePath = next
        case .failure(let problem)?:
            problems.append(problem)
            snapshot.ggufMetadata = nil
        case nil:
            return
        }
    }

    /// A mixture of experts' tensor table, when the first read stopped before it: one read of a quarter of
    /// ``expertTableBytes``, then one of the whole cap. A failed read keeps the header already read.
    private func readExpertTable(_ snapshot: inout RepoSnapshot, repoID: String) async {
        guard let header = snapshot.ggufMetadata, (header.expertCount ?? 0) > 1, header.tensors == nil,
              let path = snapshot.ggufSamplePath, let url = Self.fileURL(repoID, path: path) else { return }
        let steps = [expertTableBytes / 4, expertTableBytes].filter { $0 > ggufHeaderBytes }
        for byteCount in steps {
            guard case .success(let data) = await readPrefix(url, byteCount: byteCount, subject: .ggufHeader),
                  let larger = try? GGUFHeaderParser.parse(data, readsTensorTable: true) else { return }
            if larger.tensors != nil {
                snapshot.ggufMetadata = larger
                return
            }
            if data.count < byteCount { return }
        }
    }

    /// The lookup table's size in each complete split whose last part holds nothing else, by group id. Reads only
    /// parts large enough to matter, for an architecture whose table llama.cpp leaves in the file.
    private func lookupTableBytes(_ snapshot: RepoSnapshot, repoID: String) async -> [String: Int64] {
        guard let files = snapshot.listing?.files, let architecture = snapshot.ggufMetadata?.architecture,
              PinnedRuntimes.llamaCppLazyTableArchitectures.contains(architecture) else { return [:] }
        let sizes = Dictionary(files.map { ($0.path, $0.sizeBytes ?? 0) }, uniquingKeysWith: { first, _ in first })
        let parts = GGUFQuantGroup.groups(in: files).filter { $0.isSplit && $0.isComplete }
            .compactMap { group in group.paths.last.map { (id: group.id, path: $0, size: sizes[$0] ?? 0) } }
            .filter { $0.size > PinnedRuntimes.llamaCppLazyTableThreshold }
            .prefix(Self.maxLookupTableReads)
        return await withTaskGroup(of: (String, Int64?).self) { group in
            for part in parts {
                group.addTask { await (part.id, lookupTableBytes(repoID: repoID, path: part.path, size: part.size)) }
            }
            return await group.reduce(into: [:]) { tables, item in tables[item.0] = item.1 }
        }
    }

    private func lookupTableBytes(repoID: String, path: String, size: Int64) async -> Int64? {
        guard let url = Self.fileURL(repoID, path: path),
              case .success(let data) = await readPrefix(url, byteCount: Self.lookupTableProbeBytes,
                                                         subject: .ggufHeader),
              let header = try? GGUFHeaderParser.parse(data, readsTensorTable: true), header.isLookupTableOnly
        else { return nil }
        return header.tensors?.tensorBytes(fileSize: UInt64(size))?[GGUFHeader.lookupTableTensor]
    }

    /// Every loaded tensor's size, for a mixture of experts' decode estimate. Reuses the shipped-file headers when
    /// they already cover every loaded file. `nil` (keep the dense estimate) when any header cannot be read.
    private func expertTensorBytes(repoID: String, snapshot: RepoSnapshot, shipped: [String]) async -> [String: Int64]? {
        let paths = snapshot.loadedSafetensorsPaths
        guard !paths.isEmpty, paths.count <= Self.maxExpertHeaders else { return nil }
        if let merged = snapshot.singleFileHeader, Set(paths).isSubset(of: shipped.prefix(Self.maxExtraHeaders)) {
            return merged.tensorBytes
        }
        guard case .success(let header)? = await mergedSafetensorsHeader(repoID: repoID, paths: paths) else { return nil }
        return header.tensorBytes
    }

    /// The GGUF whose header is read: `requested` (or its set's part 1) when listed, else a model candidate.
    /// Name-marked adapters, projectors and draft heads are read only when nothing else is, so their header can
    /// confirm or clear the name.
    static func headerSamplePath(in files: [RepoFile], requested: String? = nil) -> String? {
        if let requested, files.contains(where: { $0.path == requested }) {
            // Only part 1 of a split carries the model's metadata.
            let first = GGUFSplitName(requested)?.firstPart
            return files.first { $0.path == first }?.path ?? requested
        }
        let candidates = files.filter { ModelArtifactClassifier.nameKind(of: $0.path) == nil }
        // An importance matrix has no layers: it is the last file worth reading.
        let named = files.filter { ModelArtifactClassifier.nameKind(of: $0.path) != .auxiliary(.importanceMatrix) }
        return headerSample(in: GGUFQuantGroup.groups(in: candidates)) ?? headerSample(in: GGUFQuantGroup.groups(in: named))
            ?? headerSample(in: GGUFQuantGroup.groups(in: files))
    }

    /// The smallest whole top-level quant first: subfolders hold auxiliary GGUFs, and scaled from a larger sample the
    /// smaller quants' resident part would come out too low (``GGUFExpertSample``).
    static func headerSample(in groups: [GGUFQuantGroup]) -> String? {
        let dwarfs = GGUFQuantGroup.unlabelledDwarfs(in: groups)
        let whole = groups.filter { $0.isComplete && !dwarfs.contains($0.id) }
        return (whole.first { !$0.firstPath.contains("/") } ?? whole.first ?? groups.first)?.firstPath
    }

    private static func unwrap<T>(_ result: Result<T, FetchProblem>?, into problems: inout [FetchProblem]) -> T? {
        switch result {
        case .success(let value)?: return value
        case .failure(let problem)?: problems.append(problem); return nil
        case nil: return nil
        }
    }

    // MARK: Repo ids

    /// `owner/repo` from a bare id or a huggingface.co / hf.co URL; `nil` otherwise.
    public static func repoID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ref = HuggingFaceRepo.parse(trimmed) { return "\(ref.owner)/\(ref.repo)" }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy(isValidSegment) else { return nil }
        return trimmed
    }

    private static func isValidSegment(_ segment: Substring) -> Bool {
        !segment.isEmpty && segment != "." && segment != ".."
            && segment.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }

    static func listingURL(_ repoID: String) -> URL? {
        URL(string: "https://huggingface.co/api/models/\(repoID)?blobs=true")
    }

    static func fileURL(_ repoID: String, path: String) -> URL? {
        let parts = repoID.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        return HuggingFaceRepo.resolveURL(owner: parts[0], repo: parts[1], revision: "main", path: path)
    }

    // MARK: Fetching

    private func fileIfListed(_ path: String, in names: Set<String>, repoID: String,
                              subject: FetchedResource) async -> Result<Data, FetchProblem>? {
        guard names.contains(path), let url = Self.fileURL(repoID, path: path) else { return nil }
        return await get(url, subject: subject)
    }

    private func ggufHeader(repoID: String, path: String?) async -> Result<GGUFHeader, FetchProblem>? {
        guard let path, let url = Self.fileURL(repoID, path: path) else { return nil }
        switch await readPrefix(url, byteCount: ggufHeaderBytes, subject: .ggufHeader) {
        case .failure(let problem):
            return .failure(problem)
        case .success(let data):
            do {
                return .success(try GGUFHeaderParser.parse(data, readsTensorTable: true))
            } catch {
                return .failure(FetchProblem(subject: .ggufHeader, statusCode: nil,
                                             message: "\(path): \(error.localizedDescription)"))
            }
        }
    }

    private func safetensorsHeader(repoID: String, path: String?) async -> Result<SafetensorsHeader, FetchProblem>? {
        guard let path, let url = Self.fileURL(repoID, path: path) else { return nil }
        let probe: Data
        switch await readPrefix(url, byteCount: Self.safetensorsProbeBytes, subject: .safetensorsHeader) {
        case .failure(let problem): return .failure(problem)
        case .success(let data): probe = data
        }
        guard let needed = SafetensorsHeader.requiredByteCount(prefix: probe) else {
            return .failure(FetchProblem(subject: .safetensorsHeader, statusCode: nil, message: "\(path): not a safetensors header",
                                         reason: .notSafetensorsHeader(path: path)))
        }
        var full = probe
        if needed > probe.count {
            switch await readPrefix(url, byteCount: needed, subject: .safetensorsHeader) {
            case .failure(let problem): return .failure(problem)
            case .success(let data): full = data
            }
        }
        guard let header = SafetensorsHeader.parse(full) else {
            return .failure(FetchProblem(subject: .safetensorsHeader, statusCode: nil, message: "\(path): unreadable safetensors header",
                                         reason: .unreadableSafetensorsHeader(path: path)))
        }
        return .success(header)
    }

    /// The headers of `paths` as one: every tensor name, and the first file's `__metadata__`.
    private func mergedSafetensorsHeader(repoID: String, paths: [String]) async -> Result<SafetensorsHeader, FetchProblem>? {
        guard !paths.isEmpty else { return nil }
        let results = await withTaskGroup(of: (Int, Result<SafetensorsHeader, FetchProblem>?).self) { group in
            for (position, path) in paths.enumerated() {
                group.addTask { await (position, safetensorsHeader(repoID: repoID, path: path)) }
            }
            return await group.reduce(into: [:]) { byPosition, item in byPosition[item.0] = item.1 }
        }
        var headers: [SafetensorsHeader] = []
        for position in paths.indices {
            switch results[position] ?? nil {
            case .success(let header)?: headers.append(header)
            case .failure(let problem)?: return .failure(problem)
            case nil: continue
            }
        }
        guard let first = headers.first else { return nil }
        let sizes = headers.reduce(into: [String: Int64]()) { merged, header in
            merged.merge(header.tensorBytes) { kept, _ in kept }
        }
        return .success(SafetensorsHeader(tensorNames: headers.flatMap(\.tensorNames).sorted(), metadata: first.metadata,
                                          tensorBytes: sizes))
    }

    private func extraTensorCounts(repoID: String, files: [RepoFile], weightMap: [String: String]) async -> [String: Int] {
        let referenced = Set(weightMap.values)
        let extras = files.filter { $0.isSafetensors && $0.isTopLevel && !referenced.contains($0.path) }
            .prefix(Self.maxExtraHeaders).map(\.path)
        return await withTaskGroup(of: (String, Int?).self) { group in
            for path in extras {
                group.addTask { await tensorCount(repoID: repoID, path: path) }
            }
            return await group.reduce(into: [:]) { counts, item in counts[item.0] = item.1 }
        }
    }

    private func tensorCount(repoID: String, path: String) async -> (String, Int?) {
        guard case .success(let header)? = await safetensorsHeader(repoID: repoID, path: path) else { return (path, nil) }
        return (path, header.tensorNames.count)
    }

    private func get(_ url: URL, subject: FetchedResource) async -> Result<Data, FetchProblem> {
        if let limited = latch.problem { return .failure(limited) }
        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        authorizer.authorize(&request)
        do {
            let (data, response) = try await transport.data(for: request)
            if let problem = problem(in: response, subject: subject) { return .failure(problem) }
            return .success(data)
        } catch {
            return .failure(FetchProblem(subject: subject, statusCode: nil, message: error.localizedDescription))
        }
    }

    /// The first `byteCount` bytes of a file. Streams and stops at the limit, so a server that ignores `Range`
    /// still costs only `byteCount` bytes.
    private func readPrefix(_ url: URL, byteCount: Int, subject: FetchedResource) async -> Result<Data, FetchProblem> {
        if let limited = latch.problem { return .failure(limited) }
        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        request.setValue("bytes=0-\(max(byteCount, 1) - 1)", forHTTPHeaderField: "Range")
        authorizer.authorize(&request)
        do {
            let (stream, response) = try await transport.bytes(for: request)
            if let problem = problem(in: response, subject: subject) { return .failure(problem) }
            return .success(try await Self.collect(stream, limit: byteCount))
        } catch {
            return .failure(FetchProblem(subject: subject, statusCode: nil, message: error.localizedDescription))
        }
    }

    private static func collect(_ stream: URLSession.AsyncBytes, limit: Int) async throws -> Data {
        var buffer = Data()
        buffer.reserveCapacity(limit)
        for try await byte in stream {
            buffer.append(byte)
            if buffer.count >= limit { break }
        }
        return buffer
    }

    private func problem(in response: URLResponse, subject: FetchedResource) -> FetchProblem? {
        let found = Self.problem(for: response, subject: subject)
        if let found { latch.record(found) }
        return found
    }

    static func problem(for response: URLResponse, subject: FetchedResource) -> FetchProblem? {
        guard let http = response as? HTTPURLResponse else {
            return FetchProblem(subject: subject, statusCode: nil, message: "\(subject.rawValue): no HTTP response",
                                reason: .noResponse)
        }
        if let limited = HuggingFaceRateLimit.problem(for: http, subject: subject) { return limited }
        let code = http.statusCode
        let text: String
        switch HuggingFaceRepo.RepoError(http) {
        case nil: return nil
        case .authRequired?: text = "HTTP \(code) — gated or private, a Hugging Face token is required"
        case .notFound?: text = "not found (HTTP 404)"
        default: text = "HTTP \(code)"
        }
        return FetchProblem(subject: subject, statusCode: code, message: "\(subject.rawValue): \(text)")
    }
}

extension FetchProblem: Error {}
