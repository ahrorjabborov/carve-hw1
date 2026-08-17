import Foundation

/// Форматирование чисел и времени для интерфейса.
///
/// Тоже чистое: и пояс, и локаль приходят снаружи, системные не берутся никогда.
/// Иначе критерий «время рендерится в поясе, зафиксированном на старте» нечем проверить —
/// тест зависел бы от настроек машины, на которой его запускают.
enum SessionFormat {
  static let locale = Locale(identifier: "ru_RU")

  static func calendar(in zone: TimeZone) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    calendar.timeZone = zone
    return calendar
  }

  /// Календарный день записи — день её **старта** в поясе старта. Сессия с 23:40 до 00:20
  /// принадлежит вечеру, а не следующему утру.
  static func day(of date: Date, in zone: TimeZone) -> DateComponents {
    calendar(in: zone).dateComponents([.year, .month, .day], from: date)
  }

  static func time(_ date: Date, in zone: TimeZone) -> String {
    date.formatted(
      Date.FormatStyle(
        date: .omitted,
        time: .shortened,
        locale: locale,
        calendar: calendar(in: zone),
        timeZone: zone
      )
    )
  }

  static func date(_ date: Date, in zone: TimeZone) -> String {
    date.formatted(
      Date.FormatStyle(
        date: .abbreviated,
        time: .omitted,
        locale: locale,
        calendar: calendar(in: zone),
        timeZone: zone
      )
    )
  }

  static func duration(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
  }

  static func distance(_ meters: Double) -> String {
    let km = meters / 1000
    return km.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " км"
  }

  static func descent(_ meters: Double) -> String {
    meters.formatted(.number.precision(.fractionLength(0)).locale(locale)) + " м"
  }

  static func speed(_ metersPerSecond: Double) -> String {
    let kmh = metersPerSecond * 3.6
    return kmh.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " км/ч"
  }
}
