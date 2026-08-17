import Foundation

/// Хранилище на файлах: индекс итогов `sessions.json` и треки `tracks/<id>.jsonl`.
/// Ни SwiftData, ни Core Data, ни `UserDefaults` — так решено в `SPEC.md`.
final class SessionStore {
  enum StoreError: LocalizedError, Equatable {
    case cannotCreateTrackFile(String)
    case writeFailed(String)

    var errorDescription: String? {
      switch self {
      case .cannotCreateTrackFile(let id):
        "Не удалось создать файл трека для записи \(id)."
      case .writeFailed(let reason):
        "Не удалось записать данные на диск: \(reason)"
      }
    }
  }

  let root: URL

  /// Индекс не разобрался и был отложен в `.broken`. Человеку про это надо сказать честно:
  /// данные не восстановлены, но и не стёрты.
  private(set) var didRecoverBrokenIndex = false

  private let fileManager = FileManager.default

  var indexURL: URL { root.appending(path: "sessions.json") }
  var brokenIndexURL: URL { root.appending(path: "sessions.json.broken") }
  var tracksDirectoryURL: URL { root.appending(path: "tracks") }

  func trackURL(for id: String) -> URL {
    tracksDirectoryURL.appending(path: "\(id).jsonl")
  }

  init(root: URL) {
    self.root = root
  }

  static func inAppContainer() -> SessionStore {
    SessionStore(root: URL.documentsDirectory)
  }

  // MARK: - Индекс

  func loadIndex() throws -> [SessionRecord] {
    guard fileManager.fileExists(atPath: indexURL.path()) else { return [] }
    let data = try Data(contentsOf: indexURL)
    do {
      return try JSONDecoder().decode([SessionRecord].self, from: data)
    } catch {
      // Не стираем и не пытаемся чинить: откладываем рядом и стартуем с пустого списка.
      try? fileManager.removeItem(at: brokenIndexURL)
      try fileManager.moveItem(at: indexURL, to: brokenIndexURL)
      didRecoverBrokenIndex = true
      return []
    }
  }

  /// Перезапись индекса. `.atomic` — это и есть «временный файл и переименование»
  /// из `SPEC.md`: половины файла на диске не окажется никогда.
  func save(_ records: [SessionRecord]) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(records)
    do {
      try data.write(to: indexURL, options: .atomic)
    } catch {
      throw StoreError.writeFailed(error.localizedDescription)
    }
  }

  // MARK: - Треки

  /// Открывает файл трека на дозапись. Файл создаётся здесь, а вызывается это по приходу
  /// первой точки — не по нажатию «старт». Иначе старт без фикса оставлял бы пустые
  /// «незавершённые записи», которые потом нечего продолжать.
  func openTrack(id: String, timeZone: TimeZone) throws -> TrackWriter {
    try fileManager.createDirectory(at: tracksDirectoryURL, withIntermediateDirectories: true)
    let url = trackURL(for: id)
    if !fileManager.fileExists(atPath: url.path()) {
      guard fileManager.createFile(atPath: url.path(), contents: nil) else {
        throw StoreError.cannotCreateTrackFile(id)
      }
    }
    return try TrackWriter(url: url, timeZone: timeZone)
  }

  /// Точки отдаются по одной. Возвращать массив нельзя: трёхчасовая сессия — это больше
  /// десяти тысяч точек, а держать в памяти положено агрегаты.
  func forEachPoint(inTrack id: String, _ body: (TrackPoint) throws -> Void) throws {
    let url = trackURL(for: id)
    guard fileManager.fileExists(atPath: url.path()) else { return }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }

    let decoder = JSONDecoder()
    var remainder = Data()
    while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
      remainder.append(chunk)
      while let newline = remainder.firstIndex(of: 0x0A) {
        let line = remainder[remainder.startIndex..<newline]
        remainder = remainder[remainder.index(after: newline)...]
        guard !line.isEmpty, let point = try? decoder.decode(TrackPoint.self, from: line) else {
          continue
        }
        try body(point)
      }
    }
    // Хвост без перевода строки — та самая «максимум последняя строка», которая может быть
    // битой после убийства процесса. Если разбирается — берём, если нет — молча пропускаем.
    if !remainder.isEmpty, let point = try? decoder.decode(TrackPoint.self, from: remainder) {
      try body(point)
    }
  }

  /// Пояс незавершённой записи. Отдельного поля под него нет и не должно быть: смещение
  /// уже лежит в метке первой точки трека, оттуда и берём.
  func trackTimeZone(id: String) throws -> TimeZone? {
    let url = trackURL(for: id)
    guard fileManager.fileExists(atPath: url.path()) else { return nil }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    guard let head = try handle.read(upToCount: 4096), let newline = head.firstIndex(of: 0x0A)
    else { return nil }

    struct Head: Decodable { let t: String }
    guard let parsed = try? JSONDecoder().decode(Head.self, from: head[..<newline]) else {
      return nil
    }
    return try? ISO8601Offset.parse(parsed.t).zone
  }

  // MARK: - Удаление

  /// Строго в этом порядке: сначала файл трека, потом строка индекса. При обрыве посередине
  /// останется запись без трека — она видна и корректна, потому что числа хранятся.
  /// Обратный порядок оставил бы трек-сироту, и приложение предложило бы продолжить
  /// только что удалённую запись.
  func delete(id: String, from records: [SessionRecord]) throws -> [SessionRecord] {
    let url = trackURL(for: id)
    if fileManager.fileExists(atPath: url.path()) {
      try fileManager.removeItem(at: url)
    }
    let remaining = records.filter { $0.id != id }
    try save(remaining)
    return remaining
  }

  // MARK: - Незавершённая запись

  /// Незавершённая запись опознаётся по треку, у которого нет итога в индексе.
  /// Таких по построению не больше одной: пока на вопрос о ней не ответили, новую
  /// запись начать нельзя.
  func unfinishedTrackID(records: [SessionRecord]) throws -> String? {
    guard fileManager.fileExists(atPath: tracksDirectoryURL.path()) else { return nil }
    let known = Set(records.map(\.id))
    let files = try fileManager.contentsOfDirectory(atPath: tracksDirectoryURL.path())
    return
      files
      .filter { $0.hasSuffix(".jsonl") }
      .map { String($0.dropLast(6)) }
      .filter { !known.contains($0) }
      .sorted()  // идентификатор начинается с метки времени, так что это сортировка по дате
      .last
  }
}

/// Открытый на дозапись файл трека. Держит дескриптор открытым, чтобы на каждую точку
/// приходился ровно один вызов записи — на этом стоит обещание «битой будет максимум
/// последняя строка». Буферизация в приложении теряла бы весь буфер целиком.
final class TrackWriter {
  let url: URL

  private let handle: FileHandle
  private let encoder: JSONEncoder

  init(url: URL, timeZone: TimeZone) throws {
    self.url = url
    handle = try FileHandle(forWritingTo: url)
    try handle.seekToEnd()

    encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    encoder.userInfo[.sessionTimeZone] = timeZone
  }

  func append(_ point: TrackPoint) throws {
    var data = try encoder.encode(point)
    data.append(0x0A)
    do {
      try handle.write(contentsOf: data)
    } catch {
      // Ошибку не глотаем: человек не должен кататься с иллюзией, что всё пишется.
      throw SessionStore.StoreError.writeFailed(error.localizedDescription)
    }
  }

  func close() {
    // `fsync` не делаем осознанно: при убийстве процесса данные уже у ядра и переживут его.
    // Гарантий при внезапном отключении питания мы не даём и не обещали.
    try? handle.close()
  }
}
