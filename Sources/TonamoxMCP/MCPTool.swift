import Foundation

/// What `tools/list` publishes for one tool. Every Tonamox tool is read-only and local.
public struct ToolDescriptor: Sendable, Equatable {
    public let name: String
    public let title: String
    /// Fixed text; never built from input.
    public let summary: String
    /// JSON Schema object; the server validates arguments against it before the tool runs.
    public let inputSchema: JSONValue

    public init(name: String, title: String, summary: String, inputSchema: JSONValue) {
        self.name = name
        self.title = title
        self.summary = summary
        self.inputSchema = inputSchema
    }

    var json: JSONValue {
        .object([
            "name": .string(name),
            "title": .string(title),
            "description": .string(summary),
            "inputSchema": inputSchema,
            "annotations": .object([
                "title": .string(title),
                "readOnlyHint": .bool(true),
                "destructiveHint": .bool(false),
                "idempotentHint": .bool(true),
                "openWorldHint": .bool(false),
            ]),
        ])
    }
}

/// Outcome of one tool execution. Failures of the call itself are `isError` results, not JSON-RPC errors.
public struct ToolCallResult: Sendable, Equatable {
    public let text: String
    public let isError: Bool

    public init(text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }

    public static func failure(_ text: String) -> ToolCallResult {
        ToolCallResult(text: text, isError: true)
    }
}

public protocol MCPTool: Sendable {
    var descriptor: ToolDescriptor { get }
    /// Arguments already passed schema validation. Should return promptly once its task is cancelled.
    func call(arguments: [String: JSONValue]) async -> ToolCallResult
}

/// The tools `tonamox-mcp` serves, in `tools/list` order. Every one reads files only through `files`.
public enum MCPToolCatalog {
    public static func standard(files: FileSandbox) -> [any MCPTool] {
        [
            PageTextTool(kind: .ocr, files: files),
            PageTextTool(kind: .document, files: files),
            TextSimilarityTool(files: files),
            ModelsCheckTool(files: files),
        ]
    }
}
