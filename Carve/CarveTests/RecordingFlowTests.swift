import Foundation
import Testing

@testable import Carve

/// Подставной источник точек: тот же протокол, что у CoreLocation, но точки подаёт тест.
/// Именно это позволяет прогнать сквозной цикл «старт → точки → стоп → карточка → список»
/// без симулятора и без человека, который жмёт кнопки.
@MainActor
final class FakeLocationSource: LocationSource {
  var permission: LocationPermission
  var onPoints: (([TrackPoint]) -> Void)?
  var onPermissionChange: ((LocationPermission) -> Void)?
  var onFailure: ((String) -> Void)?

  private(set) var isUpdating = false

  init(permission: LocationPermission = .granted) {
    self.permission = permission
  }

  func requestAuthorization() {
    permission = .granted
    onPermissionChange?(permission)
  }

  func requestFullAccuracy() {
    permission = .granted
    onPermissionChange?(permission)
  }

  func startUpdating() { isUpdating = true }
  func stopUpdating() { isUpdating = false }

  func emit(_ points: [TrackPoint]) {
    guard isUpdating else { return }
    onPoints?(points)
  }

  func revokePermission() {
    permission = .denied
    onPermissionChange?(permission)
  }

  /// Человек выключил «Точное геопозиционирование» или истекло «Разрешить один раз».
  func reduceAccuracy() {
    permission = .reducedAccuracy
    onPermissionChange?(permission)
  }
}

@MainActor
@Suite("Сквозной цикл записи")
struct RecordingFlowTests {

  private func makeRoot() throws -> URL {
    let url = URL.temporaryDirectory.appending(path: "carve-flow-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test("Старт, точки, стоп: запись сохранена, числа посчитаны, трек лежит на диске")
  func fullCycle() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let source = FakeLocationSource()
    let model = AppModel(store: store, location: source)

    model.engine.start()
    #expect(model.engine.phase == .waitingForFix)

    let points = Fixtures.leg(count: 120, from: Fixtures.origin, speedMps: 15, verticalMps: -3)
    source.emit(points)
    #expect(model.engine.phase == .recording)

    model.engine.stop()
    #expect(model.engine.phase == .idle)

    // Запись появилась в списке.
    #expect(model.records.count == 1)
    let record = try #require(model.records.first)
    #expect(record.durationSec == 119)
    #expect(record.descentDistanceM > 1600)
    #expect(record.maxSpeedMps > 10)

    // Трек лежит на диске целиком, по строке на точку.
    let text = try String(contentsOf: store.trackURL(for: record.id), encoding: .utf8)
    #expect(text.split(separator: "\n").count == 120)

    // Карточка после стопа открывается сразу — движок отдал последнюю запись.
    #expect(model.engine.lastFinished?.id == record.id)
  }

  @Test("После перезапуска приложения запись на месте")
  func recordSurvivesRelaunch() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource()
    let model = AppModel(store: SessionStore(root: root), location: source)

    model.engine.start()
    source.emit(Fixtures.leg(count: 60, from: Fixtures.origin))
    model.engine.stop()
    let savedID = try #require(model.records.first?.id)

    // Новый экземпляр на том же контейнере — это и есть перезапуск приложения.
    let relaunched = AppModel(store: SessionStore(root: root), location: FakeLocationSource())
    #expect(relaunched.records.map(\.id) == [savedID])
    #expect(relaunched.unfinishedID == nil)
  }

  @Test("Старт без фикса и сразу стоп: не сохранилось ничего, фантома нет")
  func startWithoutFixSavesNothing() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let model = AppModel(store: store, location: FakeLocationSource())

    model.engine.start()
    model.engine.stop()

    #expect(model.engine.interruption == .nothingRecorded)
    #expect(model.records.isEmpty)
    // Файл трека создаётся при первой точке, поэтому фантомной незавершённой записи нет.
    let relaunched = AppModel(store: SessionStore(root: root), location: FakeLocationSource())
    #expect(relaunched.unfinishedID == nil)
  }

  @Test("Права отозваны на ходу: запись остановлена и закрыта по последней точке")
  func permissionLostDuringRecording() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource()
    let model = AppModel(store: SessionStore(root: root), location: source)

    model.engine.start()
    let points = Fixtures.leg(count: 90, from: Fixtures.origin)
    source.emit(points)
    source.revokePermission()

    #expect(model.engine.phase == .idle)
    #expect(model.engine.interruption == .permissionLost)
    let record = try #require(model.records.first)
    // Финиш — время последней точки, а не момент отзыва прав.
    #expect(record.endedAt == points[points.count - 1].t)
  }

  @Test("Временный сбой геолокации не останавливает запись")
  func transientLocationFailureKeepsRecording() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource()
    let model = AppModel(store: SessionStore(root: root), location: source)

    model.engine.start()
    source.emit(Fixtures.leg(count: 30, from: Fixtures.origin))
    source.onFailure?("подсистема локации моргнула")

    #expect(model.engine.phase == .recording)
    #expect(model.engine.interruption == .locationFailure("подсистема локации моргнула"))
  }

  @Test("Незавершённая запись блокирует старт, «Закрыть» кладёт её в список")
  func unfinishedBlocksStartAndCloses() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)

    // Так выглядит контейнер после убийства процесса: трек есть, итога в индексе нет.
    let points = Fixtures.leg(count: 100, from: Fixtures.origin)
    let writer = try store.openTrack(id: "orphan", timeZone: TimeZone(secondsFromGMT: 3600)!)
    for point in points { try writer.append(point) }
    writer.close()

    let model = AppModel(store: store, location: FakeLocationSource())
    #expect(model.unfinishedID == "orphan")
    #expect(model.canStart == false)
    #expect(model.unfinishedPreview != nil)

    model.closeUnfinished()

    #expect(model.unfinishedID == nil)
    #expect(model.canStart)
    let record = try #require(model.records.first)
    #expect(record.id == "orphan")
    #expect(record.endedAt == points[points.count - 1].t)
  }

  @Test("«Продолжить» дописывает тот же файл, разрыв в длительность не попал")
  func resumeAppendsToSameTrack() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)

    // До убийства процесса: 60 точек, 59 секунд.
    let before = Fixtures.leg(count: 60, from: Fixtures.origin, speedMps: 15, verticalMps: -3)
    let writer = try store.openTrack(id: "orphan", timeZone: TimeZone(secondsFromGMT: 3600)!)
    for point in before { try writer.append(point) }
    writer.close()

    let source = FakeLocationSource()
    let model = AppModel(store: store, location: source)
    #expect(model.unfinishedID == "orphan")

    model.resumeUnfinished()
    #expect(model.engine.phase == .waitingForFix)

    // Человек открыл приложение через пять минут — это разрыв, а не катание.
    let resumeOrigin = TrackPoint(
      t: before[before.count - 1].t.addingTimeInterval(300),
      lat: before[before.count - 1].lat,
      lon: before[before.count - 1].lon,
      alt: before[before.count - 1].alt,
      hAcc: 5,
      vAcc: 5,
      spd: -1,
      spdAcc: -1
    )
    let after = Fixtures.leg(count: 60, from: resumeOrigin, speedMps: 15, verticalMps: -3)
    source.emit(after)
    #expect(model.engine.phase == .recording)
    model.engine.stop()

    // Файл трека остался один и тот же, точки дописаны в него.
    let tracks = try FileManager.default.contentsOfDirectory(
      atPath: store.tracksDirectoryURL.path()
    )
    #expect(tracks == ["orphan.jsonl"])
    let text = try String(contentsOf: store.trackURL(for: "orphan"), encoding: .utf8)
    #expect(text.split(separator: "\n").count == 120)

    // 59 + 59 секунд катания; пятиминутный разрыв вычтен.
    let record = try #require(model.records.first)
    #expect(record.id == "orphan")
    #expect(record.durationSec == 118)
    #expect(model.unfinishedID == nil)
  }

  @Test("Удаление записи свайпом убирает и строку списка, и файл трека")
  func deleteRemovesEverything() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let source = FakeLocationSource()
    let model = AppModel(store: store, location: source)

    model.engine.start()
    source.emit(Fixtures.leg(count: 40, from: Fixtures.origin))
    model.engine.stop()
    let record = try #require(model.records.first)

    model.delete(record)

    #expect(model.records.isEmpty)
    #expect(FileManager.default.fileExists(atPath: store.trackURL(for: record.id).path()) == false)
  }

  @Test("Неточная геолокация блокирует старт: запись не начинается")
  func reducedAccuracyBlocksStart() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource(permission: .reducedAccuracy)
    let model = AppModel(store: SessionStore(root: root), location: source)

    #expect(model.canStart == false)

    model.engine.start()

    // Ни ожидания фикса, ни подписки на обновления: объяснение вместо записи.
    #expect(model.engine.phase == .idle)
    #expect(source.isUpdating == false)
  }

  @Test("Точную геолокацию выключили на ходу: запись остановлена как при отзыве прав")
  func losingPreciseAccuracyStopsRecording() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource()
    let model = AppModel(store: SessionStore(root: root), location: source)

    model.engine.start()
    let points = Fixtures.leg(count: 50, from: Fixtures.origin)
    source.emit(points)
    source.reduceAccuracy()

    #expect(model.engine.phase == .idle)
    #expect(model.engine.interruption == .permissionLost)
    #expect(model.records.first?.endedAt == points[points.count - 1].t)
  }

  @Test("Разрешение, выданное снаружи, само запись не начинает")
  func externalGrantDoesNotStartRecording() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let source = FakeLocationSource(permission: .denied)
    let model = AppModel(store: store, location: source)

    // Человек ничего не нажимал — просто включил геолокацию в Настройках.
    source.permission = .granted
    source.onPermissionChange?(.granted)

    #expect(model.engine.phase == .idle)
    #expect(source.isUpdating == false)
    // Ни файла трека, ни фантомной незавершённой записи после такого не остаётся.
    let relaunched = AppModel(store: SessionStore(root: root), location: FakeLocationSource())
    #expect(relaunched.unfinishedID == nil)
  }

  @Test("После ответа на системный запрос запись начинается — но только если её просили")
  func startAfterSystemPrompt() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource(permission: .notAsked)
    let model = AppModel(store: SessionStore(root: root), location: source)

    model.engine.start()  // здесь всплывает системный запрос
    #expect(model.engine.phase == .waitingForFix)
    #expect(source.isUpdating)
  }

  @Test("Отказ в правах блокирует старт")
  func deniedBlocksStart() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource(permission: .denied)
    let model = AppModel(store: SessionStore(root: root), location: source)

    #expect(model.canStart == false)
    model.engine.start()
    #expect(model.engine.phase == .idle)
    #expect(source.isUpdating == false)
  }

  @Test("Заметка переживает перезапуск приложения")
  func noteSurvivesRelaunch() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = FakeLocationSource()
    let model = AppModel(store: SessionStore(root: root), location: source)

    model.engine.start()
    source.emit(Fixtures.leg(count: 40, from: Fixtures.origin))
    model.engine.stop()
    let id = try #require(model.records.first?.id)

    model.updateNote("ветер, лёд на выкате", for: id)
    model.flushNote()  // так же поступает уход приложения в фон

    let relaunched = AppModel(store: SessionStore(root: root), location: FakeLocationSource())
    #expect(relaunched.records.first?.note == "ветер, лёд на выкате")
  }
}
