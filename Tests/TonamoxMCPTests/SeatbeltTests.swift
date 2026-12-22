import Foundation
import Testing
@testable import TonamoxMCP

@Suite("Seatbelt profile")
struct SeatbeltTests {
    /// Runs `script` under the profile with sandbox-exec, which applies the same SBPL as `sandbox_init`.
    private func run(profile: String, script: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        process.arguments = ["-p", profile, "/bin/sh", "-c", script, "sh"] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    @Test func blocksNetworkWritesAndReadsOutsideTheRoot() throws {
        let fixture = try FixtureRoot()
        try fixture.write("inside.txt", Data("inside".utf8))
        let home = fixture.parent.appending(path: "home dir", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home.appending(path: "Library/Caches"),
                                                withIntermediateDirectories: true)
        let secret = home.appending(path: "secret.txt")
        try Data("secret".utf8).write(to: secret)
        let sandbox = try fixture.sandbox()
        let paths = ProcessHardening.SeatbeltPaths(root: sandbox.rootPath, home: home.path(percentEncoded: false),
                                                   executableDirectory: "/nonexistent", userDirectories: [])
        let script = """
        cat "$1/inside.txt" >/dev/null 2>&1 && echo read-root-ok
        cat "$2" >/dev/null 2>&1 || echo read-home-denied
        (echo x > "$1/new.txt") 2>/dev/null || echo write-root-denied
        /usr/bin/curl -sv --max-time 2 http://127.0.0.1:1/ 2>&1 | grep -q "not permitted" && echo network-denied
        """
        let output = try run(profile: ProcessHardening.seatbeltProfile(paths), script: script,
                             arguments: [sandbox.rootPath, secret.path(percentEncoded: false)])
        #expect(output.contains("read-root-ok"), "\(output)")
        #expect(output.contains("read-home-denied"), "\(output)")
        #expect(output.contains("write-root-denied"), "\(output)")
        #expect(output.contains("network-denied"), "\(output)")
        #expect(!FileManager.default.fileExists(atPath: fixture.url.appending(path: "new.txt").path(percentEncoded: false)))
    }

    @Test func cacheDirectoriesAreResolvedBecauseSeatbeltMatchesRealPaths() {
        #expect(ProcessHardening.SeatbeltPaths.canonical("/var/folders") == "/private/var/folders")
        let current = ProcessHardening.SeatbeltPaths.current(root: "/tmp")
        #expect(current.userDirectories.count == 2)
        #expect(current.userDirectories.allSatisfy { $0.hasPrefix("/private/var/folders/") })
        #expect(!current.home.hasSuffix("/"))
    }

    @Test func pathsAreQuotedAsSBPLStrings() {
        #expect(ProcessHardening.sbplString("/a \"b\"\\c\n") == "\"/a \\\"b\\\"\\\\c\"")
        let profile = ProcessHardening.seatbeltProfile(.init(root: "/x\") (allow network*", home: "/h",
                                                             executableDirectory: "/e", userDirectories: []))
        #expect(profile.contains(#"(subpath "/x\") (allow network*")"#))
    }
}
