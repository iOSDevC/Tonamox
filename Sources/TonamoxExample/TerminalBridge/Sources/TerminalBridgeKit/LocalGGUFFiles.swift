import Foundation

/// `.gguf` files sitting directly in one folder (the Terminal app's Documents). Foundation only, so the
/// Kit's tests cover it.
public enum LocalGGUFFiles {
    private static let resourceKeys: [URLResourceKey] = [.isRegularFileKey]

    /// Model files in `directory`, sorted by name; a split is its part 1. Vision projectors (`mmproj`) are not text
    /// models.
    public static func list(in directory: URL, fileManager: FileManager = .default,
                            loadsSplit: (URL) -> Bool = startsCompleteSplit) -> [URL] {
        let contents = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        )) ?? []
        return contents
            .filter { isModelFile($0, loadsSplit: loadsSplit) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Draft heads (`dspark-…`) are left out too: they cannot answer on their own. `loadsSplit` decides for a file named
    /// as a part; the app passes TonamoxCore's check, which also reads the header.
    public static func isModelFile(_ url: URL, loadsSplit: (URL) -> Bool = startsCompleteSplit) -> Bool {
        let name = url.lastPathComponent.lowercased()
        guard name.hasSuffix(".gguf"), name.count > ".gguf".count, !name.contains("mmproj"),
              !isDraftHead(fileName: name) else { return false }
        guard (try? url.resourceValues(forKeys: Set(resourceKeys)))?.isRegularFile == true else { return false }
        return SplitModelName(url.lastPathComponent) == nil || loadsSplit(url)
    }

    /// Part 1 of a split whose other parts are all beside it, going by the names alone.
    public static func startsCompleteSplit(_ url: URL) -> Bool {
        guard let split = SplitModelName(url.lastPathComponent), split.index == 1 else { return false }
        let folder = url.deletingLastPathComponent()
        return split.allParts.allSatisfy { exists(folder.appending(path: $0, directoryHint: .notDirectory)) }
    }

    /// Only the unambiguous markers of TonamoxCore's checker filename rule: `draft` and `mtp-` also name small
    /// chat models published for drafting, and the Kit cannot read the header to tell them apart.
    public static func isDraftHead(fileName: String) -> Bool {
        let lower = fileName.lowercased()
        let stem = lower.hasSuffix(".gguf") ? String(lower.dropLast(5)) : lower
        let words = stem.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.contains { word in draftWords.contains(word) || draftWordPrefixes.contains { word.hasPrefix($0) } }
            || zip(words, words.dropFirst()).contains { draftWordPairs.contains([$0, $1]) }
    }

    static let draftWords: Set<String> = ["dspark", "speculator"]
    static let draftWordPrefixes = ["dflash", "eagle3", "fastmtp"]
    static let draftWordPairs: Set<[String]> = [["fast", "mtp"]]

    /// True when `url` is still a regular file right now.
    public static func exists(_ url: URL, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        let found = fileManager.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
        return found && !isDirectory.boolValue
    }
}
