import CoreLocation
import Foundation

/// Катальный день: непрерывная запись от «Старт» до «Стоп».
struct SkiSession: Codable, Hashable, Identifiable {
    var id = UUID()
    var startedAt: Date
    var endedAt: Date?
    /// Название места, полученное обратным геокодированием стартовой точки.
    var placeName: String?
    var points: [TrackPoint] = []
    var runs: [SkiRun] = []
    /// Полная дистанция за сессию, включая подъёмы, метры.
    var totalDistance: Double = 0
    var maxSpeed: Double = 0

    // MARK: - Производные метрики

    var title: String { placeName ?? "Катание" }

    var duration: TimeInterval {
        max(0, (endedAt ?? points.last?.t ?? startedAt).timeIntervalSince(startedAt))
    }

    /// Суммарный перепад всех спусков — главная цифра дня.
    var verticalDrop: Double { runs.reduce(0) { $0 + $1.vertical } }

    /// Дистанция, пройденная именно на спусках.
    var descentDistance: Double { runs.reduce(0) { $0 + $1.distance } }

    var descentDuration: TimeInterval { runs.reduce(0) { $0 + $1.duration } }

    var averageDescentSpeed: Double {
        descentDuration > 0 ? descentDistance / descentDuration : 0
    }

    var maxAltitude: Double { points.map(\.alt).max() ?? 0 }
    var minAltitude: Double { points.map(\.alt).min() ?? 0 }

    var longestRun: SkiRun? { runs.max { $0.vertical < $1.vertical } }

    var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }

    func points(in run: SkiRun) -> ArraySlice<TrackPoint> {
        guard let start = points.firstIndex(where: { $0.t >= run.start }),
              let end = points.lastIndex(where: { $0.t <= run.end }),
              start <= end
        else { return [] }
        return points[start...end]
    }
}
