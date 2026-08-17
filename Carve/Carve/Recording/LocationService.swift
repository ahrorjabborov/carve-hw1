import CoreLocation
import Foundation

extension TrackPoint {
  init(_ location: CLLocation) {
    self.init(
      t: location.timestamp,
      lat: location.coordinate.latitude,
      lon: location.coordinate.longitude,
      alt: location.altitude,
      hAcc: location.horizontalAccuracy,
      vAcc: location.verticalAccuracy,
      spd: location.speed,
      spdAcc: location.speedAccuracy
    )
  }
}

/// `CLLocationManagerDelegate` вызывается вне акторов, поэтому наружу он отдаёт готовые
/// `Sendable`-значения, а не `CLLocation`. Так служба остаётся честно изолированной
/// в `MainActor`, без `assumeIsolated` и прочих обещаний компилятору.
private final class LocationDelegate: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
  private let onPoints: @Sendable ([TrackPoint]) -> Void
  private let onAuthorization: @Sendable (CLAuthorizationStatus, CLAccuracyAuthorization) -> Void
  private let onFailure: @Sendable (String) -> Void

  init(
    onPoints: @escaping @Sendable ([TrackPoint]) -> Void,
    onAuthorization: @escaping @Sendable (CLAuthorizationStatus, CLAccuracyAuthorization) -> Void,
    onFailure: @escaping @Sendable (String) -> Void
  ) {
    self.onPoints = onPoints
    self.onAuthorization = onAuthorization
    self.onFailure = onFailure
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    onPoints(locations.map(TrackPoint.init))
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    onAuthorization(manager.authorizationStatus, manager.accuracyAuthorization)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
    // `locationUnknown` — временная невозможность определить положение, а не отказ:
    // система продолжит попытки сама. Останавливать по нему запись значит терять трек
    // на ровном месте. Про отсутствие фикса человеку говорит статус GPS, а не алерт.
    if let clError = error as? CLError, clError.code == .locationUnknown { return }
    onFailure(error.localizedDescription)
  }
}

/// Разрешение на геолокацию в том виде, в каком его понимает интерфейс.
enum LocationPermission: Equatable {
  case notAsked
  case denied
  case reducedAccuracy
  case granted
}

/// Источник точек в том виде, в каком его использует движок записи. Протокол нужен не ради
/// абстракции как таковой: без него сквозной цикл «старт → точки → стоп → карточка» можно
/// проверить только руками по симулятору, а руки в прогон тестов не подставишь.
@MainActor
protocol LocationSource: AnyObject {
  var permission: LocationPermission { get }
  var onPoints: (([TrackPoint]) -> Void)? { get set }
  var onPermissionChange: ((LocationPermission) -> Void)? { get set }
  var onFailure: ((String) -> Void)? { get set }

  func requestAuthorization()
  func requestFullAccuracy()
  func startUpdating()
  func stopUpdating()
}

/// Единственное место в приложении, которое знает про CoreLocation.
@MainActor
@Observable
final class LocationService: LocationSource {
  private(set) var permission: LocationPermission = .notAsked
  private(set) var isUpdating = false

  /// Ключ из `NSLocationTemporaryUsageDescriptionDictionary` в `Info.plist`.
  static let temporaryAccuracyPurposeKey = "PreciseLocationForRecording"

  var onPoints: (([TrackPoint]) -> Void)?
  var onPermissionChange: ((LocationPermission) -> Void)?
  var onFailure: ((String) -> Void)?

  private let manager = CLLocationManager()
  private var delegate: LocationDelegate?

  init() {
    let delegate = LocationDelegate(
      onPoints: { [weak self] points in
        Task { @MainActor in self?.onPoints?(points) }
      },
      onAuthorization: { [weak self] status, accuracy in
        Task { @MainActor in self?.updatePermission(status: status, accuracy: accuracy) }
      },
      onFailure: { [weak self] message in
        Task { @MainActor in self?.onFailure?(message) }
      }
    )
    self.delegate = delegate
    manager.delegate = delegate

    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.distanceFilter = kCLDistanceFilterNone
    manager.activityType = .fitness
    // Автопауза выключается явно: иначе система вправе приостановить поток, решив, что
    // позиция не меняется. Очередь на подъёмник, кресло на восемь минут, обед — и человек
    // увидел бы вечером огрызок трека, ничего об этом не узнав.
    manager.pausesLocationUpdatesAutomatically = false
    manager.allowsBackgroundLocationUpdates = true
    manager.showsBackgroundLocationIndicator = true

    permission = Self.permission(
      status: manager.authorizationStatus,
      accuracy: manager.accuracyAuthorization
    )
  }

  func requestAuthorization() {
    manager.requestWhenInUseAuthorization()
  }

  func requestFullAccuracy() {
    manager.requestTemporaryFullAccuracyAuthorization(
      withPurposeKey: Self.temporaryAccuracyPurposeKey
    )
  }

  func startUpdating() {
    guard !isUpdating else { return }
    isUpdating = true
    manager.startUpdatingLocation()
  }

  func stopUpdating() {
    guard isUpdating else { return }
    isUpdating = false
    manager.stopUpdatingLocation()
  }

  private func updatePermission(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization) {
    let updated = Self.permission(status: status, accuracy: accuracy)
    guard updated != permission else { return }
    permission = updated
    onPermissionChange?(updated)
  }

  private static func permission(
    status: CLAuthorizationStatus,
    accuracy: CLAccuracyAuthorization
  ) -> LocationPermission {
    switch status {
    case .notDetermined:
      .notAsked
    case .denied, .restricted:
      .denied
    case .authorizedWhenInUse, .authorizedAlways:
      accuracy == .fullAccuracy ? .granted : .reducedAccuracy
    @unknown default:
      .denied
    }
  }
}
