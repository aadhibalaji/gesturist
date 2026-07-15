import Foundation

/// A `CameraSource` that replays a pre-recorded sequence of landmark frames
/// instead of reading from a real camera. This is the stand-in used by tests
/// and by CI: build one from a fixture file (or an in-memory array) and it
/// emits frames on `AsyncStream` just like `LiveCameraSource` would.
public final class ReplayCameraSource: CameraSource, @unchecked Sendable {
    public enum Pacing: Sendable {
        /// Emit frames as fast as possible — best for unit/integration tests.
        case immediate
        /// Sleep between frames using their recorded timestamp deltas,
        /// scaled by `speed` (2.0 = twice as fast as originally recorded).
        case realTime(speed: Double = 1.0)
    }

    private let recording: HandLandmarkRecording
    private let pacing: Pacing

    private var continuation: AsyncStream<HandLandmarkFrame>.Continuation?
    private var playbackTask: Task<Void, Never>?
    private let lock = NSLock()
    private var isRunning = false

    public init(recording: HandLandmarkRecording, pacing: Pacing = .immediate) {
        self.recording = recording
        self.pacing = pacing
    }

    public convenience init(frames: [HandLandmarkFrame], name: String = "in-memory", pacing: Pacing = .immediate) {
        self.init(recording: HandLandmarkRecording(name: name, frames: frames), pacing: pacing)
    }

    /// Loads a fixture recorded either as a bare `[HandLandmarkFrame]` array
    /// or as a `HandLandmarkRecording` object.
    public convenience init(fixtureURL: URL, pacing: Pacing = .immediate) throws {
        let data = try Data(contentsOf: fixtureURL)
        let decoder = JSONDecoder()
        if let recording = try? decoder.decode(HandLandmarkRecording.self, from: data) {
            self.init(recording: recording, pacing: pacing)
        } else if let frames = try? decoder.decode([HandLandmarkFrame].self, from: data) {
            self.init(frames: frames, name: fixtureURL.deletingPathExtension().lastPathComponent, pacing: pacing)
        } else {
            throw CameraSourceError.invalidFixture(fixtureURL.lastPathComponent)
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    public func frames() -> AsyncStream<HandLandmarkFrame> {
        AsyncStream { continuation in
            self.withLock { self.continuation = continuation }
        }
    }

    public func start() async throws {
        let (alreadyRunning, continuation) = withLock { (isRunning, self.continuation) }
        guard !alreadyRunning else {
            throw CameraSourceError.alreadyRunning
        }
        guard let continuation else {
            throw CameraSourceError.noSubscriber
        }
        withLock { isRunning = true }

        let framesToPlay = recording.frames
        let pacing = self.pacing
        playbackTask = Task { [weak self] in
            var previousTimestamp: TimeInterval?
            for frame in framesToPlay {
                if Task.isCancelled { break }
                if case .realTime(let speed) = pacing, let previous = previousTimestamp, speed > 0 {
                    let delta = max(0, frame.timestamp - previous)
                    let nanoseconds = UInt64((delta / speed) * 1_000_000_000)
                    if nanoseconds > 0 {
                        try? await Task.sleep(nanoseconds: nanoseconds)
                    }
                }
                previousTimestamp = frame.timestamp
                continuation.yield(frame)
            }
            continuation.finish()
            self?.markStopped()
        }
    }

    public func stop() async {
        playbackTask?.cancel()
        playbackTask = nil
        continuation?.finish()
        markStopped()
    }

    private func markStopped() {
        withLock { isRunning = false }
    }
}
