import Foundation

/// Точка трека — ровно те поля, что лежат в `tracks/<id>.jsonl`.
/// Имена сокращены не ради экономии: они зафиксированы схемой файла в `SPEC.md`.
struct TrackPoint: Sendable, Codable, Equatable {
  let t: Date
  let lat: Double
  let lon: Double
  let alt: Double
  let hAcc: Double
  let vAcc: Double
  let spd: Double
  let spdAcc: Double
}

extension CodingUserInfoKey {
  /// Пояс, в котором пишутся метки времени. Синтезированный Codable положил бы `Date`
  /// числом или UTC-строкой, а схема файла в `SPEC.md` требует смещение прямо в метке:
  /// `"2026-02-03T09:12:45+01:00"`.
  static let sessionTimeZone = CodingUserInfoKey(rawValue: "carve.sessionTimeZone")!
}

extension TrackPoint {
  enum CodingKeys: String, CodingKey {
    case t, lat, lon, alt, hAcc, vAcc, spd, spdAcc
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    t = try ISO8601Offset.parse(container.decode(String.self, forKey: .t)).date
    lat = try container.decode(Double.self, forKey: .lat)
    lon = try container.decode(Double.self, forKey: .lon)
    alt = try container.decode(Double.self, forKey: .alt)
    hAcc = try container.decode(Double.self, forKey: .hAcc)
    vAcc = try container.decode(Double.self, forKey: .vAcc)
    spd = try container.decode(Double.self, forKey: .spd)
    spdAcc = try container.decode(Double.self, forKey: .spdAcc)
  }

  func encode(to encoder: any Encoder) throws {
    let zone = encoder.userInfo[.sessionTimeZone] as? TimeZone ?? TimeZone(identifier: "UTC")!
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(ISO8601Offset.string(t, in: zone), forKey: .t)
    try container.encode(lat, forKey: .lat)
    try container.encode(lon, forKey: .lon)
    try container.encode(alt, forKey: .alt)
    try container.encode(hAcc, forKey: .hAcc)
    try container.encode(vAcc, forKey: .vAcc)
    try container.encode(spd, forKey: .spd)
    try container.encode(spdAcc, forKey: .spdAcc)
  }
}

/// Пороги расчёта. Значения по умолчанию — таблица «Пороги, выбранные без внешнего
/// основания» из `SPEC.md`. Вынесены в структуру, чтобы тест мог проверить сам порог,
/// а не только поведение при значении по умолчанию.
struct CalculationThresholds: Sendable, Equatable {
  var horizontalAccuracyLimitM: Double = 20
  var verticalAccuracyLimitM: Double = 10
  var gapSec: TimeInterval = 60
  var descentVerticalSpeedMps: Double = -0.5
  var smoothingWindowSec: TimeInterval = 15
  var descentHysteresisM: Double = 10

  static let spec = CalculationThresholds()
}

extension TrackPoint {
  /// Валидность раздельная: точка может годиться для дистанции и не годиться для перепада.
  func hasValidPosition(_ thresholds: CalculationThresholds) -> Bool {
    hAcc >= 0 && hAcc <= thresholds.horizontalAccuracyLimitM
  }

  func hasValidAltitude(_ thresholds: CalculationThresholds) -> Bool {
    vAcc >= 0 && vAcc <= thresholds.verticalAccuracyLimitM
  }
}

/// Расстояние по большому кругу. Своя формула, а не `CLLocation.distance(from:)`, чтобы
/// расчётный слой не тянул CoreLocation и оставался проверяемым без симулятора.
/// Погрешность сферической модели на масштабе спуска — доли процента.
enum Geo {
  static let earthRadiusM = 6_371_000.0

  static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
    let lat1 = a.lat * .pi / 180
    let lat2 = b.lat * .pi / 180
    let dLat = (b.lat - a.lat) * .pi / 180
    let dLon = (b.lon - a.lon) * .pi / 180
    let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * earthRadiusM * atan2(sqrt(h), sqrt(max(0, 1 - h)))
  }
}
