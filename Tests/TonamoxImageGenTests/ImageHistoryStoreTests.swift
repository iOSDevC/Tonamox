import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import TonamoxImageGen

/// Every test uses its own folder, with a space in its path like the real Application Support.
final class ImageHistoryStoreTests: XCTestCase {
    private var root: URL!
    private var directory: URL!
    private var store: ImageHistoryStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "image history \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        directory = root.appending(path: "Application Support/ImageHistory", directoryHint: .isDirectory)
        store = ImageHistoryStore(directory: directory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    // MARK: Helpers

    private static func record(_ prompt: String = "a cat", at seconds: TimeInterval = 0, index: Int = 0,
                               id: UUID = UUID()) -> ImageHistoryRecord {
        ImageHistoryRecord(id: id, createdAt: Date(timeIntervalSinceReferenceDate: seconds), engine: .coreML,
                           modelID: "m", modelName: "Model", prompt: prompt, finalPrompt: prompt, seed: .max,
                           imageIndex: index, imageCount: 4, width: 8, height: 8)
    }

    private func image(_ type: UTType = .png, side: Int = 8) throws -> URL {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let url = root.appending(path: "source-\(UUID().uuidString)", directoryHint: .notDirectory)
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func folder(_ id: UUID) -> URL {
        directory.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func names(in url: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
    }

    private func write(_ text: String, to name: String, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appending(path: name, directoryHint: .notDirectory))
    }

    private func assertSaveFails(_ record: ImageHistoryRecord, imageAt url: URL, code: CocoaError.Code,
                                 line: UInt = #line) async {
        do {
            try await store.save(record, imageAt: url, startImagePNG: nil)
            XCTFail("the save should fail", line: line)
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, code, line: line)
        }
    }

    // MARK: Saving

    func testSavedRecordIsListedWithItsImageByAnotherStore() async throws {
        let source = try image()
        let record = Self.record()
        let saved = try await store.save(record, imageAt: source, startImagePNG: nil)

        XCTAssertEqual(saved, record)
        let listed = await ImageHistoryStore(directory: directory).records()
        XCTAssertEqual(listed, [record])
        XCTAssertEqual(try Data(contentsOf: store.imageURL(for: record)), try Data(contentsOf: source))
        XCTAssertNil(store.startImageURL(for: record))
        XCTAssertEqual(names(in: directory), [record.id.uuidString])
        XCTAssertEqual(names(in: folder(record.id)), ["image.png", "record.json"])
        XCTAssertEqual(names(in: root).filter { $0.contains("%20") }, [])
    }

    func testStartPictureIsStoredAndMarkedOnTheRecord() async throws {
        let start = try Data(contentsOf: image())
        let saved = try await store.save(Self.record(), imageAt: image(), startImagePNG: start)

        XCTAssertTrue(saved.hasStartImage)
        let listed = await store.records()
        XCTAssertEqual(listed, [saved])
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(store.startImageURL(for: saved))), start)
    }

    func testAnImageInAnotherFormatIsStoredAsPNG() async throws {
        let saved = try await store.save(Self.record(), imageAt: image(.jpeg, side: 24), startImagePNG: nil)

        let stored = try XCTUnwrap(CGImageSourceCreateWithURL(store.imageURL(for: saved) as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(stored) as String?, UTType.png.identifier)
        XCTAssertEqual(CGImageSourceCreateImageAtIndex(stored, 0, nil)?.width, 24)
    }

    func testAFailedSaveLeavesNothingBehind() async throws {
        try write("not an image", to: "notes.txt", in: root)
        await assertSaveFails(Self.record(), imageAt: root.appending(path: "missing.png"), code: .fileReadNoSuchFile)
        await assertSaveFails(Self.record(), imageAt: root.appending(path: "notes.txt"), code: .fileReadCorruptFile)

        XCTAssertEqual(names(in: directory), [])
    }

    func testAnIdAlreadySavedIsNotOverwritten() async throws {
        let first = try await store.save(Self.record("first"), imageAt: image(), startImagePNG: nil)
        let second = Self.record("second", id: first.id)
        await assertSaveFails(second, imageAt: try image(), code: .fileWriteFileExists)

        let listed = await store.records()
        XCTAssertEqual(listed.map(\.prompt), ["first"])
        XCTAssertEqual(names(in: directory), [first.id.uuidString])
    }

    func testConcurrentSavesFromTwoStoresAllSurvive() async throws {
        let stores = [store!, ImageHistoryStore(directory: directory)]
        let source = try image()
        let records = (0..<40).map { Self.record("prompt \($0)", at: Double($0)) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (offset, record) in records.enumerated() {
                group.addTask {
                    _ = await stores[(offset + 1) % 2].records()
                    try await stores[offset % 2].save(record, imageAt: source, startImagePNG: nil)
                }
            }
            try await group.waitForAll()
        }

        let listed = await store.records()
        XCTAssertEqual(listed, records.reversed())
        XCTAssertEqual(names(in: directory), Set(records.map(\.id.uuidString)))
    }

    func testTheFolderIsExcludedFromBackup() async throws {
        try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    // MARK: Caption

    func testTheCaptionChangesWithoutTouchingThePictures() async throws {
        let start = try Data(contentsOf: image(side: 4))
        // Two images of one run: their dates must stay equal or the list would change its order.
        let first = try await store.save(Self.record(at: 780_000_000.123456), imageAt: image(), startImagePNG: start)
        let second = try await store.save(Self.record(at: 780_000_000.123456, index: 1), imageAt: image(),
                                          startImagePNG: nil)
        let picture = try Data(contentsOf: store.imageURL(for: first))

        let changed = try await store.setCaption(" Málaga 🎉\n", of: first.id)
        var expected = first
        expected.caption = "Málaga 🎉"
        XCTAssertEqual(changed, expected)
        var listed = await ImageHistoryStore(directory: directory).records()
        XCTAssertEqual(listed, [expected, second])
        XCTAssertEqual(try Data(contentsOf: store.imageURL(for: first)), picture)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(store.startImageURL(for: first))), start)
        XCTAssertEqual(names(in: folder(first.id)), ["image.png", "start.png", "record.json"])

        try await store.setCaption("  ", of: first.id)
        listed = await store.records()
        XCTAssertEqual(listed, [first, second])
    }

    func testChangingTheCaptionKeepsTheFieldsOfANewerVersion() async throws {
        let saved = try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        let file = folder(saved.id).appending(path: "record.json", directoryHint: .notDirectory)
        let json = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        try Data("{\"addedLater\":[1],\(json.dropFirst())".utf8).write(to: file)

        try await store.setCaption("Madrid", of: saved.id)
        let fields = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        XCTAssertEqual(fields?["addedLater"] as? [Int], [1])
        XCTAssertEqual(fields?["caption"] as? String, "Madrid")
    }

    func testTheCaptionOfADeletedRecordIsNotWritten() async throws {
        let saved = try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        try await store.delete(id: saved.id)
        do {
            try await store.setCaption("Madrid", of: saved.id)
            XCTFail("the record is gone")
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadNoSuchFile)
        }
        XCTAssertEqual(names(in: directory), [])
    }

    // MARK: Listing

    func testNewestComesFirstAndOneRunKeepsItsOrder() async throws {
        for record in [Self.record("old", at: 1), Self.record("run 1", at: 2, index: 1),
                       Self.record("new", at: 3), Self.record("run 0", at: 2, index: 0)] {
            try await store.save(record, imageAt: image(), startImagePNG: nil)
        }
        let listed = await store.records()
        XCTAssertEqual(listed.map(\.prompt), ["new", "run 0", "run 1", "old"])
    }

    func testReadingBeforeTheFirstSaveCreatesNothing() async throws {
        let listed = await store.records()
        let bytes = await store.totalBytes()
        XCTAssertEqual(listed, [])
        XCTAssertEqual(bytes, 0)
        try await store.delete(id: UUID())
        try await store.deleteAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testDamagedRecordsAreSkippedAndStayOnDisk() async throws {
        let good = try await store.save(Self.record("good"), imageAt: image(), startImagePNG: nil)
        let truncated = try await store.save(Self.record("truncated"), imageAt: image(), startImagePNG: nil)
        let withoutImage = try await store.save(Self.record("no image"), imageAt: image(), startImagePNG: nil)
        let withoutJSON = UUID()
        try write("{\"id\":", to: "record.json", in: folder(truncated.id))
        try FileManager.default.removeItem(at: store.imageURL(for: withoutImage))
        try FileManager.default.createDirectory(at: folder(withoutJSON), withIntermediateDirectories: true)

        let listed = await store.records()
        XCTAssertEqual(listed, [good])
        XCTAssertEqual(names(in: directory),
                       Set([good.id, truncated.id, withoutImage.id, withoutJSON].map(\.uuidString)))
    }

    func testARecordFromANewerEngineIsListed() async throws {
        let saved = try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        let json = folder(saved.id).appending(path: "record.json", directoryHint: .notDirectory)
        let text = try String(contentsOf: json, encoding: .utf8)
        try write(text.replacingOccurrences(of: "\"coreML\"", with: "\"bonsai\""), to: "record.json",
                  in: folder(saved.id))

        let listed = await store.records()
        XCTAssertEqual(listed.map(\.engine), [.unknown("bonsai")])
        XCTAssertEqual(listed.map(\.id), [saved.id])
    }

    func testTheIdComesFromTheFolderAndNotFromTheJSON() async throws {
        let saved = try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        let copy = UUID()
        try FileManager.default.copyItem(at: folder(saved.id), to: folder(copy))
        try await store.delete(id: saved.id)

        let listed = await store.records()
        XCTAssertEqual(listed.map(\.id), [copy])
    }

    func testForeignFoldersAndLinksAreNotListed() async throws {
        let outside = root.appending(path: "outside", directoryHint: .isDirectory)
        let saved = try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        try FileManager.default.moveItem(at: folder(saved.id), to: outside)
        try FileManager.default.createSymbolicLink(atPath: folder(saved.id).path, withDestinationPath: outside.path)
        try FileManager.default.copyItem(at: outside, to: directory.appending(path: UUID().uuidString.lowercased()))
        try FileManager.default.copyItem(at: outside, to: directory.appending(path: "notes"))

        let listed = await store.records()
        XCTAssertEqual(listed, [])
    }

    func testLeftoversOfACrashAreRemovedAndNotListed() async throws {
        try write("half", to: "image.png", in: directory.appending(path: ".incoming-\(UUID().uuidString)-x"))
        try write("half", to: "image.png", in: directory.appending(path: ".discarded-\(UUID().uuidString)"))

        let listed = await store.records()
        XCTAssertEqual(listed, [])
        XCTAssertEqual(names(in: directory), [])
    }

    func testASaveRunningInAnotherStoreIsNotTakenForALeftover() async throws {
        let running = ImageHistoryStore.ownIncomingPrefix + "x"
        try write("half", to: "image.png", in: directory.appending(path: running))

        let listed = await store.records()
        XCTAssertEqual(listed, [])
        XCTAssertEqual(names(in: directory), [running])
    }

    // MARK: Deleting

    func testDeletingOneKeepsTheOthers() async throws {
        let first = try await store.save(Self.record("first"), imageAt: image(), startImagePNG: nil)
        let second = try await store.save(Self.record("second"), imageAt: image(), startImagePNG: nil)
        try await store.delete(id: first.id)
        try await store.delete(id: first.id)

        let listed = await store.records()
        XCTAssertEqual(listed, [second])
        XCTAssertEqual(names(in: directory), [second.id.uuidString])
    }

    func testDeletingAllRemovesDamagedRecordsAndLeavesForeignFiles() async throws {
        try await store.save(Self.record(), imageAt: image(), startImagePNG: nil)
        try write("{", to: "record.json", in: folder(UUID()))
        try write("half", to: "image.png", in: directory.appending(path: ".incoming-old"))
        try write("mine", to: "notes.txt", in: directory)
        try await store.deleteAll()

        XCTAssertEqual(names(in: directory), ["notes.txt"])
        let bytes = await store.totalBytes()
        XCTAssertEqual(bytes, 0)
        let again = try await store.save(Self.record("again"), imageAt: image(), startImagePNG: nil)
        let listed = await store.records()
        XCTAssertEqual(listed, [again])
    }

    func testDeletingALinkedFolderKeepsItsTarget() async throws {
        let outside = root.appending(path: "outside", directoryHint: .isDirectory)
        let id = UUID()
        try write("keep", to: "image.png", in: outside)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder(id).path, withDestinationPath: outside.path)
        try await store.delete(id: id)

        XCTAssertEqual(names(in: directory), [])
        XCTAssertEqual(names(in: outside), ["image.png"])
    }

    func testTotalBytesCountsEveryFileOfEveryRecord() async throws {
        let source = try image()
        let start = try Data(contentsOf: image(side: 32))
        let saved = try await store.save(Self.record(), imageAt: source, startImagePNG: start)
        try write("damaged", to: "record.json", in: folder(UUID()))

        let json = try Data(contentsOf: folder(saved.id).appending(path: "record.json"))
        let expected = try Data(contentsOf: source).count + start.count + json.count + "damaged".utf8.count
        let bytes = await store.totalBytes()
        XCTAssertEqual(bytes, Int64(expected))
    }
}
