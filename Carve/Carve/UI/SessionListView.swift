import SwiftUI

/// Список записей и пустое состояние. Онбординга нет — пустое состояние его заменяет.
struct SessionListView: View {
  @Bindable var model: AppModel

  var body: some View {
    Group {
      if model.records.isEmpty {
        emptyState
      } else {
        list
      }
    }
    .navigationTitle("Carve")
  }

  private var emptyState: some View {
    ContentUnavailableView {
      Label("Записей пока нет", systemImage: "figure.skiing.downhill")
    } description: {
      Text(
        "Carve пишет GPS-трек катания и считает по нему длительность, дистанцию спуска, "
          + "суммарный перепад, максимальную и среднюю скорость."
      )
    }
  }

  private var list: some View {
    List {
      ForEach(model.records) { record in
        NavigationLink(value: record.id) {
          SessionRow(record: record)
        }
      }
      .onDelete { offsets in
        // Свайп удаляет запись вместе с файлом её трека.
        for index in offsets { model.delete(model.records[index]) }
      }
    }
  }
}

/// Строка списка: дата, длительность, дистанция, суммарный спуск. Итогов за период
/// в списке нет — они в нецелях.
struct SessionRow: View {
  let record: SessionRecord

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(SessionFormat.date(record.startedAt, in: record.timeZone))
        .font(.headline)
      Text(summary)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if !record.note.isEmpty {
        Text(record.note)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .padding(.vertical, 2)
  }

  private var summary: String {
    let duration = SessionFormat.duration(record.durationSec)
    let distance = SessionFormat.distance(record.descentDistanceM)
    let descent = SessionFormat.descent(record.descentM)
    return "\(duration) · \(distance) · ↓\(descent)"
  }
}
