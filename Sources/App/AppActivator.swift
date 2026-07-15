import SwiftUI
import AppKit

/// When launched via `swift run` (no `.app` bundle), macOS leaves keyboard
/// focus on the terminal. The window draws, but `TextField`s never receive
/// key events. Activate as a regular UI app once the first window appears.
struct AppActivator: View {
    @State private var didActivate = false

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                guard !didActivate else { return }
                didActivate = true
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}
