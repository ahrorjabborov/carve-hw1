import Foundation

@testable import Carve

/// Синтетические наборы точек. Снега в августе нет, реального трека не будет, поэтому
/// эталон задаётся здесь — и задаётся так, чтобы правильный ответ был известен заранее,
/// а не взят из прогона того же кода, который проверяем.
enum Fixtures {
  static let start = Date(timeIntervalSince1970: 1_770_000_000)

  /// Смещение по широте, дающее ровно `meters` метров в той же сферической модели,
  /// которой пользуется расчёт. Движение строго по меридиану — тогда эталон точный.
  static func latitudeOffset(meters: Double) -> Double {
    meters / Geo.earthRadiusM * 180 / .pi
  }

  /// Прямой участок: `count` точек через `stepSec`, горизонтально `speedMps` по меридиану,
  /// вертикально `verticalMps` (отрицательное — вниз).
  static func leg(
    count: Int,
    from origin: TrackPoint,
    stepSec: Double = 1,
    speedMps: Double = 15,
    verticalMps: Double = -3,
    hAcc: Double = 5,
    vAcc: Double = 5,
    spd: Double = -1,
    spdAcc: Double = -1
  ) -> [TrackPoint] {
    (0..<count).map { index in
      let elapsed = Double(index) * stepSec
      return TrackPoint(
        t: origin.t.addingTimeInterval(elapsed),
        lat: origin.lat + latitudeOffset(meters: speedMps * elapsed),
        lon: origin.lon,
        alt: origin.alt + verticalMps * elapsed,
        hAcc: hAcc,
        vAcc: vAcc,
        spd: spd,
        spdAcc: spdAcc
      )
    }
  }

  static var origin: TrackPoint {
    TrackPoint(
      t: start,
      lat: 45.2913,
      lon: 6.5807,
      alt: 2400,
      hAcc: 5,
      vAcc: 5,
      spd: -1,
      spdAcc: -1
    )
  }

  /// Продолжение трека: следующая точка после последней из `points`, сдвинутая во времени.
  static func next(after points: [TrackPoint], afterSec: Double) -> TrackPoint {
    let last = points[points.count - 1]
    return TrackPoint(
      t: last.t.addingTimeInterval(afterSec),
      lat: last.lat,
      lon: last.lon,
      alt: last.alt,
      hAcc: last.hAcc,
      vAcc: last.vAcc,
      spd: last.spd,
      spdAcc: last.spdAcc
    )
  }

  /// Воспроизводимый шум: `Double.random` в тесте сделал бы падение неповторяемым.
  struct Noise {
    private var state: UInt64

    init(seed: UInt64 = 42) { state = seed }

    /// Равномерно в диапазоне `-amplitude ... amplitude`.
    mutating func next(amplitude: Double) -> Double {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      let unit = Double(state >> 11) / Double(UInt64(1) << 53)
      return (unit * 2 - 1) * amplitude
    }
  }
}
