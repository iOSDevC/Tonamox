import Foundation
import Testing

/// Textual's default attachment loaders fetch image and emoji URLs with URLSession, so a reply could send data
/// to a server just by being shown. Every StructuredText must go through the app's offline wrapper.
@Suite struct StructuredTextWrapperLintTests {
    private static let exampleRoot = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private static let wrapperName = "OfflineStructuredText.swift"

    /// `StructuredText(`, `.init(`, `<` or a module-qualified form, not preceded by an identifier character, so
    /// `OfflineStructuredText(` does not count.
    static func usesBareStructuredText(_ source: String) -> Bool {
        source.contains(/(?:^|[^A-Za-z0-9_])StructuredText\s*(?:\(|\.init\b|<)/.anchorsMatchLineEndings())
    }

    private static func swiftFiles() throws -> [URL] {
        let enumerator = FileManager.default.enumerator(at: exampleRoot, includingPropertiesForKeys: nil)
        var files: [URL] = []
        while let next = enumerator?.nextObject() as? URL {
            let path = next.path(percentEncoded: false)
            guard next.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/") else { continue }
            files.append(next)
        }
        return files
    }

    @Test func noViewUsesStructuredTextOutsideTheWrapper() throws {
        let files = try Self.swiftFiles()
        #expect(files.count > 50)
        let offenders = try files.filter { file in
            guard file.lastPathComponent != Self.wrapperName else { return false }
            return Self.usesBareStructuredText(try String(contentsOf: file, encoding: .utf8))
        }.map(\.lastPathComponent)
        #expect(offenders.isEmpty, "StructuredText outside \(Self.wrapperName): \(offenders)")
    }

    @Test func everyConstructorSpellingCounts() {
        for spelling in ["StructuredText(markdown: x)", "StructuredText.init(markdown: x)",
                         "StructuredText (markdown: x)", "Textual.StructuredText.init(markdown: x)",
                         "Textual.StructuredText(markdown: x)", "StructuredText<Style>(markdown: x)",
                         "let v = StructuredText\n    .init(markdown: x)"] {
            #expect(Self.usesBareStructuredText(spelling), "\(spelling)")
        }
        #expect(!Self.usesBareStructuredText("OfflineStructuredText(markdown: x)"))
        #expect(!Self.usesBareStructuredText("/// Wraps StructuredText for the app."))
    }

    @Test func commandLinesAreNotSelectable() throws {
        let file = try #require(try Self.swiftFiles().first { $0.lastPathComponent == "VerbatimCommandText.swift" })
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(source.contains("isSelectable = false"))
        #expect(!source.contains("isSelectable = true"))
    }

    @Test func theWrapperSetsBothOfflineLoaders() throws {
        let wrapper = try #require(try Self.swiftFiles().first { $0.lastPathComponent == Self.wrapperName })
        let source = try String(contentsOf: wrapper, encoding: .utf8)
        #expect(Self.usesBareStructuredText(source))
        #expect(source.contains("StructuredText(markdown, parser: CJKBoldMarkdownParser())"))
        #expect(source.contains("CJKBold.repaired(try AttributedStringMarkdownParser.markdown()"))
        #expect(source.contains(".imageAttachmentLoader(OfflineAttachmentLoader("))
        #expect(source.contains(".emojiAttachmentLoader(OfflineAttachmentLoader("))
        #expect(source.contains("OpenURLAction { _ in .discarded }"))
        #expect(!source.contains("URLSession"))
        #expect(!source.contains("Data(contentsOf"))
    }
}
