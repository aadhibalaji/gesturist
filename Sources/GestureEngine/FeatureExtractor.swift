import Foundation

/// A fixed-length numeric encoding of a hand pose, produced by
/// `FeatureExtractor`. Two `FeatureVector`s can be compared directly (same
/// length, same dimension ordering) regardless of which frame produced them.
public struct FeatureVector: Codable, Equatable, Sendable {
    public var values: [Double]

    public init(values: [Double]) {
        self.values = values
    }

    public func distance(to other: FeatureVector) -> Double {
        precondition(values.count == other.values.count, "FeatureVectors must have matching dimensionality")
        var sum = 0.0
        for i in 0..<values.count {
            let d = values[i] - other.values[i]
            sum += d * d
        }
        return sum.squareRoot()
    }
}

public enum FeatureExtractionError: Error, Equatable {
    /// The frame is missing joints required to compute a scale reference
    /// (e.g. wrist or middleMCP), so no meaningful feature vector can be built.
    case insufficientLandmarks
    /// The scale reference distance was ~0, which would blow up normalization.
    case degenerateScale
}

/// Converts a `HandLandmarkFrame` into a `FeatureVector` of normalized
/// inter-joint distances and joint angles. Pure function — no camera, no
/// Vision, no I/O — so it's trivially unit-testable.
///
/// Scale invariance: every distance is normalized by the wrist→middleMCP
/// "palm length" of the same frame, so the same pose produces (approximately)
/// the same vector whether the hand is close to or far from the camera.
/// Angles are scale-invariant by construction.
public struct FeatureExtractor: Sendable {
    /// Fingertip-to-wrist and fingertip-to-thumbTip distances, each divided
    /// by the palm-length reference. Captures overall hand "openness".
    private static let distancePairs: [(HandJointName, HandJointName)] = [
        (.thumbTip, .wrist),
        (.indexTip, .wrist),
        (.middleTip, .wrist),
        (.ringTip, .wrist),
        (.littleTip, .wrist),
        (.thumbTip, .indexTip),
        (.thumbTip, .middleTip),
        (.thumbTip, .littleTip),
        (.indexTip, .littleTip)
    ]

    /// Curl angle at the middle joint of each finger (MCP–PIP–DIP for
    /// fingers, CMC–MP–IP for the thumb), in radians. Captures per-finger
    /// bend independent of hand size or camera distance.
    private static let angleTriples: [(HandJointName, HandJointName, HandJointName)] = [
        (.thumbCMC, .thumbMP, .thumbIP),
        (.indexMCP, .indexPIP, .indexDIP),
        (.middleMCP, .middlePIP, .middleDIP),
        (.ringMCP, .ringPIP, .ringDIP),
        (.littleMCP, .littlePIP, .littleDIP)
    ]

    public static let dimensionCount = distancePairs.count + angleTriples.count

    /// Human-readable name for each vector index, in the same order `extract`
    /// appends values — lets diagnostic UI label dimensions instead of
    /// showing bare indices.
    public static let dimensionLabels: [String] =
        distancePairs.map { "\($0.0.rawValue)\u{2192}\($0.1.rawValue)" }
            + angleTriples.map { "\($0.1.rawValue) curl (\($0.0.rawValue)-\($0.1.rawValue)-\($0.2.rawValue))" }

    public init() {}

    public func extract(from frame: HandLandmarkFrame) throws -> FeatureVector {
        guard let wrist = frame.point(for: .wrist), let middleMCP = frame.point(for: .middleMCP) else {
            throw FeatureExtractionError.insufficientLandmarks
        }

        let scale = Self.distance(wrist, middleMCP)
        guard scale > 1e-6 else {
            throw FeatureExtractionError.degenerateScale
        }

        var values: [Double] = []
        values.reserveCapacity(Self.dimensionCount)

        for (a, b) in Self.distancePairs {
            guard let pa = frame.point(for: a), let pb = frame.point(for: b) else {
                throw FeatureExtractionError.insufficientLandmarks
            }
            values.append(Self.distance(pa, pb) / scale)
        }

        for (a, b, c) in Self.angleTriples {
            guard let pa = frame.point(for: a), let pb = frame.point(for: b), let pc = frame.point(for: c) else {
                throw FeatureExtractionError.insufficientLandmarks
            }
            values.append(Self.angle(at: pb, from: pa, to: pc))
        }

        return FeatureVector(values: values)
    }

    private static func distance(_ a: HandJointPoint, _ b: HandJointPoint) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Angle (radians, 0...pi) at vertex `b` formed by rays b→a and b→c.
    private static func angle(at b: HandJointPoint, from a: HandJointPoint, to c: HandJointPoint) -> Double {
        let v1 = (x: a.x - b.x, y: a.y - b.y)
        let v2 = (x: c.x - b.x, y: c.y - b.y)
        let dot = v1.x * v2.x + v1.y * v2.y
        let mag1 = (v1.x * v1.x + v1.y * v1.y).squareRoot()
        let mag2 = (v2.x * v2.x + v2.y * v2.y).squareRoot()
        guard mag1 > 1e-9, mag2 > 1e-9 else { return 0 }
        let cosine = min(1, max(-1, dot / (mag1 * mag2)))
        return acos(cosine)
    }
}
