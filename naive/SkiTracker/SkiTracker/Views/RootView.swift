import SwiftUI

struct RootView: View {
    @Environment(SessionRecorder.self) private var recorder
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            LiveTrackingView()
                .tabItem { Label("Запись", systemImage: "figure.skiing.downhill") }

            HistoryView()
                .tabItem { Label("История", systemImage: "list.bullet.rectangle") }

            SettingsView()
                .tabItem { Label("Настройки", systemImage: "gearshape") }
        }
        .tint(Theme.ice)
        .onChange(of: scenePhase) { _, phase in
            // Уходя в фон, фиксируем прогресс: запись продолжается,
            // но если систему выгрузит приложение — день не пропадёт.
            if phase != .active, recorder.state == .recording {
                recorder.persist()
            }
        }
    }
}
