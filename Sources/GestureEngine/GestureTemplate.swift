import Foundation

/// A named gesture, defined by a handful of example feature vectors recorded
/// during calibration. Classification is nearest-neighbor against these
/// samples — there's no training step and no model file, just the examples
/// the user demonstrated for their own hand.
public struct GestureTemplate: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var samples: [FeatureVector]
    public var createdAt: Date
    /// One raw landmark frame representative of this gesture, kept alongside
    /// the (lossy) feature-vector samples so debug/calibration UI can render
    /// an actual joint-position skeleton instead of just numbers. Optional —
    /// and `Codable` as such — so templates persisted before this field
    /// existed still decode fine, just without a skeleton preview.
    public var representativePose: HandLandmarkFrame?

    public init(
        id: UUID = UUID(),
        name: String,
        samples: [FeatureVector],
        createdAt: Date = Date(),
        representativePose: HandLandmarkFrame? = nil
    ) {
        self.id = id
        self.name = name
        self.samples = samples
        self.createdAt = createdAt
        self.representativePose = representativePose
    }
}
