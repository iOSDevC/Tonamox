import Foundation

// MARK: - Model

/// A supported on-device model available for download and inference.
///
/// Each model maps to a Hugging Face repository (``repoID``) and carries
/// metadata such as ``purpose``, ``displayName``, ``approximateSizeMB``,
/// and ``defaultDocumentPrompt``.
///
/// Models are loaded from a JSON catalog (bundled + remote-updateable).
/// Use the convenience collections ``textModels``, ``visionModels``, and
/// ``specializedModels`` to list available models by category.
public struct Model: Sendable, Identifiable, Codable, CustomStringConvertible {

    // MARK: - Category

    /// JSON-friendly category tag — maps to ``Purpose`` at runtime.
    public enum Category: String, Codable, Sendable {
        case text
        case vision
        case visionSpecialized
    }

    // MARK: - Domain

    /// Optional domain specialization, orthogonal to ``Category`` (a code model is
    /// still a text model functionally). `nil` means general-purpose.
    public enum Domain: String, Codable, Sendable, CaseIterable, Identifiable {
        case code
        case security
        case finance
        case medicine
        case agents
        case ocr
        case networking
        case sql

        public var id: String { rawValue }

        /// Human-readable section title.
        public var displayName: String {
            switch self {
            case .code:     "Code"
            case .security: "Security"
            case .finance:  "Finance"
            case .medicine: "Medicine"
            case .agents:   "Agents"
            case .ocr:      "OCR"
            case .networking: "Networking"
            case .sql:      "SQL"
            }
        }

        /// SF Symbol representing the domain.
        public var systemImage: String {
            switch self {
            case .code:     "chevron.left.forwardslash.chevron.right"
            case .security: "lock.shield"
            case .finance:  "chart.line.uptrend.xyaxis"
            case .medicine: "cross.case"
            case .agents:   "wrench.and.screwdriver"
            case .ocr:      "doc.text.viewfinder"
            case .networking: "network"
            case .sql:      "cylinder.split.1x2"
            }
        }

        /// System prompt that primes a model for this domain when testing it.
        public var testSystemPrompt: String {
            switch self {
            case .code:
                "You are an expert programming assistant. Answer with correct, concise code."
            case .security:
                "You are a mobile application security analyzer. Identify vulnerabilities (with CWE) and give a one-line fix for each. If the code is safe, reply exactly: NO VULNERABILITIES FOUND."
            case .finance:
                "You are a financial analysis assistant. Be precise, concise, and factual."
            case .medicine:
                "You are a clinical information assistant for EDUCATIONAL use only. You are not a doctor and do not give medical advice; recommend consulting a licensed professional."
            case .agents:
                "You are an agent that solves tasks by calling the tools you are given. Call a tool when it helps; otherwise answer concisely."
            case .ocr:
                "You extract text from images accurately. Return only the extracted content, preserving its structure."
            case .networking:
                "You are a network troubleshooting assistant. Diagnose from the evidence given, propose the smallest fix with its rollback, and say when the network looks healthy."
            case .sql:
                "You write SQL for the schema you are given. Answer with one query in a sql code block, and state any assumption about the schema."
            }
        }

        /// Curated example prompts to quickly test a model in this domain.
        public var samplePrompts: [String] {
            switch self {
            case .code:
                ["Write a Swift function that reverses a string without using reversed().",
                 "Explain the difference between a struct and a class in Swift, with a short example.",
                 "Refactor to be idiomatic Swift:\nfor i in 0..<arr.count { print(arr[i]) }"]
            case .security:
                ["Find the vulnerability and give a fix:\nlet q = \"SELECT * FROM users WHERE name = '\\(name)'\"",
                 "Is storing a password in UserDefaults secure? What should I use instead?",
                 "Review for issues:\nwebView.configuration.preferences.javaScriptEnabled = true\nwebView.load(URLRequest(url: untrustedURL))"]
            case .finance:
                ["Classify the sentiment (positive/negative/neutral): 'The company missed Q4 earnings and cut its dividend.'",
                 "Explain briefly what a P/E ratio tells an investor.",
                 "Summarize the risk of holding a single stock vs an index fund."]
            case .medicine:
                ["What are common causes of a persistent dry cough? (educational)",
                 "Explain what HbA1c measures and its general reference range.",
                 "What lifestyle changes are generally recommended for high blood pressure?"]
            case .agents:
                ["Plan the steps to rename every .txt file in a folder to .md, then list the commands you would run.",
                 "Given a tool get_weather(city), answer: should I take an umbrella in Madrid today?",
                 "Break this task into tool calls: find the three largest files in ~/Downloads."]
            case .ocr:
                ["Extract all the text from this image.",
                 "Read this receipt and return store, date, items and total as JSON.",
                 "Transcribe the table in this image as Markdown."]
            case .networking:
                ["OSPF neighbors on R2 are stuck in EXSTART. What do I check first?",
                 "A BGP session flaps every few minutes. Which show commands narrow it down?",
                 "Explain the difference between an MTU mismatch and an area mismatch in OSPF."]
            case .sql:
                ["Schema: customers(id, name, country), orders(id, customer_id, total, created_at). Total sales per country in 2025, highest first.",
                 "Rewrite this query to avoid the correlated subquery: SELECT name FROM customers c WHERE (SELECT COUNT(*) FROM orders o WHERE o.customer_id = c.id) > 5;",
                 "Explain the difference between INNER JOIN and LEFT JOIN with a short example."]
            }
        }
    }

    // MARK: - Purpose

    /// The functional category of a model, determining which ``Tonamox``
    /// factory method should be used to load it.
    public enum Purpose: Sendable {
        /// Language-only generation — load with ``Tonamox/text(_:onProgress:)``.
        case text
        /// Multimodal image+text — load with ``Tonamox/vision(_:onProgress:)``.
        case vision
        /// OCR / document extraction — load with ``Tonamox/specialized(_:onProgress:)``.
        /// When `docTags` is `true` the model outputs DocTags markup (e.g. Granite Docling).
        case visionSpecialized(docTags: Bool)
    }

    // MARK: - Stored properties

    /// Stable identifier (e.g. `"qwen3_1_7b"`). Used as dictionary key and SwiftUI id.
    public let id: String

    /// Hugging Face repository path (e.g. `"mlx-community/Qwen3-1.7B-4bit"`).
    public let repoID: String

    /// A human-readable name for display in UI (e.g. "Qwen3 1.7B").
    public let displayName: String

    /// JSON-serializable category.
    public let category: Category

    /// Optional domain specialization (code / security / finance / medicine).
    /// `nil` = general-purpose. Absent in JSON decodes as `nil`.
    public let domain: Domain?

    /// Whether the model outputs DocTags markup. Only meaningful for ``Category/visionSpecialized``.
    public let docTags: Bool

    /// The weight format of this model.
    public let format: ModelFormat

    /// Approximate download size in megabytes.
    public let approximateSizeMB: Int

    /// Whether this model is an uncensored or abliterated variant.
    public let isUncensored: Bool

    /// The weights' license as the Hugging Face model card states it: `cardData.license` (`apache-2.0`, `mit`,
    /// `llama3.2`, `gemma`…), or `cardData.license_name` when that is `other`. `nil` = not recorded. Absent in JSON
    /// decodes as `nil`. See ``hasPermissiveLicense``.
    public let license: String?

    /// The GGUF filename to download (nil for MLX models).
    public let ggufFilename: String?

    /// Default prompt for document/OCR extraction. `nil` for non-specialized models.
    public let defaultDocumentPrompt: String?

    /// Number of transformer layers (used for hardware analysis).
    public let numLayers: Int

    /// Number of KV-cache heads (0 = use flat estimate for MLX models).
    public let kvHeads: Int

    /// Head dimension for KV-cache calculation (0 = use flat estimate).
    public let headDim: Int

    /// Which layers keep the whole context, a sliding window or a fixed recurrent state. `nil` = every one of
    /// ``numLayers`` keeps the whole context. Absent in JSON decodes as `nil`.
    public let kvLayers: KVCacheLayout?

    /// Mixture-of-experts routing, which sizes the decode estimate by the weights a token reads. `nil` = dense.
    /// Absent in JSON decodes as `nil`.
    public let experts: ExpertRouting?

    /// Context length the weights actually support, when it is lower than what the memory budget
    /// would grant — learned position tables (GPT-2 family) break past it instead of degrading.
    /// `nil` = no ceiling beyond memory. Absent in JSON decodes as `nil`.
    public let maxContextLength: Int?

    /// Explicit download URL for a **user-supplied** model — e.g. a Hugging Face
    /// `…/resolve/<rev>/<file>.gguf` URL the user pasted. `nil` for catalog models, which derive the URL
    /// from `repoID`+`ggufFilename` at the pinned `main` revision. When set, the downloader fetches this
    /// exact URL, honoring any revision / subfolder. Absent in JSON decodes as `nil`. See
    /// ``fromHuggingFaceURL(_:displayName:)``.
    public let downloadURL: URL?

    /// A `file://` path to a GGUF the user **already has on disk** (from ollama, LM Studio, a manual download,
    /// another tool…). When set, the model is loaded IN PLACE — never copied or re-downloaded. `nil` for
    /// catalog + remote-download models. See ``ModelSource`` / ``fromURL(_:displayName:)``.
    public let localFileURL: URL?

    /// Sampling temperature the model card recommends for chat. `nil` = not recorded; the caller's default applies.
    /// Absent in JSON decodes as `nil`.
    public private(set) var recommendedTemperature: Double? = nil

    /// Nucleus-sampling `top_p` the model card recommends for chat. `nil` = not recorded. Absent in JSON decodes as
    /// `nil`.
    public private(set) var recommendedTopP: Double? = nil

    /// Whether the chat template reasons (`<think>`) unless told not to. `nil` = not recorded. Absent in JSON decodes
    /// as `nil`.
    public private(set) var thinkingByDefault: Bool? = nil

    /// The general model these weights are a version of ("Qwen3.5 4B"), the same for its MLX and GGUF entries.
    /// `nil` = not recorded, or a fine-tune, which is a model of its own. Absent in JSON decodes as `nil`.
    public internal(set) var baseName: String? = nil

    /// Megabytes of ``approximateSizeMB`` that llama.cpp reads from storage row by row instead of loading: a per-layer
    /// embedding table over 4 GiB. `nil` = none. Absent in JSON decodes as `nil`. See ``weightsInMemoryMB``.
    public internal(set) var lookupTableSizeMB: Int? = nil

    /// Whether the GGUF's architecture keeps a recurrent state, from the file's header; `nil` = not read. See
    /// ``historySupport(profile:)``.
    var headerRecurrentState: Bool? = nil

    /// The context window a caller chose for this load, in tokens; `nil` lets the backend size it from memory
    /// (``HardwareAnalyzer/automaticContextWindow(for:profile:availableGB:)``). GGUF only; clamped at load by
    /// ``HardwareAnalyzer/chosenContextWindow(_:for:)``. Set it with ``withContextWindow(_:)``.
    public private(set) var contextWindowOverride: Int? = nil

    /// llama.cpp's experimental expert cache for this load; `nil` = off. Used only by a GGUF mixture of experts whose
    /// experts stay on the CPU. Set it with ``withExpertCache(_:)``.
    public internal(set) var expertCache: ExpertCacheOptions? = nil

    // MARK: - Computed properties

    /// Backward-compatible raw value — returns the HF repository path.
    public var rawValue: String { repoID }

    /// The functional category of this model (with associated value for docTags).
    public var purpose: Purpose {
        switch category {
        case .text:               return .text
        case .vision:             return .vision
        case .visionSpecialized:  return .visionSpecialized(docTags: docTags)
        }
    }

    /// The folder a GGUF download lands in: `<root>/models/<repoID>` under ``ModelStorage/rootDirectory``.
    /// Mirrors the `<org>/<repo>` folder structure used by mlx-swift. Despite the name it is not in Caches.
    public var cacheDirectory: URL {
        DownloadedModels.modelsDirectory.appendingPathComponent(repoID)
    }

    /// The on-disk location of this model's GGUF weights: a user's own file loaded in place
    /// (``localFileURL``), else the finished download in the app's ``DownloadedModels/appDownloadsFolder``, else
    /// under ``cacheDirectory``, else one an earlier version left in Caches, else the download destination (the app
    /// downloads folder when one is set, else ``cacheDirectory``). `nil` for MLX models or a GGUF with no filename.
    /// Both the downloader and the llama.cpp backends resolve the file here. For a split it is part 1: of a complete
    /// set, else of the first folder that holds any part, so part 1 itself may be the one missing.
    public var resolvedFileURL: URL? {
        if let localFileURL { return localFileURL }
        guard let ggufFilename else { return nil }
        let appFolder = DownloadedModels.appDownloadsFolder
        if let split = GGUFSplitName(ggufFilename), split.index == 1 {
            return ModelDownloads.locateSplit(repoID: repoID, firstPart: ggufFilename, roots: ModelStorage.readRoots,
                                              appFolder: appFolder)
        }
        if let appFolder, let file = AppFolderLayout.existingFile(repoID: repoID, filename: ggufFilename,
                                                                     in: appFolder) {
            return file
        }
        let destination = appFolder.map {
            AppFolderLayout.destination(repoID: repoID, filename: ggufFilename, in: $0)
        } ?? cacheDirectory.appendingPathComponent(ggufFilename)
        return ModelStorage.firstFile("models/\(repoID)/\(ggufFilename)", in: ModelStorage.readRoots) ?? destination
    }

    /// `true` when the model is fully downloaded on disk, in ``ModelStorage/rootDirectory`` or in Caches.
    /// MLX models check the `.complete` marker at the `TonamoxHFDownloader` path
    /// (`<root>/huggingface/hub/models--<sanitized>/snapshots/main/.complete`);
    /// GGUF models check ``resolvedFileURL``, and for a split every part beside it.
    public var isDownloaded: Bool {
        switch format {
        case .mlx:
            let sanitized = repoID.replacingOccurrences(of: "/", with: "--")
            let marker = "huggingface/hub/models--\(sanitized)/snapshots/main/.complete"
            return ModelStorage.firstFile(marker, in: ModelStorage.readRoots) != nil
        case .gguf:
            // Check the actual .gguf FILE (an in-place local file, or the download destination), not just the
            // cache dir: a partial/interrupted download leaves the dir (and a URLSession temp) but never the
            // destination file (moved into place only on completion), so a dir-only check reports a partial
            // download as ready and then fails at load.
            guard let file = resolvedFileURL else { return false }
            guard GGUFSplitName(file.lastPathComponent) == nil else { return GGUFFileSet(fileAt: file).isInstalled }
            return FileManager.default.fileExists(atPath: file.path)
        }
    }

    /// Whether this model is recommended for macOS only (too large for typical iOS devices).
    public var isMacOSRecommended: Bool {
        approximateSizeMB >= 15_000
    }

    /// The licenses ``hasPermissiveLicense`` accepts, lowercased.
    public static let permissiveLicenses: Set<String> = ["apache-2.0", "mit"]

    /// Whether ``license`` is Apache-2.0 or MIT. `false` when the license is not recorded, so an app that offers
    /// only permissively licensed models by filtering on this leaves unknown ones out.
    public var hasPermissiveLicense: Bool {
        license.map { Self.permissiveLicenses.contains($0.lowercased()) } ?? false
    }

    public var description: String { id }

    // MARK: - Hashable / Equatable

    public static func == (lhs: Model, rhs: Model) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Hashable conformance

extension Model: Hashable {}

// MARK: - User-supplied models (bring-your-own from Hugging Face)

public extension Model {

    /// Build a **user-supplied** GGUF model from a Hugging Face file URL. The user is responsible for
    /// choosing the model and complying with its license — nothing is bundled or curated.
    ///
    /// Accepts a canonical HF file URL, either form:
    /// - `https://huggingface.co/<owner>/<repo>/resolve/<rev>/[<subdir>/]<file>.gguf`
    /// - `https://huggingface.co/<owner>/<repo>/blob/<rev>/[<subdir>/]<file>.gguf`  (the UI "view file" link)
    ///
    /// Returns `nil` for anything that isn't an https `huggingface.co` URL pointing at a `.gguf` file with a
    /// resolvable `<owner>/<repo>` and revision. The `blob` form is normalised to the `resolve` download URL, and any
    /// part of a split GGUF to its part 1, which stands for the whole set.
    ///
    /// - Parameters:
    ///   - urlString: the pasted Hugging Face URL.
    ///   - displayName: optional friendly name; defaults to the file name.
    static func fromHuggingFaceURL(_ urlString: String, displayName: String? = nil) -> Model? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              comps.scheme?.lowercased() == "https",
              let host = comps.host?.lowercased(), HuggingFaceRepo.isHuggingFaceHost(host)
        else { return nil }

        // /<owner>/<repo>/(resolve|blob)/<rev>/…/<file>.gguf
        let segs = comps.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let kindIdx = segs.firstIndex(where: { $0 == "resolve" || $0 == "blob" }),
              kindIdx == 2,                                     // exactly owner/repo before it
              segs.indices.contains(kindIdx + 1),              // a revision follows
              segs.count >= kindIdx + 2,                       // …and at least a filename after the revision
              let pasted = segs.last,
              pasted.lowercased().hasSuffix(".gguf"),
              pasted.count > ".gguf".count
        else { return nil }
        let filename = GGUFSplitName(pasted)?.firstPart ?? pasted

        let repoID = "\(segs[0])/\(segs[1])"

        // Canonical download URL — normalise `blob` → `resolve`, preserve revision + any subfolder + query.
        var download = comps
        download.path = "/" + (segs.dropLast() + [filename]).enumerated()
            .map { $0.offset == kindIdx ? "resolve" : $0.element }
            .joined(separator: "/")
        guard let downloadURL = download.url else { return nil }

        let id = "custom__" + repoID.replacingOccurrences(of: "/", with: "--") + "__" + filename
        return custom(id: id, repoID: repoID, displayName: displayName ?? filename,
                      filename: filename, downloadURL: downloadURL, localFileURL: nil)
    }

    /// Auto-detect the source of a pasted string and build a user-supplied GGUF ``Model``. The user owns the
    /// model-license choice — nothing is bundled or curated. Recognizes:
    /// - a `file://` path → an in-place local `.gguf` (never copied or re-downloaded);
    /// - a `huggingface.co` URL → Hugging Face (nice `<owner>/<repo>` extraction);
    /// - any other `https` URL ending in `.gguf` → a direct download (GitHub releases, ModelScope, a CDN, a
    ///   self-hosted server…).
    /// Returns `nil` for anything not a recognizable `.gguf` source.
    static func fromURL(_ string: String, displayName: String? = nil) -> Model? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed) else { return nil }
        switch comps.scheme?.lowercased() {
        case "file":
            guard let url = comps.url else { return nil }
            return from(.localFile(url), displayName: displayName)
        case "https":
            if let host = comps.host?.lowercased(), HuggingFaceRepo.isHuggingFaceHost(host) {
                return from(.huggingFace(url: trimmed), displayName: displayName)
            }
            guard let url = comps.url else { return nil }
            return from(.directURL(url), displayName: displayName)
        default:
            return nil
        }
    }

    /// Build a user-supplied GGUF ``Model`` from an explicit ``ModelSource`` — the bridge every host app can
    /// call to add a model from any supported source without knowing the download mechanics.
    static func from(_ source: ModelSource, displayName: String? = nil) -> Model? {
        switch source {
        case .huggingFace(let url):
            return fromHuggingFaceURL(url, displayName: displayName)

        case .directURL(let url):
            guard url.scheme?.lowercased() == "https" else { return nil }
            if let part = GGUFSplitName(url.lastPathComponent), part.index > 1 {
                return GGUFSplitName.replacingFile(in: url, with: part.firstPart).flatMap {
                    from(.directURL($0), displayName: displayName)
                }
            }
            let filename = url.lastPathComponent
            guard filename.lowercased().hasSuffix(".gguf"), filename.count > ".gguf".count else { return nil }
            // Group the cache by host so re-adding the same URL reuses an existing download.
            let repoID = "url/" + (url.host ?? "download").replacingOccurrences(of: ".", with: "_")
            let id = "custom__" + repoID.replacingOccurrences(of: "/", with: "--") + "__" + filename
            return custom(id: id, repoID: repoID, displayName: displayName ?? filename,
                          filename: filename, downloadURL: url, localFileURL: nil)

        case .localFile(let url):
            guard url.isFileURL else { return nil }
            let filename = url.lastPathComponent
            guard filename.lowercased().hasSuffix(".gguf"), filename.count > ".gguf".count else { return nil }
            return custom(id: "local__" + filename, repoID: "local", displayName: displayName ?? filename,
                          filename: filename, downloadURL: nil, localFileURL: url)
        }
    }

    /// Whether this is a user-supplied model (remote download URL or in-place local file) vs a curated catalog entry.
    var isUserSupplied: Bool { downloadURL != nil || localFileURL != nil }

    /// This model loaded with a `tokens` context window; `nil` or a non-positive value goes back to the backend's
    /// own sizing. ``ModelManager`` caches each window separately and replaces the old one on the next load.
    func withContextWindow(_ tokens: Int?) -> Model {
        var copy = self
        copy.contextWindowOverride = tokens.flatMap { $0 > 0 ? $0 : nil }
        return copy
    }

    /// This model loaded with an expert cache; `nil` turns it off. ``ModelManager`` caches each setting separately and
    /// replaces the old one on the next load.
    func withExpertCache(_ options: ExpertCacheOptions?) -> Model {
        var copy = self
        copy.expertCache = options
        return copy
    }

    /// This in-place file with the sizing of `entry`, the catalogue model it was downloaded as: size, layers, KV
    /// shape, experts and context ceiling. Id, file, name and sampling stay this model's, so caches and records keyed
    /// by the local id keep working. Only for `entry`'s own file: another quant would carry the wrong figures.
    func loadedInPlace(from entry: Model) -> Model {
        var sized = Model(
            id: id, repoID: repoID, displayName: displayName, category: category, domain: domain, docTags: docTags,
            format: format, approximateSizeMB: entry.approximateSizeMB, isUncensored: isUncensored, license: license,
            ggufFilename: ggufFilename, defaultDocumentPrompt: defaultDocumentPrompt, numLayers: entry.numLayers,
            kvHeads: entry.kvHeads, headDim: entry.headDim, kvLayers: entry.kvLayers, experts: entry.experts,
            maxContextLength: entry.maxContextLength, downloadURL: downloadURL, localFileURL: localFileURL,
            recommendedTemperature: recommendedTemperature, recommendedTopP: recommendedTopP,
            thinkingByDefault: thinkingByDefault, baseName: baseName, contextWindowOverride: contextWindowOverride)
        sized.lookupTableSizeMB = entry.lookupTableSizeMB
        sized.headerRecurrentState = entry.recurrentStateIsPresent
        sized.expertCache = expertCache
        return sized
    }

    /// Synthesize a user-supplied GGUF ``Model``, filling the many fixed metadata defaults in one place.
    private static func custom(id: String, repoID: String, displayName: String, filename: String,
                               downloadURL: URL?, localFileURL: URL?) -> Model {
        Model(id: id, repoID: repoID, displayName: displayName, category: .text, domain: nil, docTags: false,
              format: .gguf, approximateSizeMB: 0, isUncensored: false, license: nil, ggufFilename: filename,
              defaultDocumentPrompt: nil, numLayers: 0, kvHeads: 0, headDim: 0, kvLayers: nil, experts: nil,
              maxContextLength: nil, downloadURL: downloadURL, localFileURL: localFileURL)
    }
}

// MARK: - ModelSource

/// Where a user-supplied model comes from — the bridge Tonamox uses to download/load from any source.
public enum ModelSource: Sendable, Equatable {
    /// A Hugging Face `.gguf` file URL (`resolve`/`blob` form).
    case huggingFace(url: String)
    /// Any direct HTTPS URL to a `.gguf` file (GitHub releases, ModelScope, a CDN, a self-hosted server…).
    case directURL(URL)
    /// A `.gguf` the user already has on disk — loaded in place, never copied or re-downloaded.
    case localFile(URL)
}

// MARK: - Static constants

public extension Model {

    // MARK: Catalog (Resources/models.json)
    static let lfm3_1_7b_gguf = ModelRegistry.shared.model(id: "lfm3_1_7b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_2b_slim_text = ModelRegistry.shared.model(id: "qwen35_2b_slim_text") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let minicpm5_2b = ModelRegistry.shared.model(id: "minicpm5_2b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let granite4_2_3b = ModelRegistry.shared.model(id: "granite4_2_3b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_4b = ModelRegistry.shared.model(id: "qwen35_4b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let gemma4_e2b_ud = ModelRegistry.shared.model(id: "gemma4_e2b_ud") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let lfm3_vl_2b_gguf = ModelRegistry.shared.model(id: "lfm3_vl_2b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_2b = ModelRegistry.shared.model(id: "qwen35_2b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_2b_ocr = ModelRegistry.shared.model(id: "qwen35_2b_ocr") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_4b_gguf = ModelRegistry.shared.model(id: "qwen35_4b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let granite4_2_3b_gguf = ModelRegistry.shared.model(id: "granite4_2_3b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let gemma4_e2b_gguf = ModelRegistry.shared.model(id: "gemma4_e2b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_4b_coder_mlx = ModelRegistry.shared.model(id: "qwen35_4b_coder_mlx") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let security_slm_1_5b_gguf = ModelRegistry.shared.model(id: "security_slm_1_5b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let security_gemma_e2b_gguf = ModelRegistry.shared.model(id: "security_gemma_e2b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let abliterated_qwen35_4b_gguf = ModelRegistry.shared.model(id: "abliterated_qwen35_4b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let heretic_qwen35_4b_mlx = ModelRegistry.shared.model(id: "heretic_qwen35_4b_mlx") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let heretic_gemma4_e2b_gguf = ModelRegistry.shared.model(id: "heretic_gemma4_e2b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let muse_glimmer_1_5_30b_gguf = ModelRegistry.shared.model(id: "muse_glimmer_1_5_30b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let gemma4_e4b_netops_gguf = ModelRegistry.shared.model(id: "gemma4_e4b_netops_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let inkling2_mini_gguf = ModelRegistry.shared.model(id: "inkling2_mini_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let prem_1b_sql_gguf = ModelRegistry.shared.model(id: "prem_1b_sql_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let medgemma_1_5_4b = ModelRegistry.shared.model(id: "medgemma_1_5_4b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_0_8b = ModelRegistry.shared.model(id: "qwen35_0_8b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let qwen35_9b_gguf = ModelRegistry.shared.model(id: "qwen35_9b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let gemma4_e4b_gguf = ModelRegistry.shared.model(id: "gemma4_e4b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let ministral3_3b_gguf = ModelRegistry.shared.model(id: "ministral3_3b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let granite4_2_8b_gguf = ModelRegistry.shared.model(id: "granite4_2_8b_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let lfm2_5_230m_gguf = ModelRegistry.shared.model(id: "lfm2_5_230m_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let lfm2_5_350m_gguf = ModelRegistry.shared.model(id: "lfm2_5_350m_gguf") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!
    static let nemotron3_nano_4b = ModelRegistry.shared.model(id: "nemotron3_nano_4b") ?? ModelRegistry.shared.models.first(where: { $0.format == .gguf })!

    // MARK: Removed from the catalog on 2026-11-26

    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var qwen3_0_6b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var qwen3_1_7b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var qwen3_4b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var gemma3_1b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var phi3_5_mini: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var llama3_2_1b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var llama3_2_3b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var smolvlm_500m: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var smolvlm_2b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_ocr", message: "Removed from the bundled catalog on 2026-11-26.")
    static var fastVLM_0_5b_fp16: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_ocr", message: "Removed from the bundled catalog on 2026-11-26.")
    static var fastVLM_1_5b_int8: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_ocr", message: "Removed from the bundled catalog on 2026-11-26.")
    static var graniteDocling_258m: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var llama3_1_8b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var qwen2_5_7b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var mistral_7b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var phi3_medium_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var gemma2_9b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var llama3_1_70b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var qwen2_5_32b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "heretic_qwen35_4b_mlx", message: "Removed from the bundled catalog on 2026-11-26.")
    static var josiefied_qwen3_1_7b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "heretic_qwen35_4b_mlx", message: "Removed from the bundled catalog on 2026-11-26.")
    static var josiefied_qwen3_4b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "heretic_qwen35_4b_mlx", message: "Removed from the bundled catalog on 2026-11-26.")
    static var josiefied_qwen3_8b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "heretic_qwen35_4b_mlx", message: "Removed from the bundled catalog on 2026-11-26.")
    static var dolphin_qwen2_1_5b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "abliterated_qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var dolphin3_qwen25_1_5b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "abliterated_qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var dolphin3_qwen25_3b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "abliterated_qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var dolphin3_llama31_8b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "abliterated_qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var llama32_3b_uncensored_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "abliterated_qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var llama31_8b_abliterated_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var granite4_tiny: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var cogito_v1_3b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "gemma4_e2b_ud", message: "Removed from the bundled catalog on 2026-11-26.")
    static var gemma4_12b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var lfm2_1_2b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var lfm25_vl_1_6b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var qwen35_2b_text: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_2b_slim_text", message: "Removed from the bundled catalog on 2026-11-26.")
    static var smollm3_3b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "medgemma_1_5_4b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var medgemma_4b: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "medgemma_1_5_4b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var mediphi_3_8b_mlx: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "medgemma_1_5_4b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var apollo2_1_5b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "medgemma_1_5_4b", message: "Removed from the bundled catalog on 2026-11-26.")
    static var medpsy_1_7b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var fingpt_mt_llama3_8b_gguf: Model { fatalError("unavailable") }
    @available(*, unavailable, renamed: "qwen35_4b_gguf", message: "Removed from the bundled catalog on 2026-11-26.")
    static var fingpt_sentiment_lfm2_1_2b_gguf: Model { fatalError("unavailable") }

    // MARK: Removed from the catalog: no loadable Hugging Face repo (scripts/verify_catalog.py)

    @available(*, unavailable, message: "mlx-community/granite-vision-3.2-2b-MLX holds no weights, and mlx-swift-lm 3.31.3 has no granite_vision model.")
    static var graniteVision_3_3: Model { fatalError("unavailable") }
    @available(*, unavailable, message: "IBM published no Granite 4.0 Compact; mlx-community/granite-4.0-compact-preview-4bit does not exist.")
    static var granite4_compact: Model { fatalError("unavailable") }
    @available(*, unavailable, message: "Gemma 4 has no 1B model (it ships E2B, E4B, 12B, 26B-A4B, 31B); mlx-community/gemma-4-1b-it-4bit does not exist.")
    static var gemma4_1b: Model { fatalError("unavailable") }
    @available(*, unavailable, message: "Gemma 4 has no 4B model; mlx-community/gemma-4-4b-it-4bit does not exist. The nearest is E4B (mlx-community/gemma-4-e4b-it-4bit).")
    static var gemma4_4b: Model { fatalError("unavailable") }
    @available(*, unavailable, message: "LiquidAI published no LFM2.5 3.2B; mlx-community/LFM-2.5-3.2B-Chat-4bit does not exist. The nearest is LFM2.5-2.6B.")
    static var lfm25_3_2b: Model { fatalError("unavailable") }
    @available(*, unavailable, message: "Ministral 3B (2412) weights were never released; Ministral 3 3B Instruct 2512 is a different model.")
    static var ministral_3b: Model { fatalError("unavailable") }
}

// MARK: - Convenience collections

public extension Model {

    /// All registered models, uncensored ones included (replaces `CaseIterable.allCases`).
    static var allModels: [Model] {
        ModelRegistry.shared.models
    }

    /// Backward-compatible alias for ``allModels``.
    static var allCases: [Model] {
        allModels
    }

    /// The models the collections below draw from: every registered model except the uncensored ones, which only
    /// ``uncensoredModels`` lists.
    static var listedModels: [Model] {
        allModels.filter { !$0.isUncensored }
    }

    /// Text-generation models, downloaded first.
    static var textModels: [Model] {
        listedModels
            .filter { $0.category == .text }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }

    /// General-purpose vision models, downloaded first.
    static var visionModels: [Model] {
        listedModels
            .filter { $0.category == .vision }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }

    /// OCR / document-specialized vision models, downloaded first.
    static var specializedModels: [Model] {
        listedModels
            .filter { $0.category == .visionSpecialized }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }

    /// GGUF-format models (require llama.cpp backend), downloaded first.
    static var ggufModels: [Model] {
        listedModels
            .filter { $0.format == .gguf }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }

    /// MLX-format models, downloaded first.
    static var mlxModels: [Model] {
        listedModels
            .filter { $0.format == .mlx }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }

    /// Models runnable on the current device, filtered by hardware compatibility.
    static var runnableModels: [Model] {
        runnable(among: listedModels, profile: .current())
    }

    /// The ones of `models` a load would not refuse for their size; `platform` decides about layer streaming.
    internal static func runnable(among models: [Model], profile: HardwareProfile,
                                  platform: TargetOS = .current) -> [Model] {
        models.filter {
            HardwareAnalyzer.assess($0, profile: profile).fitLevel.isRunnable
                && BackendRouter.layerStreamingRefusal(for: $0, profile: profile, platform: platform) == nil
        }
    }

    /// All uncensored / abliterated models, downloaded first.
    static var uncensoredModels: [Model] {
        allModels
            .filter { $0.isUncensored }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }

    /// Models tagged with `domain`, downloaded first.
    static func models(in domain: Domain) -> [Model] {
        listedModels
            .filter { $0.domain == domain }
            .sorted { $0.isDownloaded && !$1.isDownloaded }
    }
}
