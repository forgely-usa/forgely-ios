import Foundation

struct Celebration: Identifiable, Hashable {
    enum Tone { case pr, done }
    var id = UUID()
    var tone: Tone
    var kicker: String
    var title: String
    var exercise: String
    var big: String
    var sub: String
    var post: FeedPost
}

/// Reads and writes AppState as JSON in Application Support. No backend.
struct StatePersistence {
    var fileURL: URL

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Forgely", isDirectory: true).appendingPathComponent("state.json")
    }

    func load() -> AppState {
        guard let data = try? Data(contentsOf: fileURL) else { return AppState() }
        return StatePersistence.decode(data) ?? AppState()
    }

    static func decode(_ data: Data) -> AppState? {
        guard let state = try? JSONDecoder().decode(AppState.self, from: data), state.version == 1 else { return nil }
        return state
    }

    func save(_ state: AppState) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(state).write(to: fileURL, options: .atomic)
    }

    func clear() { try? FileManager.default.removeItem(at: fileURL) }
}

