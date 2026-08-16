import CoreLocation
import Foundation

/// Одна точка трека. Хранится в компактном виде — сессия на 4 часа
/// при частоте 1 Гц это ~14 000 точек, поэтому имена полей короткие.
struct TrackPoint: Codable, Hashable, Identifiable {
    var t: Date
    var lat: Double
    var lon: Double
    /// Сглаженная высота (GPS + барометр), метры над уровнем моря.
    var alt: Double
    /// Мгновенная скорость, м/с.
    var spd: Double
    /// Горизонтальная точность фикса, метры.
    var acc: Double

    var id: Date { t }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    func distance(to other: TrackPoint) -> CLLocationDistance {
        CLLocation(latitude: lat, longitude: lon)
            .distance(from: CLLocation(latitude: other.lat, longitude: other.lon))
    }
}
