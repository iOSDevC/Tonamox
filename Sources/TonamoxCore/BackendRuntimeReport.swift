import CryptoKit
import Foundation
import MachO

/// The settings the loaded backend runs with, for evaluation records: the parameters it loaded with, plus engine
/// defaults the wrapper never overrides (flash attention, KV type, GPU layers). A field that needs llama.cpp's
/// context or model pointer stays nil. Values are identifiers and numbers, never a path.
public struct BackendRuntimeReport: Sendable, Hashable {
    /// ``BackendKind`` raw value of the backend that produced it.
    public let backend: String
    /// The KV window fixed at load.
    public var contextWindow: Int?
    public var batch: Int?
    /// llama.cpp `n_ubatch` when Tonamox set it; nil leaves llama.cpp's default, unknown without the context.
    public var microBatch: Int?
    public var threads: Int?
    /// `0` on the simulator, where the fork loads no layer on the GPU; `default` leaves llama.cpp's own value.
    public var gpuLayers: String?
    public var expertsOnCPU: Bool?
    /// The expert cache the model asked for (``Model/expertCache``); this and the next three are nil without one.
    public var expertCacheBytes: Int?
    /// ``ExpertCacheOptions/ReadMode`` raw value.
    public var expertCacheReads: String?
    /// Read from llama.cpp's log, nil when it did not confirm it; 0 when the load ignored the option.
    public var expertCacheAllocatedBytes: Int?
    /// Whether decoding seems to go through the cache, from the graph sizes in the log; nil when unconfirmed. Not
    /// proof of use: ``ExpertCacheUse`` has that once the model is freed.
    public var expertCacheInDecodeGraph: Bool?
    public var flashAttention: String?
    public var kvCacheType: String?
    public var prefillStep: Int?
    public var speculative: String?
    public var temperature: Double?
    public var topP: Double?
    public var topK: Int?
    public var minP: Double?
    public var typicalP: Double?
    public var repeatPenalty: Double?
    public var repeatLastN: Int?
    /// `random` when the engine draws a seed for each reply.
    public var seed: String?
    /// `gguf`, `tokenizerConfig` or `fallback` (role-labelled transcript).
    public var chatTemplateSource: String?
    /// First 16 hex digits of the SHA-256 of the template text used.
    public var chatTemplateSHA256: String?
    /// llama.cpp's `llama_print_system_info()`: a fixed list of CPU/GPU features.
    public var engineFeatures: String?
    /// Mach-O UUID of the loaded engine image; identifies the build within one platform only.
    public var engineBinaryUUID: String?

    public init(backend: String) {
        self.backend = backend
    }

    /// A `Float` setting as stored: rounded to six decimals so 0.95 is not kept as 0.949999988.
    static func stored(_ value: Float) -> Double {
        (Double(value) * 1_000_000).rounded() / 1_000_000
    }

    /// First 16 hex digits of the SHA-256 of `text`.
    public static func shortHash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// Backends that can describe their loaded state; a separate protocol so ``InferenceBackend`` gains no requirement.
@MainActor
protocol RuntimeReporting: AnyObject {
    /// Nil before a load and after `unload()`.
    var runtimeReport: BackendRuntimeReport? { get }
}

extension Tonamox {
    /// What the loaded backend runs with (``BackendRuntimeReport``); nil before a load, for backends that do not
    /// report it (layer streaming, remote) and after an unload.
    @MainActor
    public var runtimeReport: BackendRuntimeReport? {
        (engine.backend as? any RuntimeReporting)?.runtimeReport
    }
}

/// Facts about the llama.cpp binary that need no context: the feature string and the image UUID.
enum LlamaBinaryInfo {
    /// Read once: the image and its features do not change while the process lives.
    static let systemInfo: String? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "llama_print_system_info") else {
            return nil
        }
        typealias Function = @convention(c) () -> UnsafePointer<CChar>?
        let function = unsafeBitCast(symbol, to: Function.self)
        guard let text = function() else { return nil }
        let value = String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }()

    static let imageUUID: String? = machOUUID(ofImageNamed: "llama")

    /// LC_UUID of the loaded image whose file name is `name`; the path itself is never kept.
    static func machOUUID(ofImageNamed name: String) -> String? {
        for index in 0..<_dyld_image_count() {
            guard isImage(at: index, named: name), let header = _dyld_get_image_header(index) else { continue }
            return uuid(in: header)
        }
        return nil
    }

    private static func isImage(at index: UInt32, named name: String) -> Bool {
        guard let path = _dyld_get_image_name(index) else { return false }
        return URL(fileURLWithPath: String(cString: path)).lastPathComponent == name
    }

    private static func uuid(in header: UnsafePointer<mach_header>) -> String? {
        guard header.pointee.magic == MH_MAGIC_64 else { return nil }
        var command = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
        for _ in 0..<header.pointee.ncmds {
            let load = command.load(as: load_command.self)
            if load.cmd == LC_UUID {
                return uuidText(command.load(as: uuid_command.self).uuid)
            }
            command = next(after: command, size: load.cmdsize)
        }
        return nil
    }

    private static func next(after command: UnsafeRawPointer, size: UInt32) -> UnsafeRawPointer {
        command.advanced(by: Int(size))
    }

    private static func uuidText(_ bytes: uuid_t) -> String {
        UUID(uuid: bytes).uuidString
    }
}
