#if canImport(MLXLLM)
import CoreImage
import Foundation
import MLXLMCommon

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A chat turn as MLX vision models take it, its image never written to disk.
enum MLXImageInput {
    /// Throws ``TonamoxError/imageProcessingFailed`` when `image` cannot be encoded as JPEG.
    static func turn(prompt: String, image: PlatformImage?) throws -> UserInput {
        let images = try image.map { [try inMemory($0)] } ?? []
        // Not `UserInput(prompt:images:)`: it leaves `images`, which the processors read, empty.
        return UserInput(chat: [.user(prompt, images: images)])
    }

    private static func inMemory(_ image: PlatformImage) throws -> UserInput.Image {
        guard let data = jpegData(image), let decoded = CIImage(data: data) else {
            throw TonamoxError.imageProcessingFailed
        }
        return .ciImage(decoded)
    }

    private static func jpegData(_ image: PlatformImage) -> Data? {
#if canImport(UIKit)
        return image.jpegData(compressionQuality: 0.9)
#else
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .jpeg, properties: [:])
#endif
    }

    // MARK: - Files of earlier versions

    /// Removes, once per process, the images earlier versions wrote and a killed app left behind. The hour spares one
    /// that another process with an earlier version is using: on macOS they share the temporary folder.
    static let leftoverSweep = Task.detached(priority: .utility) {
        removeLeftovers(in: FileManager.default.temporaryDirectory, writtenBefore: Date.now.addingTimeInterval(-3600))
    }

    static func removeLeftovers(in folder: URL, writtenBefore limit: Date) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        for file in files where isLeftoverName(file.lastPathComponent) {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let written = values.contentModificationDate, written < limit else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// `mlxedge_<uuid>.jpg`
    private static func isLeftoverName(_ name: String) -> Bool {
        let prefix = "mlxedge_", suffix = ".jpg"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) != nil
    }
}
#endif
