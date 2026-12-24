import Foundation
import ImageIO
import TonamoxCore   // PlatformImage

// MARK: - Public request / result types

/// A LoRA adapter to fold into generation: a local `.safetensors` file plus its weight.
public struct LoRA: Sendable, Equatable {
    public var url: URL
    public var scale: Float
    public init(url: URL, scale: Float = 1.0) {
        self.url = url
        self.scale = scale
    }
}

/// A text-to-image request. Maps directly onto mflux's CLI surface.
public struct ImageGenRequest: Sendable {
    public var prompt: String
    /// mflux `--model`: an alias ("schnell"/"dev") OR a HuggingFace repo id / local path. The plain
    /// aliases resolve to black-forest-labs' GATED repos (need HF auth); an ungated pre-quantized
    /// community repo (e.g. "dhairyashil/FLUX.1-schnell-mflux-4bit") downloads with no login.
    public var model: String
    /// mflux `--base-model` (architecture): required when `model` is a custom repo/path so mflux
    /// knows it's schnell vs dev. `nil` for the plain aliases, which are self-describing.
    public var baseModel: String?
    /// mflux `--steps`; `nil` uses the model's default (schnell needs very few).
    public var steps: Int?
    /// mflux `--seed`; `nil` lets ``MFluxEngine`` pick one, returned in ``ImageGenResult/seed``.
    public var seed: UInt64?
    /// FLUX sides are multiples of 16; mflux rounds any other value down.
    public var width: Int
    public var height: Int
    /// mflux `--quantize` (3/4/5/6/8); `nil` runs full precision.
    public var quantize: Int?
    /// mflux `--low-ram`: trade speed for a smaller peak working set. Relevant on tight Macs.
    public var lowRAM: Bool
    /// mflux `--lora-paths` / `--lora-scales`. Empty = no LoRA.
    public var loras: [LoRA]

    public init(
        prompt: String,
        model: String = "schnell",
        baseModel: String? = nil,
        steps: Int? = nil,
        seed: UInt64? = nil,
        width: Int = 1024,
        height: Int = 1024,
        quantize: Int? = 4,
        lowRAM: Bool = false,
        loras: [LoRA] = []
    ) {
        self.prompt = prompt
        self.model = model
        self.baseModel = baseModel
        self.steps = steps
        self.seed = seed
        self.width = width
        self.height = height
        self.quantize = quantize
        self.lowRAM = lowRAM
        self.loras = loras
    }
}

/// A generated image plus its PNG file on disk.
public struct ImageGenResult: Sendable {
    public let image: PlatformImage
    public let fileURL: URL
    /// The seed that made the image; `nil` when the engine does not report it.
    public let seed: UInt64?

    init(image: PlatformImage, fileURL: URL, seed: UInt64? = nil) {
        self.image = image
        self.fileURL = fileURL
        self.seed = seed
    }
}

// MARK: - Errors

public enum ImageGenError: LocalizedError {
    /// mflux runs on macOS only; on iOS use ``CoreMLDiffusionEngine``.
    case unsupportedPlatform
    /// `mflux-generate` was not found. `installHint` is the exact command to install it.
    case engineNotFound(installHint: String)
    /// A supplied LoRA `.safetensors` path does not exist.
    case loraNotFound(URL)
    /// mflux ran but exited non-zero; carries its stderr tail.
    case generationFailed(String)
    /// mflux exited 0 but no output image was produced.
    case outputMissing

    public var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            return "mflux runs on macOS only (Apple Silicon + Python)."
        case .engineNotFound(let hint):
            return "mflux is not installed. Install it with: \(hint)"
        case .loraNotFound(let url):
            return "LoRA file not found: \(url.path)"
        case .generationFailed(let detail):
            return "Image generation failed: \(detail)"
        case .outputMissing:
            return "mflux reported success but wrote no image."
        }
    }
}

// MARK: - MFluxEngine

/// Drives Filip Strand's **mflux** (FLUX on Apple MLX) as a subprocess to generate images and
/// fold in `lora.safetensors` adapters.
///
/// **macOS-only, and non-sandboxed-only.** mflux is a Python CLI; a Swift package cannot embed a
/// Python runtime, so this locates and execs an *already-installed* `mflux-generate`. The macOS
/// App Sandbox forbids exec-ing external binaries, so this serves the `tonamox` CLI and non-sandboxed
/// apps — not App-Store-sandboxed apps. An in-process, sandbox-safe engine (mzbac/flux.swift) is a
/// separate, dependency-gated path and is intentionally not wired here.
///
/// FLUX is far too large for iPhone (quantized schnell weights are 9.2 GB measured), so off macOS `isAvailable` is
/// `false` and `generate` throws `.unsupportedPlatform`. On iPhone, use ``CoreMLDiffusionEngine`` (Stable
/// Diffusion on Core ML) instead.
public struct MFluxEngine: Sendable {

    /// An explicit path to `mflux-generate`, if the caller knows it. Otherwise discovery is used.
    public var executableOverride: URL?
    /// mflux writes the prompt, the seed and the full paths of the LoRA files inside every PNG. `true` rewrites the
    /// file with the pixels only, for images that will be shared; `false` (the default) keeps what mflux wrote.
    public var removesMetadata: Bool

    public init(executableOverride: URL? = nil, removesMetadata: Bool = false) {
        self.executableOverride = executableOverride
        self.removesMetadata = removesMetadata
    }

    /// Whether an mflux engine can run on this machine right now (macOS + binary discoverable).
    public var isAvailable: Bool {
        #if os(macOS)
        return (try? resolveExecutable()) != nil
        #else
        return false
        #endif
    }

    /// The exact command a user should run to install mflux.
    public static let installHint = "uv tool install mflux"

    /// Generate an image. `outputDirectory` defaults to a unique temp dir; the PNG is named by seed and UUID, so runs
    /// into one folder never collide. Cancelling the task ends mflux and throws `CancellationError`.
    public func generate(
        _ request: ImageGenRequest,
        outputDirectory: URL? = nil
    ) async throws -> ImageGenResult {
        #if os(macOS)
        try Task.checkCancellation()
        let exe = try resolveExecutable()

        for lora in request.loras where !FileManager.default.fileExists(atPath: lora.url.path) {
            throw ImageGenError.loraNotFound(lora.url)
        }

        let outDir = outputDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("auraimagegen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let seed = request.seed ?? UInt64(UInt32.random(in: .min ... .max))
        var seededRequest = request
        seededRequest.seed = seed
        let outputURL = outDir.appendingPathComponent("image-\(seed)-\(UUID().uuidString).png")

        do {
            try await MFluxProcess.run(executable: exe,
                                       arguments: Self.buildArguments(for: seededRequest, output: outputURL))
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: outputURL.path) else { throw ImageGenError.outputMissing }
            if removesMetadata { try Self.removeMetadata(from: outputURL) }
            guard let image = PlatformImage(contentsOfFile: outputURL.path) else {
                throw ImageGenError.outputMissing
            }
            return ImageGenResult(image: image, fileURL: outputURL, seed: seed)
        } catch {
            try? FileManager.default.removeItem(at: outputDirectory == nil ? outDir : outputURL)
            throw error
        }
        #else
        throw ImageGenError.unsupportedPlatform
        #endif
    }

    /// Rewrites `file` as a PNG of its pixels and colour space alone.
    static func removeMetadata(from file: URL) throws {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ImageGenError.outputMissing }
        try CoreMLDiffusionEngine.pngData(of: picture).write(to: file, options: .atomic)
    }

    // MARK: - Argument construction (pure, unit-tested without running mflux)

    /// Build the `mflux-generate` argument vector. Verified against mflux's CLI docs:
    /// `--model --prompt --steps --seed --width --height --quantize --low-ram --output
    /// --lora-paths --lora-scales`.
    static func buildArguments(for r: ImageGenRequest, output: URL) -> [String] {
        var a: [String] = ["--model", r.model]
        if let base = r.baseModel { a += ["--base-model", base] }
        a += ["--prompt", r.prompt]
        if let steps = r.steps { a += ["--steps", String(steps)] }
        if let seed = r.seed { a += ["--seed", String(seed)] }
        a += ["--width", String(r.width), "--height", String(r.height)]
        if let q = r.quantize { a += ["--quantize", String(q)] }
        if r.lowRAM { a += ["--low-ram"] }
        if !r.loras.isEmpty {
            a += ["--lora-paths"] + r.loras.map(\.url.path)
            a += ["--lora-scales"] + r.loras.map { String($0.scale) }
        }
        // mflux runs Python's str.format over the path, so a brace in a folder name would fail after the whole run.
        a += ["--output", output.path.replacing("{", with: "{{").replacing("}", with: "}}")]
        return a
    }

    // MARK: - Discovery

    #if os(macOS)
    /// Locate `mflux-generate`: explicit override → `~/.local/bin` (uv's default) → `PATH`.
    func resolveExecutable() throws -> URL {
        if let override = executableOverride {
            if FileManager.default.isExecutableFile(atPath: override.path) { return override }
            throw ImageGenError.engineNotFound(installHint: Self.installHint)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let uvBin = home.appendingPathComponent(".local/bin/mflux-generate")
        if FileManager.default.isExecutableFile(atPath: uvBin.path) { return uvBin }

        if let onPath = Self.searchPATH("mflux-generate") { return onPath }
        throw ImageGenError.engineNotFound(installHint: Self.installHint)
    }

    /// Resolve a command name against the `PATH` environment variable.
    static func searchPATH(_ name: String) -> URL? {
        guard let path = ProcessInfo.processInfo.environment["PATH"] else { return nil }
        for dir in path.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }
    #endif
}
