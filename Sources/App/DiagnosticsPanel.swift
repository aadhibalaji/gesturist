import SwiftUI
import GestureEngine

/// Debugs "why doesn't this match" by diffing the live feature vector
/// against the nearest recorded sample of the nearest template,
/// dimension-by-dimension — so it's visible whether a mismatch is a few
/// dimensions dominating (e.g. a units/normalization bug) or a genuinely
/// unrelated pose (spread roughly evenly across every dimension).
struct DiagnosticsPanel: View {
    let pipeline: GesturePipeline

    private struct Row: Identifiable {
        let id: Int
        let label: String
        let live: Double
        let template: Double
        let contributionShare: Double
    }

    private struct Snapshot {
        let templateName: String
        let distance: Double
        let rows: [Row]
    }

    /// `ClassificationResult.template` is nil once the distance exceeds
    /// `matchThreshold`, which is exactly the case this panel exists to
    /// debug — so this re-derives "nearest template regardless of
    /// threshold" instead of relying on the (possibly nil) classified template.
    private var snapshot: Snapshot? {
        guard let liveVector = pipeline.lastFeatureVector, !pipeline.templates.isEmpty else { return nil }

        let candidates = pipeline.templates.compactMap { template in
            pipeline.nearestSample(in: template).map { (template: template, nearest: $0) }
        }
        guard let best = candidates.min(by: { $0.nearest.distance < $1.nearest.distance }) else { return nil }

        let diffs = zip(liveVector.values, best.nearest.sample.values).map { $0 - $1 }
        let squared = diffs.map { $0 * $0 }
        let totalSquared = squared.reduce(0, +)
        guard totalSquared > 0 else { return nil }

        let rows = (0..<liveVector.values.count).map { i in
            Row(
                id: i,
                label: i < FeatureExtractor.dimensionLabels.count ? FeatureExtractor.dimensionLabels[i] : "[\(i)]",
                live: liveVector.values[i],
                template: best.nearest.sample.values[i],
                contributionShare: squared[i] / totalSquared
            )
        }
        return Snapshot(templateName: best.template.name, distance: best.nearest.distance, rows: rows)
    }

    var body: some View {
        ScrollView {
            if let snapshot {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nearest: \(snapshot.templateName)").font(.caption.bold())
                    Text(String(format: "distance = \u{221A}(\u{03A3} diff\u{00B2}) = %.4f", snapshot.distance))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)

                    Text("Top contributors").font(.caption.bold())
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(snapshot.rows.sorted { $0.contributionShare > $1.contributionShare }.prefix(5)) { row in
                            rowView(row)
                        }
                    }

                    Divider()

                    Text("All dimensions").font(.caption.bold())
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(snapshot.rows) { row in
                            rowView(row)
                        }
                    }
                }
            } else {
                Text(pipeline.lastFeatureVector == nil ? "No hand detected" : "No templates to compare against")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func rowView(_ row: Row) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color(for: row.contributionShare)).frame(width: 8, height: 8)
            Text(row.label).font(.caption2.monospaced()).frame(width: 150, alignment: .leading).lineLimit(1)
            Text(String(format: "live %.3f", row.live)).font(.caption2.monospacedDigit()).frame(width: 80, alignment: .leading)
            Text(String(format: "tmpl %.3f", row.template)).font(.caption2.monospacedDigit()).frame(width: 80, alignment: .leading)
            Text(String(format: "%.0f%%", row.contributionShare * 100))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(color(for: row.contributionShare))
        }
    }

    private func color(for contributionShare: Double) -> Color {
        if contributionShare > 0.30 { return .red }
        if contributionShare > 0.15 { return .yellow }
        return .green
    }
}
