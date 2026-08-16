import CoreLocation
import Foundation
import Observation

/// Тонкая обёртка над CLLocationManager, настроенная под горные лыжи:
/// максимальная точность, работа в фоне (телефон лежит в кармане) и
/// отсечка заведомо мусорных фиксов.
@MainActor
@Observable
final class LocationTracker: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    private(set) var isUpdating = false
    /// Точность последнего фикса, метры — показываем в UI индикатором качества GPS.
    private(set) var accuracy: CLLocationDistance?
    private(set) var lastLocation: CLLocation?

    /// Только «чистые» фиксы, прошедшие фильтр.
    var onLocation: ((CLLocation) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = manager.authorizationStatus
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        guard isAuthorized else {
            requestAuthorization()
            return
        }
        // Фоновые обновления доступны только при выданном разрешении,
        // иначе CoreLocation бросает исключение.
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        isUpdating = true
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        isUpdating = false
    }

    /// Разовый фикс, чтобы показать высоту и качество сигнала до старта записи.
    func requestOneShot() {
        guard isAuthorized else { return }
        manager.requestLocation()
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorizationStatus = status
            if isUpdating, isAuthorized {
                start()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            for location in locations where Self.isUsable(location) {
                accuracy = location.horizontalAccuracy
                lastLocation = location
                onLocation?(location)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown — временная потеря сигнала под подъёмником,
        // CoreLocation продолжит попытки сам, отдельная обработка не нужна.
    }

    private static func isUsable(_ location: CLLocation) -> Bool {
        guard location.horizontalAccuracy > 0,
              location.horizontalAccuracy <= Tuning.maxHorizontalAccuracy
        else { return false }
        return abs(location.timestamp.timeIntervalSinceNow) <= Tuning.maxFixAge
    }
}
