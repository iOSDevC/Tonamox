import Foundation

/// `.gguf` files sitting directly in one folder (the Terminal app's Documents). Foundation only, so the
/// Kit's tests cover it.
public enum LocalGGUFFiles {
    private static let resourceKeys: [URLResourceKey] = [.isRegularFileKey]

    /// Model files in `directory`, sorted by name. Vision projectors (`mmproj`) are not text models.
    public static func list(in directory: URL, fileManager: FileManager = .default) -> [URL] {
        let contents = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        )) ?? []
        return contents
            .filter { isModelFile($0) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Draft heads (`dspark-…`) are left out too: they cannot answer on their own.
    public static func isModelFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        guard name.hasSuffix(".gguf"), name.count > ".gguf".count, !name.contains("mmproj"),
              !isDraftHead(fileName: name) else { return false }
        return (try? url.resourceValues(forKeys: Set(resourceKeys)))?.isRegularFile == true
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
