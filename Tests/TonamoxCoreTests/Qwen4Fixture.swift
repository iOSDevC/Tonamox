import Foundation
import XCTest
@testable import TonamoxCore

/// AtomicChat's `Qwen4-35B-A3B` IQ2_XS set: the keys of its part 1 (read 2026-12-21) with synthetic tensor
/// sizes, which test the sizing rules and not the real file.
enum Qwen4Fixture {
    static let gibibyte: UInt64 = 1 << 30
    static let table = "per_layer_token_embd.weight"
    static let tableBytes = gibibyte * 107 / 10
    static let partNames = ["q-IQ2_XS-00001-of-00002.gguf", "q-IQ2_XS-00002-of-00002.gguf"]

    /// 9 GiB of routed experts, 2.5 GiB resident, 0.2 GiB of input embedding.
    static let weights: [(String, UInt64)] = [
        ("token_embd.weight", gibibyte / 5), ("output.weight", gibibyte / 5),
        ("blk.0.attn_q.weight", gibibyte * 23 / 10), ("blk.0.ffn_down_exps.weight", gibibyte * 4),
        ("blk.0.ffn_up_exps.weight", gibibyte * 5),
    ]

    struct Part {
        let bytes: Data
        let fileSize: UInt64

        func header() throws -> GGUFHeader { try GGUFHeaderParser.parse(bytes, readsTensorTable: true) }
    }

    static func part(architecture: String? = "qwen4exp", tensors: [(String, UInt64)],
                     split: (index: Int, count: Int)? = nil, splitTensors: Int? = nil, experts: Bool = true,
                     contextLength: Bool = true) throws -> Part {
        var file = GGUFBytes(tensorCount: UInt64(tensors.count))
        if let architecture { modelKeys(&file, architecture, experts: experts, contextLength: contextLength) }
        if let split {
            file.key("split.no", .uint16) { $0.int(UInt16(split.index)) }
            file.key("split.count", .uint16) { $0.int(UInt16(split.count)) }
            if let splitTensors { file.key("split.tensors.count", .int32) { $0.int(Int32(splitTensors)) } }
        }
        var offset: UInt64 = 0
        for (name, size) in tensors {
            file.tensor(name, offset: offset)
            offset += size
        }
        let data = file.encoded
        let start = try XCTUnwrap(GGUFHeaderParser.parse(data, readsTensorTable: true).tensors).dataStart
        return Part(bytes: data, fileSize: start + offset)
    }

    /// Part 1 with every weight and part 2 with the table alone.
    static func set(architecture: String = "qwen4exp", experts: Bool = true) throws -> [Part] {
        [try part(architecture: architecture, tensors: weights, split: (0, 2), experts: experts),
         try part(architecture: nil, tensors: [(table, tableBytes)], split: (1, 2))]
    }

    /// The header of ``weights``, without some architecture keys or with other values for them.
    static func header(architecture: String = "qwen4exp", dropping: Set<String> = [],
                       setting: [String: UInt32] = [:]) throws -> GGUFHeader {
        let full = try part(architecture: architecture, tensors: weights).header()
        var metadata = full.metadata
        for key in dropping { metadata["\(architecture).\(key)"] = nil }
        for (key, value) in setting { metadata["\(architecture).\(key)"] = .uint32(value) }
        return GGUFHeader(version: full.version, tensorCount: full.tensorCount, declaredKeyCount: full.declaredKeyCount,
                          metadata: metadata, isComplete: true, tensorNames: full.tensorNames, tensors: full.tensors)
    }

    private static func modelKeys(_ file: inout GGUFBytes, _ arch: String, experts: Bool, contextLength: Bool) {
        file.key("general.architecture", .string) { $0.string(arch) }
        var numbers: [(String, UInt32)] = [
            ("block_count", 41), ("embedding_length", 2048), ("attention.head_count", 16),
            ("attention.head_count_kv", 2), ("attention.key_length", 256), ("attention.value_length", 256),
            ("nextn_predict_layers", 1), ("ssm.conv_kernel", 4), ("ssm.state_size", 128), ("ssm.group_count", 16),
            ("ssm.inner_size", 4096), ("full_attention_interval", 4), ("hyper_connection.count", 4),
            ("attention.indexer.head_count", 4), ("attention.indexer.key_length", 128), ("ple.ngram_size", 3),
            ("ple.conv_kernel", 4),
        ]
        if contextLength { numbers.append(("context_length", 1_048_576)) }
        if experts { numbers += [("expert_count", 256), ("expert_used_count", 8)] }
        for (name, value) in numbers {
            file.key("\(arch).\(name)", .uint32) { $0.int(value) }
        }
        // The last entry is the NextN block, which gets no cache.
        file.key("\(arch).attention.recurrent_layers", .array) {
            $0.array(of: .bool, (0..<41).map { GGUFBytes.uint8Value($0 % 4 == 3 || $0 == 40 ? 0 : 1) })
        }
        file.key("\(arch).attention.compress_ratios", .array) {
            $0.array(of: .int32, (0..<41).map { GGUFBytes.int32Value($0 % 4 == 3 || $0 == 40 ? 4 : 0) })
        }
        file.key("\(arch).ple.layers", .array) { $0.array(of: .int32, [GGUFBytes.int32Value(1)]) }
    }
}

/// A folder of GGUF files whose data section is a hole, so a 10 GiB part takes a few KB of disk.
final class SparseGGUFFolder {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Split GGUF \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func write(_ part: Qwen4Fixture.Part, as name: String) throws -> URL {
        let file = root.appendingPathComponent(name)
        try part.bytes.write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: part.fileSize)
        try handle.close()
        return file
    }

    /// Writes the set under ``Qwen4Fixture/partNames`` and returns part 1 as a user-supplied model.
    func model(of parts: [Qwen4Fixture.Part]) throws -> Model {
        for (part, name) in zip(parts, Qwen4Fixture.partNames) { try write(part, as: name) }
        return try XCTUnwrap(Model.from(.localFile(root.appendingPathComponent(Qwen4Fixture.partNames[0]))))
    }
}
