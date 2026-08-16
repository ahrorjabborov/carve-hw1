import Foundation

/// Один спуск: отрезок трека от локального максимума высоты до локального минимума.
struct SkiRun: Codable, Hashable, Identifiable {
    var id = UUID()
    /// Порядковый номер спуска в сессии, начиная с 1.
    var number: Int
    var start: Date
    var end: Date
    /// Пройденное расстояние по горизонтали, метры.
    var distance: Double
    /// Перепад высот (набранный вниз), метры.
    var vertical: Double
    var maxSpeed: Double
    var startAltitude: Double
    var endAltitude: Double

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }

    var averageSpeed: Double { duration > 0 ? distance / duration : 0 }

    /// Средний уклон трассы в градусах.
    var slopeDegrees: Double {
        guard distance > 1 else { return 0 }
        return atan(vertical / distance) * 180 / .pi
    }

    /// Собирает статистику спуска из «сырых» точек трека.
    static func make(number: Int, points: ArraySlice<TrackPoint>) -> SkiRun? {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return nil }

        var distance = 0.0
        var maxSpeed = 0.0
        var previous = first
        // Перепад считаем с гистерезисом, иначе шум GPS/барометра накапливается в километры.
        var accumulator = VerticalAccumulator(hysteresis: Tuning.altitudeHysteresis)

        for point in points {
            let step = point.distance(to: previous)
            if step >= Tuning.minDistanceStep {
                distance += step
                previous = point
            }
            maxSpeed = max(maxSpeed, point.spd)
            accumulator.update(altitude: point.alt, at: point.t)
        }

        return SkiRun(
            number: number,
            start: first.t,
            end: last.t,
            distance: distance,
            vertical: accumulator.descent,
            maxSpeed: maxSpeed,
            startAltitude: first.alt,
            endAltitude: last.alt
        )
    }
}
