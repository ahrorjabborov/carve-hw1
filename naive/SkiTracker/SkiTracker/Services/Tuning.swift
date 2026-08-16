import CoreLocation
import Foundation

/// Все пороги фильтрации в одном месте — их проще крутить после реального катания.
enum Tuning {
    /// Фиксы хуже этой точности выбрасываем целиком.
    static let maxHorizontalAccuracy: CLLocationDistance = 30
    /// Фиксы старше этого возраста считаем протухшими (кэш CoreLocation).
    static let maxFixAge: TimeInterval = 5
    /// Минимальный шаг между точками — отсекает «дрожание» на месте.
    static let minDistanceStep: CLLocationDistance = 2.0
    /// Физически невозможная для лыж скорость: 216 км/ч.
    static let maxPlausibleSpeed: CLLocationSpeed = 60
    /// Скорость ниже этой считаем стоянием.
    static let idleSpeed: CLLocationSpeed = 0.7

    /// Мёртвая зона по высоте: пока не прошли столько метров в одну сторону,
    /// направление не меняем. Гасит шум альтиметра.
    static let altitudeHysteresis: Double = 3.0

    /// Спуск засчитывается в статистику, только если набрал столько перепада…
    static let minRunVertical: Double = 15
    /// …и длился хотя бы столько.
    static let minRunDuration: TimeInterval = 15

    /// Как часто автосохранять активную сессию.
    static let autosaveInterval: TimeInterval = 30
}

/// Направление движения по вертикали.
enum VerticalDirection {
    case flat, down, up
}

/// Считает набор и сброс высоты по «зигзагу» с гистерезисом:
/// пока движение не выйдет за мёртвую зону, направление не переключается,
/// поэтому шум ±1–2 м не превращается в сотни метров перепада.
struct VerticalAccumulator {
    let hysteresis: Double

    private(set) var descent: Double = 0
    private(set) var ascent: Double = 0
    private(set) var direction: VerticalDirection = .flat

    /// Последний экстремум — вершина при спуске, дно при подъёме.
    private(set) var extremeAltitude: Double?
    private(set) var extremeDate: Date?

    /// Смена направления, если она произошла на этом сэмпле.
    enum Event {
        case none
        /// Начался спуск с вершины (высота, время её прохождения).
        case startedDescending(altitude: Double, at: Date)
        /// Начался подъём со дна.
        case startedAscending(altitude: Double, at: Date)
    }

    init(hysteresis: Double = Tuning.altitudeHysteresis) {
        self.hysteresis = hysteresis
    }

    @discardableResult
    mutating func update(altitude: Double, at date: Date) -> Event {
        guard let extreme = extremeAltitude else {
            extremeAltitude = altitude
            extremeDate = date
            return .none
        }

        switch direction {
        case .down:
            if altitude < extreme {
                descent += extreme - altitude
                extremeAltitude = altitude
                extremeDate = date
            } else if altitude > extreme + hysteresis {
                let bottom = extreme
                let bottomDate = extremeDate ?? date
                direction = .up
                extremeAltitude = altitude
                extremeDate = date
                return .startedAscending(altitude: bottom, at: bottomDate)
            }

        case .up:
            if altitude > extreme {
                ascent += altitude - extreme
                extremeAltitude = altitude
                extremeDate = date
            } else if altitude < extreme - hysteresis {
                let top = extreme
                let topDate = extremeDate ?? date
                direction = .down
                extremeAltitude = altitude
                extremeDate = date
                return .startedDescending(altitude: top, at: topDate)
            }

        case .flat:
            if altitude < extreme - hysteresis {
                let top = extreme
                let topDate = extremeDate ?? date
                direction = .down
                extremeAltitude = altitude
                extremeDate = date
                return .startedDescending(altitude: top, at: topDate)
            } else if altitude > extreme + hysteresis {
                let bottom = extreme
                let bottomDate = extremeDate ?? date
                direction = .up
                extremeAltitude = altitude
                extremeDate = date
                return .startedAscending(altitude: bottom, at: bottomDate)
            } else if altitude > extreme {
                // держим верхнюю границу мёртвой зоны, пока направление неизвестно
                extremeAltitude = altitude
                extremeDate = date
            }
        }

        return .none
    }
}
