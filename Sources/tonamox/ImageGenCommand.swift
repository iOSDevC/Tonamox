import Darwin
import Foundation
import TonamoxImageGen

extension TonamoxCLI {
    /// `tonamox imagegen`: drives mflux (FLUX on MLX). macOS only, requires `uv tool install mflux`. The PNG's path →
    /// stdout; progress and the seed → stderr.
    static func runImageGen(_ args: [String]) async throws {
        let command: ImageGenCommandLine
        do {
            command = try ImageGenCommandLine.parse(args)
        } catch let error as ImageGenUsageError {
            err("tonamox imagegen: \(error.message)\n" + ImageGenCommandLine.usage)
            exit(2)
        }
        guard case .generate(let request, let outputDirectory) = command else {
            print(ImageGenCommandLine.usage, terminator: "")
            exit(0)
        }

        let engine = MFluxEngine()
        guard engine.isAvailable else {
            throw ImageGenError.engineNotFound(installHint: MFluxEngine.installHint)
        }
        let loraNote = request.loras.isEmpty ? "" : ", \(request.loras.count) LoRA"
        err("Generating \(request.width)×\(request.height) (\(request.model)\(loraNote)) — this can take a while…\n")

        do {
            let result = try await stoppingOnSignal {
                try await engine.generate(request, outputDirectory: outputDirectory)
            }
            print(result.fileURL.path)
            if let seed = result.seed { err("— seed \(seed)\n") }
        } catch is CancellationError {
            exit(130)
        }
    }

    /// Ctrl-C or SIGTERM cancels `operation` and waits for it: mflux has its own process group, so the terminal's
    /// signal does not reach it, and quitting first would leave it running.
    static func stoppingOnSignal<Output: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        let work = Task(operation: operation)
        let sources = [SIGINT, SIGTERM].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                FileHandle.standardError.write(Data("\nStopping mflux…\n".utf8))
                work.cancel()
            }
            source.resume()
            return source
        }
        defer { sources.forEach { $0.cancel() } }
        return try await work.value
    }
}
