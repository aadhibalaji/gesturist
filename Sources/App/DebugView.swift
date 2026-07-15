import SwiftUI
import GestureEngine
import ActionBridge

/// Dev-focused debug/testing window: live camera + skeleton overlay,
/// recognition status (confidence/dwell/cooldown), the gesture library,
/// a confusability matrix, a scrolling event log, a perf HUD, and live
/// tuning sliders. Replaces the old bare idle screen — this is what you
/// actually develop and tune the gesture pipeline against.
struct DebugView: View {
    @State private var store = GestureTemplateStore()
    @State private var pipeline: GesturePipeline
    @State private var selectedTemplateID: GestureTemplate.ID?
    @State private var sidebarTab: SidebarTab = .library
    @State private var isPresentingCalibration = false

    init() {
        let store = GestureTemplateStore()
        _store = State(initialValue: store)
        _pipeline = State(initialValue: GesturePipeline(store: store))
    }

    private enum SidebarTab: String, CaseIterable {
        case library = "Library"
        case confusability = "Confusability"
        case diagnostics = "Diagnostics"
        case eventLog = "Event Log"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            HSplitView {
                VStack(alignment: .leading, spacing: 12) {
                    cameraPanel
                    RecognitionStatusPanel(pipeline: pipeline)
                    TuningControls(pipeline: pipeline)
                }
                .frame(minWidth: 480, maxWidth: .infinity)
                .layoutPriority(1)

                VStack(alignment: .leading, spacing: 8) {
                    Picker("", selection: $sidebarTab) {
                        ForEach(SidebarTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    switch sidebarTab {
                    case .library:
                        GestureLibraryPanel(pipeline: pipeline, selectedTemplateID: $selectedTemplateID)
                    case .confusability:
                        ConfusabilityMatrixPanel(pipeline: pipeline)
                    case .diagnostics:
                        DiagnosticsPanel(pipeline: pipeline)
                    case .eventLog:
                        EventLogPanel(pipeline: pipeline)
                    }
                }
                .frame(minWidth: 340, maxWidth: 420)
            }
        }
        .padding(16)
        .frame(minWidth: 960, minHeight: 680)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isPresentingCalibration) {
            CalibrationFlowView(pipeline: pipeline, store: store)
        }
    }

    private var header: some View {
        HStack {
            Text("GestureCV Debug").font(.title2).bold()
            Text(pipeline.statusMessage).foregroundStyle(.secondary)
            Spacer()
            liveActionsToggle
            Button("Add Gesture") { isPresentingCalibration = true }
            Button("Start") { pipeline.start() }
            Button("Stop") { pipeline.stop() }
        }
    }

    /// Deliberately loud: flipping this on means a recognized gesture will
    /// actually launch an app / run a shortcut / send a keystroke, not just
    /// get logged — that's real side effects on your Mac, so it should never
    /// look like just another quiet checkbox.
    private var liveActionsToggle: some View {
        Toggle(isOn: $pipeline.liveActionsEnabled) {
            Text(pipeline.liveActionsEnabled ? "Test mode: LIVE ACTIONS" : "Test mode: actions logged only")
                .font(.caption.bold())
        }
        .toggleStyle(.switch)
        .tint(.red)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            (pipeline.liveActionsEnabled ? Color.red : Color.secondary).opacity(0.15),
            in: RoundedRectangle(cornerRadius: 6)
        )
    }

    private var cameraPanel: some View {
        ZStack(alignment: .topTrailing) {
            LiveCameraFeedView(pipeline: pipeline)
                .overlay(MatchFeedbackOverlay(pipeline: pipeline))
            PerformanceHUD(pipeline: pipeline)
                .padding(8)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Performance HUD

private struct PerformanceHUD: View {
    let pipeline: GesturePipeline

    private var isSlow: Bool { pipeline.classificationLatencyMs > 50 }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(String(format: "%.0f fps", pipeline.cameraFPS))
            Text(String(format: "%.1f ms", pipeline.classificationLatencyMs))
                .foregroundStyle(isSlow ? .red : .secondary)
        }
        .font(.caption.monospacedDigit())
        .padding(6)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(.white)
    }
}

// MARK: - Recognition status panel

private struct RecognitionStatusPanel: View {
    let pipeline: GesturePipeline

    private var dwellProgress: Double {
        switch pipeline.lastOutcome {
        case .accumulating(_, let progress): return progress
        case .fired: return 1
        default: return 0
        }
    }

    private var cooldownFraction: Double? {
        guard case .suppressedByCooldown(_, let remaining) = pipeline.lastOutcome, pipeline.cooldownDuration > 0 else { return nil }
        return min(1, max(0, remaining / pipeline.cooldownDuration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(pipeline.lastRecognizedGesture ?? "No match")
                .font(.largeTitle.bold())

            HStack {
                Text(String(format: "Confidence: %.0f%%", pipeline.lastConfidence * 100))
                ProgressView(value: pipeline.lastConfidence).frame(width: 160)
            }

            if let distance = pipeline.lastClassification?.distance, distance.isFinite {
                Text(String(format: "Nearest template distance: %.3f (threshold %.3f)", distance, pipeline.matchThreshold))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Dwell")
                ProgressView(value: dwellProgress).frame(width: 160)
                Text(String(format: "%.0f%%", dwellProgress * 100)).font(.caption.monospacedDigit())
            }

            if let cooldownFraction {
                HStack {
                    Text("Cooldown").foregroundStyle(.orange)
                    ProgressView(value: 1 - cooldownFraction).tint(.orange).frame(width: 160)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Tuning controls

private struct TuningControls: View {
    @Bindable var pipeline: GesturePipeline
    // Same AppStorage key `MatchFeedbackOverlay` reads — this toggle and the
    // overlay's own read stay in sync automatically via UserDefaults.
    @AppStorage("matchFeedbackSoundEnabled") private var soundEnabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Match threshold").frame(width: 120, alignment: .leading)
                Slider(value: $pipeline.matchThreshold, in: 0.05...1.0)
                Text(String(format: "%.2f", pipeline.matchThreshold)).font(.caption.monospacedDigit()).frame(width: 40)
            }
            HStack {
                Text("Dwell time").frame(width: 120, alignment: .leading)
                Slider(value: $pipeline.dwellDuration, in: 0.0...2.0)
                Text(String(format: "%.2fs", pipeline.dwellDuration)).font(.caption.monospacedDigit()).frame(width: 40)
            }
            Toggle("Match/cooldown sound cues", isOn: $soundEnabled)
                .toggleStyle(.checkbox)
        }
        .padding(12)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Gesture library panel

private struct GestureLibraryPanel: View {
    let pipeline: GesturePipeline
    @Binding var selectedTemplateID: GestureTemplate.ID?

    private let columns = [GridItem(.adaptive(minimum: 120), spacing: 8)]

    private var selectedTemplate: GestureTemplate? {
        pipeline.templates.first { $0.id == selectedTemplateID }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(pipeline.templates) { template in
                    templateCell(template)
                        .onTapGesture { selectedTemplateID = template.id }
                }
            }

            if let selectedTemplate {
                FeatureVectorInspector(template: selectedTemplate)
                    .padding(.top, 12)
            }
        }
    }

    private func templateCell(_ template: GestureTemplate) -> some View {
        let isSelected = template.id == selectedTemplateID
        return VStack(spacing: 4) {
            SkeletonOverlay(frame: template.representativePose, mirrored: false)
                .scaleEffect(x: -1, y: 1)
                .frame(width: 100, height: 100)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 6))
                .clipped()
            Text(template.name).font(.caption.bold())
            Text("\(template.samples.count) samples").font(.caption2).foregroundStyle(.secondary)
            if let action = pipeline.actionMapping[template.name] {
                Text(actionDescription(action)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(6)
        .background(isSelected ? Color.accentColor.opacity(0.25) : Color(white: 0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func actionDescription(_ action: GestureAction) -> String {
        switch action {
        case .launchApp(let bundleID): return "Launch \(bundleID)"
        case .runShortcut(let name): return "Shortcut: \(name)"
        case .sendKeystroke(let keyCode, _): return "Key \(keyCode)"
        }
    }
}

private struct FeatureVectorInspector: View {
    let template: GestureTemplate

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Feature vector (sample 1 of \(template.samples.count))").font(.caption.bold())
            if let sample = template.samples.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(sample.values.enumerated()), id: \.offset) { index, value in
                            Text(String(format: "[%02d] %.4f", index, value))
                                .font(.caption2.monospaced())
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
        }
        .padding(8)
        .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Confusability matrix panel

private struct ConfusabilityMatrixPanel: View {
    let pipeline: GesturePipeline

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    Color.clear.frame(width: 70, height: 24)
                    ForEach(pipeline.templates) { template in
                        Text(template.name).font(.caption2).frame(width: 60).lineLimit(1)
                    }
                }
                ForEach(pipeline.templates) { rowTemplate in
                    GridRow {
                        Text(rowTemplate.name).font(.caption2).frame(width: 70, alignment: .leading).lineLimit(1)
                        ForEach(pipeline.templates) { colTemplate in
                            let score = rowTemplate.id == colTemplate.id ? 1.0 : pipeline.confusability(rowTemplate, colTemplate)
                            Text(String(format: "%.2f", score))
                                .font(.caption2.monospacedDigit())
                                .frame(width: 60, height: 28)
                                .background(heatColor(score))
                        }
                    }
                }
            }
        }
    }

    private func heatColor(_ score: Double) -> Color {
        Color(hue: (1 - score) * 0.33, saturation: 0.7, brightness: 0.55)
    }
}

// MARK: - Event log panel

private struct EventLogPanel: View {
    let pipeline: GesturePipeline

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(pipeline.eventLog) { event in
                    HStack(spacing: 6) {
                        Text(Self.timeFormatter.string(from: event.timestamp))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(event.gestureName ?? "none")
                            .font(.caption2.bold())
                        Text(String(format: "%.0f%%", event.confidence * 100))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(statusLabel(event.status))
                            .font(.caption2)
                            .foregroundStyle(statusColor(event.status))
                    }
                }
            }
        }
    }

    private func statusLabel(_ status: RecognitionEvent.Status) -> String {
        switch status {
        case .fired: return "fired"
        case .suppressedByCooldown: return "cooldown"
        case .belowThreshold: return "below threshold"
        case .accumulating: return "accumulating"
        }
    }

    private func statusColor(_ status: RecognitionEvent.Status) -> Color {
        switch status {
        case .fired: return .green
        case .suppressedByCooldown: return .orange
        case .belowThreshold: return .secondary
        case .accumulating: return .yellow
        }
    }
}

#Preview {
    DebugView()
}
