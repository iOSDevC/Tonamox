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
                + "single-file chat model llama.cpp can load, its architecture and size, and whether its weights "
                + "fit a device's memory budget. Hugging Face repo ids are not supported.",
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
        case .success(let candidate):
            lines = [
                "verdict: importable",
                "architecture: \(FramedText.field(candidate.architecture))",
                "name: \(FramedText.field(candidate.header.modelName ?? "-"))",
                "known_architecture: \(candidate.isKnownArchitecture ? "yes" : "no") "
                    + "(llama.cpp \(GGUFImportCandidate.llamaCppBuild))",
            ]
        }
        let gigabytes = Double(header.size) / 1_000_000_000
        lines.append("file_bytes: \(header.size)")
        lines.append("device: \(preset.id), budget: \(preset.budgetText)")
        lines.append("fits_weights: \(gigabytes <= preset.budgetGB ? "yes" : "no") "
            + "(weights only; the KV cache and runtime need more)")
        return ToolCallResult(text: Self.render(path: path, lines: lines))
    }

    private static func render(path: SandboxPath, lines: [String]) -> String {
        var output = BatchOutput(tool: "models_check", characterCap: BatchLimits.standard.characterCap)
        _ = output.append(lines.joined(separator: "\n"), path: path.display)
        return output.render()
    }

    private static func rejected(_ rejection: GGUFImportRejection) -> [String] {
        ["verdict: rejected", "reason: \(reason(rejection))"]
    }

    private static func reason(_ rejection: GGUFImportRejection) -> String {
        switch rejection {
        case .notGGUFExtension: "the name does not end in .gguf"
        case .splitPart(let index, let total): "part \(index) of a \(total)-part split GGUF"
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
