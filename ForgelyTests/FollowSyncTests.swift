import XCTest
@testable import Forgely

final class FollowSyncTests: XCTestCase {
    func testFollowEnsuresProfileThenInsertsNormalizedIds() async throws {
        let transport = FollowTransport()
        let social = makeSocial(transport)
        try await social.follow(followerId: "USER-1", followingId: "USER-2")

        XCTAssertTrue(transport.paths.contains { $0.contains("/rpc/ensure_own_profile") })
        let follow = try XCTUnwrap(transport.requests.last { $0.url.path.hasSuffix("/follows") || $0.url.path.contains("/rpc/follow_user") })
        XCTAssertEqual(follow.method, "POST")
        if follow.url.path.hasSuffix("/follows") {
            let body = try XCTUnwrap(follow.body)
            let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [[String: Any]])
            XCTAssertEqual(rows.first?["follower_id"] as? String, "user-1")
            XCTAssertEqual(rows.first?["following_id"] as? String, "user-2")
        } else {
            let body = try XCTUnwrap(follow.body)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual((json["target"] as? String)?.lowercased(), "user-2")
        }
        XCTAssertEqual(transport.follows, ["user-1->user-2"])
    }

    func testFollowRetriesAfterMissingProfileForeignKey() async throws {
        let transport = FollowTransport()
        transport.followRPCMissing = true
        transport.failFollowUntilProfileExists = true
        let social = makeSocial(transport)
        try await social.follow(followerId: "user-1", followingId: "user-2")
        XCTAssertTrue(transport.profileExists)
        XCTAssertEqual(transport.follows, ["user-1->user-2"])
        XCTAssertGreaterThanOrEqual(transport.followAttempts, 2)
    }

    func testDuplicateFollowIsTreatedAsSuccess() async throws {
        let transport = FollowTransport()
        transport.follows = ["user-1->user-2"]
        let social = makeSocial(transport)
        try await social.follow(followerId: "user-1", followingId: "user-2")
        XCTAssertEqual(transport.follows, ["user-1->user-2"])
    }

    func testUnfollowDeletesOwnFollowRow() async throws {
        let transport = FollowTransport()
        transport.follows = ["user-1->user-2"]
        let social = makeSocial(transport)
        try await social.unfollow(followerId: "USER-1", followingId: "USER-2")
        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(request.method, "DELETE")
        XCTAssertTrue(request.url.absoluteString.contains("follower_id=eq.user-1"))
        XCTAssertTrue(request.url.absoluteString.contains("following_id=eq.user-2"))
        XCTAssertTrue(transport.follows.isEmpty)
    }

    func testFailedFollowRollsBackOptimisticState() async {
        let transport = FollowTransport()
        transport.failAllFollows = true
        let account = makeAccount(transport)
        account.socialAuthors["user-2"] = PublicProfile(id: "user-2", handle: "nk23", displayName: "NK", bio: "", isCreator: false, followerCount: 0, followingCount: 0, isFollowing: false)

        await account.toggleFollow("user-2")

        XCTAssertFalse(account.store.state.followingIds.contains("user-2"))
        XCTAssertEqual(account.socialAuthors["user-2"]?.isFollowing, false)
        XCTAssertEqual(account.socialAuthors["user-2"]?.followerCount, 0)
        XCTAssertTrue(account.socialError?.contains("Could not follow this lifter") == true)
        XCTAssertTrue(account.socialError?.contains("insert failed") == true)
    }

    func testSuccessfulFollowKeepsOptimisticState() async {
        let transport = FollowTransport()
        let account = makeAccount(transport)
        account.socialAuthors["user-2"] = PublicProfile(id: "user-2", handle: "nk23", displayName: "NK", bio: "", isCreator: false, followerCount: 0, followingCount: 0, isFollowing: false)

        await account.toggleFollow("user-2")

        XCTAssertTrue(account.store.state.followingIds.contains("user-2"))
        XCTAssertEqual(account.socialAuthors["user-2"]?.isFollowing, true)
        XCTAssertEqual(account.socialAuthors["user-2"]?.followerCount, 1)
        XCTAssertNil(account.socialError)
        XCTAssertEqual(transport.follows, ["user-1->user-2"])
    }

    func testForegroundSyncCreatesProfileAndRefreshesWithoutManualSync() async {
        let transport = FollowTransport()
        let account = makeAccount(transport)
        XCTAssertFalse(transport.profileExists)

        await account.syncOnForeground()

        XCTAssertTrue(transport.profileExists)
        XCTAssertTrue(transport.paths.contains { $0.contains("/profiles") || $0.contains("/rpc/ensure_own_profile") })
        XCTAssertTrue(transport.paths.contains { $0.contains("/follows") })
        XCTAssertNotNil(account.lastSyncedAt)
    }

    func testRapidForegroundCallsDoNotStampede() async {
        let transport = FollowTransport()
        transport.holdSync = true
        let account = makeAccount(transport)

        async let first: Void = account.syncOnForeground()
        try? await Task.sleep(nanoseconds: 30_000_000)
        await account.syncOnForeground()
        transport.releaseSync()
        await first

        let profileWrites = transport.requests.filter {
            $0.method == "POST" && ($0.url.path.hasSuffix("/profiles") || $0.url.path.contains("/rpc/ensure_own_profile"))
        }
        XCTAssertLessThanOrEqual(profileWrites.count, 4)
        XCTAssertTrue(transport.profileExists)
    }

    func testFollowErrorHelpersRecognizePostgresCodes() {
        XCTAssertTrue(SocialClient.isDuplicateFollow(RESTError.server("duplicate key value violates unique constraint (23505)")))
        XCTAssertTrue(SocialClient.isMissingProfileFK(RESTError.server("insert or update on table \"follows\" violates foreign key constraint \"follows_follower_id_fkey\" (23503)")))
        XCTAssertFalse(SocialClient.isMissingProfileFK(RESTError.server("Could not reach the server.")))
    }

    private func makeSocial(_ transport: FollowTransport) -> SocialClient {
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        return SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
    }

    private func makeAccount(_ transport: FollowTransport) -> AccountSession {
        let store = AppStore(state: AppState(), persistence: nil)
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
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

/// In-memory stand-in for profiles, follows, and the follow/profile RPCs.
final class FollowTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var syncContinuation: CheckedContinuation<Void, Never>?
    var holdSync = false
    var failFollowUntilProfileExists = false
    var followRPCMissing = false
    var failAllFollows = false
    var profileExists = false
    var follows: [String] = []
    var followAttempts = 0
    private(set) var requests: [HTTPRequest] = []

    var paths: [String] { requests.map(\.url.path) }

    func releaseSync() {
        lock.lock()
        holdSync = false
        let continuation = syncContinuation
        syncContinuation = nil
        lock.unlock()
        continuation?.resume()
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.lock()
        requests.append(request)
        let shouldHold = holdSync && request.url.path.contains("/profiles")
        lock.unlock()
        if shouldHold {
            await withCheckedContinuation { continuation in
                lock.lock()
                if holdSync {
                    syncContinuation = continuation
                    lock.unlock()
                } else {
                    lock.unlock()
                    continuation.resume()
                }
            }
        }

        let path = request.url.path
        if path.contains("/rpc/ensure_own_profile") {
            lock.lock(); profileExists = true; lock.unlock()
            return json(200, NSNull())
        }
        if path.contains("/rpc/follow_user") {
            if followRPCMissing {
                return json(404, ["message": "Could not find the function public.follow_user"])
            }
            return handleFollowRPC(request)
        }
        if path.hasSuffix("/profiles") {
            if request.method == "POST" {
                lock.lock(); profileExists = true; lock.unlock()
                return HTTPResponse(status: 201, headers: [:], body: Data())
            }
            lock.lock(); let exists = profileExists; lock.unlock()
            return json(200, exists ? [["id": "user-1", "display_name": "Matt", "handle": "matt"]] : [])
        }
        if path.hasSuffix("/follows") {
            return handleFollows(request)
        }
        if request.method == "GET" {
            return json(200, [])
        }
        return HTTPResponse(status: 201, headers: [:], body: Data())
    }

    private func handleFollowRPC(_ request: HTTPRequest) -> HTTPResponse {
        lock.lock()
        followAttempts += 1
        let failAll = failAllFollows
        let needsProfile = failFollowUntilProfileExists && followAttempts == 1
        if needsProfile { profileExists = false }
        lock.unlock()
        if failAll { return json(500, ["message": "insert failed"]) }
        if needsProfile {
            return json(409, ["message": "insert or update on table \"follows\" violates foreign key constraint \"follows_follower_id_fkey\"", "code": "23503"])
        }
        let target = rpcTarget(request.body) ?? "user-2"
        let key = "user-1->\(SocialID.normalize(target))"
        lock.lock()
        if follows.contains(key) {
            lock.unlock()
            return json(409, ["message": "duplicate key value violates unique constraint", "code": "23505"])
        }
        follows.append(key)
        profileExists = true
        lock.unlock()
        return json(200, NSNull())
    }

    private func handleFollows(_ request: HTTPRequest) -> HTTPResponse {
        if request.method == "GET" {
            lock.lock()
            let rows = follows.map { key -> [String: String] in
                let parts = key.split(separator: ">")
                let follower = String(parts[0].dropLast(1))
                let following = parts.count > 1 ? String(parts[1]) : ""
                if request.url.absoluteString.contains("following_id=eq.") {
                    return ["follower_id": follower]
                }
                return ["following_id": following]
            }
            lock.unlock()
            return json(200, rows)
        }
        if request.method == "DELETE" {
            lock.lock(); follows.removeAll(); lock.unlock()
            return HTTPResponse(status: 204, headers: [:], body: Data())
        }
        lock.lock()
        followAttempts += 1
        let failAll = failAllFollows
        let needsProfile = failFollowUntilProfileExists && followAttempts == 1
        lock.unlock()
        if failAll { return json(500, ["message": "insert failed"]) }
        if needsProfile {
            return json(409, ["message": "insert or update on table \"follows\" violates foreign key constraint \"follows_follower_id_fkey\"", "code": "23503"])
        }
        let rows = decodeRows(request.body)
        let follower = SocialID.normalize(rows.first?["follower_id"] as? String ?? "user-1")
        let following = SocialID.normalize(rows.first?["following_id"] as? String ?? "")
        let key = "\(follower)->\(following)"
        lock.lock()
        if follows.contains(key) {
            lock.unlock()
            return json(409, ["message": "duplicate key value violates unique constraint", "code": "23505"])
        }
        follows.append(key)
        profileExists = true
        lock.unlock()
        return HTTPResponse(status: 201, headers: [:], body: Data())
    }

    private func rpcTarget(_ body: Data?) -> String? {
        guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        return json["target"] as? String
    }

    private func decodeRows(_ body: Data?) -> [[String: Any]] {
        guard let body else { return [] }
        if let rows = try? JSONSerialization.jsonObject(with: body) as? [[String: Any]] { return rows }
        if let row = try? JSONSerialization.jsonObject(with: body) as? [String: Any] { return [row] }
        return []
    }

    private func json(_ status: Int, _ value: Any) -> HTTPResponse {
        let body: Data
        if value is NSNull {
            body = Data("null".utf8)
        } else {
            body = (try? JSONSerialization.data(withJSONObject: value)) ?? Data("[]".utf8)
        }
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: body)
    }
}
