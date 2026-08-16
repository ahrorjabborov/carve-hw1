import SwiftUI

@main
struct SkiTrackerApp: App {
    @State private var store: SessionStore
    @State private var recorder: SessionRecorder

    init() {
        let store = SessionStore()
        _store = State(initialValue: store)
        _recorder = State(initialValue: SessionRecorder(store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(recorder)
                .preferredColorScheme(.dark)
        }
    }
}
