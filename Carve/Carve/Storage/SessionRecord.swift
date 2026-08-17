import Foundation

/// Строка индекса `sessions.json` — итоги одной записи. Ровно та схема, что в `SPEC.md`.
///
/// Пояс не хранится отдельным полем: он вытаскивается из смещения в `startedAt`.
/// Так карточка и список рендерят время в поясе места, где катались, а не в текущем поясе
/// телефона — человек, вернувшийся домой, видит те же цифры, что видел на горе.
struct SessionRecord: Identifiable, Sendable, Equatable, Codable {
  let id: String
  let startedAt: Date
  let endedAt: Date
  let timeZone: TimeZone
  let durationSec: Double
  let descentDistanceM: Double
  let descentM: Double
  let maxSpeedMps: Double
  let avgSpeedMps: Double
  var note: String

  enum CodingKeys: String, CodingKey {
    case id, startedAt, endedAt, durationSec, descentDistanceM, descentM
    case maxSpeedMps, avgSpeedMps, note
  }

  init(
    id: String,
    startedAt: Date,
    endedAt: Date,
    timeZone: TimeZone,
    durationSec: Double,
    descentDistanceM: Double,
    descentM: Double,
    maxSpeedMps: Double,
    avgSpeedMps: Double,
    note: String = ""
  ) {
    self.id = id
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.timeZone = timeZone
    self.durationSec = durationSec
    self.descentDistanceM = descentDistanceM
    self.descentM = descentM
    self.maxSpeedMps = maxSpeedMps
    self.avgSpeedMps = avgSpeedMps
    self.note = note
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    let started = try ISO8601Offset.parse(container.decode(String.self, forKey: .startedAt))
    startedAt = started.date
    timeZone = started.zone
    endedAt = try ISO8601Offset.parse(container.decode(String.self, forKey: .endedAt)).date
    durationSec = try container.decode(Double.self, forKey: .durationSec)
    descentDistanceM = try container.decode(Double.self, forKey: .descentDistanceM)
    descentM = try container.decode(Double.self, forKey: .descentM)
    maxSpeedMps = try container.decode(Double.self, forKey: .maxSpeedMps)
    avgSpeedMps = try container.decode(Double.self, forKey: .avgSpeedMps)
    note = try container.decode(String.self, forKey: .note)
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(ISO8601Offset.string(startedAt, in: timeZone), forKey: .startedAt)
    try container.encode(ISO8601Offset.string(endedAt, in: timeZone), forKey: .endedAt)
    try container.encode(durationSec, forKey: .durationSec)
    try container.encode(descentDistanceM, forKey: .descentDistanceM)
    try container.encode(descentM, forKey: .descentM)
    try container.encode(maxSpeedMps, forKey: .maxSpeedMps)
    try container.encode(avgSpeedMps, forKey: .avgSpeedMps)
    try container.encode(note, forKey: .note)
  }
}

extension SessionRecord {
  init(id: String, summary: SessionSummary, timeZone: TimeZone, note: String = "") {
    self.init(
      id: id,
      startedAt: summary.startedAt,
      endedAt: summary.endedAt,
      timeZone: timeZone,
      durationSec: summary.durationSec,
      descentDistanceM: summary.descentDistanceM,
      descentM: summary.descentM,
      maxSpeedMps: summary.maxSpeedMps,
      avgSpeedMps: summary.avgSpeedMps,
      note: note
    )
  }

  /// Идентификатор из `SPEC.md`: момент старта в UTC без двоеточий плюс четыре шестнадцатеричных
  /// знака. Метка делает имена файлов сортируемыми, хвост разводит две записи в одну секунду.
  static func makeID(startedAt: Date, suffix: UInt16) -> String {
    let stamp = ISO8601Offset.string(startedAt, in: TimeZone(secondsFromGMT: 0)!)
      .replacingOccurrences(of: ":", with: "-")
      .replacingOccurrences(of: "+00-00", with: "Z")
    return stamp + "-" + String(format: "%04x", suffix)
  }
}
