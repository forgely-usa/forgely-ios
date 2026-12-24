import XCTest
@testable import Forgely

final class NotificationDecodingTests: XCTestCase {
    func testParseLikeCommentFollowAndPostRows() {
        let like = AppNotification.parse([
            "id": "n1",
            "recipient_id": "USER-1",
            "actor_id": "USER-2",
            "kind": "like",
            "post_id": "post-9",
            "comment_preview": NSNull(),
            "body": NSNull(),
            "read_at": NSNull(),
            "created_at": "2026-12-24T03:07:00.000Z"
        ])
        XCTAssertEqual(like?.id, "n1")
        XCTAssertEqual(like?.recipientId, "user-1")
        XCTAssertEqual(like?.actorId, "user-2")
        XCTAssertEqual(like?.kind, .like)
        XCTAssertEqual(like?.postId, "post-9")
        XCTAssertNil(like?.readAt)
        XCTAssertEqual(like?.isUnread, true)
        XCTAssertGreaterThan(like?.createdAt ?? 0, 0)

        let comment = AppNotification.parse([
            "id": "n2",
            "recipient_id": "user-1",
            "actor_id": "user-2",
            "kind": "comment",
            "post_id": "post-9",
            "comment_preview": "Nice set",
            "body": "Nice set",
            "read_at": "2026-12-24T04:00:00.000Z",
            "created_at": "2026-12-24T03:10:00.000Z"
        ])
        XCTAssertEqual(comment?.kind, .comment)
        XCTAssertEqual(comment?.snippet, "Nice set")
        XCTAssertEqual(comment?.isUnread, false)

        XCTAssertEqual(AppNotification.parse(["id": "n3", "recipient_id": "user-1", "actor_id": "user-2", "kind": "follow"])?.kind, .follow)
        XCTAssertEqual(AppNotification.parse(["id": "n4", "recipient_id": "user-1", "actor_id": "user-2", "kind": "post", "post_id": "p1"])?.kind, .post)
        XCTAssertNil(AppNotification.parse(["id": "bad", "kind": "like"]))
        XCTAssertNil(AppNotification.parse(["id": "n5", "recipient_id": "user-1", "actor_id": "user-2", "kind": "share"]))
    }

    func testSentencesUseHandleAndCommentSnippet() {
        var like = sample(.like)
        like.actorHandle = "nk23"
        XCTAssertEqual(like.sentence, "@nk23 liked your post")

        var comment = sample(.comment)
        comment.actorHandle = "nk23"
        comment.commentPreview = "leave the grindy rep"
        XCTAssertEqual(comment.sentence, "@nk23 commented: leave the grindy rep")

        var follow = sample(.follow)
        follow.actorHandle = "nk23"
        XCTAssertEqual(follow.sentence, "@nk23 started following you")
        XCTAssertTrue(follow.opensProfile)

        var post = sample(.post)
        post.actorHandle = "nk23"
        XCTAssertEqual(post.sentence, "@nk23 shared a new post")
        XCTAssertFalse(post.opensProfile)
    }

    func testEnrichAddsDisplayNameAndHandle() {
        let item = sample(.like)
        let profile = PublicProfile(id: "user-2", handle: "nina", displayName: "Nina Park", bio: "", isCreator: false)
        let enriched = NotificationInbox.enrich([item], profiles: [profile])
        XCTAssertEqual(enriched.first?.actorHandle, "nina")
        XCTAssertEqual(enriched.first?.actorShownName, "Nina Park")
        XCTAssertEqual(enriched.first?.sentence, "@nina liked your post")
    }

    private func sample(_ kind: NotificationKind) -> AppNotification {
        AppNotification(
            id: "n-\(kind.rawValue)",
            recipientId: "user-1",
            actorId: "user-2",
            kind: kind,
            postId: kind == .follow ? nil : "post-1",
            commentPreview: nil,
            body: nil,
            readAt: nil,
            createdAt: 1_000
        )
    }
}

final class NotificationInboxStateTests: XCTestCase {
    func testUnreadCountIgnoresReadRows() {
        let unread = sample("a", readAt: nil, createdAt: 30)
        let read = sample("b", readAt: 20, createdAt: 20)
        let older = sample("c", readAt: nil, createdAt: 10)
        XCTAssertEqual(NotificationInbox.unreadCount([unread, read, older]), 2)
        XCTAssertEqual(NotificationInbox.unreadCount([]), 0)
    }

    func testMarkReadAndMarkAllRead() {
        let items = [
            sample("a", readAt: nil, createdAt: 30),
            sample("b", readAt: nil, createdAt: 20),
            sample("c", readAt: 5, createdAt: 10)
        ]
        let one = NotificationInbox.markingRead(items, id: "a", at: 99)
        XCTAssertEqual(one.first { $0.id == "a" }?.readAt, 99)
        XCTAssertNil(one.first { $0.id == "b" }?.readAt)
        XCTAssertEqual(NotificationInbox.unreadCount(one), 1)

        let all = NotificationInbox.markingAllRead(items, at: 100)
        XCTAssertEqual(NotificationInbox.unreadCount(all), 0)
        XCTAssertEqual(all.first { $0.id == "c" }?.readAt, 5)
    }

    func testSortedNewestFirst() {
        let items = [
            sample("old", readAt: nil, createdAt: 10),
            sample("new", readAt: nil, createdAt: 30),
            sample("mid", readAt: nil, createdAt: 20)
        ]
        XCTAssertEqual(NotificationInbox.sorted(items).map(\.id), ["new", "mid", "old"])
    }

    func testMissingSchemaMessages() {
        XCTAssertTrue(NotificationInbox.missingSchema("Could not find the table 'public.notifications' in the schema cache"))
        XCTAssertTrue(NotificationInbox.missingSchema("relation \"public.notifications\" does not exist"))
        XCTAssertTrue(NotificationInbox.missingSchema("Could not find the table public.notifications (PGRST205)"))
        XCTAssertFalse(NotificationInbox.missingSchema("Could not reach the server."))
        XCTAssertFalse(NotificationInbox.missingSchema("Could not find the 'image_path' column of 'posts' in the schema cache"))
    }

    private func sample(_ id: String, readAt: Double?, createdAt: Double) -> AppNotification {
        AppNotification(
            id: id,
            recipientId: "user-1",
            actorId: "user-2",
            kind: .like,
            postId: "post-1",
            commentPreview: nil,
            body: nil,
            readAt: readAt,
            createdAt: createdAt
        )
    }
}

final class NotificationClientTests: XCTestCase {
    func testFetchNotificationsJoinsPublicProfiles() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [[
            "id": "n1",
            "recipient_id": "user-1",
            "actor_id": "user-2",
            "kind": "comment",
            "post_id": "post-9",
            "comment_preview": "Strong",
            "body": "Strong",
            "read_at": NSNull(),
            "created_at": "2026-12-24T03:07:00.000Z"
        ]], matching: { $0.url.path.contains("/notifications") && $0.method == "GET" })
        transport.enqueue(status: 200, json: [[
            "id": "user-2",
            "handle": "nk23",
            "display_name": "Nina",
            "bio": "",
            "is_creator": false
        ]], matching: { $0.url.path.contains("/public_profiles") })
        let social = makeSocial(transport)
        let items = try await social.fetchNotifications(recipientId: "user-1")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.actorHandle, "nk23")
        XCTAssertEqual(items.first?.sentence, "@nk23 commented: Strong")
        XCTAssertEqual(NotificationInbox.unreadCount(items), 1)
        let request = try XCTUnwrap(transport.requests.first { $0.url.path.contains("/notifications") })
        XCTAssertTrue(request.url.absoluteString.contains("recipient_id=eq.user-1"))
    }

    func testMissingNotificationsTableReturnsEmptyInbox() async throws {
        let transport = MockHTTPTransport()
        let missing = HTTPResponse(
            status: 404,
            headers: ["Content-Type": "application/json"],
            body: Data(#"{"message":"Could not find the table 'public.notifications' in the schema cache","code":"PGRST205"}"#.utf8)
        )
        transport.enqueue(missing, matching: { $0.url.path.contains("/notifications") && $0.method == "GET" })
        transport.enqueue(missing, matching: { $0.url.path.contains("/notifications") && $0.method == "PATCH" })
        transport.enqueue(missing, matching: { $0.url.path.contains("/notifications") && $0.method == "PATCH" })
        let social = makeSocial(transport)
        let items = try await social.fetchNotifications(recipientId: "user-1")
        XCTAssertEqual(items, [])
        try await social.markNotificationRead(id: "n1", recipientId: "user-1")
        try await social.markAllNotificationsRead(recipientId: "user-1")
    }

    func testMarkReadPatchesReadAt() async throws {
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 204, headers: [:], body: Data())
        let social = makeSocial(transport)
        try await social.markNotificationRead(id: "n1", recipientId: "user-1")
        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(request.method, "PATCH")
        XCTAssertTrue(request.url.path.hasSuffix("/notifications"))
        XCTAssertTrue(request.url.absoluteString.contains("id=eq.n1"))
        let body = try XCTUnwrap(request.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertNotNil(json["read_at"])
    }

    func testAccountSessionKeepsEmptyInboxWhenOfflineOrSchemaMissing() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let missing = MockHTTPTransport()
        missing.enqueue(
            status: 404,
            json: ["message": "Could not find the table 'public.notifications' in the schema cache"],
            matching: { $0.url.path.contains("/notifications") }
        )
        missing.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: missing, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.refreshNotifications()
        XCTAssertEqual(account.notifications, [])
        XCTAssertEqual(account.unreadNotificationCount, 0)
        XCTAssertTrue(account.notificationsReady)

        let offline = AccountSession(
            store: store,
            config: config,
            transport: FailingHTTPTransport(error: HTTPTransportError.offline("offline")),
            storage: storage,
            queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        )
        await offline.refreshNotifications()
        XCTAssertEqual(offline.notifications, [])
        XCTAssertEqual(offline.unreadNotificationCount, 0)
        XCTAssertTrue(offline.notificationsReady)
        await offline.markNotificationRead("n1")
        await offline.markAllNotificationsRead()
        XCTAssertEqual(offline.unreadNotificationCount, 0)
    }

    func testAccountSessionMarkReadUpdatesUnreadCount() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [
            [
                "id": "n1",
                "recipient_id": "user-1",
                "actor_id": "user-2",
                "kind": "like",
                "post_id": "post-9",
                "read_at": NSNull(),
                "created_at": "2026-12-24T03:07:00.000Z"
            ],
            [
                "id": "n2",
                "recipient_id": "user-1",
                "actor_id": "user-3",
                "kind": "follow",
                "read_at": NSNull(),
                "created_at": "2026-12-24T03:08:00.000Z"
            ]
        ], matching: { $0.url.path.contains("/notifications") && $0.method == "GET" })
        transport.enqueue(status: 200, json: [
            ["id": "user-2", "handle": "nk23", "display_name": "Nina", "bio": "", "is_creator": false],
            ["id": "user-3", "handle": "ada", "display_name": "Ada", "bio": "", "is_creator": false]
        ], matching: { $0.url.path.contains("/public_profiles") })
        transport.fallback = HTTPResponse(status: 204, headers: [:], body: Data())
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.refreshNotifications()
        XCTAssertEqual(account.unreadNotificationCount, 2)
        await account.markNotificationRead("n1")
        XCTAssertEqual(account.unreadNotificationCount, 1)
        XCTAssertEqual(account.notifications.first { $0.id == "n1" }?.isUnread, false)
        await account.markAllNotificationsRead()
        XCTAssertEqual(account.unreadNotificationCount, 0)
    }

    private func makeSocial(_ transport: MockHTTPTransport, storage: SessionStorage = MemorySessionStorage()) -> SocialClient {
        let sessionStorage: SessionStorage
        if let memory = storage as? MemorySessionStorage, memory.load() == nil {
            memory.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
            sessionStorage = memory
        } else {
            sessionStorage = storage
        }
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: sessionStorage)
        return SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
    }
}
