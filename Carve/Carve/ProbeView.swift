import CoreLocation
import SwiftUI

/// Временный экран шага 1. Показывает сырые поля `CLLocation` как есть, без округлений
/// и переводов в км/ч: задача — увидеть, что именно отдаёт симулятор.
struct ProbeView: View {
  @State private var model = ProbeModel()

  var body: some View {
    NavigationStack {
      List {
        Section("Разрешение") {
          LabeledContent("Статус", value: statusText)
          LabeledContent("Точность", value: accuracyText)
          if let failure = model.failure {
            LabeledContent("Ошибка", value: failure)
              .foregroundStyle(.red)
          }
        }

        Section("Диапазоны по \(model.samples.count) точкам") {
          if model.ranges.isEmpty {
            Text("Точек пока нет")
              .foregroundStyle(.secondary)
          }
          ForEach(model.ranges, id: \.name) { range in
            LabeledContent(range.name) {
              Text(text(for: range))
                .monospaced()
            }
          }
        }

        Section("Последние точки") {
          ForEach(Array(model.samples.suffix(12).enumerated().reversed()), id: \.offset) { item in
            Text(line(for: item.element))
              .font(.caption2)
              .monospaced()
          }
        }
      }
      .navigationTitle("Разведка GPS")
      // simctl не умеет тапать по экрану, поэтому разведка стартует сама:
      // иначе прогон нельзя провести из терминала и показать вывод командой.
      .task {
        model.requestAuthorization()
        model.start()
      }
      .toolbar {
        ToolbarItemGroup(placement: .bottomBar) {
          Button("Разрешение") { model.requestAuthorization() }
          Button("Точная") { model.requestFullAccuracy() }
          Button(model.isRunning ? "Стоп" : "Старт") {
            if model.isRunning { model.stop() } else { model.start() }
          }
          .buttonStyle(.borderedProminent)
          Button("Сброс") { model.clear() }
        }
      }
    }
  }

  private func text(for range: ProbeModel.FieldRange) -> String {
    let low = f(range.min)
    let high = f(range.max)
    return "\(low) … \(high)  (\(range.distinct) знач.)"
  }

  private func line(for sample: RawSample) -> String {
    let time = sample.t.formatted(date: .omitted, time: .standard)
    return """
      \(time)
      alt \(f(sample.alt)) / ell \(f(sample.ellipsoidalAlt)) / vAcc \(f(sample.vAcc))
      spd \(f(sample.spd)) / spdAcc \(f(sample.spdAcc)) / hAcc \(f(sample.hAcc))
      """
  }

  private func f(_ value: Double) -> String {
    String(format: "%.2f", value)
  }

  private var statusText: String {
    switch model.authorization {
    case .notDetermined: "не запрошено"
    case .restricted: "ограничено"
    case .denied: "запрещено"
    case .authorizedAlways: "всегда"
    case .authorizedWhenInUse: "при использовании"
    @unknown default: "неизвестно"
    }
  }

  private var accuracyText: String {
    switch model.accuracy {
    case .fullAccuracy: "полная"
    case .reducedAccuracy: "приблизительная"
    @unknown default: "неизвестно"
    }
  }
}
