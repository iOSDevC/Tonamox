import Foundation
import TonamoxCore

/// `models_check`: offline check of one local GGUF from its header, against a device preset's memory budget.
/// Reads the header through the sandbox's verified fd; never touches the network.
struct ModelsCheckTool: MCPTool {
    let files: FileSandbox

    static var deviceIDs: [String] { [DevicePreset.thisDeviceID] + DevicePreset.classes.map(\.id) }

    var descriptor: ToolDescriptor {
        ToolDescriptor(
            name: "models_check", title: "Offline GGUF check",
            summary: "Check a local .gguf file under the server's root without network access: whether it is a "
                + "chat model llama.cpp can load, whole or split into parts, its architecture and size, and whether its "
                + "weights fit a device's memory budget. Any part of a split checks the whole set. Hugging "
                + "Face repo ids are not supported.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object(["type": .string("string"), "minLength": .int(1), "maxLength": .int(1_024)]),
                    "device": .object(["type": .string("string"),
                                       "enum": .array(Self.deviceIDs.map(JSONValue.string))]),
                ]),
                "required": .array([.string("path")]),
                "additionalProperties": .bool(false),
            ]))
    }

    func call(arguments: [String: JSONValue]) async -> ToolCallResult {
        let deviceID = arguments["device"]?.stringValue ?? DevicePreset.thisDeviceID
        guard let preset = DevicePreset.named(deviceID) else { return .failure("Unknown device preset.") }
        let path: SandboxPath
        let header: (bytes: Data, size: Int64)
        do throws(PathRefusal) {
            path = try files.sandboxPath(arguments["path"]?.stringValue ?? "")
            guard case .file = try files.resolve(path.display) else { return .failure("Refused: not a regular file.") }
            if let split = GGUFSplitName(path.components.last ?? "") {
                return checkSplit(split, at: path, on: preset)
            }
            if let rejection = GGUFImportCheck.rejection(forFileName: path.components.last ?? "") {
                return ToolCallResult(text: Self.render(path: path, lines: Self.rejected(rejection)))
            }
            header = try files.readPrefix(path, limit: GGUFImportCheck.headerReadLimit)
        } catch {
            return .failure("Refused: \(error.message).")
        }
        var lines: [String]
        switch GGUFImportCheck.inspect(fileName: path.components.last ?? "", headerBytes: header.bytes) {
        case .failure(let rejection):
            lines = Self.rejected(rejection)
        case .success(let candidate) where (candidate.header.splitCount ?? 0) > 1:
            return ToolCallResult(text: Self.render(path: path, lines: Self.rejected(Self.renamedPart)))
        case .success(let candidate):
            lines = Self.importable(candidate)
        }
        lines += Self.sizes(fileBytes: header.size, weightBytes: header.size, on: preset)
        return ToolCallResult(text: Self.render(path: path, lines: lines))
    }

    // MARK: Splits

    /// The set `path` belongs to, or `path` alone when it is a whole model that only has a part's name.
    private func checkSplit(_ split: GGUFSplitName, at path: SandboxPath, on preset: DevicePreset) -> ToolCallResult {
        let names = split.allParts
        let requested = path.components.last ?? ""
        var read: [String: (header: GGUFHeader, fileBytes: Int64)] = [:]
        var refused: (name: String, cause: PathRefusal)?
        let outcome = GGUFImportCheck.inspectSplit(split) { name in
            if let known = read[name] { return known }
            do {
                // Only part 1, or a whole model under a part's name, carries a tokenizer before its split keys.
                let limit = name == names[0] || name == requested
                    ? GGUFImportCheck.splitHeaderReadLimit : GGUFImportCheck.headerReadLimit
                let part = try partHeader(name, beside: path, limit: limit)
                read[name] = part
                return part
            } catch let cause as PathRefusal {
                refused = (name, cause)
                throw cause
            }
        }
        if let refused {
            guard refused.cause == .notFound, refused.name != requested else {
                return .failure("Refused: \(refused.cause.message).")
            }
            let part = (names.firstIndex(of: refused.name) ?? 0) + 1
            let reason = "part \(part) of \(split.total) is missing (\(FramedText.field(refused.name)))"
            return ToolCallResult(text: Self.render(path: path, lines: Self.rejected(reason)))
        }
        switch outcome {
        case .failure(let rejection):
            return ToolCallResult(text: Self.render(path: path, lines: Self.rejected(Self.reason(rejection))))
        case .success(let candidate):
            let sizes = read.values.map(\.fileBytes)
            let total = sizes.reduce(0, +)
            let table = candidate.lookupTableBytes ?? 0
            let extra = sizes.count > 1 ? ["parts: \(sizes.count)", "lookup_table_bytes: \(table)"] : []
            return ToolCallResult(text: Self.render(path: path, lines: Self.importable(candidate) + extra
                + Self.sizes(fileBytes: total, weightBytes: total - table, on: preset)))
        }
    }

    /// Resolved through the sandbox like any path in a call, so its root and symlink rules hold for every part.
    private func partHeader(_ name: String, beside path: SandboxPath,
                            limit: Int) throws -> (header: GGUFHeader, fileBytes: Int64) {
        let part = try files.sandboxPath((path.components.dropLast() + [name]).joined(separator: "/"))
        let start = try files.readPrefix(part, limit: min(limit, GGUFImportCheck.headerReadLimit))
        let header = try GGUFHeaderParser.parse(start.bytes, readsTensorTable: true)
        guard !header.isComplete || header.tensors == nil, start.bytes.count < min(Int64(limit), start.size) else {
            return (header, start.size)
        }
        let more = try files.readPrefix(part, limit: limit)
        return (try GGUFHeaderParser.parse(more.bytes, readsTensorTable: true), more.size)
    }

    // MARK: Output

    private static func importable(_ candidate: GGUFImportCandidate) -> [String] {
        [
            "verdict: importable",
            "architecture: \(FramedText.field(candidate.architecture))",
            "name: \(FramedText.field(candidate.header.modelName ?? "-"))",
            "known_architecture: \(candidate.isKnownArchitecture ? "yes" : "no") "
                + "(llama.cpp \(GGUFImportCandidate.llamaCppBuild))",
        ]
    }

    private static func sizes(fileBytes: Int64, weightBytes: Int64, on preset: DevicePreset) -> [String] {
        let gigabytes = Double(weightBytes) / 1_000_000_000
        return [
            "file_bytes: \(fileBytes)",
            "device: \(preset.id), budget: \(preset.budgetText)",
            "fits_weights: \(gigabytes <= preset.budgetGB ? "yes" : "no") "
                + "(weights only; the KV cache and runtime need more)",
        ]
    }

    private static func render(path: SandboxPath, lines: [String]) -> String {
        var output = BatchOutput(tool: "models_check", characterCap: BatchLimits.standard.characterCap)
        _ = output.append(lines.joined(separator: "\n"), path: path.display)
        return output.render()
    }

    private static func rejected(_ rejection: GGUFImportRejection) -> [String] { rejected(reason(rejection)) }

    private static func rejected(_ reason: String) -> [String] { ["verdict: rejected", "reason: \(reason)"] }

    private static let renamedPart = "one part of a split GGUF under another name, so llama.cpp cannot find the rest"

    private static func reason(_ rejection: GGUFSetRejection) -> String {
        switch rejection {
        case .file(let rejection): reason(rejection)
        case .missingPart(let name, let total): "one of the \(total) parts is missing (\(FramedText.field(name)))"
        case .mismatchedPart(let name): "the parts do not belong together (\(FramedText.field(name)))"
        case .renamedPart: renamedPart
        case .unrelatedFiles: "the files are not the parts of one model"
        }
    }

    private static func reason(_ rejection: GGUFImportRejection) -> String {
        switch rejection {
        case .notGGUFExtension: "the name does not end in .gguf"
        case .splitPart(let index, let total): "named as part \(index) of \(total), but not as llama.cpp names split files"
        case .notGGUF: "the file does not start with the GGUF magic"
        case .unsupportedVersion(let version): "unsupported GGUF version \(version)"
        case .unreadable: "the header is truncated or malformed"
        case .visionProjector: "a vision projector (mmproj), not a chat model"
        case .importanceMatrix: "an importance matrix, not a model"
        case .adapter: "a LoRA adapter, useless without its base model"
        case .draftHead: "a speculative-decoding draft head"
        case .missingArchitecture: "no general.architecture"
        case .notAChatModel(let architecture): "not a chat model (architecture \(FramedText.field(architecture)))"
        }
    }
}
