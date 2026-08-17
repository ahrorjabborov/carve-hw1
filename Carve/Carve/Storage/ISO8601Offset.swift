import Foundation

/// Метка времени со **смещением внутри строки**: `2026-02-03T09:12:44+01:00`.
///
/// Стандартная стратегия `.iso8601` у `JSONEncoder` пишет всё в UTC и теряет смещение,
/// а по `SPEC.md` пояс фиксируется на старте записи и потом определяет, как карточка
/// показывает время. Держать пояс отдельным полем нельзя — схема файла его не предусматривает,
/// значит он живёт там же, где и задуман: в самой метке.
enum ISO8601Offset {
  enum ParseError: Error, Equatable {
    case malformed(String)
  }

  static func string(_ date: Date, in zone: TimeZone) -> String {
    date.formatted(
      Date.ISO8601FormatStyle(
        dateSeparator: .dash,
        dateTimeSeparator: .standard,
        timeSeparator: .colon,
        timeZoneSeparator: .colon,
        includingFractionalSeconds: false,
        timeZone: zone
      )
    )
  }

  static func parse(_ text: String) throws -> (date: Date, zone: TimeZone) {
    guard let zone = zone(in: text) else { throw ParseError.malformed(text) }
    let style = Date.ISO8601FormatStyle(
      dateSeparator: .dash,
      dateTimeSeparator: .standard,
      timeSeparator: .colon,
      timeZoneSeparator: .colon,
      includingFractionalSeconds: false,
      timeZone: zone
    )
    guard let date = try? style.parse(text) else { throw ParseError.malformed(text) }
    return (date, zone)
  }

  /// Смещение вытаскивается из хвоста строки руками: разборщик даты его знает, но наружу
  /// не отдаёт, а нам нужен именно пояс, а не только момент.
  private static func zone(in text: String) -> TimeZone? {
    if text.hasSuffix("Z") { return TimeZone(secondsFromGMT: 0) }
    guard text.count >= 6 else { return nil }
    let tail = String(text.suffix(6))
    guard let sign = tail.first, sign == "+" || sign == "-" else { return nil }
    let parts = tail.dropFirst().split(separator: ":")
    guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else {
      return nil
    }
    let seconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
    return TimeZone(secondsFromGMT: seconds)
  }
}
