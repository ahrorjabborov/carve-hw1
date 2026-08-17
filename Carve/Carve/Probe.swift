import CoreLocation
import Foundation

/// Сырые поля одного обновления `CLLocation` — ровно тот набор, который требует выяснить
/// «нулевой шаг» из `SPEC.md`: что симулятор кладёт в `altitude`, `speed`, `speedAccuracy`
/// и `verticalAccuracy`. Временная структура: после шага 1 её место занимает точка трека.
struct RawSample: Sendable, Codable {
  let t: Date
  let lat: Double
  let lon: Double
  let alt: Double
  let ellipsoidalAlt: Double
  let hAcc: Double
  let vAcc: Double
  let spd: Double
  let spdAcc: Double
  let course: Double
  let courseAcc: Double
}

extension RawSample {
  init(_ location: CLLocation) {
    self.init(
      t: location.timestamp,
      lat: location.coordinate.latitude,
      lon: location.coordinate.longitude,
      alt: location.altitude,
      ellipsoidalAlt: location.ellipsoidalAltitude,
      hAcc: location.horizontalAccuracy,
      vAcc: location.verticalAccuracy,
      spd: location.speed,
      spdAcc: location.speedAccuracy,
      course: location.course,
      courseAcc: location.courseAccuracy
    )
  }
}

/// `CLLocationManagerDelegate` вызывается вне акторов, поэтому наружу отдаются уже готовые
/// `Sendable`-значения, а не `CLLocation`. Так модель остаётся честно изолированной
/// в `MainActor`, без `assumeIsolated` и прочих обещаний компилятору.
final class LocationDelegateShim: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
  private let onSamples: @Sendable ([RawSample]) -> Void
  private let onAuthorization: @Sendable (CLAuthorizationStatus, CLAccuracyAuthorization) -> Void
  private let onFailure: @Sendable (String) -> Void

  init(
    onSamples: @escaping @Sendable ([RawSample]) -> Void,
    onAuthorization: @escaping @Sendable (CLAuthorizationStatus, CLAccuracyAuthorization) -> Void,
    onFailure: @escaping @Sendable (String) -> Void
  ) {
    self.onSamples = onSamples
    self.onAuthorization = onAuthorization
    self.onFailure = onFailure
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    onSamples(locations.map(RawSample.init))
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    onAuthorization(manager.authorizationStatus, manager.accuracyAuthorization)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
    onFailure(error.localizedDescription)
  }
}

/// Разведочная модель шага 1. Пишет всё пришедшее и на экран, и в `probe.jsonl` в контейнере
/// приложения: снимок экрана годится как доказательство, а файл — как точные числа,
/// которые можно вытащить через `simctl get_app_container`.
@MainActor
@Observable
final class ProbeModel {
  private(set) var samples: [RawSample] = []
  private(set) var authorization: CLAuthorizationStatus = .notDetermined
  private(set) var accuracy: CLAccuracyAuthorization = .reducedAccuracy
  private(set) var failure: String?
  private(set) var isRunning = false

  let logURL: URL

  private let manager = CLLocationManager()
  private var shim: LocationDelegateShim?
  private let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }()

  init() {
    logURL = URL.documentsDirectory.appending(path: "probe.jsonl")

    let shim = LocationDelegateShim(
      onSamples: { [weak self] samples in
        Task { @MainActor in self?.receive(samples) }
      },
      onAuthorization: { [weak self] status, accuracy in
        Task { @MainActor in
          self?.authorization = status
          self?.accuracy = accuracy
        }
      },
      onFailure: { [weak self] message in
        Task { @MainActor in self?.failure = message }
      }
    )
    self.shim = shim

    manager.delegate = shim
    // Набор из SPEC.md: максимальная точность, без фильтра по расстоянию, фитнес-активность,
    // автопауза выключена явно — иначе система приостановит поток на подъёмнике.
    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.distanceFilter = kCLDistanceFilterNone
    manager.activityType = .fitness
    manager.pausesLocationUpdatesAutomatically = false
    manager.allowsBackgroundLocationUpdates = true
    manager.showsBackgroundLocationIndicator = true

    authorization = manager.authorizationStatus
    accuracy = manager.accuracyAuthorization
  }

  func requestAuthorization() {
    manager.requestWhenInUseAuthorization()
  }

  func requestFullAccuracy() {
    manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "PreciseLocationForRecording")
  }

  func start() {
    failure = nil
    isRunning = true
    manager.startUpdatingLocation()
  }

  func stop() {
    isRunning = false
    manager.stopUpdatingLocation()
  }

  func clear() {
    samples = []
    failure = nil
    try? FileManager.default.removeItem(at: logURL)
  }

  private func receive(_ incoming: [RawSample]) {
    samples.append(contentsOf: incoming)
    for sample in incoming {
      appendToLog(sample)
    }
  }

  private func appendToLog(_ sample: RawSample) {
    guard var data = try? encoder.encode(sample) else { return }
    data.append(0x0A)
    let manager = FileManager.default
    if !manager.fileExists(atPath: logURL.path()) {
      manager.createFile(atPath: logURL.path(), contents: nil)
    }
    guard let handle = try? FileHandle(forWritingTo: logURL) else { return }
    defer { try? handle.close() }
    try? handle.seekToEnd()
    try? handle.write(contentsOf: data)
  }
}

extension ProbeModel {
  /// Свёртка по всем пришедшим точкам: именно она отвечает на вопрос нулевого шага —
  /// приходит ли высота вообще и есть ли доплеровская скорость.
  struct FieldRange {
    let name: String
    let min: Double
    let max: Double
    let distinct: Int
  }

  var ranges: [FieldRange] {
    guard !samples.isEmpty else { return [] }
    return [
      range("alt", samples.map(\.alt)),
      range("ellAlt", samples.map(\.ellipsoidalAlt)),
      range("vAcc", samples.map(\.vAcc)),
      range("hAcc", samples.map(\.hAcc)),
      range("spd", samples.map(\.spd)),
      range("spdAcc", samples.map(\.spdAcc)),
    ]
  }

  private func range(_ name: String, _ values: [Double]) -> FieldRange {
    FieldRange(
      name: name,
      min: values.min() ?? 0,
      max: values.max() ?? 0,
      distinct: Set(values).count
    )
  }
}
