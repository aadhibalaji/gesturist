import AVFoundation

/// Optional capability for a `CameraSource` that's backed by a real capture
/// session: exposes the `AVCaptureSession` so UI can attach an
/// `AVCaptureVideoPreviewLayer` for a live video feed. `CameraSource` itself
/// stays camera/Vision-agnostic; sources without a real session (like
/// `ReplayCameraSource`) simply don't conform, and callers fall back to
/// rendering the skeleton alone.
public protocol CameraPreviewProviding: AnyObject {
    var captureSession: AVCaptureSession { get }
}
