import XCTest
@testable import GestureEngine

final class GestureClassifierTests: XCTestCase {
    private let extractor = FeatureExtractor()
    private let classifier = GestureClassifier()

    private func makeTemplate(_ archetype: HandPoseArchetype, name: String, sampleCount: Int = 4) throws -> GestureTemplate {
        let frames = SyntheticHandPoseFactory.makeSequence(archetype: archetype, frameCount: sampleCount, jitter: 0.005)
        let samples = try frames.map { try extractor.extract(from: $0) }
        return GestureTemplate(name: name, samples: samples)
    }

    func testClassifiesCloseMatchWithHighConfidence() throws {
        let fistTemplate = try makeTemplate(.closedFist, name: "fist")
        let openPalmTemplate = try makeTemplate(.openPalm, name: "openPalm")

        // A slightly shakier (but still recognizably fist-shaped) query,
        // simulating a real recalibration attempt rather than an exact replay
        // of a stored sample.
        var rng = SeededGenerator(seed: 7)
        let queryFrame = SyntheticHandPoseFactory.makeFrame(archetype: .closedFist, jitter: 0.005, using: &rng)
        let queryVector = try extractor.extract(from: queryFrame)

        let result = classifier.classify(queryVector, against: [fistTemplate, openPalmTemplate])

        XCTAssertEqual(result.template?.name, "fist")
        XCTAssertLessThan(result.distance, classifier.matchThreshold)
        // The match should be substantially more confident than a coin flip,
        // without pinning an exact number that would make this test brittle
        // to small tuning changes in the distance/confidence curve.
        XCTAssertGreaterThan(result.confidence, 0.3)
    }

    func testReturnsNoMatchForOutOfDistributionInput() throws {
        let fistTemplate = try makeTemplate(.closedFist, name: "fist")
        let openPalmTemplate = try makeTemplate(.openPalm, name: "openPalm")

        // Average the two archetypes' feature vectors together — this lands
        // roughly halfway between both templates, farther from either than
        // any real sample of either gesture would be.
        let fistVector = fistTemplate.samples[0]
        let openPalmVector = openPalmTemplate.samples[0]
        let midpoint = FeatureVector(values: zip(fistVector.values, openPalmVector.values).map { ($0 + $1) / 2 })

        let strictClassifier = GestureClassifier(matchThreshold: 0.15)
        let result = strictClassifier.classify(midpoint, against: [fistTemplate, openPalmTemplate])

        XCTAssertNil(result.template)
    }

    func testNearestSampleFindsTheClosestSampleWithinATemplate() throws {
        let fistTemplate = try makeTemplate(.closedFist, name: "fist")

        var rng = SeededGenerator(seed: 11)
        let queryFrame = SyntheticHandPoseFactory.makeFrame(archetype: .closedFist, jitter: 0.005, using: &rng)
        let queryVector = try extractor.extract(from: queryFrame)

        guard let nearest = classifier.nearestSample(to: queryVector, in: fistTemplate) else {
            return XCTFail("expected a nearest sample")
        }

        // The reported distance must actually be the minimum across every
        // sample, and the reported sample must be a real member of the template.
        XCTAssertTrue(fistTemplate.samples.contains(nearest.sample))
        let trueMinDistance = fistTemplate.samples.map { queryVector.distance(to: $0) }.min()!
        XCTAssertEqual(nearest.distance, trueMinDistance, accuracy: 1e-9)
    }

    func testNearestSampleReturnsNilForEmptyTemplate() {
        let emptyTemplate = GestureTemplate(name: "empty", samples: [])
        let vector = FeatureVector(values: Array(repeating: 0, count: FeatureExtractor.dimensionCount))
        XCTAssertNil(classifier.nearestSample(to: vector, in: emptyTemplate))
    }

    func testConfusabilityIsHighForNearIdenticalTemplatesAndLowForDistinctOnes() throws {
        let fistTemplateA = try makeTemplate(.closedFist, name: "fistA")
        let fistTemplateB = try makeTemplate(.closedFist, name: "fistB")
        let openPalmTemplate = try makeTemplate(.openPalm, name: "openPalm")

        let similarScore = classifier.confusability(fistTemplateA, fistTemplateB)
        let distinctScore = classifier.confusability(fistTemplateA, openPalmTemplate)

        XCTAssertGreaterThan(similarScore, distinctScore)
        XCTAssertGreaterThan(similarScore, 0.5)
    }
}
