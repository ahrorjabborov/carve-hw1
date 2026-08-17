import Foundation
import Testing

@testable import Carve

/// Тесты хранилища. Работают на временной директории: реальный контейнер приложения
/// им не нужен, а значит их можно гонять без симулятора и без ручных приготовлений.
@Suite("Хранилище")
struct StorageTests {

  private func makeRoot() throws -> URL {
    let url = URL.temporaryDirectory.appending(path: "carve-tests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func record(id: String, zone: TimeZone, note: String = "") -> SessionRecord {
    SessionRecord(
      id: id,
      startedAt: Date(timeIntervalSince1970: 1_770_000_000),
      endedAt: Date(timeIntervalSince1970: 1_770_018_240),
      timeZone: zone,
      durationSec: 18240,
      descentDistanceM: 24310,
      descentM: 9120,
      maxSpeedMps: 21.4,
      avgSpeedMps: 9.1,
      note: note
    )
  }

  @Test("Индекс переживает запись и чтение вместе с поясом старта")
  func indexRoundTrip() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let zone = TimeZone(secondsFromGMT: 3600)!

    try store.save([record(id: "a", zone: zone, note: "хорошо ехал")])
    let loaded = try store.loadIndex()

    #expect(loaded.count == 1)
    #expect(loaded[0].note == "хорошо ехал")
    // Пояс восстановлен из смещения в метке, отдельного поля под него нет.
    #expect(loaded[0].timeZone.secondsFromGMT() == 3600)
    #expect(store.didRecoverBrokenIndex == false)
  }

  @Test("Индекс хранит время со смещением пояса прямо в метке")
  func indexKeepsOffsetInTimestamp() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)

    try store.save([record(id: "a", zone: TimeZone(secondsFromGMT: 3600)!)])
    let text = try String(contentsOf: store.indexURL, encoding: .utf8)

    #expect(text.contains("+01:00"))
  }

  @Test("Испорченный sessions.json откладывается рядом, список стартует пустым")
  func brokenIndexIsSetAside() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)

    try "это не JSON".write(to: store.indexURL, atomically: true, encoding: .utf8)
    let loaded = try store.loadIndex()

    #expect(loaded.isEmpty)
    #expect(store.didRecoverBrokenIndex)
    #expect(FileManager.default.fileExists(atPath: store.brokenIndexURL.path()))
    // Данные не восстановлены, но и не стёрты: старая копия лежит рядом целиком.
    let saved = try String(contentsOf: store.brokenIndexURL, encoding: .utf8)
    #expect(saved == "это не JSON")
  }

  @Test("Удаление записи сносит и файл трека, и строку индекса")
  func deleteRemovesTrackAndRow() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let zone = TimeZone(secondsFromGMT: 3600)!

    let writer = try store.openTrack(id: "a", timeZone: zone)
    try writer.append(Fixtures.origin)
    writer.close()
    let records = [record(id: "a", zone: zone), record(id: "b", zone: zone)]
    try store.save(records)

    let remaining = try store.delete(id: "a", from: records)

    #expect(remaining.map(\.id) == ["b"])
    #expect(FileManager.default.fileExists(atPath: store.trackURL(for: "a").path()) == false)
    #expect(try store.loadIndex().map(\.id) == ["b"])
  }

  @Test("Оборванная последняя строка трека не роняет чтение, целые точки на месте")
  func tornLastLineIsSkipped() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let zone = TimeZone(secondsFromGMT: 3600)!

    let writer = try store.openTrack(id: "a", timeZone: zone)
    for point in Fixtures.leg(count: 3, from: Fixtures.origin) { try writer.append(point) }
    writer.close()

    // Так выглядит файл после убийства процесса на середине записи строки.
    let handle = try FileHandle(forWritingTo: store.trackURL(for: "a"))
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(#"{"alt":21"#.utf8))
    try handle.close()

    var read: [TrackPoint] = []
    try store.forEachPoint(inTrack: "a") { read.append($0) }

    #expect(read.count == 3)
    #expect(read[0].lat == Fixtures.origin.lat)
  }

  @Test("Точки трека пишутся со смещением пояса, по одной строке на точку")
  func trackLinesCarryOffset() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)

    let writer = try store.openTrack(id: "a", timeZone: TimeZone(secondsFromGMT: 3600)!)
    for point in Fixtures.leg(count: 4, from: Fixtures.origin) { try writer.append(point) }
    writer.close()

    let text = try String(contentsOf: store.trackURL(for: "a"), encoding: .utf8)
    let lines = text.split(separator: "\n")

    #expect(lines.count == 4)
    #expect(lines.allSatisfy { $0.contains("+01:00") })
  }

  @Test("Незавершённая запись опознаётся по треку без итога в индексе")
  func unfinishedTrackIsDetected() throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SessionStore(root: root)
    let zone = TimeZone(secondsFromGMT: 3600)!

    for id in ["closed", "orphan"] {
      let writer = try store.openTrack(id: id, timeZone: zone)
      try writer.append(Fixtures.origin)
      writer.close()
    }
    let records = [record(id: "closed", zone: zone)]
    try store.save(records)

    #expect(try store.unfinishedTrackID(records: records) == "orphan")
    // После закрытия сироты незавершённых не остаётся.
    let all = records + [record(id: "orphan", zone: zone)]
    #expect(try store.unfinishedTrackID(records: all) == nil)
  }

  @Test("Идентификатор записи строится из метки старта и сортируется по времени")
  func identifiersSortByTime() {
    let early = SessionRecord.makeID(
      startedAt: Date(timeIntervalSince1970: 1_770_000_000),
      suffix: 0xffff
    )
    let late = SessionRecord.makeID(
      startedAt: Date(timeIntervalSince1970: 1_770_003_600),
      suffix: 0x0001
    )

    #expect(early < late)
    #expect(early.hasSuffix("-ffff"))
    #expect(early.contains("Z"))
  }
}
