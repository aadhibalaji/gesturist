import Foundation

public enum CalibrationError: Error, Equatable {
    case notEnoughFrames(requested: Int, received: Int)
    case cameraStartFailed
}

/// A single recorded gesture along with how confusable it is against every
/// template that already existed before it was recorded — surfaced so
/// calibration UI can warn "this looks a lot like your 'scroll down' gesture."
public struct CalibrationOutcome: Equatable, Sendable {
    public var template: GestureTemplate
    public var confusability: [(templateID: UUID, templateName: String, score: Double)]

    public static func == (lhs: CalibrationOutcome, rhs: CalibrationOutcome) -> Bool {
        lhs.template == rhs.template
            && lhs.confusability.map(\.templateID) == rhs.confusability.map(\.templateID)
            && lhs.confusability.map(\.score) == rhs.confusability.map(\.score)
    }
}

/// Orchestrates recording samples for a new gesture from a `CameraSource`,
/// scoring how confusable it is against existing templates, and persisting
/// the resulting template library to disk as JSON (local only — no network).
public final class CalibrationSession: @unchecked Sendable {
    public private(set) var templates: [GestureTemplate]

    private let cameraSource: CameraSource
    private let featureExtractor: FeatureExtractor
    private let classifier: GestureClassifier

    public init(
        cameraSource: CameraSource,
        featureExtractor: FeatureExtractor = FeatureExtractor(),
        classifier: GestureClassifier = GestureClassifier(),
        existingTemplates: [GestureTemplate] = []
    ) {
        self.cameraSource = cameraSource
        self.featureExtractor = featureExtractor
        self.classifier = classifier
        self.templates = existingTemplates
    }

    /// Records `sampleCount` frames from the camera source, extracts features
    /// from each, and returns a new `GestureTemplate` plus a confusability
    /// report against every template already in the session. The template is
    /// added to `templates` but not persisted — call `save(to:)` for that.
    @discardableResult
    public func recordGesture(named name: String, sampleCount: Int = 5) async throws -> CalibrationOutcome {
        let stream = cameraSource.frames()
        try await cameraSource.start()
        defer { Task { await cameraSource.stop() } }

        var samples: [FeatureVector] = []
        var lastFrame: HandLandmarkFrame?
        for await frame in stream {
            if let vector = try? featureExtractor.extract(from: frame) {
                samples.append(vector)
                lastFrame = frame
            }
            if samples.count >= sampleCount {
                break
            }
        }

        guard samples.count >= sampleCount else {
            throw CalibrationError.notEnoughFrames(requested: sampleCount, received: samples.count)
        }

        let newTemplate = GestureTemplate(name: name, samples: samples, representativePose: lastFrame)
        let report = templates.map { existing in
            (templateID: existing.id, templateName: existing.name, score: classifier.confusability(newTemplate, existing))
        }

        templates.append(newTemplate)
        return CalibrationOutcome(template: newTemplate, confusability: report)
    }

    public func removeTemplate(id: UUID) {
        templates.removeAll { $0.id == id }
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(templates)
        try data.write(to: url, options: .atomic)
    }

    public func load(from url: URL) throws {
        let data = try Data(contentsOf: url)
        templates = try JSONDecoder().decode([GestureTemplate].self, from: data)
    }
}
