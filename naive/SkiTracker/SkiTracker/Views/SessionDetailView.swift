import Charts
import MapKit
import SwiftUI

struct SessionDetailView: View {
    var session: SkiSession
    /// Тот же экран показывается сразу после «Стоп» — тогда добавляем кнопку закрытия.
    var isSummary: Bool = false

    @AppStorage("unitSystem") private var unit: UnitSystem = .metric
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    if session.points.count > 1 {
                        TrackMap(session: session)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Theme.stroke, lineWidth: 1)
                            )
                    }

                    summary
                    if session.points.count > 2 { altitudeProfile }
                    runList
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSummary {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    // MARK: - Итоги

    private var summary: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatTile(
                    icon: "arrow.down.right",
                    title: "Перепад",
                    value: Fmt.vertical(session.verticalDrop, unit: unit),
                    unit: unit.altitudeUnit,
                    tint: Theme.deepIce
                )
                StatTile(
                    icon: "arrow.left.and.right",
                    title: "На спусках",
                    value: Fmt.distance(session.descentDistance, unit: unit),
                    unit: unit.distanceUnit
                )
            }
            HStack(spacing: 12) {
                StatTile(
                    icon: "bolt.fill",
                    title: "Максимум",
                    value: Fmt.speed(session.maxSpeed, unit: unit),
                    unit: unit.speedUnit,
                    tint: Theme.alert
                )
                StatTile(
                    icon: "speedometer",
                    title: "Средняя",
                    value: Fmt.speed(session.averageDescentSpeed, unit: unit),
                    unit: unit.speedUnit,
                    tint: Theme.lift
                )
            }

            VStack(spacing: 10) {
                StatRow(title: "Начало", value: Fmt.time(session.startedAt))
                if let end = session.endedAt {
                    StatRow(title: "Конец", value: Fmt.time(end))
                }
                StatRow(title: "Всего на склоне", value: Fmt.compactDuration(session.duration))
                StatRow(title: "Время спусков", value: Fmt.compactDuration(session.descentDuration))
                StatRow(title: "Спусков", value: "\(session.runs.count)")
                StatRow(
                    title: "Общий путь",
                    value: Fmt.distance(session.totalDistance, unit: unit) + " " + unit.distanceUnit
                )
                StatRow(
                    title: "Высоты",
                    value: "\(Fmt.altitude(session.minAltitude, unit: unit))–\(Fmt.altitude(session.maxAltitude, unit: unit)) \(unit.altitudeUnit)"
                )
            }
            .cardStyle()
        }
    }

    // MARK: - Профиль высоты

    private var altitudeProfile: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Профиль высоты")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.calm)
                .textCase(.uppercase)
                .tracking(0.8)

            Chart {
                ForEach(downsampled) { point in
                    AreaMark(
                        x: .value("Время", point.t),
                        y: .value("Высота", unit.altitude(point.alt))
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Theme.ice.opacity(0.45), Theme.ice.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Время", point.t),
                        y: .value("Высота", unit.altitude(point.alt))
                    )
                    .foregroundStyle(Theme.ice)
                    .lineStyle(.init(lineWidth: 1.6))
                    .interpolationMethod(.monotone)
                }
            }
            .chartYScale(domain: yDomain)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Theme.stroke)
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .foregroundStyle(Theme.calm)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Theme.stroke)
                    AxisValueLabel().foregroundStyle(Theme.calm)
                }
            }
            .frame(height: 160)
        }
        .cardStyle()
    }

    /// График на 14 000 точек тормозит — прореживаем до ~300.
    private var downsampled: [TrackPoint] {
        let target = 300
        guard session.points.count > target else { return session.points }
        let stride = session.points.count / target
        return session.points.enumerated().compactMap { index, point in
            index % stride == 0 ? point : nil
        }
    }

    private var yDomain: ClosedRange<Double> {
        let low = unit.altitude(session.minAltitude)
        let high = unit.altitude(session.maxAltitude)
        let padding = max(20, (high - low) * 0.1)
        return (low - padding)...(high + padding)
    }

    // MARK: - Спуски

    private var runList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Спуски")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.calm)
                .textCase(.uppercase)
                .tracking(0.8)
                .padding(.leading, 4)

            if session.runs.isEmpty {
                Text("Спусков не зафиксировано")
                    .font(.subheadline)
                    .foregroundStyle(Theme.calm)
                    .frame(maxWidth: .infinity)
                    .cardStyle()
            } else {
                ForEach(session.runs) { run in
                    RunRow(run: run, unit: unit, isBest: run.id == session.longestRun?.id)
                }
            }
        }
    }
}

struct RunRow: View {
    var run: SkiRun
    var unit: UnitSystem
    var isBest: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(isBest ? Theme.ice.opacity(0.22) : Theme.card)
                    .frame(width: 42, height: 42)
                Text("\(run.number)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(isBest ? Theme.ice : .white)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(Fmt.vertical(run.vertical, unit: unit) + " " + unit.altitudeUnit)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text("·")
                        .foregroundStyle(Theme.calm)
                    Text(Fmt.distance(run.distance, unit: unit) + " " + unit.distanceUnit)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.calm)
                }
                .monospacedDigit()

                Text("\(Fmt.time(run.start)) · \(Fmt.duration(run.duration)) · уклон \(String(format: "%.0f", run.slopeDegrees))°")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.calm)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.speed(run.maxSpeed, unit: unit))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.speedColor(run.maxSpeed))
                Text("макс " + unit.speedUnit)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.calm)
            }
        }
        .cardStyle(padding: 12)
    }
}

/// Карта трека: подъёмники серым, спуски — ледяным.
private struct TrackMap: View {
    var session: SkiSession

    var body: some View {
        Map(initialPosition: .region(region)) {
            MapPolyline(coordinates: session.coordinates)
                .stroke(Color.white.opacity(0.35), lineWidth: 3)

            ForEach(session.runs) { run in
                MapPolyline(coordinates: Array(session.points(in: run)).map(\.coordinate))
                    .stroke(Theme.ice, lineWidth: 4)
            }
        }
        .mapStyle(.hybrid(elevation: .realistic))
        .allowsHitTesting(false)
    }

    private var region: MKCoordinateRegion {
        let coordinates = session.coordinates
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 46.55, longitude: 11.85),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        }

        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.004, (maxLat - minLat) * 1.4),
                longitudeDelta: max(0.004, (maxLon - minLon) * 1.4)
            )
        )
    }
}
