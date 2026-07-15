import XCTest
@testable import GestureEngine
import ActionBridge

/// Runs a fixture recording through the full pipeline — ReplayCameraSource
/// → FeatureExtractor → GestureClassifier → ActionExecuting — with no real
/// camera involved. This is the "does the whole thing actually work
/// together" test.
final class EndToEndPipelineTests: XCTestCase {
    private let extractor = FeatureExtractor()
    private let classifier = GestureClassifier()

    private func makeTemplate(_ archetype: HandPoseArchetype, name: String) throws -> GestureTemplate {
        let frames = SyntheticHandPoseFactory.makeSequence(archetype: archetype, frameCount: 5, jitter: 0.01, seed: 99)
        let samples = try frames.map { try extractor.extract(from: $0) }
        return GestureTemplate(name: name, samples: samples)
    }

    func testReplayedFistFixtureFiresMappedAction() async throws {
        let fistTemplate = try makeTemplate(.closedFist, name: "fist")
        let openPalmTemplate = try makeTemplate(.openPalm, name: "openPalm")
        let templates = [fistTemplate, openPalmTemplate]

        let actionMapping: [String: GestureAction] = [
            "fist": .launchApp(bundleID: "com.apple.calculator"),
            "openPalm": .runShortcut(name: "Lights On")
        ]

        let fixtureURL = FixtureLocator.url(for: "fist_sequence.json")
        let camera = try ReplayCameraSource(fixtureURL: fixtureURL, pacing: .immediate)
        let executor = RecordingActionExecutor()

        let stream = camera.frames()
        try await camera.start()
        for await frame in stream {
            guard let vector = try? extractor.extract(from: frame) else { continue }
            let result = classifier.classify(vector, against: templates)
            guard let matchedTemplate = result.template else { continue }
            if let action = actionMapping[matchedTemplate.name] {
                executor.perform(action)
            }
        }

        XCTAssertFalse(executor.performedActions.isEmpty, "Expected at least one action to fire from the fist fixture")
        XCTAssertTrue(executor.performedActions.allSatisfy { $0 == .launchApp(bundleID: "com.apple.calculator") })
    }

    func testReplayedOpenPalmFixtureFiresDifferentAction() async throws {
        let fistTemplate = try makeTemplate(.closedFist, name: "fist")
        let openPalmTemplate = try makeTemplate(.openPalm, name: "openPalm")
        let templates = [fistTemplate, openPalmTemplate]

        let actionMapping: [String: GestureAction] = [
            "fist": .launchApp(bundleID: "com.apple.calculator"),
            "openPalm": .runShortcut(name: "Lights On")
        ]

        let fixtureURL = FixtureLocator.url(for: "open_palm_sequence.json")
        let camera = try ReplayCameraSource(fixtureURL: fixtureURL, pacing: .immediate)
        let executor = RecordingActionExecutor()

        let stream = camera.frames()
        try await camera.start()
        for await frame in stream {
            guard let vector = try? extractor.extract(from: frame) else { continue }
            let result = classifier.classify(vector, against: templates)
            guard let matchedTemplate = result.template else { continue }
            if let action = actionMapping[matchedTemplate.name] {
                executor.perform(action)
            }
        }

        XCTAssertFalse(executor.performedActions.isEmpty, "Expected at least one action to fire from the open-palm fixture")
        XCTAssertTrue(executor.performedActions.allSatisfy { $0 == .runShortcut(name: "Lights On") })
    }
}
