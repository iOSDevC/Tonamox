import Foundation
import Testing
@testable import TonamoxMCP

@Suite("FileSandbox root")
struct SandboxRootTests {
    private func refusal(_ root: String, home: String) -> RootRefusal? {
        do {
            _ = try FileSandbox(root: root, homeDirectory: home)
            return nil
        } catch {
            return error
        }
    }

    @Test func refusesSystemLocations() throws {
        let fixture = try FixtureRoot()
        let home = fixture.parent.appending(path: "home").path(percentEncoded: false)
        #expect(refusal("/", home: home) == .protectedLocation)
        #expect(refusal("/etc", home: home) == .protectedLocation)
        #expect(refusal("/private", home: home) == .protectedLocation)
        #expect(refusal("/dev", home: home) == .protectedLocation)
    }

    @Test func refusesHomeItsAncestorsLibraryAndHiddenFolders() throws {
        let fixture = try FixtureRoot()
        let home = fixture.parent.appending(path: "home dir", directoryHint: .isDirectory)
        for folder in ["Library/Caches", ".ssh", "Projects/.git", "Projects/app"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        let homePath = home.path(percentEncoded: false)
        #expect(refusal(homePath, home: homePath) == .protectedLocation)
        #expect(refusal(fixture.parent.path(percentEncoded: false), home: homePath) == .protectedLocation)
        #expect(refusal(home.appending(path: "Library").path(percentEncoded: false), home: homePath) == .protectedLocation)
        #expect(refusal(home.appending(path: "Library/Caches").path(percentEncoded: false), home: homePath)
                == .protectedLocation)
        #expect(refusal(home.appending(path: ".ssh").path(percentEncoded: false), home: homePath) == .protectedLocation)
        #expect(refusal(home.appending(path: "Projects/.git").path(percentEncoded: false), home: homePath)
                == .protectedLocation)
        #expect(refusal(home.appending(path: "Projects/app").path(percentEncoded: false), home: homePath) == nil)
    }

    @Test func rootThroughSymlinkIsJudgedByItsTarget() throws {
        let fixture = try FixtureRoot()
        let home = fixture.parent.appending(path: "home", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let toHome = fixture.parent.appending(path: "link to home").path(percentEncoded: false)
        try FileManager.default.createSymbolicLink(atPath: toHome, withDestinationPath: home.path(percentEncoded: false))
        #expect(refusal(toHome, home: home.path(percentEncoded: false)) == .protectedLocation)

        let toRoot = fixture.parent.appending(path: "link to root").path(percentEncoded: false)
        try FileManager.default.createSymbolicLink(atPath: toRoot, withDestinationPath: fixture.path)
        let sandbox = try FileSandbox(root: toRoot, homeDirectory: home.path(percentEncoded: false))
        #expect(sandbox.rootPath.hasSuffix("/root dir"))
        #expect(!sandbox.rootPath.contains("link to root"))
    }

    @Test func refusesMissingRootAndFile() throws {
        let fixture = try FixtureRoot()
        try fixture.write("plain.txt", Data("x".utf8))
        let home = fixture.parent.appending(path: "home").path(percentEncoded: false)
        #expect(refusal(fixture.url.appending(path: "absent").path(percentEncoded: false), home: home) == .cannotOpen)
        #expect(refusal(fixture.url.appending(path: "plain.txt").path(percentEncoded: false), home: home) == .cannotOpen)
        #expect(refusal("", home: home) == .cannotOpen)
    }

    @Test func refusesDatalessMaterialization() {
        ProcessHardening.refuseDatalessMaterialization()
        #expect(!ProcessHardening.materializesDatalessFiles)
    }
}

@Suite("FileSandbox paths")
struct SandboxPathTests {
    private func refusal(_ sandbox: FileSandbox, _ path: String, cap: Int = 1_024) -> PathRefusal? {
        do {
            guard case .file(let file) = try sandbox.resolve(path) else { return .notRegularFile }
            _ = try sandbox.read(file, cap: cap)
            return nil
        } catch {
            return error
        }
    }

    @Test func refusesTraversalNulTildeAndOutsidePaths() throws {
        let fixture = try FixtureRoot()
        try fixture.write("a.txt", Data("a".utf8))
        let sandbox = try fixture.sandbox()
        #expect(refusal(sandbox, "../root dir/a.txt") == .invalidPath)
        #expect(refusal(sandbox, "sub/../a.txt") == .invalidPath)
        #expect(refusal(sandbox, "a.txt\0.png") == .invalidPath)
        #expect(refusal(sandbox, "~/a.txt") == .invalidPath)
        #expect(refusal(sandbox, "") == .invalidPath)
        #expect(refusal(sandbox, "/etc/hosts") == .outsideRoot)
        #expect(refusal(sandbox, fixture.parent.path(percentEncoded: false) + "/root dirx/a.txt") == .outsideRoot)
        #expect(refusal(sandbox, "a.txt") == nil)
        #expect(refusal(sandbox, "./a.txt") == nil)
        #expect(refusal(sandbox, fixture.url.appending(path: "a.txt").path(percentEncoded: false)) == nil)
        #expect(refusal(sandbox, sandbox.rootPath + "/a.txt") == nil)
    }

    @Test func refusesHiddenAndSecretNamesWhenNamed() throws {
        let fixture = try FixtureRoot()
        let secret = Data("secret".utf8)
        for name in [".env", ".env.local", "server.pem", "tls.key", "id_ed25519", "cert.p12", ".git/config"] {
            try fixture.write(name, secret)
        }
        let sandbox = try fixture.sandbox()
        for name in [".env", ".env.local", "server.pem", "tls.key", "id_ed25519", "cert.p12", ".git/config"] {
            #expect(refusal(sandbox, name) == .hiddenOrSecret, "\(name)")
        }
    }

    @Test func refusesSymlinkedFileAndDirectory() throws {
        let fixture = try FixtureRoot()
        try fixture.write("real.txt", Data("real".utf8))
        try fixture.symlink("link.txt", to: fixture.url.appending(path: "real.txt").path(percentEncoded: false))
        try fixture.symlink("hosts", to: "/etc/hosts")
        try fixture.symlink("etc", to: "/etc")
        let sandbox = try fixture.sandbox()
        #expect(refusal(sandbox, "link.txt") == .symlink)
        #expect(refusal(sandbox, "hosts") == .symlink)
        #expect(refusal(sandbox, "etc/hosts") == .symlink)
    }

    @Test func fifoBehindSymlinkedDirectoryOrInsideRootDoesNotBlock() async throws {
        let fixture = try FixtureRoot()
        let outside = fixture.parent.appending(path: "outside dir", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FixtureRoot.makeFIFO(at: outside.appending(path: "pipe").path(percentEncoded: false))
        try FixtureRoot.makeFIFO(at: fixture.url.appending(path: "inner pipe").path(percentEncoded: false))
        try fixture.symlink("dev", to: outside.path(percentEncoded: false))
        let sandbox = try fixture.sandbox()
        let answers = Mailbox<PathRefusal?>()
        Thread.detachNewThread {
            answers.put(self.refusal(sandbox, "dev/pipe"))
            answers.put(self.refusal(sandbox, "inner pipe"))
        }
        #expect(await answers.take(timeout: .seconds(5)) == .some(.symlink))
        #expect(await answers.take(timeout: .seconds(5)) == .some(.notRegularFile))
    }

    @Test func refusesHardLinksAndOversizedFiles() throws {
        let fixture = try FixtureRoot()
        try fixture.write("original.txt", Data("shared".utf8))
        try fixture.hardLink("alias.txt", to: "original.txt")
        try fixture.write("exact.bin", Data(repeating: 7, count: 1_024))
        try fixture.write("over.bin", Data(repeating: 7, count: 1_025))
        let sandbox = try fixture.sandbox()
        #expect(refusal(sandbox, "alias.txt") == .hardLink)
        #expect(refusal(sandbox, "original.txt") == .hardLink)
        #expect(refusal(sandbox, "exact.bin", cap: 1_024) == nil)
        #expect(refusal(sandbox, "over.bin", cap: 1_024) == .tooLarge)
    }

    @Test func readPrefixStopsAtTheLimit() throws {
        let fixture = try FixtureRoot()
        try fixture.write("big.bin", Data(repeating: 1, count: 100_000))
        let sandbox = try fixture.sandbox()
        let prefix = try sandbox.readPrefix(sandbox.sandboxPath("big.bin"), limit: 10)
        #expect(prefix.bytes.count == 10)
        #expect(prefix.size == 100_000)
    }

    @Test func listingSkipsHiddenAndSymlinksAndHonoursDepth() throws {
        let fixture = try FixtureRoot()
        try fixture.write("b.png", Data())
        try fixture.write("a.png", Data())
        try fixture.write(".env", Data())
        try fixture.write("id_rsa", Data())
        try fixture.write("sub/c.png", Data())
        try fixture.write("sub/deeper/d.png", Data())
        try fixture.symlink("loop", to: ".")
        let sandbox = try fixture.sandbox()
        let root = try sandbox.sandboxPath(".")
        let flat = try sandbox.list(root, recursive: false)
        #expect(flat.files.map(\.display) == ["a.png", "b.png"])
        #expect(flat.hiddenCount == 2)
        #expect(flat.skipped.map(\.path.display) == ["loop"])
        let deep = try sandbox.list(root, recursive: true, maxDepth: 2)
        #expect(deep.files.map(\.display) == ["a.png", "b.png", "sub/c.png"])
        let deepest = try sandbox.list(root, recursive: true)
        #expect(deepest.files.map(\.display) == ["a.png", "b.png", "sub/c.png", "sub/deeper/d.png"])
    }
}
