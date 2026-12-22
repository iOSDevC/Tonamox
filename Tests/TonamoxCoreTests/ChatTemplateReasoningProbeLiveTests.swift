import Foundation
import XCTest
@testable import TonamoxCore

/// Opt-in: `TONAMOX_REASONING_PROBE_ROOT=~/models swift test --filter ChatTemplateReasoningProbeLiveTests`. Probes
/// the chat template of every GGUF file, MLX snapshot folder and `.jinja` file under the root, reading headers and
/// text only (no weights, no download), and prints one line each, with the catalogue entry when a file matches one.
final class ChatTemplateReasoningProbeLiveTests: XCTestCase {
    func testProbeTemplatesOnDisk() throws {
        guard let path = ProcessInfo.processInfo.environment["TONAMOX_REASONING_PROBE_ROOT"], !path.isEmpty else {
            throw XCTSkip("TONAMOX_REASONING_PROBE_ROOT is not set")
        }
        let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        let sources = Self.templateSources(under: root)
        guard !sources.isEmpty else { throw XCTSkip("no GGUF, MLX snapshot or .jinja template under \(root.path)") }

        var probed = 0
        for source in sources {
            if let line = try describe(source) {
                print("probe | \(line)")
                probed += 1
            }
        }
        print("probe | \(probed) templates probed, \(sources.count - probed) without a template")
        XCTAssertGreaterThan(probed, 0)
    }

    private func describe(_ source: URL) throws -> String? {
        let result: ChatTemplateReasoning?
        switch source.pathExtension {
        case "gguf":
            result = try? ChatTemplateReasoningProbe.probe(ggufAt: source)
        case "jinja" where source.lastPathComponent != "chat_template.jinja":
            result = (try? String(contentsOf: source, encoding: .utf8)).map { ChatTemplateReasoningProbe.probe(template: $0) }
        default:
            result = ChatTemplateReasoningProbe.probe(mlxSnapshotAt: source)
        }
        guard let result else { return nil }
        let entry = Self.catalogueEntry(for: source).map { " [\($0)]" } ?? ""
        return "\(source.lastPathComponent)\(entry): \(Self.summary(result))"
    }

    static func summary(_ result: ChatTemplateReasoning) -> String {
        let thinking = result.thinkingDefault.map(\.rawValue) ?? "-"
        let effort = result.effortValues.isEmpty ? "-" : result.effortValues.joined(separator: "/")
        var flags: [String] = []
        if result.effortIsFreeForm { flags.append("free-form") }
        if result.effortRequiresThinking { flags.append("effort-needs-thinking") }
        if result.effortIgnoredWithTools { flags.append("effort-ignored-with-tools") }
        if let tag = result.openedTag { flags.append("opens \(tag)") }
        if !result.unsupportedVariables.isEmpty {
            flags.append("unsupported \(result.unsupportedVariables.joined(separator: ","))")
        }
        return "thinking=\(thinking) effort=\(effort) default=\(result.effortDefault ?? "-")"
            + (flags.isEmpty ? "" : " " + flags.joined(separator: " "))
    }

    static func catalogueEntry(for source: URL) -> String? {
        let name = source.lastPathComponent
        return Model.allModels.first { model in
            model.ggufFilename.map { ($0 as NSString).lastPathComponent == name } ?? false
                || name == "main" && source.path.contains(model.repoID.replacingOccurrences(of: "/", with: "--"))
        }?.id
    }

    /// GGUF files, `.jinja` files and folders holding `chat_template.jinja`, `chat_template.json` or a
    /// `tokenizer_config.json`, sorted by path.
    static func templateSources(under root: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        let snapshotFiles: Set<String> = ["chat_template.jinja", "chat_template.json", "tokenizer_config.json"]
        var found: Set<URL> = []
        while let url = walker.nextObject() as? URL {
            if url.pathExtension == "gguf" || (url.pathExtension == "jinja" && !snapshotFiles.contains(url.lastPathComponent)) {
                found.insert(url)
            } else if snapshotFiles.contains(url.lastPathComponent) {
                found.insert(url.deletingLastPathComponent())
            }
        }
        return found.sorted { $0.path < $1.path }
    }
}
