import SwiftUI
import AVFoundation
import AppKit

/// Renders the live video feed from a `CameraPreviewProviding` camera source
/// via `AVCaptureVideoPreviewLayer`. Mirrored selfie presentation is applied
/// by the parent (`LiveCameraFeedView`) so video and skeleton stay in sync —
/// `AVCaptureConnection.isVideoMirroringSupported` is often false on Mac
/// cameras, so layer-level mirroring alone would leave the overlay flipped.
/// `ReplayCameraSource` doesn't conform to `CameraPreviewProviding`, so
/// `DebugView` simply omits this and shows the overlay on a plain background
/// instead.
struct CameraPreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewNSView {
        let view = PreviewNSView()
        view.previewLayer.session = session
        // .resizeAspect (not fill) so the skeleton overlay's normalized
        // joint coordinates — which map to the *whole* video image — stay
        // aligned with what's on screen instead of drifting under a crop.
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: PreviewNSView, context: Context) {
        nsView.previewLayer.session = session
    }

    final class PreviewNSView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = previewLayer
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            wantsLayer = true
            layer = previewLayer
        }
    }
}
