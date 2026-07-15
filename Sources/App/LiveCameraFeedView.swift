import SwiftUI
import GestureEngine

/// Live camera feed + skeleton overlay for a running `GesturePipeline`. Used
/// both as `DebugView`'s main focal panel and inside the calibration
/// wizard's recording step — both read the same already-running pipeline
/// rather than spinning up a second camera session (a `CameraSource` only
/// supports one subscriber).
struct LiveCameraFeedView: View {
    let pipeline: GesturePipeline

    var body: some View {
        ZStack {
            if let liveSource = pipeline.activeCameraSource as? CameraPreviewProviding {
                CameraPreviewView(session: liveSource.captureSession)
            } else {
                Color.black
            }
            // Draw in camera/Vision space (no per-joint x-flip); the container
            // scaleEffect below mirrors video + skeleton together for a
            // webcam-style self view.
            SkeletonOverlay(frame: pipeline.lastFrame, mirrored: false)
        }
        .scaleEffect(x: -1, y: 1)
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
        .background(Color.black)
        .clipped()
        .cornerRadius(8)
    }
}
