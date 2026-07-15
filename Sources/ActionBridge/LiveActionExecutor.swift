import AppKit
import Foundation

/// Actually performs gesture actions on the Mac: launches apps via
/// `NSWorkspace`, runs Shortcuts via the `shortcuts` CLI, and synthesizes
/// keystrokes via `CGEvent`. Never instantiated by the test suite —
/// `RecordingActionExecutor` stands in there.
public final class LiveActionExecutor: ActionExecuting, @unchecked Sendable {
    public init() {}

    public func perform(_ action: GestureAction) {
        switch action {
        case .launchApp(let bundleID):
            launchApp(bundleID: bundleID)
        case .runShortcut(let name):
            runShortcut(name: name)
        case .sendKeystroke(let keyCode, let modifiers):
            sendKeystroke(keyCode: keyCode, modifiers: modifiers)
        }
    }

    private func launchApp(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            print("[LiveActionExecutor] no application found for bundle id \(bundleID)")
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func runShortcut(name: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        do {
            try process.run()
        } catch {
            print("[LiveActionExecutor] failed to run shortcut \(name): \(error)")
        }
    }

    private func sendKeystroke(keyCode: UInt16, modifiers: KeyModifiers) {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }

        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyDown?.flags = flags
        keyUp?.flags = flags
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
