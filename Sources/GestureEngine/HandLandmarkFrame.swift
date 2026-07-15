import Foundation

/// Mirrors `VNHumanHandPoseObservation.JointName`, decoupled from Vision so
/// the rest of the pipeline (and JSON fixtures) never depend on the framework.
public enum HandJointName: String, CaseIterable, Codable, CodingKeyRepresentable, Hashable, Sendable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
}

/// One joint's position (normalized image coordinates, 0...1) and Vision's
/// confidence score for that detection.
public struct HandJointPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var confidence: Double

    public init(x: Double, y: Double, confidence: Double) {
        self.x = x
        self.y = y
        self.confidence = confidence
    }
}

public enum Handedness: String, Codable, Sendable {
    case left, right, unknown
}

/// A plain, serializable representation of one Vision hand-pose observation.
/// This is the boundary type between camera/Vision code and the rest of the
/// pipeline: `FeatureExtractor`, fixtures, and recordings all operate on this.
public struct HandLandmarkFrame: Codable, Equatable, Sendable {
    public var timestamp: TimeInterval
    public var handedness: Handedness
    public var joints: [HandJointName: HandJointPoint]

    public init(timestamp: TimeInterval, handedness: Handedness, joints: [HandJointName: HandJointPoint]) {
        self.timestamp = timestamp
        self.handedness = handedness
        self.joints = joints
    }

    public func point(for joint: HandJointName) -> HandJointPoint? {
        joints[joint]
    }

    /// Mean Vision confidence across every detected joint in this frame — a
    /// quick at-a-glance signal of how trustworthy the whole pose is (e.g.
    /// for flagging a low-quality calibration capture). 0 if no joints.
    public var averageConfidence: Double {
        guard !joints.isEmpty else { return 0 }
        return joints.values.map(\.confidence).reduce(0, +) / Double(joints.count)
    }
}

/// A named sequence of frames, used for fixture files and calibration recordings.
public struct HandLandmarkRecording: Codable, Equatable, Sendable {
    public var name: String
    public var frames: [HandLandmarkFrame]

    public init(name: String, frames: [HandLandmarkFrame]) {
        self.name = name
        self.frames = frames
    }
}
