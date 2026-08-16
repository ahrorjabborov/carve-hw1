import CoreLocation
import SwiftUI

struct LiveTrackingView: View {
    @Environment(SessionRecorder.self) private var recorder
    @AppStorage("unitSystem") private var unit: UnitSystem = .metric

    @State private var finishedSession: SkiSession?
    @State private var showStopConfirmation = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 22) {
                        header
                        SpeedDial(
                            speed: recorder.speed,
                            maxSpeed: recorder.maxSpeed,
                            unit: unit
                        )
                        stats
                        if recorder.location.isDenied {
                            permissionNotice
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                }
                // Кнопка всегда под рукой — в перчатках прокручивать неудобно.
                .safeAreaInset(edge: .bottom) {
                    controls
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .background(.ultraThinMaterial)
                }
            }
            .navigationTitle("Катание")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .onAppear {
            if recorder.location.authorizationStatus == .notDetermined {
                recorder.location.requestAuthorization()
            } else if recorder.state == .idle {
                recorder.location.requestOneShot()
            }
        }
        .sheet(item: $finishedSession) { session in
            NavigationStack {
                SessionDetailView(session: session, isSummary: true)
            }
        }
        .confirmationDialog("Завершить катание?", isPresented: $showStopConfirmation, titleVisibility: .visible) {
            Button("Завершить и сохранить", role: .destructive) {
                finishedSession = recorder.stop()
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    // MARK: - Секции

    private var header: some View {
        VStack(spacing: 10) {
            StatusPill(
                phase: recorder.phase,
                hasSignal: recorder.hasSignal,
                accuracy: recorder.location.accuracy
            )
            if recorder.state == .paused {
                Text("Пауза — GPS выключен")
                    .font(.caption)
                    .foregroundStyle(Theme.lift)
            }
        }
        .padding(.top, 4)
    }

    private var stats: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatTile(
                    icon: "arrow.down.right",
                    title: "Перепад",
                    value: Fmt.vertical(recorder.verticalDrop, unit: unit),
                    unit: unit.altitudeUnit,
                    tint: Theme.deepIce
                )
                StatTile(
                    icon: "point.topleft.down.to.point.bottomright.curvepath",
                    title: "Дистанция",
                    value: Fmt.distance(recorder.descentDistance, unit: unit),
                    unit: unit.distanceUnit
                )
            }

            HStack(spacing: 12) {
                StatTile(
                    icon: "bolt.fill",
                    title: "Максимум",
                    value: Fmt.speed(recorder.maxSpeed, unit: unit),
                    unit: unit.speedUnit,
                    tint: Theme.alert
                )
                StatTile(
                    icon: "figure.skiing.downhill",
                    title: "Спусков",
                    value: "\(recorder.runCount)",
                    unit: recorder.activeRun != nil ? "+ идёт" : "",
                    tint: Theme.lift
                )
            }

            HStack(spacing: 12) {
                StatTile(
                    icon: "mountain.2.fill",
                    title: "Высота",
                    value: recorder.altitude.map { Fmt.altitude($0, unit: unit) } ?? "—",
                    unit: unit.altitudeUnit,
                    tint: Theme.calm
                )
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    StatTile(
                        icon: "clock",
                        title: "Время",
                        value: Fmt.duration(elapsed(at: context.date)),
                        unit: "",
                        tint: Theme.calm
                    )
                }
            }

            if let run = recorder.activeRun {
                activeRunCard(run)
            }
        }
    }

    private func activeRunCard(_ run: SessionRecorder.ActiveRun) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Спуск №\(recorder.runCount + 1)", systemImage: "arrow.down.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ice)
                Spacer()
                Text(Fmt.duration(Date().timeIntervalSince(run.start)))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.calm)
                    .monospacedDigit()
            }
            HStack(spacing: 18) {
                inlineStat("перепад", Fmt.vertical(recorder.activeRunVertical, unit: unit) + " " + unit.altitudeUnit)
                inlineStat("длина", Fmt.distance(run.distance, unit: unit) + " " + unit.distanceUnit)
                inlineStat("макс", Fmt.speed(run.maxSpeed, unit: unit) + " " + unit.speedUnit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func inlineStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.calm)
                .textCase(.uppercase)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }

    private var permissionNotice: some View {
        VStack(spacing: 10) {
            Label("Нет доступа к геопозиции", systemImage: "location.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.alert)
            Text("Скорость и перепад считаются по GPS. Включите доступ в настройках iOS.")
                .font(.caption)
                .foregroundStyle(Theme.calm)
                .multilineTextAlignment(.center)
            Button("Открыть настройки") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .cardStyle()
    }

    private var controls: some View {
        HStack(spacing: 14) {
            if recorder.state != .idle {
                Button {
                    recorder.state == .paused ? recorder.start() : recorder.pause()
                } label: {
                    Image(systemName: recorder.state == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 20, weight: .bold))
                        .frame(width: 62, height: 62)
                        .background(Theme.card, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 1))
                        .foregroundStyle(.white)
                }
            }

            Button {
                if recorder.state == .idle {
                    recorder.start()
                } else {
                    showStopConfirmation = true
                }
            } label: {
                Text(recorder.state == .idle ? "СТАРТ" : "СТОП")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(
                        recorder.state == .idle
                            ? LinearGradient(colors: [Theme.ice, Theme.deepIce], startPoint: .leading, endPoint: .trailing)
                            : LinearGradient(colors: [Theme.alert, Theme.alert.opacity(0.75)], startPoint: .leading, endPoint: .trailing),
                        in: Capsule()
                    )
                    .foregroundStyle(recorder.state == .idle ? Color.black.opacity(0.85) : .white)
            }
        }
        .animation(.snappy, value: recorder.state)
    }

    private func elapsed(at date: Date) -> TimeInterval {
        guard let session = recorder.session else { return 0 }
        return date.timeIntervalSince(session.startedAt)
    }
}

#Preview {
    let store = SessionStore()
    return LiveTrackingView()
        .environment(store)
        .environment(SessionRecorder(store: store))
        .preferredColorScheme(.dark)
}
