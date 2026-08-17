import Foundation
import Testing

@testable import Carve

/// Юнит-тесты расчётного слоя. По `SPEC.md` это единственное доказательство чисел:
/// симулятор высоту не подаёт, а снега в августе нет.
@Suite("Расчёт итогов сессии")
struct CalculationTests {

  private func relativeError(_ actual: Double, _ expected: Double) -> Double {
    abs(actual - expected) / expected
  }

  @Test("Эталонный набор: дистанция и перепад расходятся с эталоном не больше чем на 5 %")
  func referenceRun() throws {
    // 200 точек на 1 Гц: 15 м/с по земле, -3 м/с по высоте.
    let points = Fixtures.leg(count: 200, from: Fixtures.origin, speedMps: 15, verticalMps: -3)
    let summary = try #require(DescentCalculator.summarize(points))

    #expect(relativeError(summary.descentDistanceM, 199 * 15) <= 0.05)
    #expect(relativeError(summary.descentM, 199 * 3) <= 0.05)
    #expect(summary.durationSec == 199)
  }

  @Test("Точка-выброс с horizontalAccuracy = 100 м не изменила максимальную скорость")
  func outlierDoesNotAffectMaxSpeed() throws {
    var points = Fixtures.leg(count: 200, from: Fixtures.origin)
    let victim = points[100]
    // Координаты те же, но точность мусорная, а скорость — как у самолёта.
    points[100] = TrackPoint(
      t: victim.t,
      lat: victim.lat,
      lon: victim.lon,
      alt: victim.alt,
      hAcc: 100,
      vAcc: victim.vAcc,
      spd: 99,
      spdAcc: 0
    )

    let summary = try #require(DescentCalculator.summarize(points))
    #expect(summary.maxSpeedMps < 20)
  }

  @Test("Точка с verticalAccuracy = −1 не участвовала в перепаде")
  func invalidAltitudeIgnored() throws {
    let clean = Fixtures.leg(count: 200, from: Fixtures.origin)
    var dirty = clean
    let victim = dirty[100]
    dirty[100] = TrackPoint(
      t: victim.t,
      lat: victim.lat,
      lon: victim.lon,
      alt: 5000,  // высота из другой вселенной
      hAcc: victim.hAcc,
      vAcc: -1,  // ...но помеченная как негодная
      spd: victim.spd,
      spdAcc: victim.spdAcc
    )

    let expected = try #require(DescentCalculator.summarize(clean))
    let actual = try #require(DescentCalculator.summarize(dirty))

    // Побитового равенства здесь ждать нельзя, и это не дефект: гистерезис переустанавливает
    // максимум после каждого зачёта, поэтому выпадение одной точки из ряда высот сдвигает
    // фазу накопления в пределах одного шага. Проверяем то, что заявлено критерием:
    // дикая высота не участвовала — иначе перепад вырос бы на тысячи метров, а не на три.
    #expect(abs(actual.descentM - expected.descentM) <= 15)
    #expect(actual.descentDistanceM == expected.descentDistanceM)
  }

  @Test("Вертикальный шум ±5 м на неподвижном участке не накрутил суммарный спуск")
  func verticalNoiseDoesNotAccumulate() throws {
    var noise = Fixtures.Noise()
    let base = Fixtures.origin
    let points = (0..<300).map { index in
      TrackPoint(
        t: base.t.addingTimeInterval(Double(index)),
        lat: base.lat,
        lon: base.lon,
        alt: base.alt + noise.next(amplitude: 5),
        hAcc: 5,
        vAcc: 5,
        spd: 0,
        spdAcc: 0
      )
    }

    let summary = try #require(DescentCalculator.summarize(points))
    #expect(summary.descentM == 0)
    #expect(summary.descentDistanceM == 0)
  }

  @Test("Отрезок через разрыв больше 60 с не дал ни дистанции, ни перепада, ни скорости")
  func gapContributesNothing() throws {
    let first = Fixtures.leg(count: 60, from: Fixtures.origin, speedMps: 15, verticalMps: -3)
    let last = first[first.count - 1]
    // Через 5 минут человек оказывается на 10 км дальше и на 500 м ниже: за этим отрезком
    // нет измерения, только два конца.
    let resumeOrigin = TrackPoint(
      t: last.t.addingTimeInterval(300),
      lat: last.lat + Fixtures.latitudeOffset(meters: 10_000),
      lon: last.lon,
      alt: last.alt - 500,
      hAcc: 5,
      vAcc: 5,
      spd: -1,
      spdAcc: -1
    )
    let second = Fixtures.leg(count: 60, from: resumeOrigin, speedMps: 15, verticalMps: -3)

    let summary = try #require(DescentCalculator.summarize(first + second))

    #expect(summary.durationSec == 118)  // 59 + 59, разрыв вычтен
    #expect(summary.descentDistanceM < 2000)  // 10 км прыжка не вошли
    #expect(summary.descentDistanceM > 1600)
    #expect(summary.descentM < 400)  // провал на 500 м не вошёл
    #expect(summary.descentM > 300)
    #expect(summary.maxSpeedMps < 20)  // 10 км за 300 с дали бы 33 м/с
  }

  @Test("Участок подъёмника не попал ни в дистанцию, ни в максималку")
  func liftIsExcluded() throws {
    let descent = Fixtures.leg(count: 101, from: Fixtures.origin, speedMps: 15, verticalMps: -3)
    let liftOrigin = Fixtures.next(after: descent, afterSec: 1)
    // Подъёмник едет вверх, да ещё и с доплеровской скоростью 30 м/с — если он просочится
    // в расчёт, это будет видно сразу по обоим числам.
    let lift = Fixtures.leg(
      count: 300,
      from: liftOrigin,
      speedMps: 5,
      verticalMps: 2,
      spd: 30,
      spdAcc: 0
    )

    let summary = try #require(DescentCalculator.summarize(descent + lift))

    #expect(summary.descentDistanceM > 1300)
    #expect(summary.descentDistanceM < 1600)  // 1495 м подъёмника не добавились
    #expect(summary.maxSpeedMps < 20)
  }

  @Test("Средняя скорость равна дистанции спуска, делённой на время в спуске")
  func averageSpeedUsesDescentTime() throws {
    let descent = Fixtures.leg(count: 101, from: Fixtures.origin, speedMps: 15, verticalMps: -3)
    let liftOrigin = Fixtures.next(after: descent, afterSec: 1)
    let lift = Fixtures.leg(count: 500, from: liftOrigin, speedMps: 0, verticalMps: 1)

    let summary = try #require(DescentCalculator.summarize(descent + lift))

    // Общая длительность 600 с при 1500 м дала бы 2,5 м/с — вот этого быть не должно.
    #expect(summary.durationSec == 600)
    #expect(summary.avgSpeedMps > 14)
    #expect(summary.avgSpeedMps < 16)
  }

  @Test("Прогон на 10 000 точек: в памяти держатся агрегаты, а не весь массив")
  func tenThousandPoints() throws {
    let base = Fixtures.origin
    // Ленивая последовательность: массива из 10 000 точек не существует ни на входе,
    // ни внутри расчёта.
    let stream = (0..<10_000).lazy.map { index -> TrackPoint in
      let elapsed = Double(index)
      return TrackPoint(
        t: base.t.addingTimeInterval(elapsed),
        lat: base.lat + Fixtures.latitudeOffset(meters: 15 * elapsed),
        lon: base.lon,
        alt: base.alt - 0.5 * elapsed,
        hAcc: 5,
        vAcc: 5,
        spd: -1,
        spdAcc: -1
      )
    }

    var calculator = DescentCalculator()
    let started = ContinuousClock.now
    for point in stream { calculator.consume(point) }
    let summary = calculator.finish()
    let elapsed = ContinuousClock.now - started

    #expect(summary != nil)
    #expect(calculator.peakBufferedPoints < 100)
    #expect(elapsed < .seconds(5))
  }

  @Test("Время рендерится в поясе старта, а не в системном")
  func timeRendersInFixedZone() throws {
    let started = TimeZone(secondsFromGMT: 3600)!
    let elsewhere = TimeZone(secondsFromGMT: 3 * 3600)!

    var components = DateComponents()
    components.year = 2026
    components.month = 2
    components.day = 3
    components.hour = 9
    components.minute = 12
    components.second = 44
    components.timeZone = started
    let moment = try #require(Calendar(identifier: .gregorian).date(from: components))

    // Ведущего нуля в русской локали нет — «9:12», а не «09:12».
    #expect(SessionFormat.time(moment, in: started) == "9:12")
    // Тот же момент в другом поясе выглядит иначе — значит пояс действительно применяется,
    // а не игнорируется в пользу системного.
    #expect(SessionFormat.time(moment, in: elsewhere) == "11:12")
  }

  @Test("Запись с 23:40 до 00:20 остаётся одной записью за дату старта")
  func sessionAcrossMidnight() throws {
    let zone = TimeZone(secondsFromGMT: 3600)!
    var components = DateComponents()
    components.year = 2026
    components.month = 2
    components.day = 3
    components.hour = 23
    components.minute = 40
    components.timeZone = zone
    let startMoment = try #require(Calendar(identifier: .gregorian).date(from: components))

    let origin = TrackPoint(
      t: startMoment,
      lat: 45.2913,
      lon: 6.5807,
      alt: 2400,
      hAcc: 5,
      vAcc: 5,
      spd: -1,
      spdAcc: -1
    )
    // 40 минут, точки через 5 с.
    let points = Fixtures.leg(
      count: 481,
      from: origin,
      stepSec: 5,
      speedMps: 8,
      verticalMps: -0.6
    )

    let summary = try #require(DescentCalculator.summarize(points))

    #expect(summary.durationSec == 2400)
    #expect(SessionFormat.day(of: summary.startedAt, in: zone).day == 3)
    #expect(SessionFormat.day(of: summary.endedAt, in: zone).day == 4)
  }
}
