import Foundation

enum RecordingPhase: Equatable {
  case idle
  /// Разрешение есть, точек ещё нет. Таймер не идёт: он стартует с первой точки.
  case waitingForFix
  case recording
}

/// Три состояния, которые человек должен различать глазом. «Фикса нет» и «сигнал слабый» —
/// не одно и то же: в первом случае не ловится вообще, во втором точки идут, но их
/// отбрасывает порог годности. Иначе не отличить «плохо ехал» от «плохо ловилось».
enum GPSQuality: Equatable {
  case noFix
  case weak
  case good
}

/// Живые числа на экране записи. Предварительные по построению: сглаживание по окну
/// запаздывает и требует данных «после», поэтому финальные считаются заново по всему треку
/// при остановке. Расхождение с карточкой ожидаемо и дефектом не считается.
struct LiveStats: Equatable {
  var elapsedSec: Double = 0
  var currentSpeedMps: Double = 0
  var descentDistanceM: Double = 0
  var descentM: Double = 0
  var maxSpeedMps: Double = 0
}

/// Причина, по которой запись остановилась сама.
enum RecordingInterruption: Equatable {
  case permissionLost
  case diskFailure(String)
  case nothingRecorded
  /// Сбой геолокации, который не является отказом в правах. Запись при этом продолжается:
  /// терять трек из-за временной ошибки подсистемы — хуже, чем показать сообщение.
  case locationFailure(String)
}

@MainActor
@Observable
final class RecordingEngine {
  private(set) var phase: RecordingPhase = .idle
  private(set) var quality: GPSQuality = .noFix
  private(set) var live = LiveStats()
  /// Фикса нет дольше двух минут — пора подсказать и предложить отменить старт.
  private(set) var fixSearchTimedOut = false
  private(set) var interruption: RecordingInterruption?
  /// Только что закрытая запись — её карточку человек видит сразу после «Стоп».
  private(set) var lastFinished: SessionRecord?

  /// Индекс изменился — списку пора перечитаться.
  var onIndexChanged: (() -> Void)?

  private let store: SessionStore
  private let location: any LocationSource

  private var calculator = DescentCalculator()
  private var writer: TrackWriter?
  private var sessionID: String?
  private var sessionZone = TimeZone.current
  private var firstPointTime: Date?
  private var lastPointTime: Date?
  private var lastValidPointTime: Date?
  private var waitingSince: Date?
  private var ticker: Task<Void, Never>?
  /// Продолжение, отложенное до ответа на системный запрос разрешения.
  private var pendingResumeID: String?
  /// Старт, отложенный до ответа на системный запрос. Без этого флага запись начиналась бы
  /// сама на **любом** появлении разрешения — например когда человек включил геолокацию
  /// в Настройках через час, ничего в приложении не нажимая.
  private var pendingStart = false

  /// «Ищем спутники» дольше двух минут — порог из `SPEC.md`.
  private let fixTimeoutSec: TimeInterval = 120

  init(store: SessionStore, location: any LocationSource) {
    self.store = store
    self.location = location

    location.onPoints = { [weak self] points in
      self?.receive(points)
    }
    location.onPermissionChange = { [weak self] permission in
      self?.permissionChanged(to: permission)
    }
    location.onFailure = { [weak self] message in
      // Именно сообщаем, а не останавливаем: остановка — прерогатива отказа в правах
      // и сбоя записи на диск, а не любой ошибки CoreLocation.
      self?.interruption = .locationFailure(message)
    }
  }

  // MARK: - Управление записью

  /// Разрешение спрашиваем при первом нажатии «старт», а не на первом запуске:
  /// в контексте отказов заметно меньше.
  func start() {
    guard phase == .idle else { return }
    interruption = nil
    fixSearchTimedOut = false

    switch location.permission {
    case .notAsked:
      pendingStart = true
      location.requestAuthorization()
      return
    case .denied, .reducedAccuracy:
      return
    case .granted:
      break
    }

    beginWaitingForFix()
  }

  func cancelWaitingForFix() {
    guard phase == .waitingForFix else { return }
    teardown()
    phase = .idle
    fixSearchTimedOut = false
  }

  func stop() {
    switch phase {
    case .idle:
      return
    case .waitingForFix:
      teardown()
      phase = .idle
      // Файл трека создаётся при первой точке, поэтому сохранять нечего и фантомной
      // незавершённой записи не появится.
      interruption = .nothingRecorded
    case .recording:
      finish()
    }
  }

  // MARK: - Незавершённая запись

  /// Закрывает найденный трек-сироту: числа считаются по тому, что успело записаться,
  /// финиш равен времени последней точки, а не моменту, когда человек открыл приложение.
  func closeUnfinished(id: String) {
    do {
      let zone = try store.trackTimeZone(id: id) ?? .current
      try writeSummary(id: id, zone: zone)
    } catch {
      interruption = .diskFailure(error.localizedDescription)
    }
  }

  /// Продолжает найденный трек-сироту: новые точки дописываются **в тот же файл**,
  /// а промежуток между последней старой и первой новой точкой оказывается разрывом
  /// и в длительность не войдёт — этим занимается сам расчёт, отдельного кода не нужно.
  func resumeUnfinished(id: String) {
    guard phase == .idle else { return }
    interruption = nil
    fixSearchTimedOut = false

    switch location.permission {
    case .notAsked:
      pendingResumeID = id
      location.requestAuthorization()
      return
    case .denied, .reducedAccuracy:
      return
    case .granted:
      break
    }

    do {
      let zone = try store.trackTimeZone(id: id) ?? .current
      // Состояние расчёта восстанавливается прогоном уже записанных точек: иначе живые
      // числа на экране начались бы с нуля, как будто предыдущего куска не было.
      var restored = DescentCalculator()
      var first: Date?
      var last: Date?
      try store.forEachPoint(inTrack: id) { point in
        restored.consume(point)
        if first == nil { first = point.t }
        last = point.t
      }

      writer = try store.openTrack(id: id, timeZone: zone)
      calculator = restored
      sessionID = id
      sessionZone = zone
      firstPointTime = first
      lastPointTime = last
      lastValidPointTime = nil
      quality = .noFix
      waitingSince = Date()
      phase = .waitingForFix
      refreshLive()
      location.startUpdating()
      startTicking()
    } catch {
      interruption = .diskFailure(error.localizedDescription)
    }
  }

  // MARK: - Приём точек

  private func beginWaitingForFix() {
    phase = .waitingForFix
    quality = .noFix
    live = LiveStats()
    calculator = DescentCalculator()
    firstPointTime = nil
    lastPointTime = nil
    lastValidPointTime = nil
    waitingSince = Date()
    location.startUpdating()
    startTicking()
  }

  private func receive(_ points: [TrackPoint]) {
    guard phase != .idle else { return }

    for point in points {
      lastPointTime = point.t
      if point.hasValidPosition(.spec) { lastValidPointTime = point.t }

      if writer == nil {
        guard startTrack(with: point) else { return }
      } else if phase == .waitingForFix {
        // Продолжение: файл уже открыт, ждали только первую точку после разрыва.
        phase = .recording
        fixSearchTimedOut = false
      }

      do {
        try writer?.append(point)
      } catch {
        handleFailure(.diskFailure(error.localizedDescription))
        return
      }

      calculator.consume(point)
      live.currentSpeedMps = point.spd >= 0 ? point.spd : live.currentSpeedMps
    }

    refreshLive()
    refreshQuality()
  }

  /// Файл трека создаётся здесь — по первой точке, а не по нажатию «старт».
  private func startTrack(with point: TrackPoint) -> Bool {
    let zone = TimeZone.current
    let id = SessionRecord.makeID(startedAt: point.t, suffix: UInt16.random(in: 0...UInt16.max))
    do {
      writer = try store.openTrack(id: id, timeZone: zone)
    } catch {
      handleFailure(.diskFailure(error.localizedDescription))
      return false
    }
    sessionID = id
    sessionZone = zone
    firstPointTime = point.t
    phase = .recording
    fixSearchTimedOut = false
    return true
  }

  /// Живые агрегаты снимаются копией калькулятора: он значимый тип, поэтому копию можно
  /// «дозакрыть» и получить срез, не трогая основной ход расчёта. Числа при этом
  /// считаются ровно тем же кодом, что и финальные, — расходиться будет только хвост окна.
  private func refreshLive() {
    var snapshot = calculator
    guard let partial = snapshot.finish() else { return }
    live.descentDistanceM = partial.descentDistanceM
    live.descentM = partial.descentM
    live.maxSpeedMps = partial.maxSpeedMps
    // Длительность берётся у расчёта, а не считается как «последняя минус первая»:
    // после продолжения записи разрыв не должен попадать в таймер на экране.
    live.elapsedSec = partial.durationSec
  }

  private func refreshQuality() {
    guard let last = lastPointTime else {
      quality = .noFix
      return
    }
    // Порог тот же, что у разрыва трека: изобретать ещё одну константу под интерфейс,
    // которой нет в спеке, — плохая идея.
    if Date().timeIntervalSince(last) > CalculationThresholds.spec.gapSec {
      quality = .noFix
    } else if lastValidPointTime == last {
      quality = .good
    } else {
      quality = .weak
    }
  }

  // MARK: - Завершение

  private func finish() {
    let id = sessionID
    teardown()
    phase = .idle

    guard let id else {
      interruption = .nothingRecorded
      return
    }
    do {
      try writeSummary(id: id, zone: sessionZone)
    } catch {
      interruption = .diskFailure(error.localizedDescription)
    }
    sessionID = nil
  }

  /// Финальные числа считаются заново по всему треку — уже с диска. Заодно это проверка,
  /// что записалось именно то, что показывалось.
  private func writeSummary(id: String, zone: TimeZone) throws {
    var calculator = DescentCalculator()
    try store.forEachPoint(inTrack: id) { calculator.consume($0) }
    guard let summary = calculator.finish() else { return }

    let record = SessionRecord(id: id, summary: summary, timeZone: zone)
    var index = try store.loadIndex()
    index.append(record)
    try store.save(index)
    lastFinished = record
    onIndexChanged?()
  }

  func acknowledgeFinished() {
    lastFinished = nil
  }

  func acknowledgeInterruption() {
    interruption = nil
  }

  private func permissionChanged(to permission: LocationPermission) {
    switch phase {
    case .idle:
      // Начинаем только если человек действительно нажал «старт» или «продолжить»
      // и мы ждём ответа на системный запрос. Разрешение, выданное снаружи — в Настройках
      // или командой, — запись не запускает: он её не просил.
      guard permission == .granted else {
        pendingStart = false
        pendingResumeID = nil
        return
      }
      if let id = pendingResumeID {
        pendingResumeID = nil
        pendingStart = false
        resumeUnfinished(id: id)
      } else if pendingStart {
        pendingStart = false
        beginWaitingForFix()
      }
    case .waitingForFix, .recording:
      // Права отозвали, выключили точную геолокацию или истекло «Разрешить один раз».
      // Молча продолжать нечего: сессия закрывается по последней точке.
      guard permission != .granted else { return }
      let wasRecording = phase == .recording
      if wasRecording { finish() } else { cancelWaitingForFix() }
      interruption = .permissionLost
    }
  }

  private func handleFailure(_ reason: RecordingInterruption) {
    guard phase != .idle else { return }
    if phase == .recording {
      finish()
    } else {
      teardown()
      phase = .idle
    }
    interruption = reason
  }

  private func teardown() {
    location.stopUpdating()
    ticker?.cancel()
    ticker = nil
    writer?.close()
    writer = nil
    waitingSince = nil
    pendingResumeID = nil
    pendingStart = false
  }

  private func startTicking() {
    ticker?.cancel()
    ticker = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, let self else { return }
        self.tick()
      }
    }
  }

  private func tick() {
    switch phase {
    case .idle:
      return
    case .waitingForFix:
      if let since = waitingSince, Date().timeIntervalSince(since) > fixTimeoutSec {
        fixSearchTimedOut = true
      }
    case .recording:
      refreshQuality()
    }
  }
}
