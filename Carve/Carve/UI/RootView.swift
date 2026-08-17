import SwiftUI
import UIKit

/// Корневой экран: список либо запись, плюс все блокирующие вопросы и сообщения об отказах.
struct RootView: View {
  @State private var model = AppModel()
  @State private var path: [String] = []
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack(path: $path) {
      Group {
        if model.engine.phase == .idle {
          SessionListView(model: model)
            .safeAreaInset(edge: .bottom) { startArea }
        } else {
          RecordingView(model: model)
        }
      }
      .navigationDestination(for: String.self) { id in
        SessionCardView(model: model, recordID: id)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      // Заметка сохраняется принудительно при уходе в фон — иначе последняя секунда
      // ввода терялась бы ровно тогда, когда телефон убирают в карман.
      if phase != .active { model.flushNote() }
    }
    .onChange(of: model.engine.lastFinished?.id) { _, id in
      guard let id else { return }
      path = [id]
      model.engine.acknowledgeFinished()
    }
    // Алерт ровно один. Три `.alert` на одной вью SwiftUI не показывает: выигрывает
    // последний, остальные молча теряются — и человек не узнаёт, что запись встала.
    .alert(prompt?.title ?? "", isPresented: promptBinding) {
      switch prompt {
      case .unfinished:
        // «Продолжить» — единственная часть этого диалога, которая режется по резервному
        // плану; «Закрыть» относится к ядру и остаётся при любом раскладе.
        Button("Продолжить") { model.resumeUnfinished() }
        Button("Закрыть") { model.closeUnfinished() }
      case .brokenStorage:
        Button("Понятно") { model.acknowledgeBrokenStorage() }
      case .interruption:
        Button("Понятно") { model.engine.acknowledgeInterruption() }
      case nil:
        EmptyView()
      }
    } message: {
      Text(promptMessage)
    }
  }

  // MARK: - Единственный алерт

  private enum Prompt {
    case brokenStorage
    case unfinished
    case interruption

    var title: String {
      switch self {
      case .brokenStorage: "Файл записей повреждён"
      case .unfinished: "Найдена незавершённая запись"
      case .interruption: "Запись остановлена"
      }
    }
  }

  /// Порядок важен: сначала состояние хранилища, потом блокирующий вопрос,
  /// и только потом сообщение о прерывании.
  private var prompt: Prompt? {
    if model.storageWasBroken { return .brokenStorage }
    if model.unfinishedID != nil { return .unfinished }
    if model.engine.interruption != nil { return .interruption }
    return nil
  }

  private var promptBinding: Binding<Bool> {
    Binding(get: { prompt != nil }, set: { _ in })
  }

  private var promptMessage: String {
    switch prompt {
    case .brokenStorage:
      "Разобрать sessions.json не удалось. Старая копия сохранена рядом как "
        + "sessions.json.broken, список начат заново. Ничего не стёрто."
    case .unfinished:
      unfinishedDescription
    case .interruption:
      interruptionDescription
    case nil:
      ""
    }
  }

  // MARK: - Старт и разрешения

  @ViewBuilder
  private var startArea: some View {
    VStack(spacing: 12) {
      switch model.location.permission {
      case .denied:
        PermissionNotice(
          text: "Без доступа к геолокации записывать нечего: скорость и перепад высоты "
            + "берутся только из GPS.",
          action: "Открыть Настройки"
        ) {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
        }
      case .reducedAccuracy:
        PermissionNotice(
          text: "Включена приблизительная геолокация. Для скорости и перепада нужна точная — "
            + "приблизительного положения не хватает.",
          action: "Включить точную"
        ) {
          model.location.requestFullAccuracy()
        }
      case .notAsked, .granted:
        EmptyView()
      }

      Button {
        model.engine.start()
      } label: {
        Text("Начать запись")
          .font(.title3.weight(.semibold))
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(!model.canStart)
    }
    .padding()
    .background(.bar)
  }

  // MARK: - Тексты вопросов

  private var unfinishedDescription: String {
    guard let preview = model.unfinishedPreview else {
      return "Приложение закрылось во время записи. Продолжить её или закрыть?"
    }
    let time = SessionFormat.time(preview.startedAt, in: model.unfinishedZone)
    let duration = SessionFormat.duration(preview.durationSec)
    let distance = SessionFormat.distance(preview.descentDistanceM)
    return "Запись от \(time), \(duration), \(distance). Продолжить или закрыть?"
  }

  private var interruptionDescription: String {
    switch model.engine.interruption {
    case .permissionLost:
      "Доступ к геолокации пропал во время записи. Сессия закрыта по последней точке."
    case .diskFailure(let reason):
      "Не удалось записать данные на диск, запись остановлена. \(reason)"
    case .nothingRecorded:
      "Ни одной точки не пришло, поэтому сохранять нечего — запись не создана."
    case .locationFailure(let reason):
      "Сбой геолокации: \(reason) Запись продолжается — следите за статусом GPS."
    case nil:
      ""
    }
  }
}

private struct PermissionNotice: View {
  let text: String
  let action: String
  let handler: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(text)
        .font(.footnote)
        .foregroundStyle(Color.supportingText)
        .fixedSize(horizontal: false, vertical: true)
      Button(action, action: handler)
        .font(.footnote.weight(.semibold))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
