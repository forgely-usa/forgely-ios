import Foundation

enum RESTError: Error, Equatable {
    case notConfigured
    case unauthorized
    case network
    case server(String)
}

/// Minimal PostgREST client. Upserts use `Prefer: resolution=merge-duplicates`.
final class SupabaseRESTClient: @unchecked Sendable {
    let config: SupabaseConfig
    let transport: HTTPTransport
    let auth: SupabaseAuthClient

    init(config: SupabaseConfig, transport: HTTPTransport, auth: SupabaseAuthClient) {
        self.config = config
        self.transport = transport
        self.auth = auth
    }

    func select(table: String, query: [String: String] = [:]) async throws -> [[String: Any]] {
        let session = try await auth.validSession()
        var components = URLComponents(url: config.restBase.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "select", value: query["select"] ?? "*")]
        for (key, value) in query where key != "select" {
            items.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = items
        let request = HTTPRequest(method: "GET", url: components.url!, headers: auth.restHeaders(accessToken: session.accessToken))
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not load \(table).") }
        return (try? JSONSerialization.jsonObject(with: response.body)) as? [[String: Any]] ?? []
    }

    func upsert(table: String, rows: [[String: Any]], onConflict: String) async throws {
        guard !rows.isEmpty else { return }
        let session = try await auth.validSession()
        var components = URLComponents(url: config.restBase.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "on_conflict", value: onConflict)]
        var headers = auth.restHeaders(accessToken: session.accessToken)
        headers["Prefer"] = "resolution=merge-duplicates,return=minimal"
        let body = try JSONSerialization.data(withJSONObject: rows)
        let request = HTTPRequest(method: "POST", url: components.url!, headers: headers, body: body)
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not save \(table).") }
    }

    func delete(table: String, query: [String: String]) async throws {
        let session = try await auth.validSession()
        var components = URLComponents(url: config.restBase.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var headers = auth.restHeaders(accessToken: session.accessToken)
        headers["Prefer"] = "return=minimal"
        let request = HTTPRequest(method: "DELETE", url: components.url!, headers: headers)
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not delete from \(table).") }
    }

    private func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let first: HTTPResponse
        do {
            first = try await transport.send(request)
        } catch {
            throw RESTError.network
        }
        if first.status != 401 { return first }
        let session = try await auth.refreshIfNeeded(force: true)
        var retry = request
        retry.headers["Authorization"] = "Bearer \(session.accessToken)"
        do {
            return try await transport.send(retry)
        } catch {
            throw RESTError.network
        }
    }

    private func text(_ data: Data) -> String? {
        if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return (json["message"] as? String) ?? (json["hint"] as? String) ?? (json["error"] as? String)
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? raw : nil
    }
}

enum ISO8601Stamp {
    static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static let fallback: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func string(fromMs ms: Double) -> String {
        formatter.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    static func ms(from value: Any?) -> Double {
        if let n = value as? Double { return n > 10_000_000_000 ? n : n * 1000 }
        if let n = value as? Int { return Double(n) }
        if let s = value as? String {
            if let date = formatter.date(from: s) ?? fallback.date(from: s) {
                return date.timeIntervalSince1970 * 1000
            }
        }
        return 0
    }
}
