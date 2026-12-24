import CoreML
import XCTest
#if canImport(StableDiffusion)
import StableDiffusion
#endif
@testable import TonamoxImageGen

final class DiffusionRequestTests: XCTestCase {

    func testDefaults() {
        let request = DiffusionRequest(prompt: "a fox")
        XCTAssertEqual(request.negativePrompt, "")
        XCTAssertEqual(request.steps, 20)
        XCTAssertEqual(request.guidanceScale, 7.5)
        XCTAssertNil(request.seed)
        XCTAssertEqual(request.imageCount, 1)
        XCTAssertNil(request.startImage)
        XCTAssertEqual(request.strength, 0.6)
        XCTAssertEqual(request.effectiveSteps, 20)
        XCTAssertNoThrow(try request.validate())
    }

    func testEveryOutOfRangeFieldIsNamedNotClamped() {
        let cases: [(DiffusionRequest, String)] = [
            (DiffusionRequest(prompt: ""), "prompt"),
            (DiffusionRequest(prompt: " \n\t"), "prompt"),
            (DiffusionRequest(prompt: "a", steps: 0), "steps"),
            (DiffusionRequest(prompt: "a", steps: 51), "steps"),
            (DiffusionRequest(prompt: "a", guidanceScale: 0.99), "guidanceScale"),
            (DiffusionRequest(prompt: "a", guidanceScale: 20.01), "guidanceScale"),
            (DiffusionRequest(prompt: "a", guidanceScale: .nan), "guidanceScale"),
            (DiffusionRequest(prompt: "a", imageCount: 0), "imageCount"),
            (DiffusionRequest(prompt: "a", imageCount: 5), "imageCount"),
        ]
        for (request, field) in cases {
            XCTAssertThrowsError(try request.validate(), "\(request)") { error in
                guard case .invalidRequest(let named, let reason)? = error as? OnDeviceImageGenError else {
                    return XCTFail("\(error)")
                }
                XCTAssertEqual(named, field)
                XCTAssertFalse(reason.isEmpty)
            }
        }
    }

    func testBoundariesAreValid() {
        let valid = [
            DiffusionRequest(prompt: "a", steps: 1, guidanceScale: 1, imageCount: 1),
            DiffusionRequest(prompt: "a", steps: 50, guidanceScale: 20, imageCount: 4),
        ]
        for request in valid {
            XCTAssertNoThrow(try request.validate())
        }
    }

    func testOutOfRangeMessageShowsTheValue() {
        XCTAssertThrowsError(try DiffusionRequest(prompt: "a", steps: 80).validate()) { error in
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, "steps: must be 1–50, got 80")
        }
    }

    // MARK: Start image

    private func imageRequest(steps: Int, strength: Float) throws -> DiffusionRequest {
        DiffusionRequest(prompt: "a", steps: steps, startImage: try DiffusionFixtures.startImage(), strength: strength)
    }

    private static func makeRequest(_ picture: DiffusionStartImage?, steps: Int, strength: Float) -> DiffusionRequest {
        DiffusionRequest(prompt: "a", steps: steps, startImage: picture, strength: strength)
    }

    func testStrengthIsIgnoredWithoutAStartImage() {
        for strength in [Float.nan, -1, 0, 0.01, 1, .infinity] {
            let request = Self.makeRequest(nil, steps: 4, strength: strength)
            XCTAssertNoThrow(try request.validate())
            XCTAssertEqual(request.effectiveSteps, 4)
        }
    }

    func testStrengthOutOfRangeOrTooLowForOneStepIsRefused() throws {
        let refused: [(steps: Int, strength: Float)] = [
            (20, 0), (20, -0.5), (20, 1), (20, 1.5), (20, .nan), (20, .infinity), (20, -.infinity),
            (4, 0.2), (20, 0.04), (1, 0.999), (50, .leastNonzeroMagnitude),
        ]
        for (steps, strength) in refused {
            XCTAssertThrowsError(try imageRequest(steps: steps, strength: strength).validate()) { error in
                guard case .invalidRequest("strength", _)? = error as? OnDeviceImageGenError else {
                    return XCTFail("\(steps) × \(strength): \(error)")
                }
            }
        }
    }

    func testEffectiveStepsAreTheStrengthShareRoundedDown() throws {
        XCTAssertEqual(try imageRequest(steps: 20, strength: 0.6).effectiveSteps, 12)
        XCTAssertEqual(try imageRequest(steps: 4, strength: 0.25).effectiveSteps, 1)
        XCTAssertEqual(try imageRequest(steps: 7, strength: 0.5).effectiveSteps, 3)
        XCTAssertEqual(try imageRequest(steps: 4, strength: .nan).effectiveSteps, 0)
        XCTAssertEqual(try imageRequest(steps: -3, strength: 0.5).effectiveSteps, 0)
        XCTAssertEqual(try imageRequest(steps: 4, strength: 2).effectiveSteps, 4)
    }

    #if canImport(StableDiffusion)
    func testEveryAcceptedStrengthStaysInsideTheRealSchedulersSteps() throws {
        let sample = MLShapedArray<Float32>(scalars: [0.5], shape: [1])
        let picture = try DiffusionFixtures.startImage()
        let hundredths = (0...100).map { Float($0) / 100 }
        for steps in DiffusionRequest.stepRange {
            let scheduler = Self.makeScheduler(steps: steps)
            for strength in hundredths + Self.boundaries(of: steps) {
                let request = Self.makeRequest(picture, steps: steps, strength: strength)
                let isUsable = strength > 0 && strength < 1 && Self.schedulerSteps(steps, strength) >= 1
                XCTAssertEqual((try? request.validate()) != nil, isUsable, "\(steps) × \(strength)")
                // Outside the accepted range addNoise ends the process, so it is only called inside it.
                guard isUsable else { continue }
                XCTAssertEqual(scheduler.addNoise(originalSample: sample, noise: [sample], strength: strength).count, 1)
                XCTAssertEqual(scheduler.calculateTimesteps(strength: strength).count, request.effectiveSteps,
                               "\(steps) × \(strength)")
            }
        }
    }

    /// Each strength where one more step fits, with its neighbours, and both ends of the range.
    private static func boundaries(of steps: Int) -> [Float] {
        (1...steps).map { Float($0) / Float(steps) }.flatMap { [$0.nextDown, $0, $0.nextUp] }
            + [.leastNonzeroMagnitude, Float(1).nextDown]
    }

    /// The expression in `Scheduler.addNoise`.
    private static func schedulerSteps(_ steps: Int, _ strength: Float) -> Int {
        Int(Float(steps) * strength)
    }

    private static func makeScheduler(steps: Int) -> DPMSolverMultistepScheduler {
        DPMSolverMultistepScheduler(stepCount: steps)
    }

    func testOnlyAStartingImageTurnsThePipelineToImageToImage() throws {
        let request = try imageRequest(steps: 20, strength: 0.4)
        let picture = try XCTUnwrap(request.startImage?.prepared(side: 8))

        let fromPicture = StableDiffusionRunner.configuration(for: request, seed: 7, startingImage: picture)
        let fromText = StableDiffusionRunner.configuration(for: DiffusionRequest(prompt: "a", strength: 0.4), seed: 7,
                                                           startingImage: nil)

        XCTAssertEqual(fromPicture.mode, .imageToImage)
        XCTAssertEqual(fromPicture.strength, 0.4)
        XCTAssertEqual(fromPicture.stepCount, 20)
        XCTAssertEqual(fromText.mode, .textToImage)
        XCTAssertEqual(fromText.strength, 1)
    }
    #endif
}
