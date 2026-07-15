import Foundation

/// Archetypal hand poses expressed as plausible joint coordinates, used to
/// build synthetic `HandLandmarkFrame`s without a real camera. This backs
/// the fixture files in `Fixtures/`, the app's placeholder demo templates,
/// and the unit tests — anywhere the pipeline needs "a fist-like pose" or
/// "an open-palm-like pose" without recording one.
public enum HandPoseArchetype: String, CaseIterable, Sendable {
    case closedFist
    case openPalm
}

public struct SyntheticHandPoseFactory: Sendable {
    /// Joint positions in a local coordinate space where the wrist is the
    /// origin, roughly matching normalized-image-coordinate proportions.
    private static let localJoints: [HandPoseArchetype: [HandJointName: (x: Double, y: Double)]] = [
        .openPalm: [
            .wrist: (0.0, 0.0),
            .thumbCMC: (-0.05, -0.05), .thumbMP: (-0.09, -0.12), .thumbIP: (-0.13, -0.18), .thumbTip: (-0.17, -0.24),
            .indexMCP: (-0.02, -0.15), .indexPIP: (-0.03, -0.30), .indexDIP: (-0.04, -0.42), .indexTip: (-0.05, -0.52),
            .middleMCP: (0.0, -0.16), .middlePIP: (0.0, -0.33), .middleDIP: (0.0, -0.46), .middleTip: (0.0, -0.57),
            .ringMCP: (0.02, -0.15), .ringPIP: (0.03, -0.31), .ringDIP: (0.04, -0.43), .ringTip: (0.05, -0.53),
            .littleMCP: (0.04, -0.13), .littlePIP: (0.06, -0.25), .littleDIP: (0.07, -0.34), .littleTip: (0.08, -0.42)
        ],
        .closedFist: [
            .wrist: (0.0, 0.0),
            .thumbCMC: (-0.05, -0.05), .thumbMP: (-0.08, -0.08), .thumbIP: (-0.06, -0.04), .thumbTip: (-0.04, -0.02),
            .indexMCP: (-0.02, -0.15), .indexPIP: (-0.03, -0.20), .indexDIP: (-0.02, -0.14), .indexTip: (-0.01, -0.09),
            .middleMCP: (0.0, -0.16), .middlePIP: (0.0, -0.22), .middleDIP: (0.01, -0.15), .middleTip: (0.01, -0.09),
            .ringMCP: (0.02, -0.15), .ringPIP: (0.03, -0.20), .ringDIP: (0.02, -0.14), .ringTip: (0.02, -0.09),
            .littleMCP: (0.04, -0.13), .littlePIP: (0.05, -0.17), .littleDIP: (0.04, -0.12), .littleTip: (0.03, -0.08)
        ]
    ]

    /// Builds one frame for the given archetype.
    ///
    /// - Parameters:
    ///   - scale: multiplies every joint offset — simulates the hand being
    ///     closer to (>1) or farther from (<1) the camera.
    ///   - center: where the wrist lands in normalized image coordinates.
    ///   - jitter: max absolute per-axis noise added to each joint, for
    ///     simulating tremor/imprecision. 0 for exact/deterministic poses.
    ///   - rng: injectable so callers can get deterministic jitter in tests.
    public static func makeFrame(
        archetype: HandPoseArchetype,
        scale: Double = 1.0,
        center: (x: Double, y: Double) = (0.5, 0.5),
        jitter: Double = 0.0,
        timestamp: TimeInterval = 0,
        handedness: Handedness = .right,
        using rng: inout some RandomNumberGenerator
    ) -> HandLandmarkFrame {
        guard let base = localJoints[archetype] else {
            preconditionFailure("No synthetic pose defined for \(archetype)")
        }

        var joints: [HandJointName: HandJointPoint] = [:]
        for (joint, offset) in base {
            let noiseX = jitter > 0 ? Double.random(in: -jitter...jitter, using: &rng) : 0
            let noiseY = jitter > 0 ? Double.random(in: -jitter...jitter, using: &rng) : 0
            joints[joint] = HandJointPoint(
                x: center.x + offset.x * scale + noiseX,
                y: center.y + offset.y * scale + noiseY,
                confidence: 0.9
            )
        }

        return HandLandmarkFrame(timestamp: timestamp, handedness: handedness, joints: joints)
    }

    public static func makeFrame(
        archetype: HandPoseArchetype,
        scale: Double = 1.0,
        center: (x: Double, y: Double) = (0.5, 0.5),
        jitter: Double = 0.0,
        timestamp: TimeInterval = 0,
        handedness: Handedness = .right
    ) -> HandLandmarkFrame {
        var rng = SystemRandomNumberGenerator()
        return makeFrame(
            archetype: archetype,
            scale: scale,
            center: center,
            jitter: jitter,
            timestamp: timestamp,
            handedness: handedness,
            using: &rng
        )
    }

    /// A short sequence of frames for the same archetype, with small jitter
    /// between frames to emulate a real (slightly shaky) recording.
    public static func makeSequence(
        archetype: HandPoseArchetype,
        frameCount: Int,
        jitter: Double = 0.01,
        frameInterval: TimeInterval = 1.0 / 30.0,
        seed: UInt64 = 42
    ) -> [HandLandmarkFrame] {
        var rng = SeededGenerator(seed: seed)
        return (0..<frameCount).map { i in
            makeFrame(
                archetype: archetype,
                jitter: jitter,
                timestamp: Double(i) * frameInterval,
                using: &rng
            )
        }
    }
}

/// A tiny deterministic PRNG so synthetic fixtures are reproducible across
/// runs/machines (unlike `SystemRandomNumberGenerator`).
public struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0xdeadbeef : seed
    }

    public mutating func next() -> UInt64 {
        // splitmix64
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
