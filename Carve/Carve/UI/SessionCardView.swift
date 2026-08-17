import SwiftUI

/// Карточка записи: пять чисел, время старта и финиша, строка заметки.
/// Трек не читает вообще — числа посчитаны один раз при закрытии сессии и лежат в индексе.
struct SessionCardView: View {
  @Bindable var model: AppModel
  let recordID: String

  @FocusState private var noteFocused: Bool

  private var record: SessionRecord? {
    model.records.first { $0.id == recordID }
  }

  var body: some View {
    Group {
      if let record {
        content(record)
      } else {
        ContentUnavailableView("Запись удалена", systemImage: "trash")
      }
    }
    .navigationTitle(record.map { SessionFormat.date($0.startedAt, in: $0.timeZone) } ?? "")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func content(_ record: SessionRecord) -> some View {
    List {
      Section {
        NumberRow(title: "Длительность", value: SessionFormat.duration(record.durationSec))
        NumberRow(
          title: "Дистанция по спуску",
          value: SessionFormat.distance(record.descentDistanceM)
        )
        NumberRow(title: "Суммарный спуск", value: SessionFormat.descent(record.descentM))
        NumberRow(
          title: "Максимальная скорость",
          value: SessionFormat.speed(record.maxSpeedMps)
        )
        NumberRow(title: "Средняя скорость", value: SessionFormat.speed(record.avgSpeedMps))
      }

      Section("Время") {
        // Пояс — тот, что был зафиксирован на старте: человек, вернувшийся домой,
        // видит те же цифры, что видел на горе.
        NumberRow(title: "Старт", value: SessionFormat.time(record.startedAt, in: record.timeZone))
        NumberRow(title: "Финиш", value: SessionFormat.time(record.endedAt, in: record.timeZone))
      }

      Section("Заметка") {
        TextField(
          "Одной строкой",
          text: Binding(
            get: { record.note },
            set: { model.updateNote($0, for: record.id) }
          )
        )
        .focused($noteFocused)
        .submitLabel(.done)
        .onSubmit { model.flushNote() }
      }
    }
  }
}

private struct NumberRow: View {
  let title: String
  let value: String

  var body: some View {
    // LabeledContent сам переносит значение под заголовок на крупном шрифте,
    // поэтому на Accessibility XL ничего не наезжает.
    LabeledContent(title, value: value)
      .font(.body)
  }
}
