import SwiftUI

/// Круговой спидометр: дуга 270°, заливка градиентом по текущей скорости.
struct SpeedDial: View {
    var speed: Double            // м/с
    var maxSpeed: Double         // м/с, отметка максимума за сессию
    var scaleMax: Double = 90    // верх шкалы в км/ч
    var unit: UnitSystem

    private let sweep: Double = 270

    private var fraction: Double {
        let value = unit.speed(speed)
        let top = unit == .metric ? scaleMax : scaleMax * 0.62
        return min(1, max(0, value / top))
    }

    private var peakFraction: Double {
        let value = unit.speed(maxSpeed)
        let top = unit == .metric ? scaleMax : scaleMax * 0.62
        return min(1, max(0, value / top))
    }

    var body: some View {
        ZStack {
            arc(fraction: 1)
                .stroke(Color.white.opacity(0.08), style: .init(lineWidth: 18, lineCap: .round))

            arc(fraction: fraction)
                .stroke(
                    AngularGradient(
                        colors: [Theme.ice, Theme.speedColor(speed)],
                        center: .center,
                        angle: .degrees(135)
                    ),
                    style: .init(lineWidth: 18, lineCap: .round)
                )
                .animation(.easeOut(duration: 0.45), value: fraction)
                .shadow(color: Theme.speedColor(speed).opacity(0.5), radius: 12)

            // Метка максимума за сессию.
            if peakFraction > 0.02 {
                PeakMarker(fraction: peakFraction, sweep: sweep)
                    .stroke(Color.white.opacity(0.8), style: .init(lineWidth: 3, lineCap: .round))
            }

            VStack(spacing: -2) {
                Text(Fmt.speed(speed, unit: unit))
                    .font(.system(size: 78, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: speed)
                Text(unit.speedUnit)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.calm)
                    .textCase(.uppercase)
                    .tracking(2)
            }
        }
        .frame(width: 250, height: 250)
        .padding(9)
    }

    private func arc(fraction: Double) -> some Shape {
        Circle()
            .trim(from: 0, to: (sweep / 360) * fraction)
            .rotation(.degrees(135))
    }
}

/// Короткая риска на дуге — рекорд скорости за сессию.
private struct PeakMarker: Shape {
    var fraction: Double
    var sweep: Double

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let angle = Angle.degrees(135 + sweep * fraction)
        var path = Path()
        path.move(to: point(center: center, radius: radius - 14, angle: angle))
        path.addLine(to: point(center: center, radius: radius + 4, angle: angle))
        return path
    }

    private func point(center: CGPoint, radius: CGFloat, angle: Angle) -> CGPoint {
        CGPoint(
            x: center.x + radius * cos(angle.radians),
            y: center.y + radius * sin(angle.radians)
        )
    }
}

#Preview {
    ZStack {
        Theme.backgroundGradient.ignoresSafeArea()
        SpeedDial(speed: 18.5, maxSpeed: 24, unit: .metric)
    }
}
