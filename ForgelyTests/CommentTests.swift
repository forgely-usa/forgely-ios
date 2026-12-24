import XCTest
@testable import Forgely

final class CommentMergeTests: XCTestCase {
    func testAllCommentsKeepsLocalExtrasWhenPostHasNone() {
        var state = AppState()
        let post = FeedPost(id: "p1", programId: "", authorId: "nk", kind: "note", pinned: nil, time: "26m", text: "Test", kudos: 0, stats: nil, image: nil, comments: [])
        state.extraComments["p1"] = [
            Comment(id: "c-local-1", authorId: "me", text: "Yo yo", time: "Just now", replyTo: nil),
            Comment(id: "c-local-2", authorId: "me", text: "Hello?", time: "Just now", replyTo: nil)
        ]
        XCTAssertEqual(Logic.allComments(post, state).map(\.text), ["Yo yo", "Hello?"])
    }

    func testAllCommentsDoesNotDuplicateOptimisticCopiesAfterRefresh() {
        var state = AppState()
        let post = FeedPost(
            id: "p1",
            programId: "",
            authorId: "nk",
            kind: "note",
            pinned: nil,
            time: "26m",
            text: "Test",
            kudos: 0,
            stats: nil,
            image: nil,
            comments: [
                Comment(id: "server-1", authorId: "me", text: "Yo yo", time: "Just now", replyTo: nil),
                Comment(id: "server-2", authorId: "me", text: "Hello?", time: "Just now", replyTo: nil)
            ]
        )
        // TestFlight bug: local optimistic ids never matched the inserted rows,
        // so concatenate showed Yo yo / Hello? / Yo yo / Hello? and a count of 4.
        state.extraComments["p1"] = [
            Comment(id: "c-local-1", authorId: "me", text: "Yo yo", time: "Just now", replyTo: nil),
            Comment(id: "c-local-2", authorId: "me", text: "Hello?", time: "Just now", replyTo: nil)
        ]
        let comments = Logic.allComments(post, state)
        XCTAssertEqual(comments.map(\.text), ["Yo yo", "Hello?"])
        XCTAssertEqual(comments.count, 2)
        XCTAssertEqual(comments.map(\.id), ["server-1", "server-2"])
    }

    func testAllCommentsKeepsASecondIdenticalCommentStillInFlight() {
        var state = AppState()
        let post = FeedPost(
            id: "p1",
            programId: "",
            authorId: "nk",
            kind: "note",
            pinned: nil,
            time: "26m",
            text: "Test",
            kudos: 0,
            stats: nil,
            image: nil,
            comments: [Comment(id: "server-1", authorId: "me", text: "Nice", time: "1m", replyTo: nil)]
        )
        state.extraComments["p1"] = [
            Comment(id: "c-local-1", authorId: "me", text: "Nice", time: "Just now", replyTo: nil),
            Comment(id: "c-local-2", authorId: "me", text: "Nice", time: "Just now", replyTo: nil)
        ]
        XCTAssertEqual(Logic.allComments(post, state).map(\.text), ["Nice", "Nice"])
    }

    func testAllCommentsKeepsSampleCommentsAndALocalReply() {
        var state = AppState()
        let post = FeedPost(
            id: "p1",
            programId: "ember",
            authorId: "noor",
            kind: "note",
            pinned: nil,
            time: "2h",
            text: "Plan",
            kudos: 0,
            stats: nil,
            image: nil,
            comments: [Comment(id: "p1:c1", authorId: "casey", text: "Same here.", time: "1h", replyTo: nil)]
        )
        state.extraComments["p1"] = [
            Comment(id: "c-local-1", authorId: "me", text: "Try a slower eccentric.", time: "Just now", replyTo: "p1:c1")
        ]
        XCTAssertEqual(Logic.allComments(post, state).map(\.text), ["Same here.", "Try a slower eccentric."])
    }

    func testLeftoverExtrasDropUploadedCopiesAndKeepFailedOnes() {
        let posted = [Comment(id: "server-1", authorId: "me", text: "Yo yo", time: "Just now", replyTo: nil)]
        let extras = [
            Comment(id: "c-local-1", authorId: "me", text: "Yo yo", time: "Just now", replyTo: nil),
            Comment(id: "c-local-2", authorId: "me", text: "Hello?", time: "Just now", replyTo: nil)
        ]
        XCTAssertEqual(Logic.leftoverExtraComments(posted: posted, extras: extras).map(\.text), ["Hello?"])
    }
}

final class SocialCommentSubmitTests: XCTestCase {
    func testSubmittedCommentsAppearOnceAfterRefresh() async throws {
        let transport = CommentFeedTransport()
        let account = makeAccount(transport)
        account.socialFeed = [transport.feedPost()]

        await account.addSocialComment(postId: "p1", text: "Yo yo", replyTo: nil)
        await account.addSocialComment(postId: "p1", text: "Hello?", replyTo: nil)

        let post = try XCTUnwrap(account.socialFeed.first { $0.id == "p1" })
        let comments = Logic.allComments(post, account.store.state)
        XCTAssertEqual(comments.map(\.text), ["Yo yo", "Hello?"])
        XCTAssertEqual(comments.count, 2)
        XCTAssertEqual(transport.insertedBodies, ["Yo yo", "Hello?"])
        XCTAssertNil(account.store.state.extraComments["p1"])
        XCTAssertEqual(Set(transport.insertedIds).count, 2)
        XCTAssertEqual(Set(comments.map(\.id)), Set(transport.insertedIds))
    }

    func testRefreshHidesAlreadyPersistedDuplicateExtras() async throws {
        let transport = CommentFeedTransport()
        transport.seedRemoteComments([
            ["id": "server-1", "post_id": "p1", "author_id": "user-1", "body": "Yo yo", "created_at": "2026-12-24T20:01:00.000Z"],
            ["id": "server-2", "post_id": "p1", "author_id": "user-1", "body": "Hello?", "created_at": "2026-12-24T20:02:00.000Z"]
        ])
        let account = makeAccount(transport)
        account.store.addComment("p1", "Yo yo")
        account.store.addComment("p1", "Hello?")
        XCTAssertEqual(account.store.state.extraComments["p1"]?.count, 2)

        await account.refreshSocialFeed()

        let post = try XCTUnwrap(account.socialFeed.first { $0.id == "p1" })
        let comments = Logic.allComments(post, account.store.state)
        XCTAssertEqual(comments.map(\.text), ["Yo yo", "Hello?"])
        XCTAssertEqual(comments.count, 2)
        XCTAssertNil(account.store.state.extraComments["p1"])
    }

    func testOverlappingSendDoesNotInsertTwice() async throws {
        let transport = CommentFeedTransport()
        transport.holdInserts = true
        let account = makeAccount(transport)
        account.socialFeed = [transport.feedPost()]

        async let first: Void = account.addSocialComment(postId: "p1", text: "Yo yo", replyTo: nil)
        try await waitUntil { transport.insertStarted }
        await account.addSocialComment(postId: "p1", text: "Yo yo", replyTo: nil)
        transport.releaseInserts()
        await first

        XCTAssertEqual(transport.insertedBodies, ["Yo yo"])
        let post = try XCTUnwrap(account.socialFeed.first { $0.id == "p1" })
        XCTAssertEqual(Logic.allComments(post, account.store.state).map(\.text), ["Yo yo"])
    }

    func testFailedInsertKeepsTheOptimisticCommentVisible() async throws {
        let transport = CommentFeedTransport()
        transport.failInserts = true
        let account = makeAccount(transport)
        account.socialFeed = [transport.feedPost()]

        await account.addSocialComment(postId: "p1", text: "Yo yo", replyTo: nil)

        let post = try XCTUnwrap(account.socialFeed.first { $0.id == "p1" })
        XCTAssertEqual(Logic.allComments(post, account.store.state).map(\.text), ["Yo yo"])
        XCTAssertEqual(account.store.state.extraComments["p1"]?.map(\.text), ["Yo yo"])
        XCTAssertNotNil(account.socialError)
    }

    private func makeAccount(_ transport: CommentFeedTransport) -> AccountSession {
        let store = AppStore(state: AppState(), persistence: nil)
        store.state.followingIds = ["user-2"]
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

    private func waitUntil(_ predicate: @escaping () -> Bool) async throws {
        for _ in 0..<50 {
            if predicate() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Timed out waiting for comment insert to start")
    }
}

/// Serves a followed author's post and records comment inserts so refresh can
/// return the same rows the client just wrote.
final class CommentFeedTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var comments: [[String: Any]] = []
    private var insertContinuation: CheckedContinuation<Void, Never>?
    var holdInserts = false
    var failInserts = false
    private(set) var insertStarted = false
    private(set) var insertedBodies: [String] = []
    private(set) var insertedIds: [String] = []

    func feedPost() -> FeedPost {
        FeedPost(id: "p1", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "26m", text: "Test", kudos: 0, stats: nil, image: nil, comments: [])
    }

    func seedRemoteComments(_ rows: [[String: Any]]) {
        lock.lock()
        comments = rows
        lock.unlock()
    }

    func releaseInserts() {
        lock.lock()
        holdInserts = false
        let continuation = insertContinuation
        insertContinuation = nil
        lock.unlock()
        continuation?.resume()
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let path = request.url.path
        if request.method == "POST", path.contains("post_comments") {
            lock.lock()
            insertStarted = true
            let shouldHold = holdInserts
            lock.unlock()
            if shouldHold {
                await withCheckedContinuation { continuation in
                    lock.lock()
                    if holdInserts {
                        insertContinuation = continuation
                        lock.unlock()
                    } else {
                        lock.unlock()
                        continuation.resume()
                    }
                }
            }
            if failInserts {
                return json(status: 500, ["message": "insert failed"])
            }
            let rows = decodeRows(request.body)
            lock.lock()
            for row in rows {
                comments.append(row)
                if let body = row["body"] as? String { insertedBodies.append(body) }
                if let id = row["id"] as? String { insertedIds.append(id) }
            }
            lock.unlock()
            return HTTPResponse(status: 201, headers: [:], body: Data())
        }
        if path.contains("/posts") {
            return json(status: 200, [[
                "id": "p1",
                "author_id": "user-2",
                "body": "Test",
                "tag": "note",
                "created_at": "2026-12-24T20:00:00.000Z"
            ]])
        }
        if path.contains("post_comments") {
            lock.lock()
            let rows = comments.map { row -> [String: Any] in
                var next = row
                if next["created_at"] == nil { next["created_at"] = "2026-12-24T20:01:00.000Z" }
                if next["post_id"] == nil { next["post_id"] = "p1" }
                return next
            }
            lock.unlock()
            return json(status: 200, rows)
        }
        return json(status: 200, [])
    }

    private func decodeRows(_ body: Data?) -> [[String: Any]] {
        guard let body else { return [] }
        if let rows = try? JSONSerialization.jsonObject(with: body) as? [[String: Any]] { return rows }
        if let row = try? JSONSerialization.jsonObject(with: body) as? [String: Any] { return [row] }
        return []
    }

    private func json(status: Int, _ value: Any) -> HTTPResponse {
        let body = (try? JSONSerialization.data(withJSONObject: value)) ?? Data("[]".utf8)
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: body)
    }
}
