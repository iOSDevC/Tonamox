import Foundation
import XCTest
@testable import TonamoxImageGen

final class ImageHistoryRecordTests: XCTestCase {
    private static let requiredFields = """
        "id": "6F9619FF-8B86-4011-B42D-00C04FC964FF", "createdAt": 780000000.25, "modelID": "m", "modelName": "Model",
        "prompt": "a cat", "finalPrompt": "a cat, photo", "negativePrompt": "", "imageIndex": 1, "imageCount": 4,
        "width": 512, "height": 512, "hasStartImage": false
        """

    private func decode(_ json: String) throws -> ImageHistoryRecord {
        try JSONDecoder().decode(ImageHistoryRecord.self, from: Data(json.utf8))
    }

    private func roundTrip(_ record: ImageHistoryRecord) throws -> ImageHistoryRecord {
        try JSONDecoder().decode(ImageHistoryRecord.self, from: JSONEncoder().encode(record))
    }

    func testEveryFieldSurvivesARoundTrip() throws {
        let record = ImageHistoryRecord(
            createdAt: Date(timeIntervalSinceReferenceDate: 780_000_000.123456), engine: .coreML, modelID: "hf:o/r/c",
            modelName: "Stable Diffusion", modelRevision: "abc", prompt: "un faro \"rojo\"",
            finalPrompt: "un faro, óleo", styleID: "oil", negativePrompt: "blurry", steps: 20, guidance: 7.5,
            seed: .max, imageIndex: 3, imageCount: 4, computeUnits: DiffusionComputeUnits.gpu.rawValue,
            width: 512, height: 768, elapsedSeconds: 12.34,
            strength: 0.6, hasStartImage: true, caption: "Málaga 🎉")
        XCTAssertEqual(try roundTrip(record), record)
    }

    func testKnownEnginesKeepTheirStoredNames() throws {
        for (engine, name) in [(ImageHistoryRecord.Engine.coreML, "coreML"), (.flux, "flux"),
                               (.imagePlayground, "imagePlayground")] {
            XCTAssertEqual(engine.rawValue, name)
            XCTAssertEqual(try decode("{\"engine\": \"\(name)\", \(Self.requiredFields)}").engine, engine)
        }
    }

    func testUnknownEngineKeepsTheRecordAndItsName() throws {
        let record = try decode("{\"engine\": \"bonsai\", \(Self.requiredFields)}")
        XCTAssertEqual(record.engine, .unknown("bonsai"))
        XCTAssertEqual(record.prompt, "a cat")
        XCTAssertEqual(try roundTrip(record), record)
    }

    func testMissingOptionalFieldsAndExtraFieldsDecode() throws {
        let record = try decode("{\"engine\": \"flux\", \"addedLater\": [1], \(Self.requiredFields)}")
        XCTAssertNil(record.seed)
        XCTAssertNil(record.modelRevision)
        XCTAssertNil(record.strength)
        XCTAssertNil(record.caption)
        XCTAssertEqual(record.imageIndex, 1)
    }

    func testABlankCaptionIsNone() {
        func record(_ caption: String?) -> ImageHistoryRecord {
            ImageHistoryRecord(engine: .flux, modelID: "m", modelName: "Model", prompt: "a cat", finalPrompt: "a cat",
                               width: 8, height: 8, caption: caption)
        }
        XCTAssertNil(record(" \n").caption)
        XCTAssertEqual(record(" one\nline ").caption, "one line")
    }
}
