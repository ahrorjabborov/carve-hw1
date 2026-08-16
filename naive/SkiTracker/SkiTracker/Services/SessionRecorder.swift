import CoreLocation
import Foundation
import Observation
import UIKit

/// Мозг приложения: собирает поток GPS-фиксов в сессию, на лету считает
/// скорость / перепад / дистанцию и сам нарезает трек на спуски.
@MainActor
@Observable
final class SessionRecorder {
    enum State: Equatable {
        case idle, recording, paused
    }

    /// Что человек делает прямо сейчас — по этому красится статус в UI.
    enum Phase: Equatable {
        case idle, descending, lift, resting
    }

    // MARK: - Публичное состояние

    private(set) var state: State = .idle
    private(set) var session: SkiSession?

    private(set) var speed: CLLocationSpeed = 0
    private(set) var maxSpeed: CLLocationSpeed = 0
    private(set) var altitude: Double?
    private(set) var totalDistance: CLLocationDistance = 0
    private(set) var completedRuns: [SkiRun] = []
    private(set) var activeRun: ActiveRun?
    private(set) var lastFixDate: Date?

    let location = LocationTracker()
    private let fuser = AltitudeFuser()
    private let store: SessionStore
    private let geocoder = CLGeocoder()

    private var accumulator = VerticalAccumulator()
    private var points: [TrackPoint] = []
    private var lastAcceptedLocation: CLLocation?
    private var lastSavedAt: Date?
    private var placeName: String?
    private var didRequestPlaceName = false

    /// Спуск, который идёт прямо сейчас.
    struct ActiveRun: Equatable {
        var start: Date
        var startAltitude: Double
        var distance: CLLocationDistance = 0
        var verticalAtStart: Double
        var maxSpeed: CLLocationSpeed = 0
    }

    init(store: SessionStore) {
        self.store = store
        location.onLocation = { [weak self] location in
            self?.handle(location)
        }
        fuser.onUpdate = { [weak self] altitude in
            // Барометр обновляется чаще GPS — высота в UI не «залипает».
            guard let self, state == .recording else { return }
            self.altitude = altitude
        }
    }

    // MARK: - Производные метрики для UI

    /// Суммарный перепад: завершённые спуски плюс текущий.
    var verticalDrop: Double {
        completedRuns.reduce(0) { $0 + $1.vertical } + activeRunVertical
    }

    var activeRunVertical: Double {
        guard let run = activeRun else { return 0 }
        return max(0, accumulator.descent - run.verticalAtStart)
    }

    /// Дистанция, пройденная на спусках (без подъёмников).
    var descentDistance: CLLocationDistance {
        completedRuns.reduce(0) { $0 + $1.distance } + (activeRun?.distance ?? 0)
    }

    var runCount: Int { completedRuns.count }

    var averageDescentSpeed: CLLocationSpeed {
        let duration = completedRuns.reduce(0) { $0 + $1.duration }
            + (activeRun.map { Date().timeIntervalSince($0.start) } ?? 0)
        return duration > 0 ? descentDistance / duration : 0
    }

    var phase: Phase {
        guard state == .recording else { return .idle }
        if activeRun != nil { return .descending }
        if speed < Tuning.idleSpeed { return .resting }
        return .lift
    }

    /// Сигнал GPS потерян, если больше 10 секунд нет годных фиксов.
    var hasSignal: Bool {
        guard let last = lastFixDate else { return false }
        return Date().timeIntervalSince(last) < 10
    }

    var barometerAvailable: Bool { fuser.barometerAvailable }

    // MARK: - Управление записью

    func start() {
        guard state != .recording else { return }

        if state == .paused {
            state = .recording
            location.start()
            fuser.start()
            return
        }

        reset()
        session = SkiSession(startedAt: Date())
        state = .recording
        lastSavedAt = Date()
        fuser.start()
        location.start()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func pause() {
        guard state == .recording else { return }
        state = .paused
        closeActiveRun(at: points.last?.t ?? Date())
        location.stop()
        fuser.stop()
        persist()
    }

    @discardableResult
    func stop() -> SkiSession? {
        guard state != .idle else { return nil }

        closeActiveRun(at: points.last?.t ?? Date())
        location.stop()
        fuser.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        state = .idle

        guard var finished = session else { return nil }
        finished.endedAt = Date()
        finished.points = points
        finished.runs = completedRuns
        finished.totalDistance = totalDistance
        finished.maxSpeed = maxSpeed
        finished.placeName = placeName

        // Сессию без единого спуска сохранять незачем.
        if finished.runs.isEmpty && finished.totalDistance < 100 {
            store.delete(finished)
        } else {
            store.save(finished)
        }

        session = nil
        // Экран записи возвращается в нулевое состояние — итоги дня уже в истории.
        reset()
        return finished
    }

    /// Промежуточное сохранение — чтобы день не потерялся при выгрузке приложения из памяти.
    func persist() {
        guard var current = session else { return }
        current.points = points
        current.runs = completedRuns
        current.totalDistance = totalDistance
        current.maxSpeed = maxSpeed
        current.placeName = placeName
        store.save(current)
        lastSavedAt = Date()
    }

    private func reset() {
        points.removeAll()
        completedRuns.removeAll()
        activeRun = nil
        accumulator = VerticalAccumulator()
        lastAcceptedLocation = nil
        totalDistance = 0
        maxSpeed = 0
        speed = 0
        altitude = nil
        placeName = nil
        didRequestPlaceName = false
        fuser.reset()
    }

    // MARK: - Обработка фиксов

    private func handle(_ location: CLLocation) {
        lastFixDate = Date()
        fuser.ingestGPS(altitude: location.altitude, verticalAccuracy: location.verticalAccuracy)
        altitude = fuser.altitude

        guard state == .recording, session != nil else { return }
        resolvePlaceName(from: location)

        let speedValue = instantaneousSpeed(for: location)
        speed = speedValue
        if speedValue <= Tuning.maxPlausibleSpeed {
            maxSpeed = max(maxSpeed, speedValue)
        }

        // Дистанция: только шаги больше порога дрожания и физически возможные.
        if let previous = lastAcceptedLocation {
            let step = location.distance(from: previous)
            let dt = location.timestamp.timeIntervalSince(previous.timestamp)
            let plausible = dt > 0 && step / dt <= Tuning.maxPlausibleSpeed
            if step >= Tuning.minDistanceStep && plausible {
                totalDistance += step
                activeRun?.distance += step
                lastAcceptedLocation = location
            }
        } else {
            lastAcceptedLocation = location
        }

        let alt = fuser.altitude ?? location.altitude
        points.append(TrackPoint(
            t: location.timestamp,
            lat: location.coordinate.latitude,
            lon: location.coordinate.longitude,
            alt: alt,
            spd: speedValue,
            acc: location.horizontalAccuracy
        ))

        activeRun?.maxSpeed = max(activeRun?.maxSpeed ?? 0, speedValue)

        switch accumulator.update(altitude: alt, at: location.timestamp) {
        case .startedDescending(let topAltitude, let topDate):
            openRun(at: topDate, altitude: topAltitude)
        case .startedAscending(let bottomAltitude, let bottomDate):
            closeActiveRun(at: bottomDate, altitude: bottomAltitude)
        case .none:
            break
        }

        if let lastSavedAt, Date().timeIntervalSince(lastSavedAt) > Tuning.autosaveInterval {
            persist()
        }
    }

    /// CoreLocation отдаёт скорость с датчика; если она недоступна — считаем сами.
    private func instantaneousSpeed(for location: CLLocation) -> CLLocationSpeed {
        if location.speed >= 0, location.speedAccuracy >= 0, location.speed <= Tuning.maxPlausibleSpeed {
            return location.speed
        }
        guard let previous = lastAcceptedLocation else { return 0 }
        let dt = location.timestamp.timeIntervalSince(previous.timestamp)
        guard dt > 0.2 else { return speed }
        let derived = location.distance(from: previous) / dt
        return derived <= Tuning.maxPlausibleSpeed ? derived : speed
    }

    // MARK: - Спуски

    private func openRun(at date: Date, altitude: Double) {
        guard activeRun == nil else { return }
        // Дистанцию спуска добираем из уже записанных точек: вершина осталась позади.
        let alreadyCovered = distanceInPoints(from: date)
        activeRun = ActiveRun(
            start: date,
            startAltitude: altitude,
            distance: alreadyCovered,
            verticalAtStart: accumulator.descent,
            maxSpeed: speed
        )
    }

    private func closeActiveRun(at date: Date, altitude: Double? = nil) {
        guard let run = activeRun else { return }
        activeRun = nil

        guard let start = points.firstIndex(where: { $0.t >= run.start }),
              let end = points.lastIndex(where: { $0.t <= date }),
              start < end,
              var finished = SkiRun.make(number: completedRuns.count + 1, points: points[start...end])
        else { return }

        if let altitude { finished.endAltitude = altitude }

        // Короткие «спуски» — это выкат к подъёмнику или скачок GPS, а не трасса.
        guard finished.vertical >= Tuning.minRunVertical,
              finished.duration >= Tuning.minRunDuration
        else { return }

        completedRuns.append(finished)
    }

    private func distanceInPoints(from date: Date) -> CLLocationDistance {
        guard let startIndex = points.firstIndex(where: { $0.t >= date }), startIndex < points.count - 1
        else { return 0 }
        var total = 0.0
        var previous = points[startIndex]
        for point in points[(startIndex + 1)...] {
            let step = point.distance(to: previous)
            if step >= Tuning.minDistanceStep {
                total += step
                previous = point
            }
        }
        return total
    }

    // MARK: - Название места

    private func resolvePlaceName(from location: CLLocation) {
        guard !didRequestPlaceName else { return }
        didRequestPlaceName = true
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let placemark = placemarks?.first
                self.placeName = placemark?.name
                    ?? placemark?.subLocality
                    ?? placemark?.locality
                    ?? placemark?.administrativeArea
            }
        }
    }
}
