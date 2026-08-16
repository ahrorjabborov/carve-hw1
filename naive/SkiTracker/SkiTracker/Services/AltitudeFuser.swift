import CoreMotion
import Foundation

/// Высота от GPS шумит на ±10–20 м — по ней невозможно честно посчитать перепад.
/// Барометр (CMAltimeter) даёт точные *относительные* изменения (±0.3 м), но не знает
/// абсолютную высоту. Здесь они склеиваются: относительная высота барометра
/// привязывается к медленно сглаженной высоте GPS.
@MainActor
final class AltitudeFuser {
    private let altimeter = CMAltimeter()
    private var isBarometerRunning = false

    /// Сглаженная GPS-высота (экспоненциальное среднее).
    private var smoothedGPS: Double?
    /// Последнее показание барометра, метры относительно старта.
    private var relativeBaro: Double?
    /// Сдвиг, переводящий относительную высоту барометра в абсолютную.
    private var baroOffset: Double?

    /// Текущая лучшая оценка высоты над уровнем моря, метры.
    private(set) var altitude: Double?
    private(set) var barometerAvailable = false

    /// Вызывается при каждом обновлении барометра — чаще, чем приходит GPS.
    var onUpdate: ((Double) -> Void)?

    func start() {
        guard CMAltimeter.isRelativeAltitudeAvailable(), !isBarometerRunning else { return }
        isBarometerRunning = true
        barometerAvailable = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            MainActor.assumeIsolated {
                self.ingestBarometer(data.relativeAltitude.doubleValue)
            }
        }
    }

    func stop() {
        guard isBarometerRunning else { return }
        altimeter.stopRelativeAltitudeUpdates()
        isBarometerRunning = false
    }

    func reset() {
        smoothedGPS = nil
        relativeBaro = nil
        baroOffset = nil
        altitude = nil
    }

    // MARK: - Вход

    func ingestGPS(altitude raw: Double, verticalAccuracy: Double) {
        // Плохая вертикальная точность — фикс не используем для привязки.
        guard verticalAccuracy > 0, verticalAccuracy < 40 else { return }

        // Чем хуже точность, тем меньше доверия конкретному фиксу.
        let alpha = max(0.05, min(0.3, 6 / verticalAccuracy))
        smoothedGPS = smoothedGPS.map { $0 + alpha * (raw - $0) } ?? raw

        guard let smoothed = smoothedGPS else { return }

        if let baro = relativeBaro {
            if let offset = baroOffset {
                // Медленно подтягиваем привязку к GPS, чтобы компенсировать
                // изменение атмосферного давления в течение дня.
                baroOffset = offset + 0.01 * ((smoothed - baro) - offset)
            } else {
                baroOffset = smoothed - baro
            }
            altitude = baro + (baroOffset ?? 0)
        } else {
            altitude = smoothed
        }
    }

    private func ingestBarometer(_ relative: Double) {
        relativeBaro = relative
        guard let offset = baroOffset else { return }
        let value = relative + offset
        altitude = value
        onUpdate?(value)
    }
}
