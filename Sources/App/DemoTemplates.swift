import Foundation
import GestureEngine
import ActionBridge

/// Two hardcoded templates and a gesture→action mapping, standing in for a
/// real calibration flow (not built yet). Built from `SyntheticHandPoseFactory`
/// so the app has something to classify against on first launch, before any
/// real calibration UI exists.
enum DemoTemplates {
    static func makeTemplates() -> [GestureTemplate] {
        let extractor = FeatureExtractor()

        func samples(for archetype: HandPoseArchetype) -> [FeatureVector] {
            SyntheticHandPoseFactory.makeSequence(archetype: archetype, frameCount: 5, jitter: 0.015)
                .compactMap { try? extractor.extract(from: $0) }
        }

        func representativePose(for archetype: HandPoseArchetype) -> HandLandmarkFrame {
            SyntheticHandPoseFactory.makeFrame(archetype: archetype)
        }

        return [
            GestureTemplate(
                name: "closedFist",
                samples: samples(for: .closedFist),
                representativePose: representativePose(for: .closedFist)
            ),
            GestureTemplate(
                name: "openPalm",
                samples: samples(for: .openPalm),
                representativePose: representativePose(for: .openPalm)
            )
        ]
    }

    /// Placeholder gesture→action mapping. Real mappings will eventually be
    /// user-configured and persisted alongside the templates themselves.
    static let actionMapping: [String: GestureAction] = [
        "closedFist": .sendKeystroke(keyCode: 49), // space bar
        "openPalm": .launchApp(bundleID: "com.apple.finder")
    ]
}
