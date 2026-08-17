import Foundation
import Testing

@testable import Carve

// Файл ждёт переименования в TimestampTests.swift: дымовой набор шага 1 своё отработал
// и заменён настоящими проверками формата меток времени.

/// Метка времени со смещением — единственное место, где хранится часовой пояс записи.
/// Ошибка здесь тихо переносит все записи в другой пояс, поэтому разбор проверяется
/// отдельно, включая отрицательные смещения и `Z`.
@Suite("Метки времени со смещением")
struct TimestampTests {

  @Test("Метка с положительным смещением разбирается и в момент, и в пояс")
  func positiveOffset() throws {
    let parsed = try ISO8601Offset.parse("2026-02-03T09:12:44+01:00")

    #expect(parsed.zone.secondsFromGMT() == 3600)
    // Тот же момент в UTC — 08:12:44.
    let inUTC = ISO8601Offset.string(parsed.date, in: TimeZone(secondsFromGMT: 0)!)
    #expect(inUTC == "2026-02-03T08:12:44Z")
  }

  @Test("Отрицательное смещение не путается со знаком")
  func negativeOffset() throws {
    let parsed = try ISO8601Offset.parse("2026-02-03T09:12:44-05:30")

    #expect(parsed.zone.secondsFromGMT() == -(5 * 3600 + 30 * 60))
    #expect(ISO8601Offset.string(parsed.date, in: parsed.zone) == "2026-02-03T09:12:44-05:30")
  }

  @Test("Метка в UTC пишется и читается как Z")
  func utcSuffix() throws {
    let parsed = try ISO8601Offset.parse("2026-02-03T08:12:44Z")

    #expect(parsed.zone.secondsFromGMT() == 0)
    #expect(ISO8601Offset.string(parsed.date, in: parsed.zone) == "2026-02-03T08:12:44Z")
  }

  @Test("Мусор вместо метки не разбирается молча")
  func malformedIsRejected() {
    #expect(throws: ISO8601Offset.ParseError.self) {
      try ISO8601Offset.parse("вчера вечером")
    }
  }

  @Test("Точка трека переживает запись и чтение без потери полей и пояса")
  func trackPointRoundTrip() throws {
    let point = TrackPoint(
      t: Date(timeIntervalSince1970: 1_770_000_000),
      lat: 45.2913,
      lon: 6.5807,
      alt: 2140.2,
      hAcc: 8,
      vAcc: 6,
      spd: 12.4,
      spdAcc: 1.1
    )

    let encoder = JSONEncoder()
    encoder.userInfo[.sessionTimeZone] = TimeZone(secondsFromGMT: 3600)!
    let data = try encoder.encode(point)

    #expect(String(decoding: data, as: UTF8.self).contains("+01:00"))
    let restored = try JSONDecoder().decode(TrackPoint.self, from: data)
    #expect(restored == point)
  }
}
