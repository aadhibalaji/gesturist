import Foundation

/// What the state machine decided about a single classified frame. This is
/// the single source of truth debug UI (dwell fill, cooldown countdown,
/// event log) reads from — it's also what actually gates whether an action
/// fires, so "why didn't anything happen" always has one authoritative answer.
public enum RecognitionOutcome: Equatable, Sendable {
    /// No template matched (classifier returned nil / below match threshold).
    case belowThreshold
    /// A template matched and is being held; `progress` is 0...1 toward `dwellDuration`.
    case accumulating(template: GestureTemplate, progress: Double)
    /// Dwell completed this frame and the action should fire now.
    case fired(template: GestureTemplate)
    /// A template matched (and would otherwise fire/accumulate) but a
    /// previous fire is still in cooldown; `remaining` is seconds left.
    case suppressedByCooldown(template: GestureTemplate, remaining: TimeInterval)
}

/// Turns a per-frame `ClassificationResult` stream into discrete recognition
/// events by requiring a gesture be held continuously for `dwellDuration`
/// before it fires, then blocking re-fires for `cooldownDuration`. Pure and
/// synchronous — no camera/Vision/UI dependencies — so it's unit-testable in
/// isolation from the rest of the pipeline.
public struct RecognitionStateMachine: Sendable {
    /// How long (seconds) a gesture must be held before it fires.
    public var dwellDuration: TimeInterval
    /// How long (seconds) after firing before the same/any gesture can fire again.
    public var cooldownDuration: TimeInterval

    private var dwellTemplateID: UUID?
    private var dwellStartedAt: TimeInterval?
    private var cooldownUntil: TimeInterval?

    public init(dwellDuration: TimeInterval = 0.4, cooldownDuration: TimeInterval = 1.0) {
        self.dwellDuration = dwellDuration
        self.cooldownDuration = cooldownDuration
    }

    /// Feeds one classified frame at `timestamp` (seconds, monotonically
    /// increasing per stream) and returns the resulting outcome.
    public mutating func update(_ result: ClassificationResult, at timestamp: TimeInterval) -> RecognitionOutcome {
        guard let template = result.template else {
            dwellTemplateID = nil
            dwellStartedAt = nil
            return .belowThreshold
        }

        if let cooldownUntil, timestamp < cooldownUntil {
            // Cooldown also resets any in-progress dwell so a fresh hold is
            // required once cooldown ends, rather than instantly re-firing.
            dwellTemplateID = nil
            dwellStartedAt = nil
            return .suppressedByCooldown(template: template, remaining: cooldownUntil - timestamp)
        }

        if dwellTemplateID != template.id {
            dwellTemplateID = template.id
            dwellStartedAt = timestamp
        }

        let elapsed = timestamp - (dwellStartedAt ?? timestamp)
        if elapsed >= dwellDuration {
            dwellTemplateID = nil
            dwellStartedAt = nil
            self.cooldownUntil = timestamp + cooldownDuration
            return .fired(template: template)
        }

        let progress = dwellDuration > 0 ? min(1, max(0, elapsed / dwellDuration)) : 1
        return .accumulating(template: template, progress: progress)
    }

    /// Resets all dwell/cooldown state, e.g. when the camera stops.
    public mutating func reset() {
        dwellTemplateID = nil
        dwellStartedAt = nil
        cooldownUntil = nil
    }
}
