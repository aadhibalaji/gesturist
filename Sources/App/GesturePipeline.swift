import Foundation
import GestureEngine
import ActionBridge
import Observation

/// One entry in the debug event log: what the recognizer decided about a
/// frame, and what happened as a result. Logged on meaningful transitions
/// (not every frame) so a whole test session stays reviewable instead of
/// being drowned in repeated "still holding" entries.
struct RecognitionEvent: Identifiable {
    let id = UUID()
    let timestamp: Date
    let gestureName: String?
    let confidence: Double
    let status: Status

    enum Status: Equatable {
        case fired
        case suppressedByCooldown(remaining: TimeInterval)
        case belowThreshold
        case accumulating

        /// Case identity without associated values — used to detect a real
        /// transition (e.g. "just entered cooldown") without being fooled by
        /// a continuously-changing payload like `remaining`.
        enum Kind: Equatable {
            case fired, suppressedByCooldown, belowThreshold, accumulating
        }

        var kind: Kind {
            switch self {
            case .fired: return .fired
            case .suppressedByCooldown: return .suppressedByCooldown
            case .belowThreshold: return .belowThreshold
            case .accumulating: return .accumulating
            }
        }
    }
}

/// Wires together camera → landmarks → feature extraction → classification
/// → dwell/cooldown gating → action execution, and publishes everything the
/// debug UI needs to observe about that pipeline in real time.
@Observable
final class GesturePipeline {
    private(set) var lastRecognizedGesture: String?
    private(set) var lastConfidence: Double = 0
    private(set) var statusMessage = "Idle"

    /// Most recent frame, for the live skeleton overlay.
    private(set) var lastFrame: HandLandmarkFrame?
    /// Most recent classification, including distance-to-nearest even when
    /// nothing matched (so "almost recognized X" is visible, not just a flat
    /// failure).
    private(set) var lastClassification: ClassificationResult?
    /// The feature vector extracted from `lastFrame`, if extraction
    /// succeeded. Exposed so diagnostic/calibration UI can reuse exactly
    /// what the live pipeline already computed instead of re-extracting.
    private(set) var lastFeatureVector: FeatureVector?
    /// Most recent recognition outcome (dwell progress / cooldown / fired),
    /// the single source of truth for the recognition status panel.
    private(set) var lastOutcome: RecognitionOutcome?

    private(set) var eventLog: [RecognitionEvent] = []
    private static let eventLogCapacity = 50

    private(set) var cameraFPS: Double = 0
    private(set) var classificationLatencyMs: Double = 0

    private let store: GestureTemplateStore
    var templates: [GestureTemplate] { store.templates }
    var actionMapping: [String: GestureAction] { store.actionMapping }

    private var classifier: GestureClassifier
    private var stateMachine: RecognitionStateMachine
    private let featureExtractor = FeatureExtractor()
    private let cameraSource: CameraSource
    private let actionExecutor: ActionExecuting
    private let liveActionExecutor: ActionExecuting

    private var runLoop: Task<Void, Never>?
    private var previousFrameTimestamp: TimeInterval?
    private var lastLoggedStatus: RecognitionEvent.Status?
    private var lastLoggedGestureName: String?

    /// Live-tunable from the debug view's sliders; takes effect on the next
    /// processed frame, no restart required.
    var matchThreshold: Double {
        get { classifier.matchThreshold }
        set { classifier.matchThreshold = newValue }
    }

    /// Live-tunable dwell duration (seconds) required before a held gesture fires.
    var dwellDuration: TimeInterval {
        get { stateMachine.dwellDuration }
        set { stateMachine.dwellDuration = newValue }
    }

    /// Read-only — used to compute the cooldown progress bar's fraction. Not
    /// exposed as a tuning slider per the current debug-UI scope.
    var cooldownDuration: TimeInterval { stateMachine.cooldownDuration }

    /// Exposes the active camera source so UI can check for
    /// `CameraPreviewProviding` (live video) without owning camera lifecycle itself.
    var activeCameraSource: CameraSource { cameraSource }

    /// Whether the camera loop is currently active — lets other UI (e.g. the
    /// calibration wizard's recording step) tell "no camera running yet"
    /// apart from "running, but no hand in frame."
    var isRunning: Bool { runLoop != nil }

    /// Off by default: fired actions go to the safe, non-mutating
    /// `actionExecutor` (just recorded/logged), so simply testing
    /// recognition doesn't also launch apps or send keystrokes. Flip this on
    /// to route fires to `liveActionExecutor` instead — the deliberate "test
    /// this gesture for real" toggle.
    var liveActionsEnabled = false

    /// Defaults to a live camera + a logging (non-mutating) executor, so
    /// simply launching the app doesn't start firing real actions before
    /// `liveActionsEnabled` is deliberately turned on.
    init(
        store: GestureTemplateStore,
        cameraSource: CameraSource = LiveCameraSource(),
        actionExecutor: ActionExecuting = RecordingActionExecutor(),
        liveActionExecutor: ActionExecuting = LiveActionExecutor(),
        classifier: GestureClassifier = GestureClassifier(),
        stateMachine: RecognitionStateMachine = RecognitionStateMachine()
    ) {
        self.store = store
        self.cameraSource = cameraSource
        self.actionExecutor = actionExecutor
        self.liveActionExecutor = liveActionExecutor
        self.classifier = classifier
        self.stateMachine = stateMachine
    }

    func confusability(_ a: GestureTemplate, _ b: GestureTemplate) -> Double {
        classifier.confusability(a, b)
    }

    /// The closest recorded sample within `template` to the current live
    /// feature vector, for diagnostic dimension-by-dimension comparison.
    func nearestSample(in template: GestureTemplate) -> (sample: FeatureVector, distance: Double)? {
        guard let lastFeatureVector else { return nil }
        return classifier.nearestSample(to: lastFeatureVector, in: template)
    }

    func start() {
        guard runLoop == nil else { return }
        statusMessage = "Starting camera..."
        runLoop = Task {
            do {
                let stream = cameraSource.frames()
                try await cameraSource.start()
                statusMessage = "Watching for gestures"
                for await frame in stream {
                    process(frame)
                }
            } catch {
                statusMessage = "Camera failed to start: \(error)"
            }
        }
    }

    func stop() {
        runLoop?.cancel()
        runLoop = nil
        Task { await cameraSource.stop() }
        stateMachine.reset()
        previousFrameTimestamp = nil
        statusMessage = "Idle"
    }

    private func process(_ frame: HandLandmarkFrame) {
        lastFrame = frame
        updateFPS(for: frame)

        let clock = ContinuousClock()
        let start = clock.now
        let vector = try? featureExtractor.extract(from: frame)
        let result = vector.map { classifier.classify($0, against: templates) }
        classificationLatencyMs = start.duration(to: clock.now).milliseconds

        lastFeatureVector = vector

        guard let result else {
            lastClassification = nil
            lastOutcome = .belowThreshold
            lastRecognizedGesture = nil
            lastConfidence = 0
            return
        }

        lastClassification = result
        lastConfidence = result.confidence

        let outcome = stateMachine.update(result, at: frame.timestamp)
        lastOutcome = outcome
        logIfNeeded(outcome, confidence: result.confidence)

        switch outcome {
        case .fired(let template):
            lastRecognizedGesture = template.name
            if let action = actionMapping[template.name] {
                let executor = liveActionsEnabled ? liveActionExecutor : actionExecutor
                executor.perform(action)
            }
        case .accumulating(let template, _):
            lastRecognizedGesture = template.name
        case .suppressedByCooldown(let template, _):
            lastRecognizedGesture = template.name
        case .belowThreshold:
            lastRecognizedGesture = nil
        }
    }

    private func updateFPS(for frame: HandLandmarkFrame) {
        defer { previousFrameTimestamp = frame.timestamp }
        guard let previous = previousFrameTimestamp else { return }
        let delta = frame.timestamp - previous
        guard delta > 0 else { return }
        let instantaneousFPS = 1 / delta
        // Light smoothing so the HUD doesn't flicker frame-to-frame.
        cameraFPS = cameraFPS == 0 ? instantaneousFPS : cameraFPS * 0.8 + instantaneousFPS * 0.2
    }

    private func logIfNeeded(_ outcome: RecognitionOutcome, confidence: Double) {
        let status: RecognitionEvent.Status
        let gestureName: String?
        switch outcome {
        case .fired(let template):
            status = .fired
            gestureName = template.name
        case .suppressedByCooldown(let template, let remaining):
            status = .suppressedByCooldown(remaining: remaining)
            gestureName = template.name
        case .belowThreshold:
            status = .belowThreshold
            gestureName = nil
        case .accumulating(let template, _):
            status = .accumulating
            gestureName = template.name
        }

        // Always log fires (rare, important); otherwise only log when the
        // *kind* of outcome or the matched gesture changes, so holding a
        // gesture for a whole dwell/cooldown period doesn't spam identical
        // entries. Compared by kind rather than full equality because
        // `.suppressedByCooldown(remaining:)`'s payload changes every frame —
        // comparing the whole status would treat that countdown itself as a
        // constant stream of "transitions."
        let isTransition = status.kind != lastLoggedStatus?.kind || gestureName != lastLoggedGestureName
        guard status == .fired || isTransition else { return }

        lastLoggedStatus = status
        lastLoggedGestureName = gestureName

        let event = RecognitionEvent(timestamp: Date(), gestureName: gestureName, confidence: confidence, status: status)
        eventLog.insert(event, at: 0)
        if eventLog.count > Self.eventLogCapacity {
            eventLog.removeLast(eventLog.count - Self.eventLogCapacity)
        }
    }
}

private extension Duration {
    var milliseconds: Double {
        let (seconds, attoseconds) = (components.seconds, components.attoseconds)
        return Double(seconds) * 1000 + Double(attoseconds) * 1e-15
    }
}
