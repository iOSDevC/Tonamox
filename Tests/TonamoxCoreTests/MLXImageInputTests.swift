#if canImport(MLXLLM)
import CoreGraphics
import Foundation
import MLXLMCommon
import Testing
@testable import TonamoxCore

/// The image a vision model gets and the clean-up of earlier versions' files. No model.
struct MLXImageInputTests {
    private func picture(width: Int, height: Int) throws -> PlatformImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try #require(context.makeImage())
#if canImport(UIKit)
        return PlatformImage(cgImage: cgImage)
#else
        return PlatformImage(cgImage: cgImage, size: CGSize(width: width, height: height))
#endif
    }

    private func imageFiles() throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
        return Set(names.filter { $0.hasPrefix("mlxedge_") })
    }

    @Test func theTurnCarriesTheImageInMemoryAtItsSize() throws {
        let before = try imageFiles()
        let input = try MLXImageInput.turn(prompt: "Hi", image: picture(width: 64, height: 48))
        guard input.images.count == 1, case .ciImage(let image) = input.images[0] else {
            Issue.record("no image in memory: \(input.images)")
            return
        }
        #expect(image.extent == CGRect(x: 0, y: 0, width: 64, height: 48))
        #expect(try imageFiles().isSubset(of: before))
    }

    @Test func aTurnWithoutAnImageCarriesNone() throws {
        #expect(try MLXImageInput.turn(prompt: "Hi", image: nil).images.isEmpty)
    }

    @Test func anImageThatCannotBeEncodedThrows() {
        #expect {
            _ = try MLXImageInput.turn(prompt: "Hi", image: PlatformImage())
        } throws: { error in
            if case TonamoxError.imageProcessingFailed = error { true } else { false }
        }
    }

    @Test func theCleanUpRemovesOnlyOldFilesWithThatName() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "tonamox image sweep \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date.now
        func write(_ name: String, minutesAgo: Double) throws {
            let file = folder.appending(path: name)
            try Data("x".utf8).write(to: file)
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(-minutesAgo * 60)], ofItemAtPath: file.path)
        }
        let old = "mlxedge_\(UUID().uuidString).jpg", recent = "mlxedge_\(UUID().uuidString).jpg"
        let others = ["mlxedge_notes.jpg", "mlxedge_\(UUID().uuidString).png", "\(UUID().uuidString).jpg"]
        try write(old, minutesAgo: 90)
        try write(recent, minutesAgo: 10)
        for name in others { try write(name, minutesAgo: 90) }
        let directory = "mlxedge_\(UUID().uuidString).jpg"
        try FileManager.default.createDirectory(at: folder.appending(path: directory), withIntermediateDirectories: false)
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-90 * 60)], ofItemAtPath: folder.appending(path: directory).path)

        MLXImageInput.removeLeftovers(in: folder, writtenBefore: now.addingTimeInterval(-3600))

        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(left) == Set(others + [recent, directory]))
    }
}
#endif
