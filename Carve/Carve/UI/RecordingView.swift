import SwiftUI

/// Экран записи: таймер и скорость крупно, остальное мелко. Пока нет первой точки —
/// вместо таймера «Ищем спутники».
struct RecordingView: View {
  @Bindable var model: AppModel
  @State private var confirmingStop = false

  var body: some View {
    VStack(spacing: 24) {
      if model.engine.phase == .waitingForFix {
        searching
      } else {
        headline
        details
      }

      Spacer()
      GPSStatusBadge(quality: model.engine.quality)
      stopButton
    }
    .padding()
    .navigationTitle("Запись")
    .navigationBarBackButtonHidden()
    .confirmationDialog(
      "Остановить запись?",
      isPresented: $confirmingStop,
      titleVisibility: .visible
    ) {
      Button("Остановить", role: .destructive) { model.engine.stop() }
      Button("Продолжить запись", role: .cancel) {}
    } message: {
      Text("Запись будет закрыта и попадёт в список.")
    }
  }

  private var searching: some View {
    VStack(spacing: 16) {
      ProgressView()
      Text("Ищем спутники")
        .font(.title2)
      if model.engine.fixSearchTimedOut {
        Text(
          "Больше двух минут без сигнала. Выйдите на открытое место и проверьте, "
            + "что геолокация включена."
        )
        .font(.footnote)
        .foregroundStyle(Color.supportingText)
        .multilineTextAlignment(.center)
        Button("Отменить старт") { model.engine.cancelWaitingForFix() }
      }
    }
    .frame(maxWidth: .infinity)
  }

  private var headline: some View {
    VStack(spacing: 8) {
      Text(SessionFormat.duration(model.engine.live.elapsedSec))
        .font(.system(size: 64, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .minimumScaleFactor(0.4)
        .lineLimit(1)
      Text(SessionFormat.speed(model.engine.live.currentSpeedMps))
        .font(.system(size: 40, weight: .medium, design: .rounded))
        .monospacedDigit()
        .minimumScaleFactor(0.4)
        .lineLimit(1)
    }
  }

  private var details: some View {
    // Живые числа предварительные: сглаживание запаздывает, финальные считаются
    // заново по всему треку при остановке.
    VStack(spacing: 8) {
      LabeledContent(
        "Дистанция",
        value: SessionFormat.distance(model.engine.live.descentDistanceM)
      )
      LabeledContent("Спуск", value: SessionFormat.descent(model.engine.live.descentM))
      LabeledContent(
        "Максималка",
        value: SessionFormat.speed(model.engine.live.maxSpeedMps)
      )
    }
    .font(.subheadline)
    .foregroundStyle(Color.supportingText)
  }

  private var stopButton: some View {
    Button {
      confirmingStop = true
    } label: {
      Text("Стоп")
        .font(.title3.weight(.semibold))
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.borderedProminent)
    .tint(.red)
    .controlSize(.large)
  }
}

/// Статус GPS. Три состояния различимы и цветом, и текстом — на цвет одного полагаться
/// нельзя ни при дальтонизме, ни в чёрно-белом скриншоте.
struct GPSStatusBadge: View {
  let quality: GPSQuality

  var body: some View {
    Label(text, systemImage: icon)
      .font(.footnote)
      .foregroundStyle(color)
  }

  private var text: String {
    switch quality {
    case .good: "Сигнал в норме"
    case .weak: "Сигнал слабый, часть точек отбрасывается"
    case .noFix: "Фикса нет"
    }
  }

  private var icon: String {
    switch quality {
    case .good: "location.fill"
    case .weak: "location.slash"
    case .noFix: "location.slash.fill"
    }
  }

  private var color: Color {
    switch quality {
    case .good: .green
    case .weak: .orange
    case .noFix: .red
    }
  }
}
