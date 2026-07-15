import XCTest
@testable import GestureEngine

final class CalibrationSessionTests: XCTestCase {
    func testRecordGestureBuildsTemplateFromReplayedFrames() async throws {
        let fixtureURL = FixtureLocator.url(for: "fist_sequence.json")
        let camera = try ReplayCameraSource(fixtureURL: fixtureURL, pacing: .immediate)
        let session = CalibrationSession(cameraSource: camera)

        let outcome = try await session.recordGesture(named: "myFist", sampleCount: 5)

        XCTAssertEqual(outcome.template.name, "myFist")
        XCTAssertEqual(outcome.template.samples.count, 5)
        XCTAssertTrue(outcome.confusability.isEmpty, "No prior templates existed, so there's nothing to be confusable with")
        XCTAssertEqual(session.templates.count, 1)
    }

    func testRecordGestureThrowsWhenFixtureHasTooFewFrames() async throws {
        let fixtureURL = FixtureLocator.url(for: "fist_sequence.json")
        let camera = try ReplayCameraSource(fixtureURL: fixtureURL, pacing: .immediate)
        let session = CalibrationSession(cameraSource: camera)

        do {
            _ = try await session.recordGesture(named: "tooMany", sampleCount: 999)
            XCTFail("Expected notEnoughFrames error")
        } catch CalibrationError.notEnoughFrames {
            // expected
        }
    }

    func testSaveAndLoadRoundTripsTemplates() async throws {
        let fixtureURL = FixtureLocator.url(for: "open_palm_sequence.json")
        let camera = try ReplayCameraSource(fixtureURL: fixtureURL, pacing: .immediate)
        let session = CalibrationSession(cameraSource: camera)
        _ = try await session.recordGesture(named: "myOpenPalm", sampleCount: 5)

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try session.save(to: tempURL)

        let reloadedCamera = try ReplayCameraSource(fixtureURL: fixtureURL, pacing: .immediate)
        let reloadedSession = CalibrationSession(cameraSource: reloadedCamera)
        try reloadedSession.load(from: tempURL)

        XCTAssertEqual(reloadedSession.templates.count, 1)
        XCTAssertEqual(reloadedSession.templates.first?.name, "myOpenPalm")
    }
}
