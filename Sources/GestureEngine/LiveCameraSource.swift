import AVFoundation
import Vision
import Foundation

/// A `CameraSource` backed by a real `AVCaptureSession` and Vision's hand-pose
/// requests. This is the only place in the pipeline that imports
/// AVFoundation/Vision — everything downstream operates on the
/// camera-agnostic `HandLandmarkFrame`. Never instantiated by the test suite.
public final class LiveCameraSource: NSObject, CameraSource, CameraPreviewProviding, @unchecked Sendable {
    public var maximumHandCount: Int = 1

    /// Exposed via `CameraPreviewProviding` so debug/preview UI can attach an
    /// `AVCaptureVideoPreviewLayer` to show the actual video feed.
    public var captureSession: AVCaptureSession { session }

    private let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let processingQueue = DispatchQueue(label: "com.gesturecv.livecamerasource.processing")
    private let handPoseRequest = VNDetectHumanHandPoseRequest()

    private var continuation: AsyncStream<HandLandmarkFrame>.Continuation?
    private let lock = NSLock()
    private var isRunning = false

    public override init() {
        super.init()
        handPoseRequest.maximumHandCount = maximumHandCount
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
        let alreadyRunning = withLock { isRunning }
        guard !alreadyRunning else {
            throw CameraSourceError.alreadyRunning
        }

        guard try await Self.requestCameraAccess() else {
            throw CameraSourceError.permissionDenied
        }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video) else {
            throw CameraSourceError.deviceUnavailable
        }

        let input = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        session.sessionPreset = .high
        if session.canAddInput(input) {
            session.addInput(input)
        }
        videoOutput.setSampleBufferDelegate(self, queue: processingQueue)
        videoOutput.alwaysDiscardsLateVideoFrames = true
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }
        session.commitConfiguration()

        withLock { isRunning = true }

        session.startRunning()
    }

    public func stop() async {
        session.stopRunning()
        continuation?.finish()
        withLock { isRunning = false }
    }

    private static func requestCameraAccess() async throws -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}

extension LiveCameraSource: AVCaptureVideoDataOutputSampleBufferDelegate {
    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([handPoseRequest])
            guard let observation = handPoseRequest.results?.first else { return }
            let frame = try Self.makeFrame(from: observation, timestamp: timestamp)
            lock.lock()
            let continuation = self.continuation
            lock.unlock()
            continuation?.yield(frame)
        } catch {
            // Detection failures are expected (e.g. no hand in frame) — just
            // skip the frame rather than tearing down the session.
        }
    }

    private static func makeFrame(
        from observation: VNHumanHandPoseObservation,
        timestamp: TimeInterval
    ) throws -> HandLandmarkFrame {
        var joints: [HandJointName: HandJointPoint] = [:]
        let recognizedPoints = try observation.recognizedPoints(.all)
        for (visionJoint, mapped) in Self.jointMapping {
            guard let point = recognizedPoints[visionJoint] else { continue }
            joints[mapped] = HandJointPoint(
                x: Double(point.location.x),
                y: Double(point.location.y),
                confidence: Double(point.confidence)
            )
        }

        let handedness: Handedness = observation.chirality == .left ? .left
            : observation.chirality == .right ? .right
            : .unknown

        return HandLandmarkFrame(timestamp: timestamp, handedness: handedness, joints: joints)
    }

    private static let jointMapping: [VNHumanHandPoseObservation.JointName: HandJointName] = [
        .wrist: .wrist,
        .thumbCMC: .thumbCMC, .thumbMP: .thumbMP, .thumbIP: .thumbIP, .thumbTip: .thumbTip,
        .indexMCP: .indexMCP, .indexPIP: .indexPIP, .indexDIP: .indexDIP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleDIP: .middleDIP, .middleTip: .middleTip,
        .ringMCP: .ringMCP, .ringPIP: .ringPIP, .ringDIP: .ringDIP, .ringTip: .ringTip,
        .littleMCP: .littleMCP, .littlePIP: .littlePIP, .littleDIP: .littleDIP, .littleTip: .littleTip
    ]
}
