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
    var sessionKey: String = ""
    var prId: String? = nil
    var prDeltaLb: Double? = nil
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

/// JPEG files next to state.json. Posts and avatars store the filename only.
enum MediaFiles {
    /// Tests point this at a temp folder. The app leaves it nil and uses Application Support.
    nonisolated(unsafe) static var rootOverride: URL?

    static func supportDirectory() -> URL {
        if let rootOverride { return rootOverride }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Forgely", isDirectory: true)
    }

    static func directory() -> URL {
        supportDirectory().appendingPathComponent("images", isDirectory: true)
    }

    static func fileURL(_ name: String) -> URL {
        directory().appendingPathComponent((name as NSString).lastPathComponent)
    }

    static func read(_ name: String) -> Data? {
        try? Data(contentsOf: fileURL(name))
    }

    static func write(_ data: Data, name: String) throws -> String {
        let safe = (name as NSString).lastPathComponent
        guard !safe.isEmpty, safe != ".", safe != ".." else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: directory(), withIntermediateDirectories: true)
        try data.write(to: directory().appendingPathComponent(safe), options: .atomic)
        return safe
    }

    static func delete(_ name: String?) {
        guard let name, !name.isEmpty else { return }
        try? FileManager.default.removeItem(at: fileURL(name))
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: directory())
    }
}

