import Foundation

/// Public client configuration. Values come from Info.plist or the process
/// environment. Empty, missing, or `$(...)` placeholders mean local-only mode.
struct SupabaseConfig: Equatable, Sendable {
    var url: URL
    var anonKey: String
    var callbackURL: URL

    var authBase: URL { url.appendingPathComponent("auth/v1") }
    var restBase: URL { url.appendingPathComponent("rest/v1") }

    static let defaultCallback = "forgely://auth-callback"

    static func load(
        info: [String: Any] = Bundle.main.infoDictionary ?? [:],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> SupabaseConfig? {
        let urlString = firstUsable(
            environment["SUPABASE_URL"],
            info["SUPABASE_URL"] as? String
        )
        let key = firstUsable(
            environment["SUPABASE_ANON_KEY"],
            info["SUPABASE_ANON_KEY"] as? String
        )
        let callback = firstUsable(
            environment["FORGELY_AUTH_CALLBACK"],
            info["FORGELY_AUTH_CALLBACK"] as? String,
            defaultCallback
        ) ?? defaultCallback
        guard let urlString, let key, let url = URL(string: urlString), url.scheme == "https" || url.scheme == "http" else {
            return nil
        }
        guard let callbackURL = URL(string: callback) else { return nil }
        return SupabaseConfig(url: url, anonKey: key, callbackURL: callbackURL)
    }

    static func isConfigured(
        info: [String: Any] = Bundle.main.infoDictionary ?? [:],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        load(info: info, environment: environment) != nil
    }

    private static func firstUsable(_ values: String?...) -> String? {
        for raw in values {
            guard let raw else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("$(") { continue }
            if trimmed.contains("YOUR_") { continue }
            return trimmed
        }
        return nil
    }
}
