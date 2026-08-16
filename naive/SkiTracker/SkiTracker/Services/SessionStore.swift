import Foundation
import Observation

/// Хранит сессии как отдельные JSON-файлы в Documents/Sessions —
/// так автосохранение активной записи не переписывает весь архив.
@MainActor
@Observable
final class SessionStore {
    private(set) var sessions: [SkiSession] = []

    private let directory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sessions", isDirectory: true)
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Агрегаты для экрана истории

    var totalVertical: Double { sessions.reduce(0) { $0 + $1.verticalDrop } }
    var totalDistance: Double { sessions.reduce(0) { $0 + $1.descentDistance } }
    var totalRuns: Int { sessions.reduce(0) { $0 + $1.runs.count } }
    var bestSpeed: Double { sessions.map(\.maxSpeed).max() ?? 0 }

    // MARK: - Операции

    func load() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []

        sessions = urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(SkiSession.self, from: data)
            }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func save(_ session: SkiSession) {
        do {
            let data = try encoder.encode(session)
            try data.write(to: url(for: session.id), options: .atomic)
        } catch {
            print("SessionStore: не удалось сохранить сессию — \(error)")
        }

        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
            sessions.sort { $0.startedAt > $1.startedAt }
        }
    }

    func delete(_ session: SkiSession) {
        try? FileManager.default.removeItem(at: url(for: session.id))
        sessions.removeAll { $0.id == session.id }
    }

    func delete(at offsets: IndexSet) {
        for index in offsets {
            delete(sessions[index])
        }
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }
}
