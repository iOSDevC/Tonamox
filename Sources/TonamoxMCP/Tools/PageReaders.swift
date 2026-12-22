import CoreGraphics
import Foundation
import TonamoxCore

/// Text read from one image or rendered page, and which reader produced it.
struct PageText: Sendable, Equatable {
    let text: String
    /// `ocr`, `document` or `ocr-fallback`.
    let mode: String
}

struct PageReadOptions: Sendable {
    var languages: [String] = []
    var accurate = true
    var includeTables = true
}

/// Turns a decoded, size-checked image into text. Tests inject slow or failing readers.
protocol PageReader: Sendable {
    func read(_ image: CGImage, options: PageReadOptions) async throws -> PageText
}

struct OCRPageReader: PageReader {
    func read(_ image: CGImage, options: PageReadOptions) async throws -> PageText {
        let recognized = try VisionOCRTool().recognizeText(in: image, languages: options.languages,
                                                           accurate: options.accurate)
        return PageText(text: recognized.text, mode: "ocr")
    }
}

/// `RecognizeDocumentsRequest` on macOS 26; below it, or when `forceFallback`, the OCR reader.
struct DocumentPageReader: PageReader {
    var forceFallback = false

    func read(_ image: CGImage, options: PageReadOptions) async throws -> PageText {
        #if compiler(>=6.2)
        if !forceFallback, #available(macOS 26.0, iOS 26.0, visionOS 26.0, *) {
            let documents = try await VisionDocumentTool().readDocuments(in: image, languages: options.languages)
            return PageText(text: Self.render(documents, includeTables: options.includeTables), mode: "document")
        }
        #endif
        let fallback = try await OCRPageReader().read(image, options: options)
        return PageText(text: fallback.text, mode: "ocr-fallback")
    }

    #if compiler(>=6.2)
    /// Document text, then each table as tab-separated rows. Data Detection results are left out.
    static func render(_ documents: [VisionDocumentTool.Document], includeTables: Bool) -> String {
        var sections: [String] = []
        for document in documents {
            sections.append(document.text)
            guard includeTables else { continue }
            sections.append(contentsOf: tableSections(document.tables))
        }
        return sections.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func tableSections(_ tables: [VisionDocumentTool.Table]) -> [String] {
        tables.enumerated().map { index, table in
            "Table \(index + 1):\n" + table.rows.map(tsvRow).joined(separator: "\n")
        }
    }

    private static func tsvRow(_ cells: [VisionDocumentTool.Cell]) -> String {
        cells.map { $0.text.replacing(/[\t\r\n]+/, with: " ") }.joined(separator: "\t")
    }
    #endif
}
