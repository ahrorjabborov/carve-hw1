import CoreLocation
import SwiftUI

struct SettingsView: View {
    @Environment(SessionRecorder.self) private var recorder
    @AppStorage("unitSystem") private var unit: UnitSystem = .metric

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()

                Form {
                    Section("Единицы") {
                        Picker("Система", selection: $unit) {
                            ForEach(UnitSystem.allCases) { system in
                                Text(system.title).tag(system)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .listRowBackground(Theme.card)

                    Section("Датчики") {
                        StatRow(title: "Геопозиция", value: authorizationText, tint: authorizationTint)
                        StatRow(
                            title: "Барометр",
                            value: recorder.barometerAvailable ? "используется" : "недоступен",
                            tint: recorder.barometerAvailable ? .green : Theme.calm
                        )
                        if let accuracy = recorder.location.accuracy {
                            StatRow(title: "Точность GPS", value: "±\(Int(accuracy)) м")
                        }
                    }
                    .listRowBackground(Theme.card)

                    Section {
                        Text("""
                        Перепад считается по барометру, привязанному к высоте GPS: \
                        так шум спутниковой высоты (±10–20 м) не превращается в лишние сотни метров.

                        Спуском считается непрерывное снижение минимум на \(Int(Tuning.minRunVertical)) м \
                        длительностью от \(Int(Tuning.minRunDuration)) с — подъёмники и выкаты в статистику не попадают.

                        Запись продолжается с заблокированным экраном и в кармане: включён фоновый режим геолокации.
                        """)
                        .font(.footnote)
                        .foregroundStyle(Theme.calm)
                    } header: {
                        Text("Как это считается")
                    }
                    .listRowBackground(Theme.card)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Настройки")
        }
    }

    private var authorizationText: String {
        switch recorder.location.authorizationStatus {
        case .authorizedAlways: "всегда"
        case .authorizedWhenInUse: "при использовании"
        case .denied: "запрещена"
        case .restricted: "ограничена"
        default: "не запрошена"
        }
    }

    private var authorizationTint: Color {
        recorder.location.isAuthorized ? .green : Theme.alert
    }
}
