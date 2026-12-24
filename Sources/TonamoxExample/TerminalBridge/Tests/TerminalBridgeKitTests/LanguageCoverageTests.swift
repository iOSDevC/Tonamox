import Foundation
import Testing

/// Nothing lists the texts at run time, so this reads the sources: a file outside the pending arrays of the
/// `Korean<Group>Tests` must have Korean and Chinese at every site. The rules on the texts themselves are in
/// `app-languages.py`.
@Suite struct LanguageCoverageTests {
    private static let exampleRoot = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private static let kitFolder = "TerminalBridge/Sources/TerminalBridgeKit"
    private static let appFolders = ["TonamoxTerminal", "TonamoxTerminalDownloadActivity", "DownloadActivityShared",
                                     "Terminal", "CommonUI", "Common"]

    static let pendingGroups = [
        Korean2ATests.pendingFiles, Korean2BTests.pendingFiles, Korean3ATests.pendingFiles,
        Korean3BTests.pendingFiles, Korean4ATests.pendingFiles, Korean4BTests.pendingFiles,
    ]

    private static let kit = sources(in: [kitFolder])
    private static let app = sources(in: appFolders)

    private static func sources(in folders: [String]) -> [LanguageSource] {
        folders.flatMap { folder in
            let enumerator = FileManager.default.enumerator(at: exampleRoot.appending(path: folder),
                                                            includingPropertiesForKeys: nil)
            let files = (enumerator?.allObjects ?? []).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            return files.compactMap { file in
                (try? String(contentsOf: file, encoding: .utf8)).map {
                    LanguageSource(name: file.deletingPathExtension().lastPathComponent, text: $0)
                }
            }
        }
    }

    /// An empty or unreadable folder would pass every other test.
    @Test func theSourcesAreFound() {
        let (kitFiles, appFiles) = (Self.kit.count, Self.app.count)
        let callCount = Self.kit.reduce(0) { $0 + $1.languageCalls.count }
        #expect(kitFiles > 100 && appFiles > 50)
        #expect(callCount > 1000)
    }

    @Test func finishedFilesHaveFourTextsAtEverySite() {
        let pending = Set(Self.pendingGroups.joined())
        for source in Self.kit + Self.app where !pending.contains(source.name) {
            let (name, calls) = (source.name, source.twoTextCalls)
            #expect(calls.isEmpty, "\(name)")
        }
        // Internal to the Kit; the app has other values with that name.
        for source in Self.kit where !pending.contains(source.name) {
            let (name, reads) = (source.name, source.pendingReads)
            #expect(reads == 0, "\(name) still reads `pending`")
        }
    }

    @Test func pendingFilesStillHaveSomethingPending() throws {
        let names = Self.pendingGroups.flatMap { $0 }
        #expect(Set(names).count == names.count, "a file is in two groups")
        let kit = Dictionary(Self.kit.map { ($0.name, $0.isPending) }) { first, _ in first }
        for name in names {
            let isPending = try #require(kit[name], "\(name) is pending and does not exist")
            #expect(isPending, "\(name) is finished: take it out of its pending array")
        }
    }

    /// A joined arm or a `default:` compiles for ever, and a comparison picks one side in silence.
    @Test func noSiteHidesAMissingLanguage() {
        for source in Self.kit + Self.app {
            let (name, comparisons) = (source.name, source.languageComparisons)
            let defaults = source.languageSwitchesWithDefault
            #expect(comparisons.isEmpty, "\(name)")
            #expect(defaults == 0, "\(name) has a language switch with `default:`")
            let arms = name == "AppLanguage" ? [] : source.joinedArms
            #expect(arms.isEmpty, "\(name)")
        }
    }

    // MARK: The reader

    @Test func readerFindsEveryTwoTextShape() {
        for text in [#"l.pick(es: "a", en: "b")"#, #"l.pick(es: "a, ko: x, zh: y", en: "b")"#,
                     "l.pick(\n    es: \"a\",\n    // ko: \"x\", zh: \"y\"\n    en: \"b\")",
                     #"l.pick(es: "a", en: l.pick(es: "a", en: "b", ko: "c", zh: "d"))"#,
                     #"l.pick(es: "a", en: "b", ko: "c")"#, #"LocalizedCopy(es: "a", en: "b")"#,
                     #""x \(l.pick(es: "a", en: "b")) y""#, "let r = /\"/\nl.pick(es: \"a\", en: \"b\")",
                     "l.pick(es: \"\"\"\n    ko: \"\n    \"\"\", en: \"b\")"] {
            let calls = LanguageSource(name: "x", text: text).twoTextCalls
            #expect(calls.count == 1, "\(text)")
        }
        for text in [#"l.pick(es: "a", en: "b", ko: "c", zh: "d")"#, #"l.pick(es: a ? "b" : "c", en: d, ko: e, zh: f)"#,
                     "func pick(es: String, en: String) -> String {}", #"// l.pick(es: "a", en: "b")"#,
                     #"let s = "l.pick(es: a, en: b)""#] {
            let calls = LanguageSource(name: "x", text: text).twoTextCalls
            #expect(calls.isEmpty, "\(text)")
        }
    }

    @Test func readerFindsHiddenLanguages() {
        func source(_ text: String) -> LanguageSource { LanguageSource(name: "x", text: text) }
        #expect(source("switch (n, AppLanguage.current.pending) {").pendingReads == 1)
        #expect(source("sink.yield(.pending(x))").pendingReads == 0)
        #expect(source("AppLanguage.current == .en ? a : b").languageComparisons.count == 1)
        #expect(source("if language != AppLanguage.zhHans {}").languageComparisons.count == 1)
        #expect(source("switch l { case .es: 1\ncase .en, .ko, .zhHans: 2 }").joinedArms.count == 1)
        #expect(source("switch l { case (.a, .en), (.a, .ko): 2 }").joinedArms.count == 1)
        #expect(source("switch l { case .en: 1\ncase .ko, .zhHans: 2 }").joinedArms.isEmpty)
        #expect(source("switch l { case .en: 1\ndefault: 2 }").languageSwitchesWithDefault == 1)
        #expect(source("switch l { case .en: switch n { case 1: 1\ndefault: 2 }\ncase .es: 3 }")
            .languageSwitchesWithDefault == 0)
    }
}

/// One Swift file, reduced to its code: string contents and comments are dropped, interpolations stay.
struct LanguageSource {
    let name: String
    private let code: [UInt8]
    private let codeText: String

    init(name: String, text: String) {
        self.name = name
        var reader = CodeReader(bytes: Array(text.utf8))
        code = reader.read()
        codeText = String(decoding: code, as: UTF8.self)
    }

    var isPending: Bool { !twoTextCalls.isEmpty || pendingReads > 0 }

    /// The labels of each call that carries one text per language.
    var languageCalls: [[String]] {
        let calls = /(func\s+)?\b(?:pick|select|LocalizedCopy)\(\s*es\s*:/.wordBoundaryKind(.simple)
        return codeText.matches(of: calls).compactMap { match in
            guard match.1 == nil, let open = match.0.utf8.firstIndex(of: UInt8(ascii: "(")) else { return nil }
            return labels(from: codeText.utf8.distance(from: codeText.startIndex, to: open))
        }
    }

    var twoTextCalls: [[String]] { languageCalls.filter { !$0.contains("ko") || !$0.contains("zh") } }

    var pendingReads: Int { codeText.matches(of: /\w\.pending\b/.wordBoundaryKind(.simple)).count }

    var languageComparisons: [String] {
        let comparison = /[=!]=\s*(?:AppLanguage)?\.(?:es|en|ko|zhHans)\b/.wordBoundaryKind(.simple)
        return codeText.matches(of: comparison).map { String($0.0) }
    }

    var joinedArms: [String] {
        patterns(in: 0..<code.count, nested: true).filter { pattern in
            Self.names(["en"], in: pattern) && Self.names(["ko", "zhHans"], in: pattern)
        }
    }

    var languageSwitchesWithDefault: Int {
        codeText.matches(of: /\bswitch\b/.wordBoundaryKind(.simple)).filter { match in
            var index = codeText.utf8.distance(from: codeText.startIndex, to: match.range.upperBound)
            while index < code.count, code[index] != UInt8(ascii: "{") { index = after(index) }
            guard index < code.count else { return false }
            let arms = patterns(in: (index + 1)..<after(index), nested: false)
            return arms.contains("default") && arms.contains { Self.names(["es", "en", "ko", "zhHans"], in: $0) }
        }.count
    }

    /// Whether a pattern mentions one of these cases.
    private static func names(_ languages: Set<String>, in pattern: String) -> Bool {
        pattern.matches(of: /\.(\w+)/).contains { languages.contains(String($0.1)) }
    }

    // MARK: Walking the code

    private static let openers = Set("([{".utf8)
    private static let closers = Set(")]}".utf8)

    /// The index after this byte, or after the whole group when it opens one.
    private func after(_ start: Int) -> Int {
        guard Self.openers.contains(code[start]) else { return start + 1 }
        var depth = 0
        for index in start..<code.count {
            if Self.openers.contains(code[index]) { depth += 1 }
            if Self.closers.contains(code[index]) { depth -= 1 }
            if depth == 0 { return index + 1 }
        }
        return code.count
    }

    /// The argument labels of the call whose parenthesis is at `open`.
    private func labels(from open: Int) -> [String] {
        let end = after(open) - 1
        var arguments: [String] = []
        var start = open + 1
        var index = start
        while index < end {
            if code[index] == UInt8(ascii: ",") {
                arguments.append(String(decoding: code[start..<index], as: UTF8.self))
                start = index + 1
            }
            index = after(index)
        }
        if start < end { arguments.append(String(decoding: code[start..<end], as: UTF8.self)) }
        return arguments.compactMap { $0.firstMatch(of: /^\s*(\w+)\s*:/).map { String($0.1) } }
    }

    /// The patterns of the `case` arms, plus "default". Without `nested`, only the ones at the top of the range.
    private func patterns(in range: Range<Int>, nested: Bool) -> [String] {
        var found: [String] = []
        var index = range.lowerBound
        while index < range.upperBound {
            guard let word = word(at: index) else {
                index = nested ? index + 1 : after(index)
                continue
            }
            index += word.utf8.count
            if word == "default" { found.append(word) }
            guard word == "case" else { continue }
            let start = index
            while index < range.upperBound, !Set(":{=".utf8).contains(code[index]) { index = after(index) }
            guard index < range.upperBound, code[index] == UInt8(ascii: ":") else { continue }
            found.append(String(decoding: code[start..<index], as: UTF8.self))
        }
        return found
    }

    private func word(at start: Int) -> String? {
        var end = start
        while end < code.count, CodeReader.isWord(code[end]) { end += 1 }
        return end == start ? nil : String(decoding: code[start..<end], as: UTF8.self)
    }
}

/// Copies code and drops comments and the text of strings; `"a \(x) b"` becomes `"(x)"`.
struct CodeReader {
    let bytes: [UInt8]
    private var index = 0
    private var output: [UInt8] = []

    init(bytes: [UInt8]) { self.bytes = bytes }

    static func isWord(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: "_") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
            || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
    }

    mutating func read() -> [UInt8] {
        while index < bytes.count { step() }
        return output
    }

    private func starts(_ text: String) -> Bool {
        guard index < bytes.count, bytes[index] == text.utf8.first else { return false }
        return bytes[index...].starts(with: text.utf8)
    }

    private mutating func step() {
        if starts("//") {
            while index < bytes.count, bytes[index] != UInt8(ascii: "\n") { index += 1 }
        } else if starts("/*") {
            while index < bytes.count, !starts("*/") { index += 1 }
            index += 2
        } else if !readString() {
            output.append(bytes[index])
            index += 1
        }
    }

    /// False, with nothing read, when no string starts here. A quote with no partner on its line is not a string.
    private mutating func readString() -> Bool {
        let start = index
        let kept = output.count
        while index < bytes.count, bytes[index] == UInt8(ascii: "#") { index += 1 }
        let hashes = String(repeating: "#", count: index - start)
        guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else {
            index = start
            return false
        }
        let quote = starts("\"\"\"") ? "\"\"\"" : "\""
        index += quote.utf8.count
        output.append(UInt8(ascii: "\""))
        while index < bytes.count, !starts(quote + hashes) {
            if starts("\\" + hashes + "(") {
                index += 1 + hashes.utf8.count
                readInterpolation()
            } else if starts("\\" + hashes) {
                index += 2 + hashes.utf8.count
            } else if quote.utf8.count == 1, bytes[index] == UInt8(ascii: "\n") {
                index = start
                output.removeSubrange(kept...)
                return false
            } else {
                index += 1
            }
        }
        index += quote.utf8.count + hashes.utf8.count
        output.append(UInt8(ascii: "\""))
        return true
    }

    private mutating func readInterpolation() {
        var depth = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "(") { depth += 1 }
            let closes = bytes[index] == UInt8(ascii: ")")
            step()
            if closes { depth -= 1 }
            if depth == 0 { return }
        }
    }
}
