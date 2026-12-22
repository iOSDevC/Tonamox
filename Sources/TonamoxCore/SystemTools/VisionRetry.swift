import Foundation

/// One retry for Vision text recognition when it fails with the Neural Engine error that can follow a cold model
/// compile (TD-109). Any other error, a second failure, or cancellation is thrown unchanged; only a second e5rt
/// failure is reported as "failed again".
enum VisionRetry {

    /// The error type is private to Vision (`TextRecognition.CRImageReaderError`), so it is matched by its bridged
    /// domain plus the case name; the NSError code is only the case's position and is not relied on.
    static let transientDomain = "TextRecognition.CRImageReaderError"
    static let transientCase = "e5rtError"

    /// Short on purpose: no wait between 0.5 s and 40 s recovered a stuck process in probes, so the pause only
    /// bounds the latency a retry adds under the MCP deadlines.
    static let pause: Duration = .milliseconds(500)

    static func isTransient(_ error: any Error) -> Bool {
        (error as NSError).domain == transientDomain && String(describing: error).hasPrefix(transientCase)
    }

    static func run<Value>(
        pause: Duration = pause,
        sleep: (Duration) throws -> Void = sleepUnlessCancelled,
        report: (Bool) -> Void = log(recovered:),
        _ attempt: () throws -> Value
    ) throws -> Value {
        do {
            return try attempt()
        } catch where isTransient(error) {
            try Task.checkCancellation()
            try sleep(pause)
            try Task.checkCancellation()
            do {
                let value = try attempt()
                report(true)
                return value
            } catch {
                if isTransient(error) { report(false) }
                throw error
            }
        }
    }

    static func run<Value>(
        pause: Duration = pause,
        sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        report: (Bool) -> Void = log(recovered:),
        _ attempt: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await attempt()
        } catch where isTransient(error) {
            try Task.checkCancellation()
            try await sleep(pause)
            try Task.checkCancellation()
            do {
                let value = try await attempt()
                report(true)
                return value
            } catch {
                if isTransient(error) { report(false) }
                throw error
            }
        }
    }

    /// The OCR entry points are synchronous public API, so the pause blocks; it wakes every 50 ms to honour
    /// cancellation.
    static func sleepUnlessCancelled(_ duration: Duration) throws {
        let deadline = ContinuousClock.now.advanced(by: duration)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    // stderr, not a Logger: tonamox-mcp speaks JSON-RPC on stdout, and test logs must show the retry.
    static func log(recovered: Bool) {
        #if DEBUG
        let line = "tonamox: vision e5rt retry \(recovered ? "recovered" : "failed again")\n"
        FileHandle.standardError.write(Data(line.utf8))
        #endif
    }
}
