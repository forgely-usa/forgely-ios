import XCTest
@testable import Forgely

final class AccessGateTests: XCTestCase {
    func testDiscoverStaysBrowsableSignedOut() {
        XCTAssertFalse(AccessGate.requiresSignIn(.browseDiscover, backendConfigured: true, isSignedIn: false))
        XCTAssertFalse(AccessGate.requiresSignIn(.viewProgram, backendConfigured: true, isSignedIn: false))
    }

    func testStartLogFeedAndPublishPromptSignIn() {
        XCTAssertTrue(AccessGate.requiresSignIn(.startProgram, backendConfigured: true, isSignedIn: false))
        XCTAssertTrue(AccessGate.requiresSignIn(.logWorkout, backendConfigured: true, isSignedIn: false))
        XCTAssertTrue(AccessGate.requiresSignIn(.logCardio, backendConfigured: true, isSignedIn: false))
        XCTAssertTrue(AccessGate.requiresSignIn(.openFeed, backendConfigured: true, isSignedIn: false))
        XCTAssertTrue(AccessGate.requiresSignIn(.publishProgram, backendConfigured: true, isSignedIn: false))
    }

    func testUnconfiguredBuildNeverGates() {
        for action in GatedAction.allCases {
            XCTAssertFalse(AccessGate.requiresSignIn(action, backendConfigured: false, isSignedIn: false), action.rawValue)
        }
    }

    func testSignedInUserIsNotGated() {
        for action in GatedAction.allCases {
            XCTAssertFalse(AccessGate.requiresSignIn(action, backendConfigured: true, isSignedIn: true), action.rawValue)
        }
    }
}

final class SupabaseConfigTests: XCTestCase {
    func testEmptyAndPlaceholderAreUnconfigured() {
        XCTAssertNil(SupabaseConfig.load(info: [:], environment: [:]))
        XCTAssertNil(SupabaseConfig.load(info: ["SUPABASE_URL": "", "SUPABASE_ANON_KEY": ""], environment: [:]))
        XCTAssertNil(SupabaseConfig.load(info: ["SUPABASE_URL": "$(SUPABASE_URL)", "SUPABASE_ANON_KEY": "$(SUPABASE_ANON_KEY)"], environment: [:]))
    }

    func testLoadsHttpsConfig() {
        let config = SupabaseConfig.load(
            info: ["SUPABASE_URL": "https://example.supabase.co", "SUPABASE_ANON_KEY": "anon-test-key"],
            environment: [:]
        )
        XCTAssertEqual(config?.url.absoluteString, "https://example.supabase.co")
        XCTAssertEqual(config?.anonKey, "anon-test-key")
        XCTAssertEqual(config?.callbackURL.absoluteString, "forgely://auth-callback")
    }
}

final class PKCETests: XCTestCase {
    func testSHA256KnownVector() {
        XCTAssertEqual(SHA256Portable.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testChallengeIsBase64URLSHA256() {
        let pair = PKCE.makePair(verifier: "a" * 64)
        XCTAssertEqual(pair.verifier.count, 64)
        XCTAssertFalse(pair.challenge.contains("+"))
        XCTAssertFalse(pair.challenge.contains("/"))
        XCTAssertFalse(pair.challenge.contains("="))
        XCTAssertEqual(pair.challenge, SHA256Portable.base64URL(SHA256Portable.hash(Data(pair.verifier.utf8))))
    }
}

final class SupabaseAuthClientTests: XCTestCase {
    private func makeClient(_ transport: MockHTTPTransport, storage: SessionStorage = MemorySessionStorage()) -> SupabaseAuthClient {
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        return SupabaseAuthClient(config: config, transport: transport, storage: storage)
    }

    private func sessionJSON(email: String = "matt@example.com") -> [String: Any] {
        [
            "access_token": "access-1",
            "refresh_token": "refresh-1",
            "expires_in": 3600,
            "expires_at": Int(Date().addingTimeInterval(3600).timeIntervalSince1970),
            "user": ["id": "user-1", "email": email]
        ]
    }

    func testUnauthenticatedAuthRequestsSendApiKeyWithoutBearerPublishableKey() async throws {
        let publishable = "sb_publishable_test_key_not_a_jwt"
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: sessionJSON())
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: publishable, callbackURL: URL(string: "forgely://auth-callback")!)
        let client = SupabaseAuthClient(config: config, transport: transport, storage: MemorySessionStorage())
        _ = try await client.signUp(email: "matt@example.com", password: "password1")
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.headers["apikey"], publishable)
        XCTAssertNil(request.headers["Authorization"], "Unauthenticated GoTrue calls must not send Authorization: Bearer \(publishable)")
        XCTAssertFalse((request.headers["Authorization"] ?? "").contains(publishable))

        transport.enqueue(status: 200, json: sessionJSON())
        _ = try await client.signIn(email: "matt@example.com", password: "password1")
        let signIn = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(signIn.headers["apikey"], publishable)
        XCTAssertNil(signIn.headers["Authorization"])

        transport.enqueue(status: 200, json: sessionJSON())
        _ = try await client.refreshIfNeeded(force: true)
        let refresh = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(refresh.headers["apikey"], publishable)
        XCTAssertNil(refresh.headers["Authorization"])
    }

    func testEmailSignUpReturnsSession() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: sessionJSON())
        let client = makeClient(transport)
        let outcome = try await client.signUp(email: "Matt@Example.com", password: "password1")
        guard case let .signedIn(session) = outcome else { return XCTFail("expected session") }
        XCTAssertEqual(session.userId, "user-1")
        XCTAssertEqual(session.email, "matt@example.com")
        XCTAssertEqual(transport.requests.first?.url.path, "/auth/v1/signup")
        XCTAssertEqual(client.session?.accessToken, "access-1")
    }

    func testEmailSignUpAsksForConfirmationWhenNoSession() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: ["user": ["id": "user-1", "email": "matt@example.com"]])
        let client = makeClient(transport)
        let outcome = try await client.signUp(email: "matt@example.com", password: "password1")
        XCTAssertEqual(outcome, .confirmEmail("matt@example.com"))
        XCTAssertNil(client.session)
    }

    func testEmailSignInAndInvalidCredentials() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: sessionJSON())
        let client = makeClient(transport)
        let session = try await client.signIn(email: "matt@example.com", password: "password1")
        XCTAssertEqual(session.refreshToken, "refresh-1")
        XCTAssertTrue(transport.requests[0].url.absoluteString.contains("grant_type=password"))

        transport.enqueue(status: 400, json: ["error": "invalid_credentials", "error_description": "Invalid login credentials"])
        do {
            _ = try await client.signIn(email: "matt@example.com", password: "wrong-password")
            XCTFail("expected error")
        } catch let error as AuthClientError {
            XCTAssertEqual(error, .invalidCredentials)
        }
    }

    func testAppleIDTokenExchangeSendsNonce() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: sessionJSON())
        let client = makeClient(transport)
        _ = try await client.signInWithApple(idToken: "apple-id-token", nonce: "raw-nonce")
        let body = try XCTUnwrap(transport.requests.first?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["provider"] as? String, "apple")
        XCTAssertEqual(json["id_token"] as? String, "apple-id-token")
        XCTAssertEqual(json["nonce"] as? String, "raw-nonce")
        XCTAssertTrue(transport.requests[0].url.absoluteString.contains("grant_type=id_token"))
    }

    func testGooglePKCEURLAndCodeExchange() async throws {
        let transport = MockHTTPTransport()
        let client = makeClient(transport)
        let pair = PKCE.makePair(verifier: "verifier-value-12345678901234567890123456789012")
        let url = client.googleAuthorizeURL(pkce: pair)
        XCTAssertTrue(url.absoluteString.contains("/auth/v1/authorize"))
        XCTAssertTrue(url.absoluteString.contains("provider=google"))
        XCTAssertTrue(url.absoluteString.contains("code_challenge=\(pair.challenge)"))
        XCTAssertTrue(url.absoluteString.contains("code_challenge_method=s256"))
        XCTAssertTrue(url.absoluteString.contains("redirect_to=forgely://auth-callback") || url.absoluteString.contains("redirect_to=forgely:%2F%2Fauth-callback"))

        transport.enqueue(status: 200, json: sessionJSON())
        let session = try await client.exchangePKCE(code: "auth-code-1", verifier: pair.verifier)
        XCTAssertEqual(session.userId, "user-1")
        let body = try XCTUnwrap(transport.requests.last?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["auth_code"] as? String, "auth-code-1")
        XCTAssertEqual(json["code_verifier"] as? String, pair.verifier)
        XCTAssertTrue(transport.requests.last?.url.absoluteString.contains("grant_type=pkce") == true)
    }

    func testRefreshOnExpiry() async throws {
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "old", refreshToken: "refresh-1", expiresAt: Date().addingTimeInterval(-10), userId: "user-1", email: "matt@example.com"))
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: sessionJSON())
        let client = makeClient(transport, storage: storage)
        let session = try await client.refreshIfNeeded()
        XCTAssertEqual(session.accessToken, "access-1")
        XCTAssertTrue(transport.requests[0].url.absoluteString.contains("grant_type=refresh_token"))
    }

    func testCallbackParserReadsCode() {
        let url = URL(string: "forgely://auth-callback?code=abc123")!
        XCTAssertEqual(try AuthCallback.parse(url).get(), "abc123")
    }

    func testWeakPasswordAndBadEmail() async {
        let client = makeClient(MockHTTPTransport())
        do {
            _ = try await client.signUp(email: "nope", password: "password1")
            XCTFail("expected invalid email")
        } catch let error as AuthClientError {
            XCTAssertEqual(error, .invalidEmail)
        } catch { XCTFail("\(error)") }
        do {
            _ = try await client.signUp(email: "matt@example.com", password: "short")
            XCTFail("expected weak password")
        } catch let error as AuthClientError {
            XCTAssertEqual(error, .weakPassword)
        } catch { XCTFail("\(error)") }
    }
}

final class CloudSyncTests: XCTestCase {
    func testFirstSignInKeepsLocalWorkoutsAndCardio() {
        var local = AppState()
        local.onboarded = true
        local.profile.name = "Matt"
        let log = SessionLog(sets: ["bench": [SetEntry(weight: 185, reps: 5, done: true)]], completed: true, seeded: nil, startedAt: 1, finishedAt: 2)
        local.logs["ember:1:0"] = log
        local.cardioLogs = [CardioLog(id: "c1", date: "2026-12-21", activity: "Walk", minutes: 20, miles: 1, incline: nil, speed: nil, notes: "", sessionKey: nil)]
        local.syncStamps["log:ember:1:0"] = 100
        local.syncStamps["cardio:c1"] = 100
        local.syncStamps["profile"] = 100

        let cloud = CloudSnapshot(profile: nil, programs: [], workoutLogs: [], cardioLogs: [], exerciseOrders: [], bodyMetrics: [])
        let merged = CloudSync.merge(local: local, cloud: cloud)
        XCTAssertEqual(merged.state.logs["ember:1:0"]?.sets["bench"]?.first?.weight, 185)
        XCTAssertEqual(merged.state.cardioLogs.map(\.id), ["c1"])
        XCTAssertTrue(merged.upload)
    }

    func testCloudPullWinsWhenNewer() {
        var local = AppState()
        local.logs["ember:1:0"] = SessionLog(sets: ["bench": [SetEntry(weight: 135, reps: 5, done: true)]], completed: false, updatedAt: 50)
        local.syncStamps["log:ember:1:0"] = 50
        let cloudLog = SessionLog(sets: ["bench": [SetEntry(weight: 225, reps: 3, done: true)]], completed: true, updatedAt: 90)
        let row = WorkoutLogRow(id: "u:ember:1:0", userId: "u", programId: "ember", week: 1, dayIndex: 0, sessionKey: "ember:1:0", log: cloudLog, updatedAt: 90)
        let cloud = CloudSnapshot(profile: nil, programs: [], workoutLogs: [row], cardioLogs: [], exerciseOrders: [], bodyMetrics: [])
        let merged = CloudSync.merge(local: local, cloud: cloud)
        XCTAssertEqual(merged.state.logs["ember:1:0"]?.sets["bench"]?.first?.weight, 225)
        XCTAssertEqual(merged.state.logs["ember:1:0"]?.completed, true)
    }

    func testLocalWinsWhenNewer() {
        var local = AppState()
        local.cardioLogs = [CardioLog(id: "c1", date: "2026-12-22", activity: "Run", minutes: 30, miles: 3, incline: nil, speed: nil, notes: "local", sessionKey: nil, updatedAt: 200)]
        local.syncStamps["cardio:c1"] = 200
        let cloudLog = CardioLog(id: "c1", date: "2026-12-22", activity: "Run", minutes: 10, miles: 1, incline: nil, speed: nil, notes: "cloud", sessionKey: nil, updatedAt: 100)
        let cloud = CloudSnapshot(profile: nil, programs: [], workoutLogs: [], cardioLogs: [CardioLogRow(log: cloudLog, userId: "u", updatedAt: 100)], exerciseOrders: [], bodyMetrics: [])
        let merged = CloudSync.merge(local: local, cloud: cloud)
        XCTAssertEqual(merged.state.cardioLogs.first?.notes, "local")
        XCTAssertTrue(merged.upload)
    }

    func testUnconfiguredAccountStaysLocalOnly() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let account = AccountSession(
            store: store,
            config: nil,
            transport: MockHTTPTransport(),
            storage: MemorySessionStorage(),
            queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"),
            demoMode: false
        )
        XCTAssertEqual(account.status, .localOnly)
        XCTAssertFalse(account.requiresSignIn(.startProgram))
        await account.syncNow()
        XCTAssertEqual(account.status, .localOnly)
        XCTAssertEqual(account.status.label, "Local mode (backend not configured)")
    }

    func testOfflineQueueRetriesAfterFailure() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard({
            var p = Profile(); p.name = "Matt"; return p
        }())
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 503, headers: [:], body: Data("{\"message\":\"down\"}".utf8))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let queue = FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: queue)
        await account.syncNow()
        XCTAssertEqual(account.status, .error("Could not sync. Saved locally."))
        XCTAssertFalse(account.engine?.queue.isEmpty ?? true)

        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        transport.enqueue(status: 200, json: [] as [Any], matching: { $0.method == "GET" })
        // Remaining GET/POST calls use fallback 200 with [] which is fine for select; upsert fallback 200 also succeeds.
        await account.syncNow()
        XCTAssertTrue(account.engine?.queue.isEmpty ?? false)
    }

    func testAccountAllowPromptsWhenConfiguredAndSignedOut() {
        let store = AppStore(state: AppState(), persistence: nil)
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: MockHTTPTransport(), storage: MemorySessionStorage(), queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q.json"))
        XCTAssertTrue(account.allow(.browseDiscover))
        XCTAssertFalse(account.showAuthSheet)
        XCTAssertFalse(account.allow(.startProgram))
        XCTAssertTrue(account.showAuthSheet)
        XCTAssertFalse(account.allow(.openFeed))
    }
}

private extension String {
    static func * (lhs: String, rhs: Int) -> String { String(repeating: lhs, count: rhs) }
}
