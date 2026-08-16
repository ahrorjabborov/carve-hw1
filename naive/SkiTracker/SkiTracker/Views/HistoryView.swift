import SwiftUI

struct HistoryView: View {
    @Environment(SessionStore.self) private var store
    @AppStorage("unitSystem") private var unit: UnitSystem = .metric

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()

                if store.sessions.isEmpty {
                    emptyState
                } else {
                    List {
                        totals
                            .listRowBackground(Color.clear)
                            .listRowInsets(.init(top: 8, leading: 16, bottom: 16, trailing: 16))
                            .listRowSeparator(.hidden)

                        ForEach(store.sessions) { session in
                            ZStack {
                                SessionRow(session: session, unit: unit)
                                NavigationLink {
                                    SessionDetailView(session: session)
                                } label: { EmptyView() }
                                .opacity(0)
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(.init(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowSeparator(.hidden)
                        }
                        .onDelete { store.delete(at: $0) }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("История")
        }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Всего за всё время")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.calm)
                .textCase(.uppercase)
                .tracking(0.8)

            HStack(spacing: 0) {
                totalItem(Fmt.vertical(store.totalVertical, unit: unit), unit.altitudeUnit, "перепад")
                Divider().frame(height: 34).overlay(Theme.stroke)
                totalItem(Fmt.distance(store.totalDistance, unit: unit), unit.distanceUnit, "дистанция")
                Divider().frame(height: 34).overlay(Theme.stroke)
                totalItem("\(store.totalRuns)", "", "спусков")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func totalItem(_ value: String, _ unitLabel: String, _ caption: String) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if !unitLabel.isEmpty {
                    Text(unitLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.calm)
                }
            }
            Text(caption)
                .font(.system(size: 10))
                .foregroundStyle(Theme.calm)
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.skiing.downhill")
                .font(.system(size: 46))
                .foregroundStyle(Theme.ice.opacity(0.8))
            Text("Пока пусто")
                .font(.title3.weight(.semibold))
            Text("Нажмите «Старт» на вкладке «Запись» — трек, перепад и скорость запишутся автоматически.")
                .font(.subheadline)
                .foregroundStyle(Theme.calm)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}

struct SessionRow: View {
    var session: SkiSession
    var unit: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title)
                        .font(.system(size: 16, weight: .semibold))
                    Text(Fmt.day(session.startedAt))
                        .font(.caption)
                        .foregroundStyle(Theme.calm)
                }
                Spacer()
                Text(Fmt.compactDuration(session.duration))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.calm)
            }

            HStack(spacing: 16) {
                metric("arrow.down.right", Fmt.vertical(session.verticalDrop, unit: unit) + " " + unit.altitudeUnit, Theme.deepIce)
                metric("arrow.left.and.right", Fmt.distance(session.descentDistance, unit: unit) + " " + unit.distanceUnit, Theme.ice)
                metric("bolt.fill", Fmt.speed(session.maxSpeed, unit: unit) + " " + unit.speedUnit, Theme.alert)
                metric("figure.skiing.downhill", "\(session.runs.count)", Theme.lift)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func metric(_ icon: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
    }
}
