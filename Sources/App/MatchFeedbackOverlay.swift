import SwiftUI
import AppKit
import GestureEngine
import ActionBridge

/// Prominent, unmistakable confirmation that a gesture just fired or was
/// suppressed by cooldown — the quiet text change in the status panel is
/// easy to miss while actually testing with your hands up. Layers on top of
/// (doesn't replace) the camera view: a brief border flash + a toast that
/// animates in and fades out once, plus an optional sound.
///
/// Standalone and decoupled from `DebugView`: it only depends on
/// `GesturePipeline`'s `eventLog` (the same stream the Event Log panel
/// reads), so it can be dropped into a future non-debug HUD unchanged.
///
/// Hard constraint: single pulse per real event, never repeated/rapid
/// flashing — `GesturePipeline` only appends a new event on a genuine kind
/// transition (see `RecognitionEvent.Status.kind`), and this view only
/// reacts to the *appearance of a new event id*, not to per-frame state —
/// so a held gesture cannot cause a strobe.
struct MatchFeedbackOverlay: View {
    let pipeline: GesturePipeline

    /// Off by default and shared with whatever control toggles it (same
    /// `@AppStorage` key), per "sound is secondary, visual must carry the
    /// full meaning on its own."
    @AppStorage("matchFeedbackSoundEnabled") private var soundEnabled = false

    @State private var flashKind: FlashKind?
    @State private var toast: Toast?
    @State private var lastHandledEventID: RecognitionEvent.ID?
    @State private var dismissTask: Task<Void, Never>?

    private enum FlashKind {
        case fired, suppressed

        var color: Color {
            switch self {
            case .fired: return .green
            case .suppressed: return .orange
            }
        }
    }

    private struct Toast: Identifiable {
        let id: UUID
        let kind: FlashKind
        let title: String
        let subtitle: String
    }

    private static let holdDuration: Duration = .milliseconds(1000)
    private static let fadeDuration = 0.4

    var body: some View {
        ZStack {
            if let flashKind {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(flashKind.color, lineWidth: 6)
                    .shadow(color: flashKind.color.opacity(0.85), radius: 14)
                    .allowsHitTesting(false)
            }

            if let toast {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: toast.kind == .fired ? "checkmark.circle.fill" : "clock.badge.exclamationmark.fill")
                        Text(toast.title).font(.headline)
                    }
                    Text(toast.subtitle).font(.caption)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(toast.kind.color)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 14)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.15), value: flashKind != nil)
        .animation(.easeOut(duration: 0.15), value: toast?.id)
        .onChange(of: pipeline.eventLog.first?.id) { _, _ in
            handleLatestEvent()
        }
    }

    private func handleLatestEvent() {
        guard let event = pipeline.eventLog.first, event.id != lastHandledEventID else { return }
        lastHandledEventID = event.id

        switch event.status {
        case .fired:
            guard let gestureName = event.gestureName else { return }
            trigger(
                .fired,
                title: gestureName,
                subtitle: actionArrowLabel(for: gestureName)
            )
        case .suppressedByCooldown(let remaining):
            guard let gestureName = event.gestureName else { return }
            trigger(
                .suppressed,
                title: "\(gestureName) recognized",
                subtitle: String(format: "cooldown %.1fs remaining", remaining)
            )
        case .belowThreshold, .accumulating:
            // Not a "something happened" boundary — the existing dwell
            // progress bar already covers accumulating.
            break
        }
    }

    private func trigger(_ kind: FlashKind, title: String, subtitle: String) {
        dismissTask?.cancel()
        let toastID = UUID()
        flashKind = kind
        toast = Toast(id: toastID, kind: kind, title: title, subtitle: subtitle)

        if soundEnabled {
            playSound(for: kind)
        }

        dismissTask = Task {
            try? await Task.sleep(for: Self.holdDuration)
            guard !Task.isCancelled, toast?.id == toastID else { return }
            withAnimation(.easeIn(duration: Self.fadeDuration)) {
                flashKind = nil
                toast = nil
            }
        }
    }

    private func playSound(for kind: FlashKind) {
        // Built-in system sounds — distinct, short, no bundled audio assets
        // needed. "Glass" reads as a bright confirmation; "Pop" as a duller,
        // deliberately-withheld one.
        let name = kind == .fired ? "Glass" : "Pop"
        NSSound(named: name)?.play()
    }

    private func actionArrowLabel(for gestureName: String) -> String {
        guard let action = pipeline.actionMapping[gestureName] else { return "" }
        switch action {
        case .launchApp(let bundleID):
            return "\u{2192} Launch \(bundleID)"
        case .runShortcut(let name):
            return "\u{2192} Run \u{201C}\(name)\u{201D}"
        case .sendKeystroke(let keyCode, let modifiers):
            var parts: [String] = []
            if modifiers.contains(.command) { parts.append("\u{2318}") }
            if modifiers.contains(.option) { parts.append("\u{2325}") }
            if modifiers.contains(.control) { parts.append("\u{2303}") }
            if modifiers.contains(.shift) { parts.append("\u{21E7}") }
            parts.append("\(Self.keyName(for: keyCode)) key")
            return "\u{2192} " + parts.joined(separator: " + ")
        }
    }

    private static let keyNames: [UInt16: String] = [
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Escape",
        123: "\u{2190}", 124: "\u{2192}", 125: "\u{2193}", 126: "\u{2191}"
    ]

    private static func keyName(for code: UInt16) -> String {
        keyNames[code] ?? "Key \(code)"
    }
}
