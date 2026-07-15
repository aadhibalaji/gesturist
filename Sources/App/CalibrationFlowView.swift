import SwiftUI
import GestureEngine
import ActionBridge

/// Wizard for recording a real gesture and mapping it to an action: name +
/// action, then deliberate discrete captures (not silent continuous
/// sampling — easier to get right with limited hand mobility), then a
/// confusability check against the existing library before saving. Reuses
/// the same already-running `pipeline` for its camera feed rather than
/// starting a second camera session.
struct CalibrationFlowView: View {
    let pipeline: GesturePipeline
    let store: GestureTemplateStore

    @Environment(\.dismiss) private var dismiss

    private enum Step {
        case nameAndAction
        case recording
        case confusability
    }

    private enum ActionKind: String, CaseIterable, Identifiable {
        case launchApp = "Launch App"
        case runShortcut = "Run Shortcut"
        case sendKeystroke = "Send Keystroke"
        var id: String { rawValue }
    }

    private enum Field: Hashable {
        case name, bundleID, shortcutName, keyCode
    }

    private struct CapturedSample: Identifiable {
        let id = UUID()
        let frame: HandLandmarkFrame
        let vector: FeatureVector
    }

    private static let targetSampleCount = 5
    private static let tooSimilarThreshold = 0.6

    @State private var step: Step = .nameAndAction

    @State private var name = ""
    @State private var actionKind: ActionKind = .launchApp
    @State private var bundleID = ""
    @State private var shortcutName = ""
    @State private var keyCodeText = ""
    @State private var commandModifier = false
    @State private var optionModifier = false
    @State private var controlModifier = false
    @State private var shiftModifier = false

    @State private var capturedSamples: [CapturedSample] = []
    @FocusState private var focusedField: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Gesture").font(.title2).bold()

            switch step {
            case .nameAndAction:
                nameAndActionStep
            case .recording:
                recordingStep
            case .confusability:
                confusabilityStep
            }

            Spacer(minLength: 0)

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                stepFooterButtons
            }
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 520)
        .preferredColorScheme(.dark)
        .onAppear {
            // Sheet focus is unreliable on macOS without an explicit nudge.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                focusedField = .name
            }
        }
    }

    // MARK: - Step 1: name + action

    private var isNameAndActionValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        switch actionKind {
        case .launchApp: return !bundleID.trimmingCharacters(in: .whitespaces).isEmpty
        case .runShortcut: return !shortcutName.trimmingCharacters(in: .whitespaces).isEmpty
        case .sendKeystroke: return UInt16(keyCodeText) != nil
        }
    }

    private var draftAction: GestureAction? {
        switch actionKind {
        case .launchApp:
            let trimmed = bundleID.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : .launchApp(bundleID: trimmed)
        case .runShortcut:
            let trimmed = shortcutName.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : .runShortcut(name: trimmed)
        case .sendKeystroke:
            guard let keyCode = UInt16(keyCodeText) else { return nil }
            var modifiers: KeyModifiers = []
            if commandModifier { modifiers.insert(.command) }
            if optionModifier { modifiers.insert(.option) }
            if controlModifier { modifiers.insert(.control) }
            if shiftModifier { modifiers.insert(.shift) }
            return .sendKeystroke(keyCode: keyCode, modifiers: modifiers)
        }
    }

    private var nameAndActionStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Name this gesture, then choose what it should do.")
                .foregroundStyle(.secondary)

            TextField("Gesture name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focusedField, equals: .name)

            Picker("Action", selection: $actionKind) {
                ForEach(ActionKind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch actionKind {
            case .launchApp:
                TextField("Bundle identifier (e.g. com.apple.finder)", text: $bundleID)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .bundleID)
            case .runShortcut:
                TextField("Shortcut name", text: $shortcutName)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .shortcutName)
            case .sendKeystroke:
                TextField("Key code (e.g. 49 for space)", text: $keyCodeText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .keyCode)
                HStack {
                    Toggle("\u{2318}", isOn: $commandModifier)
                    Toggle("\u{2325}", isOn: $optionModifier)
                    Toggle("\u{2303}", isOn: $controlModifier)
                    Toggle("\u{21E7}", isOn: $shiftModifier)
                }
                .toggleStyle(.button)
            }
        }
    }

    // MARK: - Step 2: recording

    private var recordingStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hold the pose in front of the camera, then click Capture. Each slot shows the skeleton that was saved so you can confirm it looks right.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if pipeline.isRunning {
                LiveCameraFeedView(pipeline: pipeline)
                    .frame(maxHeight: 260)
            } else {
                Text("Start the camera in the main window first.")
                    .foregroundStyle(.orange)
            }

            Text("Sample \(capturedSamples.count) of \(Self.targetSampleCount)")
                .font(.headline)

            HStack(spacing: 8) {
                ForEach(0..<Self.targetSampleCount, id: \.self) { index in
                    sampleSlot(index)
                }
            }

            Button("Capture") { capture() }
                .disabled(!pipeline.isRunning || pipeline.lastFrame == nil || capturedSamples.count >= Self.targetSampleCount)
                .keyboardShortcut(.defaultAction)
        }
    }

    private func sampleSlot(_ index: Int) -> some View {
        Group {
            if index < capturedSamples.count {
                let sample = capturedSamples[index]
                VStack(spacing: 2) {
                    recordedPoseThumbnail(sample.frame, size: 70)
                    Text(String(format: "%.0f%%", sample.frame.averageConfidence * 100))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(confidenceColor(sample.frame.averageConfidence))
                    Button("Redo") { capturedSamples.remove(at: index) }
                        .font(.caption2)
                }
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4]))
                    .frame(width: 70, height: 70)
            }
        }
    }

    /// Same selfie-mirrored presentation as `LiveCameraFeedView`, so thumbnails
    /// match what you saw when you hit Capture.
    private func recordedPoseThumbnail(_ frame: HandLandmarkFrame?, size: CGFloat) -> some View {
        SkeletonOverlay(frame: frame, mirrored: false)
            .scaleEffect(x: -1, y: 1)
            .frame(width: size, height: size)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 6))
            .clipped()
    }

    private func capture() {
        guard let frame = pipeline.lastFrame, let vector = pipeline.lastFeatureVector,
              capturedSamples.count < Self.targetSampleCount else { return }
        capturedSamples.append(CapturedSample(frame: frame, vector: vector))
    }

    private func confidenceColor(_ confidence: Double) -> Color {
        if confidence > 0.7 { return .green }
        if confidence > 0.4 { return .yellow }
        return .red
    }

    // MARK: - Step 3: confusability review

    private var draftTemplate: GestureTemplate {
        GestureTemplate(
            name: name.trimmingCharacters(in: .whitespaces),
            samples: capturedSamples.map(\.vector),
            representativePose: capturedSamples.last?.frame
        )
    }

    private var confusabilityReport: [(name: String, score: Double)] {
        let draft = draftTemplate
        return store.templates
            .map { (name: $0.name, score: pipeline.confusability(draft, $0)) }
            .sorted { $0.score > $1.score }
    }

    private var willReplaceExisting: Bool {
        store.templates.contains { $0.name == name.trimmingCharacters(in: .whitespaces) }
    }

    private var confusabilityStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Review “\(name.trimmingCharacters(in: .whitespaces))”")
                    .font(.headline)

                Text("These are the \(capturedSamples.count) poses that will be saved. If a slot looks wrong, go back and re-record.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .top, spacing: 16) {
                    recordedPoseThumbnail(draftTemplate.representativePose, size: 140)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("All samples").font(.subheadline.bold())
                        HStack(spacing: 6) {
                            ForEach(Array(capturedSamples.enumerated()), id: \.element.id) { index, sample in
                                VStack(spacing: 2) {
                                    recordedPoseThumbnail(sample.frame, size: 56)
                                    Text("#\(index + 1)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        if let action = draftAction {
                            Text(actionSummary(action))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Divider()

                Text("Confusability against existing gestures").font(.headline)

                if confusabilityReport.isEmpty {
                    Text("No existing gestures to compare against.").foregroundStyle(.secondary)
                } else {
                    ForEach(confusabilityReport, id: \.name) { entry in
                        HStack {
                            Text(entry.name)
                            Spacer()
                            Text(String(format: "%.2f", entry.score))
                                .foregroundStyle(entry.score >= Self.tooSimilarThreshold ? .red : .secondary)
                            if entry.score >= Self.tooSimilarThreshold {
                                Text("too similar").font(.caption2).foregroundStyle(.red)
                            }
                        }
                    }
                }

                if willReplaceExisting {
                    Text("This will replace the existing '\(name)' gesture.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private func actionSummary(_ action: GestureAction) -> String {
        switch action {
        case .launchApp(let bundleID): return "Action: launch \(bundleID)"
        case .runShortcut(let name): return "Action: run shortcut “\(name)”"
        case .sendKeystroke(let keyCode, let modifiers):
            var parts: [String] = []
            if modifiers.contains(.command) { parts.append("⌘") }
            if modifiers.contains(.option) { parts.append("⌥") }
            if modifiers.contains(.control) { parts.append("⌃") }
            if modifiers.contains(.shift) { parts.append("⇧") }
            parts.append("key \(keyCode)")
            return "Action: \(parts.joined(separator: " + "))"
        }
    }

    // MARK: - Footer

    @ViewBuilder
    private var stepFooterButtons: some View {
        switch step {
        case .nameAndAction:
            Button("Next") {
                focusedField = nil
                step = .recording
            }
            .disabled(!isNameAndActionValid)
            .keyboardShortcut(.defaultAction)
        case .recording:
            Button("Continue") { step = .confusability }
                .disabled(capturedSamples.count < Self.targetSampleCount)
        case .confusability:
            Button("Re-record") {
                capturedSamples.removeAll()
                step = .recording
            }
            Button("Save\(willReplaceExisting ? " (Replace)" : "")") {
                guard let action = draftAction else { return }
                store.save(draftTemplate, action: action)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}
