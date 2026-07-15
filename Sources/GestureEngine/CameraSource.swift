import Foundation

public enum CameraSourceError: Error, Equatable {
    case deviceUnavailable
    case permissionDenied
    case alreadyRunning
    case notRunning
    case invalidFixture(String)
    /// `start()` was called before anyone subscribed via `frames()` — there's
    /// nowhere to deliver frames, so nothing would ever be produced.
    case noSubscriber
}

/// Abstraction over "something that produces a stream of hand-landmark frames
/// over time." The rest of the pipeline (FeatureExtractor, GestureClassifier,
/// CalibrationSession) only ever talks to this protocol, never to
/// AVFoundation/Vision directly — that's what makes the whole pipeline
/// testable without a physical camera.
public protocol CameraSource: AnyObject, Sendable {
    /// Returns the stream of frames for the current run. Call this *before*
    /// `start()` and iterate the result — sources may only buffer frames for
    /// subscribers registered ahead of time, so calling `start()` first can
    /// mean frames (or, for `ReplayCameraSource`, the entire recording) are
    /// produced with nobody listening.
    func frames() -> AsyncStream<HandLandmarkFrame>

    /// Begins producing frames. Throws if the source is already running or
    /// (for live sources) if camera access is unavailable.
    func start() async throws

    /// Stops producing frames and finishes the stream returned by `frames()`.
    func stop() async
}
