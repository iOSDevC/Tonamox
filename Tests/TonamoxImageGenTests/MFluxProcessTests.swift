#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import XCTest
@testable import TonamoxImageGen

/// Drives the subprocess code with small shell scripts in a temporary folder. The real mflux never runs here.
final class MFluxProcessTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mflux fake \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(Data(base64Encoded: Self.onePixelPNG)).write(to: folder.appendingPathComponent("pixel.png"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Seed and output

    func testSeedIsPickedPassedAndReturnedWhenTheRequestHasNone() async throws {
        let engine = MFluxEngine(executableOverride: try script(Self.writeImage))
        let result = try await finish { try await engine.generate(ImageGenRequest(prompt: "x")) }.get()
        defer { try? FileManager.default.removeItem(at: result.fileURL.deletingLastPathComponent()) }

        let arguments = try recordedArguments()
        let flag = try XCTUnwrap(arguments.firstIndex(of: "--seed"))
        XCTAssertEqual(arguments[flag + 1], String(try XCTUnwrap(result.seed)))
    }

    func testSeedOfTheRequestIsKept() async throws {
        let engine = MFluxEngine(executableOverride: try script(Self.writeImage))
        let request = ImageGenRequest(prompt: "x", seed: .max)
        let result = try await finish { [folder] in
            try await engine.generate(request, outputDirectory: folder)
        }.get()
        XCTAssertEqual(result.seed, .max)
        XCTAssertTrue(try recordedArguments().contains(String(UInt64.max)))
    }

    func testTwoRunsWithOneSeedIntoOneFolderKeepBothImages() async throws {
        let engine = MFluxEngine(executableOverride: try script(Self.writeImage))
        let output = folder.appendingPathComponent("pictures {a}")
        let request = ImageGenRequest(prompt: "x", seed: 7)
        let first = try await finish { try await engine.generate(request, outputDirectory: output) }.get()
        let second = try await finish { try await engine.generate(request, outputDirectory: output) }.get()

        XCTAssertNotEqual(first.fileURL, second.fileURL)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path).count, 2)
    }

    func testTheFileMfluxMadeIsKeptUnlessItsMetadataIsRemoved() async throws {
        let secret = "/Users/someone/Loras/client.safetensors"
        let original = try pictureCarrying(secret)
        try original.write(to: folder.appendingPathComponent("pixel.png"))
        let executable = try script(Self.writeImage)

        let kept = try await output(of: MFluxEngine(executableOverride: executable))
        let cleaned = try await output(of: MFluxEngine(executableOverride: executable, removesMetadata: true))

        XCTAssertEqual(kept, original)
        XCTAssertNotNil(original.range(of: Data(secret.utf8)), "the fixture carries the path")
        XCTAssertNil(cleaned.range(of: Data(secret.utf8)))
        XCTAssertEqual(try pixels(of: cleaned), try pixels(of: original))
    }

    func testAnUnreadableImageIsOutputMissingAndLeavesNothingWhenMetadataIsRemoved() async throws {
        let engine = MFluxEngine(executableOverride: try script(#"echo junk > "$out""#), removesMetadata: true)
        let destination = folder.appendingPathComponent("junk")
        let outcome = try await finish {
            try await engine.generate(ImageGenRequest(prompt: "x"), outputDirectory: destination)
        }
        guard case .failure(ImageGenError.outputMissing) = outcome else { return XCTFail("got \(outcome)") }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), [])
    }

    private func output(of engine: MFluxEngine) async throws -> Data {
        let result = try await finish { [folder] in
            try await engine.generate(ImageGenRequest(prompt: "x"), outputDirectory: folder)
        }.get()
        return try Data(contentsOf: result.fileURL)
    }

    private func pictureCarrying(_ text: String) throws -> Data {
        let picture = try StartImageFixtures.picture(width: 6, height: 4) { context in
            context.setFillColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 3, height: 4))
        }
        return try StartImageFixtures.encoded(picture, as: .png, properties: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: text],
            kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: text]
        ])
    }

    private func pixels(of png: Data) throws -> Data {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return try XCTUnwrap(picture.dataProvider?.data as Data?)
    }

    func testExitZeroWithoutAnImageIsOutputMissing() async throws {
        let engine = MFluxEngine(executableOverride: try script("exit 0"))
        let outcome = try await finish { try await engine.generate(ImageGenRequest(prompt: "x")) }
        guard case .failure(ImageGenError.outputMissing) = outcome else { return XCTFail("got \(outcome)") }
    }

    // MARK: - Failures

    func testLargeErrorOutputDoesNotDeadlockAndKeepsItsTail() async throws {
        let detail = try await failureDetail("""
            head -c 5000000 /dev/zero | tr '\\0' 'x' >&2
            echo last-line >&2
            exit 3
            """)
        XCTAssertTrue(detail.hasSuffix("last-line\n"))
        XCTAssertEqual(detail.utf8.count, 2000)
    }

    func testSilentFailureNamesTheExitCodeOrTheSignal() async throws {
        let exited = try await failureDetail("exit 7")
        XCTAssertEqual(exited, "exit 7")
        let killed = try await failureDetail("kill -9 $$")
        XCTAssertEqual(killed, "signal 9")
    }

    func testGrandchildHoldingTheErrorOutputDoesNotDelayTheResult() async throws {
        let start = ContinuousClock.now
        let detail = try await failureDetail("""
            sleep 60 &
            echo $! > "$here/pid"
            echo broken >&2
            exit 3
            """)
        let elapsed = ContinuousClock.now - start
        let grandchild = try recordedPID()
        XCTAssertEqual(kill(grandchild, 0), 0, "the grandchild must outlive the call for this test to mean anything")
        kill(grandchild, SIGKILL)
        XCTAssertEqual(detail, "broken\n")
        XCTAssertLessThan(elapsed, .seconds(15))
    }

    func testMissingExecutableThrowsInsteadOfHanging() async throws {
        let missing = folder.appendingPathComponent("absent")
        let outcome = try await finish { try await MFluxProcess.run(executable: missing, arguments: []) }
        XCTAssertThrowsError(try outcome.get())
    }

    // MARK: - Cancel

    func testCancelEndsTheProcessAndRemovesItsOutput() async throws {
        let engine = MFluxEngine(executableOverride: try script("""
            cp "$here/pixel.png" "$out"
            echo $$ > "$here/pid"
            exec sleep 60
            """))
        let output = folder.appendingPathComponent("pictures")
        let outcome = try await finish(cancellingWhen: hasRecordedPID) {
            try await engine.generate(ImageGenRequest(prompt: "x"), outputDirectory: output)
        }
        assertCancelled(outcome)
        XCTAssertEqual(kill(try recordedPID(), 0), -1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path), [])
    }

    func testProcessThatIgnoresTerminationIsKilledAfterTheGracePeriod() async throws {
        let stubborn = try script("""
            trap '' TERM
            echo $$ > "$here/pid"
            while :; do sleep 0.05; done
            """)
        let start = ContinuousClock.now
        let outcome = try await finish(cancellingWhen: hasRecordedPID) {
            try await MFluxProcess.run(executable: stubborn, arguments: [], gracePeriod: .milliseconds(400))
        }
        assertCancelled(outcome)
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, .milliseconds(400))
        XCTAssertEqual(kill(try recordedPID(), 0), -1)
    }

    func testCancelBeforeTheStartNeverLaunchesTheProcess() async throws {
        let recorder = try script(#"echo $$ > "$here/pid""#)
        let direct = try await finish {
            withUnsafeCurrentTask { $0?.cancel() }
            try await MFluxProcess.run(executable: recorder, arguments: [])
        }
        assertCancelled(direct)

        let output = folder.appendingPathComponent("pictures")
        let throughEngine = try await finish {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await MFluxEngine(executableOverride: recorder)
                .generate(ImageGenRequest(prompt: "x"), outputDirectory: output)
        }
        assertCancelled(throughEngine)
        XCTAssertFalse(hasRecordedPID())
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testCancelRacingWithTheExitAlwaysFinishes() async throws {
        let brief = try script("exit 0")
        var cancelled = 0
        for step in 0..<80 {
            let outcome = try await outcomeOfRace(brief, cancelAfter: .microseconds(step * 250))
            switch outcome {
            case .success: break
            case .failure(is CancellationError): cancelled += 1
            case .failure(let error): XCTFail("step \(step): \(error)")
            }
        }
        XCTAssertGreaterThan(cancelled, 0)
    }

    // MARK: - Threads

    func testRunsDoNotOccupyTheCooperativePool() async throws {
        let runs = ProcessInfo.processInfo.activeProcessorCount * 2 + 2
        let waiting = try script("""
            : > "$here/started-$$"
            tries=0
            while [ ! -e "$here/go" ]; do
              tries=$((tries + 1)); [ $tries -gt 400 ] && exit 9
              sleep 0.05
            done
            """)
        let folder = folder
        let outcome = try await finish {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<runs {
                    group.addTask { try await MFluxProcess.run(executable: waiting, arguments: []) }
                }
                // Released only once every run is in flight, which needs more threads than the pool has if runs block.
                group.addTask {
                    while try Self.startedRuns(in: folder) < runs { try await Task.sleep(for: .milliseconds(20)) }
                    try Data().write(to: folder.appendingPathComponent("go"))
                }
                try await group.waitForAll()
            }
        }
        XCTAssertNoThrow(try outcome.get())
    }

    // MARK: - Helpers

    private static let onePixelPNG =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="

    /// Undoes the brace escaping, as mflux's `str.format` does.
    private static let writeImage = #"cp "$here/pixel.png" "$(printf '%s' "$out" | sed 's/{{/{/g; s/}}/}/g')""#

    private func script(_ body: String) throws -> URL {
        let file = folder.appendingPathComponent("mflux-generate")
        let prelude = """
            #!/bin/sh
            here=$(dirname "$0")
            printf '%s\\n' "$@" > "$here/arguments"
            for argument in "$@"; do
              [ "$previous" = "--output" ] && out="$argument"
              previous="$argument"
            done

            """
        try Data((prelude + body + "\n").utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    private func recordedArguments() throws -> [String] {
        try String(contentsOf: folder.appendingPathComponent("arguments"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
    }

    private func recordedPID() throws -> pid_t {
        let text = try String(contentsOf: folder.appendingPathComponent("pid"), encoding: .utf8)
        return try XCTUnwrap(pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private func hasRecordedPID() -> Bool {
        (try? recordedPID()) != nil
    }

    private static func startedRuns(in folder: URL) throws -> Int {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).count { $0.hasPrefix("started-") }
    }

    private func failureDetail(_ body: String) async throws -> String {
        let failing = try script(body)
        let outcome = try await finish { try await MFluxProcess.run(executable: failing, arguments: []) }
        guard case .failure(ImageGenError.generationFailed(let detail)) = outcome else {
            XCTFail("got \(outcome)")
            return ""
        }
        return detail
    }

    private func outcomeOfRace(_ executable: URL, cancelAfter delay: Duration) async throws -> Result<Void, any Error> {
        let work = Task { try await MFluxProcess.run(executable: executable, arguments: []) }
        try await Task.sleep(for: delay)
        work.cancel()
        return try await finish { try await work.value }
    }

    private func assertCancelled<Output>(_ outcome: Result<Output, any Error>, line: UInt = #line) {
        guard case .failure(is CancellationError) = outcome else { return XCTFail("got \(outcome)", line: line) }
    }

    /// The outcome of `operation`, or a failure after 30 s, so a hang does not stop the whole suite.
    private func finish<Output: Sendable>(
        cancellingWhen isReady: (() -> Bool)? = nil,
        _ operation: @escaping @Sendable () async throws -> Output
    ) async throws -> Result<Output, any Error> {
        let ended = expectation(description: "ended")
        let box = OutcomeBox<Output>()
        let work = Task {
            let result: Result<Output, any Error>
            do { result = .success(try await operation()) } catch { result = .failure(error) }
            box.outcome.withLock { $0 = result }
            ended.fulfill()
        }
        if let isReady {
            let deadline = ContinuousClock.now + .seconds(20)
            while !isReady(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            work.cancel()
        }
        await fulfillment(of: [ended], timeout: 30)
        work.cancel()
        return try XCTUnwrap(box.outcome.withLock { $0 })
    }
}

private final class OutcomeBox<Output: Sendable>: Sendable {
    let outcome = Mutex<Result<Output, any Error>?>(nil)
}
#endif
