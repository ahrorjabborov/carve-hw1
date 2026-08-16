import Foundation

enum UnitSystem: String, CaseIterable, Identifiable {
    case metric, imperial

    var id: String { rawValue }

    var title: String {
        switch self {
        case .metric: "Метрическая"
        case .imperial: "Имперская"
        }
    }

    var speedUnit: String {
        switch self {
        case .metric: "км/ч"
        case .imperial: "mph"
        }
    }

    var distanceUnit: String {
        switch self {
        case .metric: "км"
        case .imperial: "ми"
        }
    }

    var altitudeUnit: String {
        switch self {
        case .metric: "м"
        case .imperial: "фт"
        }
    }

    /// м/с → км/ч или mph
    func speed(_ metersPerSecond: Double) -> Double {
        switch self {
        case .metric: metersPerSecond * 3.6
        case .imperial: metersPerSecond * 2.236936
        }
    }

    /// метры → километры или мили
    func distance(_ meters: Double) -> Double {
        switch self {
        case .metric: meters / 1000
        case .imperial: meters / 1609.344
        }
    }

    /// метры → метры или футы
    func altitude(_ meters: Double) -> Double {
        switch self {
        case .metric: meters
        case .imperial: meters * 3.28084
        }
    }
}

enum Fmt {
    static func speed(_ metersPerSecond: Double, unit: UnitSystem, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f", unit.speed(max(0, metersPerSecond)))
    }

    static func distance(_ meters: Double, unit: UnitSystem) -> String {
        String(format: "%.2f", unit.distance(max(0, meters)))
    }

    static func altitude(_ meters: Double, unit: UnitSystem) -> String {
        String(format: "%.0f", unit.altitude(meters))
    }

    static func vertical(_ meters: Double, unit: UnitSystem) -> String {
        let value = unit.altitude(max(0, meters))
        return value >= 10_000
            ? String(format: "%.1fk", value / 1000)
            : String(format: "%.0f", value)
    }

    /// 1:23:45 или 23:45
    static func duration(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    /// «1 ч 24 мин» — для карточек истории.
    static func compactDuration(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours) ч \(minutes) мин" }
        return "\(minutes) мин"
    }

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM, EEEE"
        return formatter
    }()

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func day(_ date: Date) -> String { dayFormatter.string(from: date).capitalizedFirst }
    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
}

extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
