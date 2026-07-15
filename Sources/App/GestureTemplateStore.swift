import Foundation
import GestureEngine
import ActionBridge
import Observation

/// The on-disk shape: templates plus the gesture-name -> action mapping,
/// persisted together so a saved gesture and what it does never drift apart.
private struct GestureLibrary: Codable {
    var templates: [GestureTemplate]
    var actionMapping: [String: GestureAction]
}

/// Single mutable, persisted source of truth for gesture templates and their
/// action mappings. `GesturePipeline` classifies against it live and the
/// calibration wizard writes to it, so a template saved mid-session is
/// immediately classifiable — no restart, no separate reload step.
@Observable
final class GestureTemplateStore {
    private(set) var templates: [GestureTemplate]
    private(set) var actionMapping: [String: GestureAction]

    private let fileURL: URL

    init(fileURL: URL = GestureTemplateStore.defaultFileURL) {
        self.fileURL = fileURL

        if let data = try? Data(contentsOf: fileURL),
           let library = try? JSONDecoder().decode(GestureLibrary.self, from: data) {
            self.templates = library.templates
            self.actionMapping = library.actionMapping
        } else {
            // First run (or an unreadable file): seed from the placeholder
            // demo data so the app has something to classify against, and
            // write it out so the file exists from here on.
            self.templates = DemoTemplates.makeTemplates()
            self.actionMapping = DemoTemplates.actionMapping
            persist()
        }
    }

    /// Adds `template`, replacing any existing template with the same name
    /// (rather than duplicating it) — this is what lets re-recording a
    /// gesture from real data overwrite an old/placeholder version in place.
    func save(_ template: GestureTemplate, action: GestureAction) {
        templates.removeAll { $0.name == template.name }
        templates.append(template)
        actionMapping[template.name] = action
        persist()
    }

    private func persist() {
        let library = GestureLibrary(templates: templates, actionMapping: actionMapping)
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(library)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("[GestureTemplateStore] failed to persist templates: \(error)")
        }
    }

    static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("GestureCV", isDirectory: true).appendingPathComponent("templates.json")
    }
}
