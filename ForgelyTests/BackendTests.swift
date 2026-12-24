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
        XCTAssertEqual(transport.requests[0].headers["apikey"], "anon")
        XCTAssertNil(transport.requests[0].headers["Authorization"], "Apple id_token exchange must not send Authorization: Bearer publishable key")
    }

    func testAppleIDTokenExchangeWithPublishableKeyOmitsBearer() async throws {
        let publishable = "sb_publishable_test_key_not_a_jwt"
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: sessionJSON())
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: publishable, callbackURL: URL(string: "forgely://auth-callback")!)
        let client = SupabaseAuthClient(config: config, transport: transport, storage: MemorySessionStorage())
        _ = try await client.signInWithApple(idToken: "apple-id-token", nonce: "raw-nonce")
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.headers["apikey"], publishable)
        XCTAssertNil(request.headers["Authorization"])
        XCTAssertFalse((request.headers["Authorization"] ?? "").contains(publishable))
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

    func testRESTErrorShowsServerMessage() {
        let error = RESTError.server("duplicate key value violates unique constraint \"profiles_handle_key\"")
        XCTAssertEqual(error.errorDescription, "duplicate key value violates unique constraint \"profiles_handle_key\"")
        XCTAssertFalse(error.localizedDescription.contains("RESTError error"))
        XCTAssertEqual(RESTError.network(nil).errorDescription, "Could not reach the server. Your data is still saved on this phone.")
        XCTAssertEqual(
            RESTError.network("The request timed out.").errorDescription,
            "Could not reach the server (The request timed out.). Your data is still saved on this phone."
        )
    }

    func testRetryAfterServerErrorDoesNotFlipToOffline() async {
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
        XCTAssertEqual(account.lastError, "down")

        await account.syncNow()
        XCTAssertEqual(account.status, .error("Could not sync. Saved locally."))
        XCTAssertNotEqual(account.status, .offline)
        XCTAssertEqual(account.status.label, "Could not sync. Saved locally.")
        XCTAssertEqual(account.lastError, "down")
    }

    func testStaleQueueFromPreviousAccountDoesNotBlockSync() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard({
            var p = Profile(); p.name = "Matt"; return p
        }())
        let queue = FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        let stale = SyncOp(
            kind: .upsert,
            table: "profiles",
            recordId: "previous-user",
            payload: try JSONSerialization.data(withJSONObject: ["id": "previous-user", "display_name": "Old"]),
            updatedAt: 1
        )
        try JSONEncoder().encode([stale]).write(to: queue)

        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: queue)
        XCTAssertEqual(account.engine?.queue.first?.recordId, "previous-user")
        await account.syncNow()
        XCTAssertEqual(account.status.label, "Synced")
        XCTAssertTrue(account.engine?.queue.isEmpty ?? false)
        XCTAssertFalse(transport.requests.contains { request in
            request.method == "POST" && request.url.lastPathComponent == "profiles" && String(data: request.body ?? Data(), encoding: .utf8)?.contains("previous-user") == true
        })
    }

    func testCancellationIsNotReportedAsOffline() async {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard({
            var p = Profile(); p.name = "Matt"; return p
        }())
        let transport = FailingHTTPTransport(error: CancellationError())
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        let before = account.status
        await account.syncNow()
        XCTAssertNotEqual(account.status, .offline)
        XCTAssertEqual(account.status, before)
        XCTAssertNil(account.lastError)
    }

    func testURLSessionCancelledIsNotReportedAsOffline() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let transport = FailingHTTPTransport(error: URLError(.cancelled))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.syncNow()
        XCTAssertNotEqual(account.status, .offline)
        XCTAssertNil(account.lastError)
    }

    func testNetworkFailureShowsDiagnosticDetail() async {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard({
            var p = Profile(); p.name = "Matt"; return p
        }())
        let transport = FailingHTTPTransport(error: HTTPTransportError.offline("The request timed out."))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.syncNow()
        XCTAssertEqual(account.status, .offline)
        XCTAssertEqual(account.status.label, "Offline — saved locally")
        XCTAssertTrue(account.lastError?.contains("The request timed out.") == true)
    }

    func testWeekScheduleEditStampsProfileAndSurvivesOlderCloudPull() {
        var local = AppState()
        local.onboarded = true
        local.profile.name = "Matt"
        local.syncStamps["profile"] = 100
        var edited = local
        edited.profile.weekSchedule = WeekSchedule.standard.swapping(0, 1)
        CloudSync.stampChanges(from: local, to: &edited, now: 250)
        XCTAssertEqual(edited.syncStamps["profile"], 250)

        var cloudProfile = ProfileRow.from(state: local, userId: "user-google", updatedAt: 200)
        cloudProfile.weekSchedule = WeekSchedule.standard.slots
        cloudProfile.onboarded = true
        cloudProfile.displayName = "Matt"
        let cloud = CloudSnapshot(profile: cloudProfile, programs: [], workoutLogs: [], cardioLogs: [], exerciseOrders: [], bodyMetrics: [])
        let merged = CloudSync.merge(local: edited, cloud: cloud)
        XCTAssertEqual(merged.state.profile.weekSchedule, WeekSchedule.standard.swapping(0, 1))
        XCTAssertTrue(merged.upload)
        XCTAssertFalse(merged.appliedCloudProfile)
    }

    func testRapidWeekScheduleEditsAreNotRevertedByCloudStub() {
        var local = AppState()
        local.onboarded = true
        local.profile.name = "Matt"
        var schedule = WeekSchedule.standard
        for step in 0..<3 {
            var next = local
            schedule = schedule.swapping(0, min(step + 1, 6))
            next.profile.weekSchedule = schedule
            CloudSync.stampChanges(from: local, to: &next, now: 300 + Double(step))
            local = next
        }
        var cloudProfile = ProfileRow.from(state: AppState(), userId: "user-google", updatedAt: 50)
        cloudProfile.onboarded = false
        cloudProfile.displayName = ""
        cloudProfile.weekSchedule = WeekSchedule.standard.slots
        let merged = CloudSync.merge(
            local: local,
            cloud: CloudSnapshot(profile: cloudProfile, programs: [], workoutLogs: [], cardioLogs: [], exerciseOrders: [], bodyMetrics: [])
        )
        XCTAssertEqual(merged.state.profile.weekSchedule, schedule)
        XCTAssertTrue(merged.upload)
    }

    func testFailedUploadDoesNotLetLaterPullRevertLocalEdits() {
        var local = AppState()
        local.onboarded = true
        local.profile.name = "Matt"
        local.profile.weekSchedule = WeekSchedule.standard.swapping(0, 2)
        local.syncStamps["profile"] = 400
        var cloudProfile = ProfileRow.from(state: AppState(), userId: "user-1", updatedAt: 100)
        cloudProfile.onboarded = true
        cloudProfile.displayName = "Matt"
        cloudProfile.weekSchedule = WeekSchedule.standard.slots
        let merged = CloudSync.merge(
            local: local,
            cloud: CloudSnapshot(profile: cloudProfile, programs: [], workoutLogs: [], cardioLogs: [], exerciseOrders: [], bodyMetrics: [])
        )
        XCTAssertEqual(merged.state.profile.weekSchedule, WeekSchedule.standard.swapping(0, 2))
        XCTAssertTrue(merged.upload)
    }

    func testWeekScheduleLivesOnProfileAndDoesNotChangeProgramDraft() {
        var state = AppState()
        state.onboarded = true
        let before = CloudSync.snapshot(from: state, userId: "user-1")
        state.profile.weekSchedule = WeekSchedule.standard.swapping(0, 3)
        let after = CloudSync.snapshot(from: state, userId: "user-1")
        XCTAssertEqual(after.profile?.weekSchedule, WeekSchedule.standard.swapping(0, 3).slots)
        XCTAssertEqual(before.programs.map(\.draft), after.programs.map(\.draft))
        XCTAssertEqual(before.programs.map(\.id), after.programs.map(\.id))
        let profileJSON = after.profile!.json(userId: "user-1")
        XCTAssertEqual(profileJSON["week_schedule"] as? [Int], WeekSchedule.standard.swapping(0, 3).slots)
        XCTAssertNil(after.programs.first?.json()["week_schedule"])
    }

    func testEmptyHandleEncodesAsNull() {
        var state = AppState()
        state.creator.handle = ""
        let json = ProfileRow.from(state: state, userId: "user-1", updatedAt: 1).json(userId: "user-1")
        XCTAssertTrue(json["handle"] is NSNull)
        state.creator.handle = "@matt"
        let named = ProfileRow.from(state: state, userId: "user-1", updatedAt: 1).json(userId: "user-1")
        XCTAssertEqual(named["handle"] as? String, "matt")
    }

    func testCloudRecordIdsAreNamespacedPerUser() {
        XCTAssertEqual(CloudSync.cloudRecordId(userId: "aaa", localId: "my-draft"), "aaa:my-draft")
        XCTAssertEqual(CloudSync.cloudRecordId(userId: "bbb", localId: "my-draft"), "bbb:my-draft")
        XCTAssertEqual(CloudSync.localRecordId(userId: "aaa", cloudId: "aaa:my-draft"), "my-draft")
        XCTAssertEqual(CloudSync.localRecordId(userId: "aaa", cloudId: "my-draft"), "my-draft")

        var state = AppState()
        state.prs = [PR(id: "seed-bench", exercise: "Bench press", weight: 155, reps: 8, detail: "Week 2")]
        state.weightLog = [WeightEntry(id: "w-onboard", date: "2026-12-24", kg: 80, sample: nil)]
        state.cardioLogs = [CardioLog(id: "c1", date: "2026-12-24", activity: "Walk", minutes: 20, miles: nil, incline: nil, speed: nil, notes: "", sessionKey: nil)]
        let snapA = CloudSync.snapshot(from: state, userId: "user-a")
        let snapB = CloudSync.snapshot(from: state, userId: "user-b")
        XCTAssertEqual(snapA.programs.first?.json()["id"] as? String, "user-a:my-draft")
        XCTAssertEqual(snapB.programs.first?.json()["id"] as? String, "user-b:my-draft")
        XCTAssertEqual(snapA.bodyMetrics.first { $0.id == "seed-bench" }?.json()["id"] as? String, "user-a:seed-bench")
        XCTAssertEqual(snapB.bodyMetrics.first { $0.id == "w-onboard" }?.json()["id"] as? String, "user-b:w-onboard")
        XCTAssertEqual(snapA.cardioLogs.first?.json()["id"] as? String, "user-a:c1")
        XCTAssertNotEqual(snapA.programs.first?.json()["id"] as? String, snapB.programs.first?.json()["id"] as? String)
    }

    func testPayloadsMatchPhase1SchemaAndConflictTargets() throws {
        var state = AppState()
        state.onboarded = true
        state.profile.name = "Matt"
        state.profile.weekSchedule = WeekSchedule.standard.swapping(1, 2)
        state.logs["ember:1:0"] = SessionLog(sets: ["bench": [SetEntry(weight: 185, reps: 5, done: true)]], completed: true, startedAt: 1, finishedAt: 2)
        state.cardioLogs = [CardioLog(id: "c1", date: "2026-12-24", activity: "Walk", minutes: 20, miles: 1, incline: nil, speed: nil, notes: "", sessionKey: nil)]
        state.exerciseOrder["ember:0"] = ["bench"]
        state.weightLog = [WeightEntry(id: "w-onboard", date: "2026-12-24", kg: 81, sample: false)]
        let snap = CloudSync.snapshot(from: state, userId: "user-1")

        let profile = snap.profile!.json(userId: "user-1")
        for key in ["id", "handle", "display_name", "bio", "height_cm", "weight_kg", "gender", "experience", "goals", "equipment", "weekly_frequency", "is_creator", "accent", "appearance", "active_program_id", "current_week", "week_schedule", "week_anchor", "diet", "units", "photos_private", "share_stats", "onboarded", "updated_at"] {
            XCTAssertNotNil(profile[key], "profiles payload missing \(key)")
        }
        XCTAssertTrue(JSONSerialization.isValidJSONObject(profile))
        XCTAssertTrue(profile["goals"] is [String])
        XCTAssertTrue(profile["week_schedule"] is [Int])

        let program = try XCTUnwrap(snap.programs.first).json()
        for key in ["id", "owner_id", "title", "tagline", "description", "visibility", "is_public", "published", "price_cents", "metadata", "days", "meals", "draft", "updated_at"] {
            XCTAssertNotNil(program[key], "programs payload missing \(key)")
        }
        XCTAssertEqual(program["owner_id"] as? String, "user-1")
        XCTAssertTrue(["private", "public"].contains(program["visibility"] as? String ?? ""))
        XCTAssertTrue(JSONSerialization.isValidJSONObject(program))

        let log = try XCTUnwrap(snap.workoutLogs.first).json()
        for key in ["id", "user_id", "program_id", "week", "day_index", "session_key", "sets", "completed", "seeded", "started_at", "completed_at", "updated_at"] {
            XCTAssertNotNil(log[key], "workout_logs payload missing \(key)")
        }
        XCTAssertEqual(log["id"] as? String, "user-1:ember:1:0")

        let cardio = try XCTUnwrap(snap.cardioLogs.first).json()
        for key in ["id", "user_id", "date", "session_key", "activity", "duration_min", "distance", "incline", "speed", "notes", "updated_at"] {
            XCTAssertNotNil(cardio[key], "cardio_logs payload missing \(key)")
        }

        let order = try XCTUnwrap(snap.exerciseOrders.first).json()
        for key in ["user_id", "program_id", "slot", "exercise_ids", "updated_at"] {
            XCTAssertNotNil(order[key], "exercise_orders payload missing \(key)")
        }

        let metric = try XCTUnwrap(snap.bodyMetrics.first).json()
        for key in ["id", "user_id", "kind", "recorded_on", "payload", "updated_at"] {
            XCTAssertNotNil(metric[key], "body_metrics payload missing \(key)")
        }
        XCTAssertEqual(metric["kind"] as? String, "weight")
    }

    func testPushWritesProfilesBeforeDependentTablesAndUsesSchemaConflictKeys() async throws {
        var state = AppState()
        state.onboarded = true
        state.profile.name = "Matt"
        state.logs["ember:1:0"] = SessionLog(sets: [:], completed: false)
        state.cardioLogs = [CardioLog(id: "c1", date: "2026-12-24", activity: "Walk", minutes: 10, miles: nil, incline: nil, speed: nil, notes: "", sessionKey: nil)]
        state.exerciseOrder["ember:0"] = ["bench"]
        state.weightLog = [WeightEntry(id: "w-onboard", date: "2026-12-24", kg: 80, sample: nil)]

        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 201, headers: [:], body: Data())
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        let engine = CloudSyncEngine(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth), queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        try await engine.push(state: state, userId: "user-1")

        let posts = transport.requests.filter { $0.method == "POST" }
        XCTAssertEqual(posts.map { $0.url.lastPathComponent }, ["profiles", "programs", "workout_logs", "cardio_logs", "exercise_orders", "body_metrics"])
        XCTAssertEqual(URLComponents(url: posts[0].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on_conflict" }?.value, "id")
        XCTAssertEqual(URLComponents(url: posts[1].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on_conflict" }?.value, "id")
        XCTAssertEqual(URLComponents(url: posts[2].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on_conflict" }?.value, "user_id,session_key")
        XCTAssertEqual(URLComponents(url: posts[3].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on_conflict" }?.value, "id")
        XCTAssertEqual(URLComponents(url: posts[4].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on_conflict" }?.value, "user_id,program_id,slot")
        XCTAssertEqual(URLComponents(url: posts[5].url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on_conflict" }?.value, "id")

        let profileBody = try XCTUnwrap(posts[0].body)
        let profileRows = try XCTUnwrap(JSONSerialization.jsonObject(with: profileBody) as? [[String: Any]])
        XCTAssertTrue(profileRows[0]["handle"] is NSNull)
        XCTAssertNotNil(profileRows[0]["extra"])

        let programBody = try XCTUnwrap(posts[1].body)
        let programRows = try XCTUnwrap(JSONSerialization.jsonObject(with: programBody) as? [[String: Any]])
        XCTAssertEqual(programRows[0]["id"] as? String, "user-1:my-draft")
    }

    func testHandleUniqueConflictRetriesWithNullHandle() async throws {
        var state = AppState()
        state.onboarded = true
        state.creator.handle = "@matt"
        let transport = MockHTTPTransport()
        transport.enqueue(status: 409, json: ["code": "23505", "message": "duplicate key value violates unique constraint \"profiles_handle_key\""], matching: { $0.method == "POST" && $0.url.lastPathComponent == "profiles" })
        transport.fallback = HTTPResponse(status: 201, headers: [:], body: Data())
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-apple", email: "mattvruno@icloud.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        let engine = CloudSyncEngine(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth), queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        try await engine.push(state: state, userId: "user-apple")
        let profilePosts = transport.requests.filter { $0.method == "POST" && $0.url.lastPathComponent == "profiles" }
        XCTAssertEqual(profilePosts.count, 2)
        let retry = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(profilePosts[1].body)) as? [[String: Any]])
        XCTAssertTrue(retry[0]["handle"] is NSNull)
    }

    func testAccountSwitchClearsPreviousHandleAndUploadsNamespacedIds() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard({
            var p = Profile(); p.name = "Matt"; return p
        }())
        store.patchCreator { $0.handle = "@matt" }
        store.patchProfile { $0.weekSchedule = WeekSchedule.standard.swapping(0, 1) }

        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        let storage = MemorySessionStorage()
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let queue = FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: queue)

        let google = AuthSession(accessToken: "access-g", refreshToken: "refresh-g", expiresAt: Date().addingTimeInterval(3600), userId: "user-google", email: "matt@gmail.com")
        storage.save(google)
        await account.finishSignIn(google)
        XCTAssertEqual(account.status.label, "Synced")

        await account.signOut()
        let requestsBeforeApple = transport.requests.count
        let apple = AuthSession(accessToken: "access-a", refreshToken: "refresh-a", expiresAt: Date().addingTimeInterval(3600), userId: "user-apple", email: "mattvruno@icloud.com")
        storage.save(apple)
        await account.finishSignIn(apple)

        XCTAssertEqual(store.state.creator.handle, "")
        XCTAssertEqual(store.state.profile.weekSchedule, WeekSchedule.standard.swapping(0, 1))
        let appleRequests = Array(transport.requests.dropFirst(requestsBeforeApple))
        let programPosts = appleRequests.filter { $0.method == "POST" && $0.url.lastPathComponent == "programs" }
        XCTAssertFalse(programPosts.isEmpty)
        let programRows = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(programPosts.last?.body)) as? [[String: Any]])
        XCTAssertEqual(programRows.first?["id"] as? String, "user-apple:my-draft")
        let profilePosts = appleRequests.filter { $0.method == "POST" && $0.url.lastPathComponent == "profiles" }
        let profileRows = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(profilePosts.last?.body)) as? [[String: Any]])
        XCTAssertTrue(profileRows.first?["handle"] is NSNull)
    }

    func testParseWeekScheduleFromJSONNumbers() {
        let row: [String: Any] = [
            "id": "user-1",
            "display_name": "Matt",
            "week_schedule": [NSNumber(value: 1), NSNumber(value: 0), NSNumber(value: 2), NSNumber(value: 3), NSNumber(value: 4), NSNumber(value: 5), NSNumber(value: 6)],
            "current_week": NSNumber(value: 2),
            "height_cm": NSNumber(value: 180),
            "onboarded": true,
            "updated_at": "2026-12-24T03:07:00.000Z"
        ]
        let parsed = ProfileRow.parse(row)
        XCTAssertEqual(parsed.weekSchedule, [1, 0, 2, 3, 4, 5, 6])
        XCTAssertEqual(parsed.currentWeek, 2)
        XCTAssertEqual(parsed.heightCm, 180)
    }

    func testSyncDuringWeekEditKeepsLocalOrder() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard({
            var p = Profile(); p.name = "Matt"; return p
        }())
        let moved = WeekSchedule.standard.swapping(0, 1).swapping(1, 2).swapping(2, 3)
        store.patchProfile { $0.weekSchedule = moved }

        let transport = MockHTTPTransport()
        let staleProfile: [String: Any] = [
            "id": "user-1",
            "display_name": "Matt",
            "onboarded": true,
            "week_schedule": [0, 1, 2, 3, 4, 5, 6],
            "updated_at": "2026-12-24T03:07:00.000Z"
        ]
        transport.enqueue(status: 200, json: [staleProfile], matching: { $0.method == "GET" && $0.url.lastPathComponent == "profiles" })
        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.syncNow()
        XCTAssertEqual(store.state.profile.weekSchedule, moved)
        XCTAssertEqual(account.status.label, "Synced")
    }
}

final class OnboardingGateTests: XCTestCase {
    func testAlreadyOnboardedAccountSkipsToToday() {
        var state = AppState()
        state.onboarded = true
        XCTAssertTrue(OnboardingGate.shouldSkipOnboarding(state))
        XCTAssertEqual(OnboardingGate.destinationAfterSignIn(state), .today)
    }

    func testActiveProgramSkipsOnboarding() {
        var state = AppState()
        state.activeProgramId = "ember"
        XCTAssertTrue(OnboardingGate.shouldSkipOnboarding(state))
        XCTAssertEqual(OnboardingGate.destinationAfterSignIn(state), .today)
    }

    func testWorkoutLogsSkipOnboarding() {
        var state = AppState()
        state.logs["ember:1:0"] = SessionLog(sets: [:], completed: true)
        XCTAssertTrue(OnboardingGate.shouldSkipOnboarding(state))
        XCTAssertEqual(OnboardingGate.destinationAfterSignIn(state), .today)
    }

    func testCardioLogsSkipOnboarding() {
        var state = AppState()
        state.cardioLogs = [CardioLog(id: "c1", date: "2026-12-22", activity: "Run", minutes: 30, miles: 3, incline: nil, speed: nil, notes: "", sessionKey: nil)]
        XCTAssertTrue(OnboardingGate.shouldSkipOnboarding(state))
        XCTAssertEqual(OnboardingGate.destinationAfterSignIn(state), .today)
    }

    func testBrandNewAccountGoesToLifterOnboarding() {
        let state = AppState()
        XCTAssertFalse(OnboardingGate.shouldSkipOnboarding(state))
        XCTAssertEqual(OnboardingGate.destinationAfterSignIn(state), .lifter)
    }

    func testAccountStepShownWhenSignedOutAndCloudConfigured() {
        XCTAssertTrue(OnboardingGate.shouldShowAccountStep(backendConfigured: true, isSignedIn: false))
    }

    func testAccountStepBypassedWhenAlreadySignedIn() {
        XCTAssertFalse(OnboardingGate.shouldShowAccountStep(backendConfigured: true, isSignedIn: true))
    }

    func testAccountStepBypassedWhenLocalOnly() {
        XCTAssertFalse(OnboardingGate.shouldShowAccountStep(backendConfigured: false, isSignedIn: false))
        XCTAssertFalse(OnboardingGate.shouldShowAccountStep(backendConfigured: false, isSignedIn: true))
    }

    func testSplashSignInShownWhenSignedOut() {
        XCTAssertTrue(OnboardingGate.shouldShowSplashSignIn(isSignedIn: false))
        XCTAssertFalse(OnboardingGate.shouldShowSplashSignIn(isSignedIn: true))
    }

    func testPreferredNameUsesProfileThenProvider() {
        XCTAssertEqual(OnboardingGate.preferredName(profileName: "Matt", providerName: "Google Name"), "Matt")
        XCTAssertEqual(OnboardingGate.preferredName(profileName: "  ", providerName: "Ada Lovelace"), "Ada Lovelace")
        XCTAssertEqual(OnboardingGate.preferredName(profileName: "", providerName: nil), "")
    }

    func testProviderNameReadsUserMetadata() {
        let user: [String: Any] = [
            "id": "user-1",
            "email": "ada@example.com",
            "user_metadata": ["full_name": "Ada Lovelace"]
        ]
        XCTAssertEqual(SupabaseAuthClient.providerName(from: user), "Ada Lovelace")
        XCTAssertEqual(
            SupabaseAuthClient.providerName(from: ["user_metadata": ["given_name": "Ada", "family_name": "Lovelace"]]),
            "Ada Lovelace"
        )
        XCTAssertNil(SupabaseAuthClient.providerName(from: ["email": "ada@example.com"]))
    }

    func testReturningSignInMarksLogsAsOnboardedAndRoutesToday() async {
        var local = AppState()
        local.logs["ember:1:0"] = SessionLog(sets: [:], completed: true)
        let store = AppStore(state: local, persistence: nil)
        let account = AccountSession(
            store: store,
            config: nil,
            transport: MockHTTPTransport(),
            storage: MemorySessionStorage(),
            queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        )
        let destination = await account.completeReturningSignIn()
        XCTAssertEqual(destination, .today)
        XCTAssertTrue(store.state.onboarded)
    }

    func testReturningSignInSendsBrandNewAccountToLifter() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let account = AccountSession(
            store: store,
            config: nil,
            transport: MockHTTPTransport(),
            storage: MemorySessionStorage(),
            queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        )
        account.session = AuthSession(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: Date().addingTimeInterval(3600),
            userId: "user-new",
            email: "new@example.com",
            displayName: "New Lifter"
        )
        let destination = await account.completeReturningSignIn()
        XCTAssertEqual(destination, .lifter)
        XCTAssertFalse(store.state.onboarded)
        XCTAssertEqual(store.state.profile.name, "New Lifter")
    }
}

final class SocialTests: XCTestCase {
    func testUsernameNormalizeAndValidate() {
        XCTAssertEqual(Username.normalize("  @Matt_01 "), "matt_01")
        XCTAssertEqual(Username.normalize("@@Ada"), "ada")
        XCTAssertTrue(Username.isValid("matt_01"))
        XCTAssertTrue(Username.isValid("@Lifter"))
        XCTAssertFalse(Username.isValid("ab"))
        XCTAssertFalse(Username.isValid("has-hyphen"))
        XCTAssertFalse(Username.isValid("this_username_is_way_too_long"))
        XCTAssertEqual(Username.display("Matt_01"), "@matt_01")
        XCTAssertEqual(UsernameStatus.checking.label, "Checking…")
        XCTAssertEqual(UsernameStatus.available.label, "Available")
        XCTAssertEqual(UsernameStatus.taken.label, "Already taken")
        XCTAssertEqual(UsernameStatus.invalid.label, "Invalid format")
    }

    func testUsernameAvailabilityHitsRPC() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: "true", matching: { $0.url.path.contains("/rpc/is_username_available") })
        let social = makeSocial(transport)
        let available = try await social.isUsernameAvailable("@Matt_01")
        XCTAssertTrue(available)
        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(request.method, "POST")
        XCTAssertTrue(request.url.path.hasSuffix("/rpc/is_username_available"))
        let body = try XCTUnwrap(request.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["candidate"] as? String, "matt_01")
        XCTAssertEqual(request.headers["apikey"], "anon")
    }

    func testSearchUsersParsesPublicProfiles() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [
            ["id": "user-2", "handle": "nina", "display_name": "Nina Park", "bio": "Home training", "is_creator": false]
        ], matching: { $0.url.path.contains("/rpc/search_users") })
        let social = makeSocial(transport)
        let results = try await social.searchUsers(query: "@nina")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.handle, "nina")
        XCTAssertEqual(results.first?.displayName, "Nina Park")
        XCTAssertEqual(results.first?.shownHandle, "@nina")
        let body = try XCTUnwrap(transport.requests.last?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["query"] as? String, "@nina")
    }

    func testFollowAndUnfollowRequests() async throws {
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 201, headers: [:], body: Data())
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let social = makeSocial(transport, storage: storage)
        try await social.follow(followerId: "user-1", followingId: "user-2")
        XCTAssertTrue(transport.requests.contains { $0.url.path.contains("/rpc/ensure_own_profile") || $0.url.path.hasSuffix("/profiles") })
        let follow = try XCTUnwrap(transport.requests.last { $0.url.path.contains("/rpc/follow_user") || $0.url.path.hasSuffix("/follows") })
        XCTAssertEqual(follow.method, "POST")
        try await social.unfollow(followerId: "user-1", followingId: "user-2")
        let unfollow = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(unfollow.method, "DELETE")
        XCTAssertTrue(unfollow.url.absoluteString.contains("following_id=eq.user-2"))
    }

    func testFollowedFeedFiltersAndParsesNewestFirst() {
        let older = SocialPostRow(id: "p1", authorId: "user-2", body: "Squats", tag: "workout", programId: nil, createdAt: 100)
        let newer = SocialPostRow(id: "p2", authorId: "user-3", body: "Bench", tag: "note", programId: "ember", createdAt: 200)
        let mine = SocialPostRow(id: "p3", authorId: "user-1", body: "Mine", tag: "note", programId: nil, createdAt: 150)
        let stranger = SocialPostRow(id: "p4", authorId: "user-9", body: "Nope", tag: "note", programId: nil, createdAt: 300)
        let visible = SocialFeed.visiblePosts([older, newer, mine, stranger], followingIds: ["user-2", "user-3"], myId: "user-1")
        XCTAssertEqual(visible.map(\.id), ["p2", "p3", "p1"])
        let cased = SocialFeed.visiblePosts(
            [SocialPostRow(id: "p5", authorId: "USER-2", body: "Case", tag: "note", programId: nil, createdAt: 50)],
            followingIds: ["user-2"],
            myId: "user-1"
        )
        XCTAssertEqual(cased.map(\.id), ["p5"])
        let parsed = SocialPostRow.parse([
            "id": "p2",
            "author_id": "user-3",
            "body": "Bench",
            "tag": "note",
            "program_id": "ember",
            "created_at": "2026-12-24T03:07:00.000Z"
        ])
        XCTAssertEqual(parsed?.body, "Bench")
        XCTAssertEqual(parsed?.programId, "ember")
        let feed = newer.asFeedPost(liked: true, likeCount: 3, comments: [])
        XCTAssertEqual(feed.text, "Bench")
        XCTAssertEqual(feed.kudos, 2)
    }

    func testOptimisticFollowDoesNotSnapBackOnRefresh() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.toggleFollow("user-2")
        XCTAssertTrue(store.state.followingIds.contains("user-2"))
        transport.enqueue(status: 200, json: [["following_id": "user-2"]], matching: { $0.url.path.contains("/follows") && $0.method == "GET" })
        await account.refreshSocialGraph()
        XCTAssertTrue(store.state.followingIds.contains("user-2"))
    }

    private func makeSocial(_ transport: MockHTTPTransport, storage: SessionStorage = MemorySessionStorage()) -> SocialClient {
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        return SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
    }
}

private extension String {
    static func * (lhs: String, rhs: Int) -> String { String(repeating: lhs, count: rhs) }
}

/// Transport that always throws, used to cover cancellation and offline mapping.
final class FailingHTTPTransport: HTTPTransport, @unchecked Sendable {
    let error: Error
    init(error: Error) { self.error = error }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse { throw error }
}
