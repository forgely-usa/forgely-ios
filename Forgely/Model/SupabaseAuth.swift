import Foundation

enum AuthClientError: Error, Equatable, LocalizedError {
    case notConfigured
    case invalidEmail
    case weakPassword
    case invalidCredentials
    case emailNotConfirmed
    case emailTaken
    case network(String? = nil)
    case server(String)
    case missingSession
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Cloud accounts are not configured on this build."
        case .invalidEmail: return "Enter a valid email address."
        case .weakPassword: return "Use a password with at least 8 characters."
        case .invalidCredentials: return "Email or password is incorrect."
        case .emailNotConfirmed: return "Confirm your email, then sign in. Check your inbox for the link."
        case .emailTaken: return "An account with that email already exists. Sign in instead."
        case .network(let detail):
            if let detail, !detail.isEmpty {
                return "Could not reach the server (\(detail)). Your data is still saved on this phone."
            }
            return "Could not reach the server. Your data is still saved on this phone."
        case .server(let message): return message
        case .missingSession: return "Sign in to continue."
        case .cancelled: return "Sign in was cancelled."
        }
    }

    var isNetwork: Bool {
        if case .network = self { return true }
        return false
    }
}

enum SignUpOutcome: Equatable {
    case signedIn(AuthSession)
    case confirmEmail(String)
}

/// URLSession-based GoTrue client. Tests inject `MockHTTPTransport`.
final class SupabaseAuthClient: @unchecked Sendable {
    let config: SupabaseConfig
    let transport: HTTPTransport
    let storage: SessionStorage

    init(config: SupabaseConfig, transport: HTTPTransport, storage: SessionStorage) {
        self.config = config
        self.transport = transport
        self.storage = storage
    }

    var session: AuthSession? { storage.load() }

    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        let email = try validatedEmail(email)
        try validatedPassword(password)
        let body: [String: Any] = ["email": email, "password": password]
        let json = try await postAuth(path: "signup", query: [:], body: body)
        if let session = parseSession(json) {
            storage.save(session)
            return .signedIn(session)
        }
        if json["user"] != nil || json["id"] != nil {
            return .confirmEmail(email)
        }
        throw AuthClientError.server(message(from: json) ?? "Could not create the account.")
    }

    func signIn(email: String, password: String) async throws -> AuthSession {
        let email = try validatedEmail(email)
        guard !password.isEmpty else { throw AuthClientError.invalidCredentials }
        let json = try await postAuth(
            path: "token",
            query: ["grant_type": "password"],
            body: ["email": email, "password": password]
        )
        guard let session = parseSession(json) else {
            throw mapAuthError(json, fallback: .invalidCredentials)
        }
        storage.save(session)
        return session
    }

    func signInWithApple(idToken: String, nonce: String) async throws -> AuthSession {
        let json = try await postAuth(
            path: "token",
            query: ["grant_type": "id_token"],
            body: ["provider": "apple", "id_token": idToken, "nonce": nonce]
        )
        guard let session = parseSession(json) else {
            throw mapAuthError(json, fallback: .server("Apple sign-in failed."))
        }
        storage.save(session)
        return session
    }

    func googleAuthorizeURL(pkce: PKCE.Pair) -> URL {
        var components = URLComponents(url: config.authBase.appendingPathComponent("authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "provider", value: "google"),
            URLQueryItem(name: "scopes", value: "openid email profile"),
            URLQueryItem(name: "redirect_to", value: config.callbackURL.absoluteString),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
            URLQueryItem(name: "apikey", value: config.anonKey)
        ]
        return components.url!
    }

    func exchangePKCE(code: String, verifier: String) async throws -> AuthSession {
        let json = try await postAuth(
            path: "token",
            query: ["grant_type": "pkce"],
            body: ["auth_code": code, "code_verifier": verifier]
        )
        guard let session = parseSession(json) else {
            throw mapAuthError(json, fallback: .server("Google sign-in failed."))
        }
        storage.save(session)
        return session
    }

    func refreshIfNeeded(force: Bool = false) async throws -> AuthSession {
        guard var current = storage.load() else { throw AuthClientError.missingSession }
        if !force && !current.isExpired { return current }
        let json = try await postAuth(
            path: "token",
            query: ["grant_type": "refresh_token"],
            body: ["refresh_token": current.refreshToken]
        )
        guard var session = parseSession(json) else {
            storage.clear()
            throw mapAuthError(json, fallback: .missingSession)
        }
        if (session.displayName ?? "").isEmpty { session.displayName = current.displayName }
        current = session
        storage.save(session)
        return session
    }

    func validSession() async throws -> AuthSession {
        try await refreshIfNeeded()
    }

    func signOut() async {
        if let session = storage.load() {
            _ = try? await postAuth(path: "logout", query: ["scope": "local"], body: [:], accessToken: session.accessToken)
        }
        storage.clear()
    }

    func deleteAccount() async throws {
        let session = try await validSession()
        var request = HTTPRequest(
            method: "POST",
            url: config.restBase.appendingPathComponent("rpc/delete_own_account"),
            headers: restHeaders(accessToken: session.accessToken),
            body: Data("{}".utf8)
        )
        request.headers["Prefer"] = "return=minimal"
        let response = try await send(request, retryOn401: true)
        if response.status == 401 { throw AuthClientError.missingSession }
        if !response.isSuccess && response.status != 204 {
            throw AuthClientError.server(message(from: decodeJSON(response.body)) ?? "Could not delete the account.")
        }
        storage.clear()
    }

    // MARK: - Internals

    private func postAuth(path: String, query: [String: String], body: [String: Any], accessToken: String? = nil) async throws -> [String: Any] {
        var components = URLComponents(url: config.authBase.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        let data = try JSONSerialization.data(withJSONObject: body)
        // Publishable keys (`sb_publishable_...`) are not JWTs. Unauthenticated GoTrue
        // calls send only `apikey`. `Authorization: Bearer` is reserved for a user access token.
        var headers = [
            "apikey": config.anonKey,
            "Content-Type": "application/json"
        ]
        if let accessToken {
            headers["Authorization"] = "Bearer \(accessToken)"
        }
        let request = HTTPRequest(method: "POST", url: components.url!, headers: headers, body: data)
        let response: HTTPResponse
        do {
            response = try await transport.send(request)
        } catch {
            throw NetworkFailure.authError(from: error)
        }
        let json = decodeJSON(response.body)
        if response.status == 401 && path != "token" {
            throw AuthClientError.missingSession
        }
        if !response.isSuccess {
            throw mapAuthError(json, fallback: .server(message(from: json) ?? "Request failed (\(response.status))."))
        }
        return json
    }

    private func send(_ request: HTTPRequest, retryOn401: Bool) async throws -> HTTPResponse {
        let response: HTTPResponse
        do {
            response = try await transport.send(request)
        } catch {
            throw NetworkFailure.authError(from: error)
        }
        if response.status == 401 && retryOn401 {
            let refreshed = try await refreshIfNeeded(force: true)
            var retry = request
            retry.headers["Authorization"] = "Bearer \(refreshed.accessToken)"
            do {
                return try await transport.send(retry)
            } catch {
                throw NetworkFailure.authError(from: error)
            }
        }
        return response
    }

    func restHeaders(accessToken: String) -> [String: String] {
        [
            "apikey": config.anonKey,
            "Authorization": "Bearer \(accessToken)",
            "Content-Type": "application/json"
        ]
    }

    private func parseSession(_ json: [String: Any]) -> AuthSession? {
        guard let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String else { return nil }
        let expiresIn = (json["expires_in"] as? Double) ?? (json["expires_in"] as? Int).map(Double.init) ?? 3600
        let expiresAt: Date
        if let epoch = json["expires_at"] as? Double {
            expiresAt = Date(timeIntervalSince1970: epoch)
        } else if let epoch = json["expires_at"] as? Int {
            expiresAt = Date(timeIntervalSince1970: Double(epoch))
        } else {
            expiresAt = Date().addingTimeInterval(expiresIn)
        }
        let user = json["user"] as? [String: Any]
        let userId = SocialID.normalize((user?["id"] as? String) ?? (json["user_id"] as? String) ?? "")
        let email = user?["email"] as? String
        guard !userId.isEmpty else { return nil }
        return AuthSession(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: expiresAt,
            userId: userId,
            email: email,
            displayName: Self.providerName(from: user)
        )
    }

    /// Pulls a display name out of GoTrue `user_metadata` (Google, Apple, email).
    static func providerName(from user: [String: Any]?) -> String? {
        let metadata = user?["user_metadata"] as? [String: Any]
        let candidates: [String?] = [
            metadata?["full_name"] as? String,
            metadata?["name"] as? String,
            [metadata?["given_name"] as? String, metadata?["family_name"] as? String]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " "),
            user?["full_name"] as? String
        ]
        for candidate in candidates {
            let trimmed = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    private func decodeJSON(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func message(from json: [String: Any]) -> String? {
        (json["msg"] as? String)
            ?? (json["message"] as? String)
            ?? (json["error_description"] as? String)
            ?? (json["error"] as? String)
    }

    private func mapAuthError(_ json: [String: Any], fallback: AuthClientError) -> AuthClientError {
        let code = ((json["error_code"] as? String) ?? (json["error"] as? String) ?? "").lowercased()
        let text = (message(from: json) ?? "").lowercased()
        if code.contains("invalid_credentials") || text.contains("invalid login") { return .invalidCredentials }
        if code.contains("email_not_confirmed") || text.contains("email not confirmed") { return .emailNotConfirmed }
        if code.contains("user_already_exists") || text.contains("already registered") { return .emailTaken }
        if text.contains("password") && text.contains("least") { return .weakPassword }
        if let message = message(from: json), !message.isEmpty { return .server(message) }
        return fallback
    }

    private func validatedEmail(_ email: String) throws -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.contains("@"), trimmed.contains("."), trimmed.count >= 5 else { throw AuthClientError.invalidEmail }
        return trimmed
    }

    private func validatedPassword(_ password: String) throws {
        guard password.count >= 8 else { throw AuthClientError.weakPassword }
    }
}

enum AuthCallback {
    /// Pulls `code` (or an error) out of `forgely://auth-callback?...`.
    static func parse(_ url: URL) -> Result<String, AuthClientError> {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error_description" || $0.name == "error" })?.value, !error.isEmpty {
            return .failure(.server(error))
        }
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty {
            return .success(code)
        }
        // Some providers put the query on the fragment.
        if let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment {
            let fake = URL(string: "forgely://auth-callback?\(fragment)")
            if let fake { return parse(fake) }
        }
        return .failure(.server("The sign-in callback was missing a code."))
    }
}
