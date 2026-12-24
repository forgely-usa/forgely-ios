import Foundation

/// Uploads and downloads feed photos through the Supabase Storage API.
final class SupabaseStorageClient: @unchecked Sendable {
    let config: SupabaseConfig
    let transport: HTTPTransport
    let auth: SupabaseAuthClient

    init(config: SupabaseConfig, transport: HTTPTransport, auth: SupabaseAuthClient) {
        self.config = config
        self.transport = transport
        self.auth = auth
    }

    func uploadJPEG(path: String, data: Data) async throws {
        let session = try await auth.validSession()
        let url = PostPhotos.authenticatedObjectURL(base: config.url, path: path)
        var headers = auth.restHeaders(accessToken: session.accessToken)
        headers["Content-Type"] = "image/jpeg"
        headers["x-upsert"] = "true"
        let request = HTTPRequest(method: "POST", url: url, headers: headers, body: data)
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else {
            throw RESTError.server(Self.message(response.body) ?? "Could not upload the photo.")
        }
    }

    func download(path: String) async throws -> Data {
        if let data = try? await download(url: PostPhotos.publicObjectURL(base: config.url, path: path), authenticated: false), !data.isEmpty {
            return data
        }
        return try await download(url: PostPhotos.authenticatedObjectURL(base: config.url, path: path), authenticated: true)
    }

    func delete(path: String) async throws {
        let session = try await auth.validSession()
        let url = PostPhotos.authenticatedObjectURL(base: config.url, path: path)
        let request = HTTPRequest(method: "DELETE", url: url, headers: auth.restHeaders(accessToken: session.accessToken))
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        if response.status == 404 { return }
        guard response.isSuccess else {
            throw RESTError.server(Self.message(response.body) ?? "Could not delete the photo.")
        }
    }

    private func download(url: URL, authenticated: Bool) async throws -> Data {
        var headers: [String: String] = [
            "apikey": config.anonKey
        ]
        if authenticated {
            let session = try await auth.validSession()
            headers["Authorization"] = "Bearer \(session.accessToken)"
        } else {
            headers["Authorization"] = "Bearer \(config.anonKey)"
        }
        let request = HTTPRequest(method: "GET", url: url, headers: headers)
        let response = try await send(request)
        if response.status == 401 { throw RESTError.unauthorized }
        guard response.isSuccess else {
            throw RESTError.server(Self.message(response.body) ?? "Could not load the photo.")
        }
        return response.body
    }

    private func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            return try await transport.send(request)
        } catch {
            throw NetworkFailure.restError(from: error)
        }
    }

    private static func message(_ data: Data) -> String? {
        if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return (json["message"] as? String) ?? (json["error"] as? String) ?? (json["statusCode"] as? String)
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? raw : nil
    }
}
