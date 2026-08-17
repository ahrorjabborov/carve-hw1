import Foundation

/// Состояние приложения целиком: список записей, найденная незавершённая запись,
/// повреждение хранилища и движок записи. Один владелец на всё — сущностей и так
/// ровно столько, сколько описано в спеке.
@MainActor
@Observable
final class AppModel {
  private(set) var records: [SessionRecord] = []
  /// `sessions.json` не разобрался: битая копия отложена рядом, список стартует пустым.
  private(set) var storageWasBroken = false
  /// Трек без итога в индексе. Пока на вопрос о нём не ответили, новую запись начать нельзя.
  private(set) var unfinishedID: String?
  /// Итоги незавершённой записи «как есть» — чтобы вопрос был не абстрактным,
  /// а «запись от 14:32, 40 минут, 12 км».
  private(set) var unfinishedPreview: SessionSummary?
  private(set) var unfinishedZone = TimeZone.current
  private(set) var failure: String?

  let store: SessionStore
  let location: any LocationSource
  let engine: RecordingEngine

  private var noteSaveTask: Task<Void, Never>?
  private var brokenStorageAcknowledged = false

  init(store: SessionStore = .inAppContainer(), location: (any LocationSource)? = nil) {
    self.store = store
    let source = location ?? LocationService()
    self.location = source
    engine = RecordingEngine(store: store, location: source)

    engine.onIndexChanged = { [weak self] in self?.reload() }
    reload()
  }

  /// Пока на вопрос о незавершённой записи не ответили, новую начать нельзя — поэтому
  /// незавершённая всегда ровно одна. При `.notAsked` старт разрешён: именно нажатие
  /// «старт» и вызывает системный запрос разрешения.
  var canStart: Bool {
    guard unfinishedID == nil else { return false }
    switch location.permission {
    case .notAsked, .granted: return true
    case .denied, .reducedAccuracy: return false
    }
  }

  func acknowledgeBrokenStorage() {
    brokenStorageAcknowledged = true
    storageWasBroken = false
  }

  func reload() {
    do {
      let loaded = try store.loadIndex()
      records = loaded.sorted { $0.startedAt > $1.startedAt }
      storageWasBroken = store.didRecoverBrokenIndex && !brokenStorageAcknowledged
      unfinishedID = try store.unfinishedTrackID(records: loaded)
      reloadUnfinishedPreview()
    } catch {
      failure = error.localizedDescription
    }
  }

  private func reloadUnfinishedPreview() {
    guard let id = unfinishedID else {
      unfinishedPreview = nil
      return
    }
    do {
      var calculator = DescentCalculator()
      try store.forEachPoint(inTrack: id) { calculator.consume($0) }
      unfinishedPreview = calculator.finish()
      unfinishedZone = try store.trackTimeZone(id: id) ?? .current
    } catch {
      unfinishedPreview = nil
    }
  }

  func delete(_ record: SessionRecord) {
    do {
      _ = try store.delete(id: record.id, from: try store.loadIndex())
      reload()
    } catch {
      failure = error.localizedDescription
    }
  }

  func closeUnfinished() {
    guard let id = unfinishedID else { return }
    engine.closeUnfinished(id: id)
    reload()
  }

  /// Ветка «Продолжить». Режется по резервному плану целиком — вместе с кнопкой в диалоге
  /// и `RecordingEngine.resumeUnfinished`, ядра это не затрагивает.
  func resumeUnfinished() {
    guard let id = unfinishedID else { return }
    engine.resumeUnfinished(id: id)
    // Запись снова в работе, поэтому вопрос снимается: трек перестаёт быть сиротой
    // не в момент ответа, а в момент, когда его закроют.
    unfinishedID = nil
    unfinishedPreview = nil
  }

  // MARK: - Заметка

  /// Заметка сохраняется по мере ввода с задержкой в секунду: писать индекс на каждую
  /// букву — это перезапись всего файла на каждое нажатие.
  func updateNote(_ text: String, for id: String) {
    guard let index = records.firstIndex(where: { $0.id == id }) else { return }
    records[index].note = text

    noteSaveTask?.cancel()
    noteSaveTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
      self?.flushNote()
    }
  }

  /// Принудительное сохранение — при уходе приложения в фон. Иначе последняя секунда
  /// ввода терялась бы ровно в тот момент, когда человек убирает телефон в карман.
  func flushNote() {
    noteSaveTask?.cancel()
    noteSaveTask = nil
    do {
      let stored = try store.loadIndex()
      let merged = stored.map { record -> SessionRecord in
        guard let edited = records.first(where: { $0.id == record.id }) else { return record }
        var updated = record
        updated.note = edited.note
        return updated
      }
      try store.save(merged)
    } catch {
      failure = error.localizedDescription
    }
  }

  func dismissFailure() {
    failure = nil
  }
}
