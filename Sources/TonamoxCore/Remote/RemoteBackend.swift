import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Adapts a ``RemoteLLMProvider`` to the ``InferenceBackend`` protocol so remote
/// generation flows through the same `TonamoxEngine` / `Tonamox.stream()` path as
/// local models. Honors the cumulative-`onToken` contract (accumulate SSE deltas
/// before each call) and cancellation.
@MainActor
final class RemoteBackend: InferenceBackend {
    let target: RemoteTarget
    private let temperature: Float
    private let reasoning: RemoteReasoning?

    /// Usage the provider reported for the last generation, even one that later failed (for the cost ledger).
    private(set) var lastUsage: TokenUsage?
    /// True once the last generation produced text or reasoning, so a failure after it still cost tokens.
    private(set) var didReceiveOutput = false

    /// What remote generation samples at when the caller passes no temperature.
    nonisolated static let defaultTemperature: Float = 0.7

    init(
        target: RemoteTarget, temperature: Float = RemoteBackend.defaultTemperature, reasoning: RemoteReasoning? = nil
    ) {
        self.target = target
        self.temperature = temperature
        self.reasoning = reasoning
    }

    var isLoaded: Bool { true }

    func load(onProgress: @escaping @MainActor (String) -> Void) async throws {
        onProgress("Using \(target.provider.displayName)")
    }

    func unload() {}

    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await run(system: systemPrompt,
                      messages: [["role": "user", "content": prompt]],
                      maxTokens: maxTokens, onToken: onToken)
    }

    /// The provider wire types carry no grammar or response format.
    func generate(
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        constraint: GenerationConstraint,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        throw GenerationConstraintError.unsupportedBackend(.remote)
    }

    /// The image goes as a JPEG without metadata, scaled to ``maxImagePixelSide``; whether the target's model accepts
    /// images is the caller's check.
    func generate(
        prompt: String,
        image: PlatformImage?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        let encoded = try image.map { image in
            guard let data = Self.jpegData(image) else {
                throw TonamoxError.invalidResponse("The image could not be encoded as JPEG.")
            }
            return RemoteImage(data: data)
        }
        return try await generate(prompt: prompt, systemPrompt: nil, image: encoded, maxTokens: maxTokens,
                                  onToken: onToken)
    }

    /// One user turn with an already encoded image.
    func generate(
        prompt: String,
        systemPrompt: String?,
        image: RemoteImage?,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        try await run(system: systemPrompt, messages: [["role": "user", "content": prompt]], image: image,
                      maxTokens: maxTokens, onToken: onToken)
    }

    /// Long side of the image sent to a provider; a full-resolution photo would cost megabytes of base64 per turn.
    static let maxImagePixelSide: CGFloat = 1024

    static func fittedImageSize(_ pixels: CGSize) -> CGSize {
        let longSide = max(pixels.width, pixels.height)
        let scale = longSide > maxImagePixelSide ? maxImagePixelSide / longSide : 1
        return CGSize(width: max(1, (pixels.width * scale).rounded()),
                      height: max(1, (pixels.height * scale).rounded()))
    }

    /// Redrawn into a fresh bitmap at most ``maxImagePixelSide`` on its long side, so no source metadata survives.
    private static func jpegData(_ image: PlatformImage) -> Data? {
        #if canImport(UIKit)
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let size = fittedImageSize(CGSize(width: image.size.width * image.scale,
                                          height: image.size.height * image.scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        #else
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let size = fittedImageSize(CGSize(width: source.width, height: source.height))
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.draw(source, in: CGRect(origin: .zero, size: size))
        return context.makeImage().flatMap {
            NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        }
        #endif
    }

    func generate(
        messages: [[String: String]],
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        var system: String?
        var msgs = messages
        if let first = msgs.first, first["role"] == "system" {
            system = first["content"]
            msgs.removeFirst()
        }
        return try await run(system: system, messages: msgs, maxTokens: maxTokens, onToken: onToken)
    }

    // MARK: - Core

    private func run(
        system: String?,
        messages: [[String: String]],
        image: RemoteImage? = nil,
        maxTokens: Int,
        onToken: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        lastUsage = nil
        didReceiveOutput = false
        let request = RemoteRequest(
            model: target.modelID, system: system, messages: messages,
            maxTokens: maxTokens, temperature: temperature, image: image, reasoning: reasoning)
        var full = ""
        for try await event in target.provider.stream(request) {
            try Task.checkCancellation()
            switch event {
            case .token(let delta):
                didReceiveOutput = true
                full += delta
                onToken(full)          // cumulative — Tonamox.stream() re-diffs to deltas
            case .reasoning:
                didReceiveOutput = true
            case .usage(let usage):
                lastUsage = usage
            }
        }
        return full
    }
}
