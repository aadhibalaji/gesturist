import SwiftUI
import GestureEngine

/// Draws a hand-pose skeleton (joints + bones from `HandSkeleton.bones`) for
/// a single `HandLandmarkFrame`. Used both as the live overlay on top of the
/// camera feed and as the static per-template diagram in the gesture
/// library — same drawing code, different source frame and background.
struct SkeletonOverlay: View {
    let frame: HandLandmarkFrame?
    /// Mirror horizontally in drawing space. Prefer `false` for the live
    /// camera feed — `LiveCameraFeedView` mirrors the whole stack instead so
    /// video and skeleton can't drift apart. Static template thumbnails may
    /// still set this explicitly.
    var mirrored: Bool = false

    var body: some View {
        Canvas { context, size in
            guard let frame else { return }

            func point(for joint: HandJointName) -> (point: CGPoint, confidence: Double)? {
                guard let joint = frame.point(for: joint) else { return nil }
                // Vision's normalized coordinates are (0,0) bottom-left, y-up;
                // SwiftUI's Canvas is (0,0) top-left, y-down, so flip y.
                let x = mirrored ? (1 - joint.x) : joint.x
                let y = 1 - joint.y
                return (CGPoint(x: x * size.width, y: y * size.height), joint.confidence)
            }

            for (a, b) in HandSkeleton.bones {
                guard let pa = point(for: a), let pb = point(for: b) else { continue }
                var path = Path()
                path.move(to: pa.point)
                path.addLine(to: pb.point)
                context.stroke(path, with: .color(.white.opacity(0.5)), lineWidth: 2)
            }

            for joint in HandJointName.allCases {
                guard let p = point(for: joint) else { continue }
                let radius: CGFloat = 5
                let rect = CGRect(x: p.point.x - radius, y: p.point.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Self.color(for: p.confidence)))
            }
        }
    }

    static func color(for confidence: Double) -> Color {
        if confidence > 0.7 { return .green }
        if confidence > 0.4 { return .yellow }
        return .red
    }
}
