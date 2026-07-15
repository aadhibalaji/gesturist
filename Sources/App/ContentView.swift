import SwiftUI

/// Top-level view for the app window. This is the debug/testing UI — see
/// `DebugView` — used for developing and tuning the gesture pipeline; a
/// separate, polished end-user flow will replace this later.
struct ContentView: View {
    var body: some View {
        DebugView()
            .background(AppActivator())
    }
}

#Preview {
    ContentView()
}
