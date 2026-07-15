import Foundation

public struct ClassificationResult: Equatable, Sendable {
    /// The best-matching template, or `nil` if nothing was within threshold.
    public var template: GestureTemplate?
    /// 0...1, higher is better. Computed even when `template` is nil so
    /// callers can show "closest was X% confident" in calibration UI.
    public var confidence: Double
    /// Raw nearest-neighbor distance to the best-matching sample.
    public var distance: Double

    public init(template: GestureTemplate?, confidence: Double, distance: Double) {
        self.template = template
        self.confidence = confidence
        self.distance = distance
    }
}

/// Classifies a live feature vector against a set of user-recorded gesture
/// templates using 1-nearest-neighbor over all stored samples. There's no
/// training phase: adding a gesture is just adding samples to a template.
public struct GestureClassifier: Sendable {
    /// Distances at or above this are treated as "no match." Tune this per
    /// FeatureExtractor dimensionality/normalization scheme.
    public var matchThreshold: Double

    /// Controls how quickly confidence decays with distance:
    /// confidence = exp(-distance * confidenceSharpness).
    public var confidenceSharpness: Double

    public init(matchThreshold: Double = 0.35, confidenceSharpness: Double = 3.0) {
        self.matchThreshold = matchThreshold
        self.confidenceSharpness = confidenceSharpness
    }

    public func classify(_ vector: FeatureVector, against templates: [GestureTemplate]) -> ClassificationResult {
        var bestTemplate: GestureTemplate?
        var bestDistance = Double.infinity

        for template in templates {
            for sample in template.samples {
                let d = vector.distance(to: sample)
                if d < bestDistance {
                    bestDistance = d
                    bestTemplate = template
                }
            }
        }

        guard bestTemplate != nil, bestDistance.isFinite else {
            return ClassificationResult(template: nil, confidence: 0, distance: .infinity)
        }

        let confidence = exp(-bestDistance * confidenceSharpness)
        let matched = bestDistance < matchThreshold ? bestTemplate : nil
        return ClassificationResult(template: matched, confidence: confidence, distance: bestDistance)
    }

    /// Finds the single closest sample within one template to `vector`, and
    /// its distance. `classify()` only reports the winning *template*, not
    /// which of its samples produced the winning distance — diagnostic UI
    /// that wants to diff the live vector against the actual nearest sample
    /// (dimension by dimension) needs this. `nil` if the template has no samples.
    public func nearestSample(to vector: FeatureVector, in template: GestureTemplate) -> (sample: FeatureVector, distance: Double)? {
        var best: (sample: FeatureVector, distance: Double)?
        for sample in template.samples {
            let d = vector.distance(to: sample)
            if best == nil || d < best!.distance {
                best = (sample, d)
            }
        }
        return best
    }

    /// Scores how confusable two templates are, in 0...1 (higher = more
    /// likely to be mistaken for each other). Used at calibration time to
    /// warn the user their new gesture is too close to an existing one.
    ///
    /// Defined as confidence-at-the-closest-cross-template-pair, i.e. the
    /// same distance-to-confidence curve the classifier itself uses, so a
    /// confusability near 1.0 means "the classifier would likely misfire."
    public func confusability(_ templateA: GestureTemplate, _ templateB: GestureTemplate) -> Double {
        guard !templateA.samples.isEmpty, !templateB.samples.isEmpty else { return 0 }

        var closest = Double.infinity
        for a in templateA.samples {
            for b in templateB.samples {
                closest = min(closest, a.distance(to: b))
            }
        }
        guard closest.isFinite else { return 0 }
        return exp(-closest * confidenceSharpness)
    }
}
