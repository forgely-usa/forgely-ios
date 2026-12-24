import Foundation

enum RESTError: Error, Equatable, LocalizedError {
    case notConfigured
    case unauthorized
    case network(String? = nil)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Cloud accounts are not configured on this build."
        case .unauthorized: return "Your session expired. Sign in again."
        case .network(let detail):
            if let detail, !detail.isEmpty {
                return "Could not reach the server (\(detail)). Your data is still saved on this phone."
            }
            return "Could not reach the server. Your data is still saved on this phone."
        case .server(let message): return message
        }
    }

    var isNetwork: Bool {
        if case .network = self { return true }
        return false
    }

    var networkDetail: String? {
        if case .network(let detail) = self { return detail }
        return nil
    }
}

/// JSONSerialization on Apple platforms often boxes numbers as NSNumber, so
/// `as? Int` / `as? Double` / `as? [Int]` fail even when the payload is valid.
enum JSONValue {
    static func string(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if let n = value as? Double { return n }
        if let n = value as? Int { return Double(n) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    static func int(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? Double { return Int(n) }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    static func bool(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return nil
    }

    static func intArray(_ value: Any?) -> [Int]? {
        if let ints = value as? [Int] { return ints }
        if let numbers = value as? [NSNumber] { return numbers.map(\.intValue) }
        if let any = value as? [Any] {
            let mapped = any.compactMap(int)
            return mapped.count == any.count ? mapped : nil
        }
        return nil
    }

    static func stringArray(_ value: Any?) -> [String]? {
        if let strings = value as? [String] { return strings }
        if let any = value as? [Any] {
            let mapped = any.compactMap { $0 as? String }
            return mapped.count == any.count ? mapped : nil
        }
        return nil
    }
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

    func select(table: String, query: [String: String] = [:], allowAnonymous: Bool = false) async throws -> [[String: Any]] {
        var components = URLComponents(url: config.restBase.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "select", value: query["select"] ?? "*")]
        for (key, value) in query where key != "select" {
            items.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = items
        let request = HTTPRequest(method: "GET", url: components.url!, headers: try await headers(allowAnonymous: allowAnonymous))
        let response = try await send(request, allowAnonymous: allowAnonymous)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not load \(table).") }
        if response.body.isEmpty { return [] }
        guard let rows = (try? JSONSerialization.jsonObject(with: response.body)) as? [[String: Any]] else {
            throw RESTError.server("Could not read \(table).")
        }
        return rows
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

    func insert(table: String, rows: [[String: Any]]) async throws {
        guard !rows.isEmpty else { return }
        let session = try await auth.validSession()
        var headers = auth.restHeaders(accessToken: session.accessToken)
        headers["Prefer"] = "return=minimal"
        let body = try JSONSerialization.data(withJSONObject: rows)
        let request = HTTPRequest(method: "POST", url: config.restBase.appendingPathComponent(table), headers: headers, body: body)
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not save \(table).") }
    }

    /// PostgREST RPC. Username checks and people search can run signed-out with the anon key.
    func rpc(_ name: String, args: [String: Any], allowAnonymous: Bool = false) async throws -> Any {
        let body = try JSONSerialization.data(withJSONObject: args)
        let url = config.restBase.appendingPathComponent("rpc").appendingPathComponent(name)
        let request = HTTPRequest(method: "POST", url: url, headers: try await headers(allowAnonymous: allowAnonymous), body: body)
        let response = try await send(request, allowAnonymous: allowAnonymous)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not run \(name).") }
        if response.body.isEmpty { return NSNull() }
        if let object = try? JSONSerialization.jsonObject(with: response.body, options: [.fragmentsAllowed]) {
            return object
        }
        let raw = String(data: response.body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw == "true" { return true }
        if raw == "false" { return false }
        return NSNull()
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

    func update(table: String, query: [String: String], values: [String: Any]) async throws {
        let session = try await auth.validSession()
        var components = URLComponents(url: config.restBase.appendingPathComponent(table), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var headers = auth.restHeaders(accessToken: session.accessToken)
        headers["Prefer"] = "return=minimal"
        let body = try JSONSerialization.data(withJSONObject: values)
        let request = HTTPRequest(method: "PATCH", url: components.url!, headers: headers, body: body)
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else { throw RESTError.server(text(response.body) ?? "Could not update \(table).") }
    }

    private func headers(allowAnonymous: Bool) async throws -> [String: String] {
        do {
            let session = try await auth.validSession()
            return auth.restHeaders(accessToken: session.accessToken)
        } catch {
            if NetworkFailure.isCancellation(error) { throw error }
            if allowAnonymous {
                return [
                    "apikey": config.anonKey,
                    "Authorization": "Bearer \(config.anonKey)",
                    "Content-Type": "application/json"
                ]
            }
            throw error
        }
    }

    private func send(_ request: HTTPRequest, allowAnonymous: Bool = false) async throws -> HTTPResponse {
        let first: HTTPResponse
        do {
            first = try await transport.send(request)
        } catch {
            throw NetworkFailure.restError(from: error)
        }
        if first.status != 401 { return first }
        if allowAnonymous, auth.session == nil { return first }
        let session = try await auth.refreshIfNeeded(force: true)
        var retry = request
        retry.headers["Authorization"] = "Bearer \(session.accessToken)"
        do {
            return try await transport.send(retry)
        } catch {
            throw NetworkFailure.restError(from: error)
        }
    }

    private func text(_ data: Data) -> String? {
        if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let message = (json["message"] as? String) ?? (json["hint"] as? String) ?? (json["error"] as? String) ?? (json["details"] as? String)
            let code = json["code"] as? String
            if let message, let code, !message.contains(code) {
                return "\(message) (\(code))"
            }
            return message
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
