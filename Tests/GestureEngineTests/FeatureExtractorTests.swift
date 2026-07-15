import XCTest
@testable import GestureEngine

final class FeatureExtractorTests: XCTestCase {
    private let extractor = FeatureExtractor()

    func testDimensionCountMatchesDeclaredSchema() throws {
        let frame = SyntheticHandPoseFactory.makeFrame(archetype: .openPalm)
        let vector = try extractor.extract(from: frame)
        XCTAssertEqual(vector.values.count, FeatureExtractor.dimensionCount)
    }

    func testScaleInvariance() throws {
        let close = SyntheticHandPoseFactory.makeFrame(archetype: .openPalm, scale: 1.6, center: (0.5, 0.5))
        let far = SyntheticHandPoseFactory.makeFrame(archetype: .openPalm, scale: 0.6, center: (0.3, 0.7))

        let closeVector = try extractor.extract(from: close)
        let farVector = try extractor.extract(from: far)

        // Same pose at very different distances/positions from the camera
        // should produce nearly identical feature vectors.
        let distance = closeVector.distance(to: farVector)
        XCTAssertLessThan(distance, 0.02, "Expected scale-invariant features, got distance \(distance)")
    }

    func testDistinctArchetypesProduceDistinctFeatures() throws {
        let fist = try extractor.extract(from: SyntheticHandPoseFactory.makeFrame(archetype: .closedFist))
        let openPalm = try extractor.extract(from: SyntheticHandPoseFactory.makeFrame(archetype: .openPalm))

        let distance = fist.distance(to: openPalm)
        XCTAssertGreaterThan(distance, 0.3, "Expected fist and open-palm poses to be clearly distinguishable")
    }

    func testThrowsOnMissingLandmarks() {
        let incompleteFrame = HandLandmarkFrame(timestamp: 0, handedness: .right, joints: [.wrist: HandJointPoint(x: 0, y: 0, confidence: 1)])
        XCTAssertThrowsError(try extractor.extract(from: incompleteFrame)) { error in
            XCTAssertEqual(error as? FeatureExtractionError, .insufficientLandmarks)
        }
    }

    func testThrowsOnDegenerateScale() {
        var joints: [HandJointName: HandJointPoint] = [:]
        for joint in HandJointName.allCases {
            joints[joint] = HandJointPoint(x: 0.5, y: 0.5, confidence: 1)
        }
        let collapsedFrame = HandLandmarkFrame(timestamp: 0, handedness: .right, joints: joints)
        XCTAssertThrowsError(try extractor.extract(from: collapsedFrame)) { error in
            XCTAssertEqual(error as? FeatureExtractionError, .degenerateScale)
        }
    }
}
