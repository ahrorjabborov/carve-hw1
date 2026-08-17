import Foundation

/// Расчёт итогов сессии по точкам трека.
///
/// Чистый: ни файлов, ни `CLLocationManager`, ни системного времени внутри — только вход
/// и выход. Точки принимаются потоком, потому что держать весь трек в памяти нельзя:
/// трёхчасовая сессия на 1 Гц — это больше десяти тысяч точек.
///
/// Единственный буфер — окно сглаживания: чтобы понять, спускается ли человек в момент `t`,
/// нужны точки и до, и после `t`. Окно центрированное, шириной `smoothingWindowSec`,
/// поэтому в памяти живёт около полутора десятков точек независимо от длины трека.
struct DescentCalculator {
  /// Точка вместе с тем, что о ней удалось выяснить.
  private struct Classified {
    let point: TrackPoint
    let isDescent: Bool
    let speedMps: Double?
    let hasValidPosition: Bool
  }

  private let thresholds: CalculationThresholds

  private var window: [TrackPoint] = []
  private var cursor = 0

  private var firstTime: Date?
  private var lastTime: Date?
  private var gapTotalSec: TimeInterval = 0
  private var pointCount = 0

  private var previous: Classified?
  private var altitudeMax: Double?

  private var descentDistanceM = 0.0
  private var descentTimeSec = 0.0
  private var descentM = 0.0
  private var maxSpeedMps = 0.0
  private var sawSpeed = false

  /// Сколько точек одновременно лежало в буфере. Нужен не приложению, а тесту:
  /// иначе требование «в памяти агрегаты, а не весь массив» нечем проверить.
  private(set) var peakBufferedPoints = 0

  init(thresholds: CalculationThresholds = .spec) {
    self.thresholds = thresholds
  }

  mutating func consume(_ point: TrackPoint) {
    if let last = lastTime {
      let interval = point.t.timeIntervalSince(last)
      if interval > thresholds.gapSec {
        // Разрыв рвёт трек на сегменты: за отрезком через него нет измерения, только
        // два конца. Хвост прошлого сегмента домалываем на тех данных, что были, —
        // подглядывать за разрыв нельзя.
        drainAll()
        gapTotalSec += interval
        previous = nil
        altitudeMax = nil
      }
    }

    if firstTime == nil { firstTime = point.t }
    lastTime = point.t
    pointCount += 1

    window.append(point)
    peakBufferedPoints = max(peakBufferedPoints, window.count)
    drainSettled()
  }

  mutating func finish() -> SessionSummary? {
    drainAll()
    guard pointCount > 0, let start = firstTime, let end = lastTime else { return nil }

    return SessionSummary(
      startedAt: start,
      endedAt: end,
      durationSec: max(0, end.timeIntervalSince(start) - gapTotalSec),
      descentDistanceM: descentDistanceM,
      descentM: descentM,
      maxSpeedMps: sawSpeed ? maxSpeedMps : 0,
      // Дистанция и время берутся с одних и тех же отрезков — иначе шесть часов
      // на горе при пятидесяти минутах спуска дали бы среднюю 5 км/ч.
      avgSpeedMps: descentTimeSec > 0 ? descentDistanceM / descentTimeSec : 0
    )
  }

  // MARK: - Продвижение окна

  /// Отдаёт те точки, у которых окно «после» уже набралось целиком.
  private mutating func drainSettled() {
    let half = thresholds.smoothingWindowSec / 2
    while cursor < window.count, let newest = window.last,
      newest.t.timeIntervalSince(window[cursor].t) >= half
    {
      emit(at: cursor)
      cursor += 1
      pruneTail()
    }
  }

  /// Домалывает остаток на неполном окне — конец трека или разрыв.
  private mutating func drainAll() {
    while cursor < window.count {
      emit(at: cursor)
      cursor += 1
    }
    window.removeAll(keepingCapacity: true)
    cursor = 0
  }

  /// Выбрасывает точки, которые уже не попадают в окно текущей: только это и удерживает
  /// буфер от роста до размера трека.
  private mutating func pruneTail() {
    guard cursor < window.count else { return }
    let cutoff = window[cursor].t.addingTimeInterval(-thresholds.smoothingWindowSec / 2)
    var drop = 0
    while drop < cursor && window[drop].t < cutoff { drop += 1 }
    guard drop > 0 else { return }
    window.removeFirst(drop)
    cursor -= drop
  }

  // MARK: - Разметка и накопление

  private mutating func emit(at index: Int) {
    let point = window[index]
    let verticalSpeed = smoothedVerticalSpeed(at: index)
    let current = Classified(
      point: point,
      isDescent: verticalSpeed.map { $0 <= thresholds.descentVerticalSpeedMps } ?? false,
      speedMps: speed(of: point),
      hasValidPosition: point.hasValidPosition(thresholds)
    )

    accumulateDescent(point)
    if let previous { accumulateEdge(from: previous, to: current) }
    previous = current
  }

  /// Наклон высоты по методу наименьших квадратов на центрированном окне.
  /// Именно «сглаженная» скорость, а не разность двух крайних точек: вертикальный шум GPS
  /// на паре точек легко даёт метры в секунду в любую сторону.
  private func smoothedVerticalSpeed(at index: Int) -> Double? {
    let half = thresholds.smoothingWindowSec / 2
    let center = window[index].t

    var times: [Double] = []
    var altitudes: [Double] = []
    for candidate in window {
      let offset = candidate.t.timeIntervalSince(center)
      guard abs(offset) <= half, candidate.hasValidAltitude(thresholds) else { continue }
      times.append(offset)
      altitudes.append(candidate.alt)
    }
    guard times.count >= 2 else { return nil }

    let meanTime = times.reduce(0, +) / Double(times.count)
    let meanAltitude = altitudes.reduce(0, +) / Double(altitudes.count)
    var covariance = 0.0
    var variance = 0.0
    for i in times.indices {
      let dt = times[i] - meanTime
      covariance += dt * (altitudes[i] - meanAltitude)
      variance += dt * dt
    }
    guard variance > 0 else { return nil }
    return covariance / variance
  }

  /// Доплеровская скорость точнее производной от координат, но она есть не всегда:
  /// `simctl location start` отдаёт `speedAccuracy = -1`. Тогда считаем из расстояния
  /// и времени между соседними годными точками.
  private func speed(of point: TrackPoint) -> Double? {
    if point.spdAcc >= 0 && point.spd >= 0 { return point.spd }
    guard let previous, previous.hasValidPosition, point.hasValidPosition(thresholds) else {
      return nil
    }
    let dt = point.t.timeIntervalSince(previous.point.t)
    guard dt > 0 else { return nil }
    return Geo.distance(previous.point, point) / dt
  }

  /// Накопление перепада по гистерезису. Просто складывать межточечные дельты нельзя:
  /// вертикальный шум GPS накрутит сотни метров на неподвижном подъёмнике.
  private mutating func accumulateDescent(_ point: TrackPoint) {
    guard point.hasValidAltitude(thresholds) else { return }
    guard let maximum = altitudeMax else {
      altitudeMax = point.alt
      return
    }
    if point.alt > maximum {
      altitudeMax = point.alt
    } else if maximum - point.alt > thresholds.descentHysteresisM {
      descentM += maximum - point.alt
      altitudeMax = point.alt
    }
  }

  /// Отрезок идёт в зачёт, только если оба его конца размечены как спуск и оба годны
  /// по координатам. Отрезок через разрыв сюда не попадает вовсе: на разрыве связь
  /// с предыдущей точкой обрывается.
  private mutating func accumulateEdge(from start: Classified, to end: Classified) {
    guard start.isDescent, end.isDescent else { return }
    guard start.hasValidPosition, end.hasValidPosition else { return }
    let dt = end.point.t.timeIntervalSince(start.point.t)
    guard dt > 0 else { return }

    descentDistanceM += Geo.distance(start.point, end.point)
    descentTimeSec += dt

    for endpoint in [start, end] {
      guard let speed = endpoint.speedMps else { continue }
      maxSpeedMps = max(maxSpeedMps, speed)
      sawSpeed = true
    }
  }
}

extension DescentCalculator {
  /// Удобная обёртка для тестов и для пересчёта по готовому треку.
  static func summarize(
    _ points: some Sequence<TrackPoint>,
    thresholds: CalculationThresholds = .spec
  ) -> SessionSummary? {
    var calculator = DescentCalculator(thresholds: thresholds)
    for point in points { calculator.consume(point) }
    return calculator.finish()
  }
}
