import Foundation
import Testing

@testable import Carve

/// Дымовой набор шага 1: проверяет не логику, а что связка «схема → таргет тестов →
/// модуль приложения» вообще работает. На шаге 2 рядом появляются настоящие тесты расчёта.
@Suite("Каркас проекта")
struct SmokeTests {
  @Test("Точка переживает кодирование и разбор без потери полей")
  func rawSampleRoundTrip() throws {
    let sample = RawSample(
      t: Date(timeIntervalSince1970: 1_770_000_000),
      lat: 45.2913,
      lon: 6.5807,
      alt: 2140.2,
      ellipsoidalAlt: 2189.4,
      hAcc: 8,
      vAcc: 6,
      spd: 12.4,
      spdAcc: 1.1,
      course: 180,
      courseAcc: 5
    )

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let restored = try decoder.decode(RawSample.self, from: encoder.encode(sample))

    #expect(restored.alt == sample.alt)
    #expect(restored.vAcc == sample.vAcc)
    #expect(restored.spd == sample.spd)
    #expect(restored.t == sample.t)
  }
}
