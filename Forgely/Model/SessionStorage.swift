import Foundation
#if canImport(Security)
import Security
#endif

struct AuthSession: Codable, Equatable, Hashable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: String
    var email: String?
    /// Name from Apple or Google, used to prefill onboarding.
    var displayName: String? = nil

    var isExpired: Bool { Date() >= expiresAt.addingTimeInterval(-60) }
}

protocol SessionStorage: AnyObject {
    func load() -> AuthSession?
    func save(_ session: AuthSession)
    func clear()
}

final class MemorySessionStorage: SessionStorage {
    private var session: AuthSession?
    func load() -> AuthSession? { session }
    func save(_ session: AuthSession) { self.session = session }
    func clear() { session = nil }
}

final class FileSessionStorage: SessionStorage {
    var fileURL: URL
    init(fileURL: URL) { self.fileURL = fileURL }

    func load() -> AuthSession? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    func save(_ session: AuthSession) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(session) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clear() { try? FileManager.default.removeItem(at: fileURL) }
}

enum SessionStorageFactory {
    static func live() -> SessionStorage {
        #if canImport(Security)
        return KeychainSessionStorage()
        #else
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return FileSessionStorage(fileURL: base.appendingPathComponent("Forgely", isDirectory: true).appendingPathComponent("session.json"))
        #endif
    }
}

#if canImport(Security)
final class KeychainSessionStorage: SessionStorage {
    var service = "com.forgely.app.session"
    var account = "supabase"

    func load() -> AuthSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    func save(_ session: AuthSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        clear()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
#endif
