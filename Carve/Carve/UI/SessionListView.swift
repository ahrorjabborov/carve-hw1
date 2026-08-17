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

  /// Своя вёрстка вместо `ContentUnavailableView`: у системной пояснение рисуется
  /// цветом `.secondary`, который не проходит порог контраста 4,5:1 в светлой теме.
  private var emptyState: some View {
    VStack(spacing: 16) {
      Image(systemName: "figure.skiing.downhill")
        .font(.system(size: 52))
        .foregroundStyle(Color.supportingText)
      Text("Записей пока нет")
        .font(.title3.weight(.semibold))
      Text(
        "Carve пишет GPS-трек катания и считает по нему длительность, дистанцию спуска, "
          + "суммарный перепад, максимальную и среднюю скорость."
      )
      .font(.subheadline)
      .foregroundStyle(Color.supportingText)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
    }
    .padding(32)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .foregroundStyle(Color.supportingText)
      if !record.note.isEmpty {
        Text(record.note)
          .font(.footnote)
          .foregroundStyle(Color.supportingText)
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
