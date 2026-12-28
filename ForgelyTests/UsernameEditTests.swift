import XCTest
@testable import Forgely

final class UsernameEditTests: XCTestCase {
    func testOwnUsernameNeverShowsAlreadyTaken() {
        let status = UsernameEdit.status(for: "gymratmatt", current: "gymratmatt", remote: .taken)
        XCTAssertEqual(status, .current)
        XCTAssertEqual(UsernameEdit.label(for: "gymratmatt", current: "gymratmatt", status: .taken), "This is your current username")
        XCTAssertNotEqual(UsernameEdit.label(for: "gymratmatt", current: "gymratmatt", status: .taken), "Already taken")
        XCTAssertFalse(UsernameEdit.canSave(raw: "gymratmatt", current: "gymratmatt", status: .taken, backendConfigured: true, demoMode: false))
    }

    func testOwnUsernameMatchIsCaseInsensitive() {
        XCTAssertTrue(Username.matches("@GymRatMatt", current: "gymratmatt"))
        XCTAssertEqual(
            UsernameEdit.status(for: "  @GymRatMatt ", current: "gymratmatt", remote: .taken),
            .current
        )
        XCTAssertEqual(
            UsernameEdit.label(for: "@GYMRATMATT", current: "GymRatMatt", status: .available),
            "This is your current username"
        )
        XCTAssertFalse(UsernameEdit.canSave(raw: "GymRatMatt", current: "@gymratmatt", status: .available, backendConfigured: true, demoMode: false))
    }

    func testInvalidFormatShowsHintAndBlocksSave() {
        XCTAssertEqual(UsernameEdit.status(for: "ab", current: "gymratmatt", remote: .idle), .invalid)
        XCTAssertEqual(UsernameEdit.label(for: "ab", current: "gymratmatt", status: .invalid), "Use at least 3 characters.")
        XCTAssertEqual(UsernameEdit.label(for: "has-hyphen", current: "gymratmatt", status: .invalid), "Use lowercase letters, numbers, and underscores.")
        XCTAssertFalse(UsernameEdit.canSave(raw: "ab", current: "gymratmatt", status: .invalid, backendConfigured: true, demoMode: false))
        XCTAssertFalse(UsernameEdit.canSave(raw: "has-hyphen", current: "gymratmatt", status: .available, backendConfigured: false, demoMode: false))
    }

    func testTakenAndAvailableUsernames() {
        XCTAssertEqual(UsernameEdit.status(for: "nina", current: "gymratmatt", remote: .taken), .taken)
        XCTAssertEqual(UsernameEdit.label(for: "nina", current: "gymratmatt", status: .taken), "Already taken")
        XCTAssertFalse(UsernameEdit.canSave(raw: "nina", current: "gymratmatt", status: .taken, backendConfigured: true, demoMode: false))

        XCTAssertEqual(UsernameEdit.status(for: "newmatt", current: "gymratmatt", remote: .available), .available)
        XCTAssertEqual(UsernameEdit.label(for: "newmatt", current: "gymratmatt", status: .available), "Available")
        XCTAssertTrue(UsernameEdit.canSave(raw: "newmatt", current: "gymratmatt", status: .available, backendConfigured: true, demoMode: false))
        XCTAssertFalse(UsernameEdit.canSave(raw: "newmatt", current: "gymratmatt", status: .checking, backendConfigured: true, demoMode: false))
    }

    func testNameBioSaveIsNotBlockedByUsername() {
        XCTAssertTrue(UsernameEdit.nameBioCanSave(name: "Matt"))
        XCTAssertFalse(UsernameEdit.nameBioCanSave(name: "   "))
        XCTAssertTrue(UsernameEdit.nameBioCanSave(name: "Matt Vruno"))
        // Even if a username check would fail, name/bio save only looks at the name.
        XCTAssertTrue(UsernameEdit.nameBioCanSave(name: "Matt"))
        XCTAssertFalse(UsernameEdit.canSave(raw: "gymratmatt", current: "gymratmatt", status: .taken, backendConfigured: true, demoMode: false))
    }

    func testCurrentHandlePrefersProfileThenCreator() {
        XCTAssertEqual(UsernameEdit.currentHandle(profileHandle: "gymratmatt", creatorHandle: "@other"), "gymratmatt")
        XCTAssertEqual(UsernameEdit.currentHandle(profileHandle: "", creatorHandle: "@GymRatMatt"), "gymratmatt")
    }

    func testAccountSessionOwnUsernameCheckIsCurrentNotTaken() async {
        let account = makeAccount(handle: "gymratmatt", transport: MockHTTPTransport())
        account.scheduleUsernameEditCheck("gymratmatt")
        XCTAssertEqual(account.usernameEditStatus, .current)
        XCTAssertEqual(account.usernameEditStatus.label, "This is your current username")
        XCTAssertFalse(account.usernameEditCanSave("gymratmatt"))

        account.scheduleUsernameCheck("@GymRatMatt")
        XCTAssertEqual(account.usernameStatus, .available)
        XCTAssertTrue(account.usernameCanSave("GymRatMatt"))
        await account.runUsernameEditCheck("@GYMRATMATT")
        XCTAssertEqual(account.usernameEditStatus, .current)
        XCTAssertNotEqual(account.usernameEditStatus, .taken)
    }

    func testAccountSessionTakenVsAvailableFromRPC() async {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: "false", matching: { $0.url.path.contains("/rpc/is_username_available") })
        let taken = makeAccount(handle: "gymratmatt", transport: transport)
        await taken.runUsernameEditCheck("nina")
        XCTAssertEqual(taken.usernameEditStatus, .taken)
        XCTAssertFalse(taken.usernameEditCanSave("nina"))

        let open = MockHTTPTransport()
        open.enqueue(status: 200, json: "true", matching: { $0.url.path.contains("/rpc/is_username_available") })
        let available = makeAccount(handle: "gymratmatt", transport: open)
        await available.runUsernameEditCheck("newmatt")
        XCTAssertEqual(available.usernameEditStatus, .available)
        XCTAssertTrue(available.usernameEditCanSave("newmatt"))
    }

    func testAccountSessionInvalidFormatDoesNotHitRPC() async {
        let transport = MockHTTPTransport()
        let account = makeAccount(handle: "gymratmatt", transport: transport)
        await account.runUsernameEditCheck("ab")
        XCTAssertEqual(account.usernameEditStatus, .invalid)
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertFalse(account.usernameEditCanSave("ab"))
    }

    func testSaveUsernameUpdatesLocalStateAndProfiles() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: "true", matching: { $0.url.path.contains("/rpc/is_username_available") })
        transport.enqueue(status: 204, json: "", matching: { $0.method == "PATCH" && $0.url.path.contains("/profiles") })
        let account = makeAccount(handle: "gymratmatt", transport: transport, signedIn: true)
        let error = await account.saveUsername("NewMatt")
        XCTAssertNil(error)
        XCTAssertEqual(account.store.state.profile.handle, "newmatt")
        XCTAssertEqual(account.store.state.creator.handle, "@newmatt")
        let patch = try XCTUnwrap(transport.requests.last { $0.method == "PATCH" })
        XCTAssertTrue(patch.url.absoluteString.contains("id=eq.user-1"))
        let body = try XCTUnwrap(patch.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["handle"] as? String, "newmatt")
    }

    func testSaveUsernameShowsTakenWhenServerRejectsRace() async {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: "true", matching: { $0.url.path.contains("/rpc/is_username_available") })
        transport.enqueue(
            status: 409,
            json: ["code": "23505", "message": "duplicate key value violates unique constraint \"profiles_handle_key\""],
            matching: { $0.method == "PATCH" && $0.url.path.contains("/profiles") }
        )
        let account = makeAccount(handle: "gymratmatt", transport: transport, signedIn: true)
        let error = await account.saveUsername("nina")
        XCTAssertEqual(error, "Already taken")
        XCTAssertEqual(account.usernameEditStatus, .taken)
        XCTAssertEqual(account.store.state.profile.handle, "gymratmatt")
    }

    func testSaveUsernameShowsOfflineError() async {
        let transport = FailingHTTPTransport(error: URLError(.notConnectedToInternet))
        let account = makeAccount(handle: "gymratmatt", transport: transport, signedIn: true)
        await account.runUsernameEditCheck("newmatt")
        XCTAssertEqual(account.usernameEditStatus, .offline)
        let error = await account.saveUsername("newmatt")
        XCTAssertNotNil(error)
        XCTAssertTrue(error?.contains("Could not reach the server") == true)
        XCTAssertEqual(account.store.state.profile.handle, "gymratmatt")
    }

    func testNameBioPatchDoesNotRequireUsernameAvailability() {
        var state = AppState()
        state.profile.name = "Matt"
        state.profile.handle = "gymratmatt"
        state.profile.bio = "Old bio"
        let store = AppStore(state: state, persistence: nil)
        XCTAssertTrue(UsernameEdit.nameBioCanSave(name: "Matt"))
        store.patchProfile {
            $0.name = "Matt V"
            $0.bio = "Here to build muscle and eat like it matters."
        }
        XCTAssertEqual(store.state.profile.name, "Matt V")
        XCTAssertEqual(store.state.profile.bio, "Here to build muscle and eat like it matters.")
        XCTAssertEqual(store.state.profile.handle, "gymratmatt")
    }

    private func makeAccount(handle: String, transport: HTTPTransport, signedIn: Bool = false) -> AccountSession {
        var state = AppState()
        state.profile.name = "Matt"
        state.profile.handle = handle
        state.creator.handle = Username.display(handle)
        let store = AppStore(state: state, persistence: nil)
        let storage = MemorySessionStorage()
        if signedIn {
            storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        }
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        return AccountSession(
            store: store,
            config: config,
            transport: transport,
            storage: storage,
            queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        )
    }
}
