import Foundation

/// Итоги сессии — те самые пять чисел плюс границы записи.
/// Считаются один раз при закрытии сессии и дальше только читаются: список и карточка
/// трек не открывают вовсе.
struct SessionSummary: Sendable, Equatable {
  let startedAt: Date
  let endedAt: Date
  let durationSec: Double
  let descentDistanceM: Double
  let descentM: Double
  let maxSpeedMps: Double
  let avgSpeedMps: Double
}
