import XCTest
@testable import Forgely

final class PostPhotoTests: XCTestCase {
    func testStoragePathAndCacheNameStayFilesystemSafe() {
        XCTAssertEqual(PostPhotos.storagePath(userId: "user-1", postId: "post-abc"), "user-1/post-abc.jpg")
        XCTAssertEqual(PostPhotos.storagePath(userId: "a/b", postId: "p/1"), "a-b/p-1.jpg")
        XCTAssertEqual(PostPhotos.cacheFileName(postId: "post-abc"), "remote-post-abc.jpg")
        XCTAssertTrue(PostPhotos.isRemotePath("user-1/post-abc.jpg"))
        XCTAssertTrue(PostPhotos.isLocalFileName("img-abc.jpg"))
        XCTAssertFalse(PostPhotos.isLocalFileName("user-1/post-abc.jpg"))
    }

    func testJPEGMagicBytes() {
        XCTAssertTrue(PostPhotos.looksLikeJPEG(Data([0xFF, 0xD8, 0xFF, 0xE0])))
        XCTAssertFalse(PostPhotos.looksLikeJPEG(Data("not-a-jpeg".utf8)))
        XCTAssertFalse(PostPhotos.looksLikeJPEG(Data()))
    }

    func testMergedFeedKeepsLocalPhotoOnOwnSocialPost() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("forgely-photo-\(UUID().uuidString)", isDirectory: true)
        MediaFiles.rootOverride = folder
        defer { MediaFiles.rootOverride = nil; try? FileManager.default.removeItem(at: folder) }
        let name = try MediaFiles.write(Data([0xFF, 0xD8, 0xFF, 0x00]), name: "img-local.jpg")
        let local = FeedPost(id: "p1", programId: "", authorId: "me", kind: "note", pinned: nil, time: "Now", text: "Lift", kudos: 0, stats: nil, image: name, comments: [])
        let social = FeedPost(id: "p1", programId: "", authorId: "me", kind: "note", pinned: nil, time: "1m", text: "Lift", kudos: 2, stats: nil, image: nil, comments: [])
        let merged = PostPhotos.mergedFeed(social: [social], local: [local])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.image, name)
        XCTAssertEqual(merged.first?.kudos, 2)
    }

    func testMergedFeedSurfacesUnsyncedLocalPosts() {
        let local = FeedPost(id: "local-1", programId: "", authorId: "me", kind: "note", pinned: nil, time: "Just now", text: "Offline", kudos: 0, stats: nil, image: "img.jpg", comments: [])
        let social = FeedPost(id: "remote-1", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "2m", text: "Hi", kudos: 0, stats: nil, image: nil, comments: [])
        let merged = PostPhotos.mergedFeed(social: [social], local: [local])
        XCTAssertEqual(merged.map(\.id), ["local-1", "remote-1"])
        XCTAssertEqual(merged.first?.image, "img.jpg")
    }

    func testMergedFeedHonorsHiddenAndBlocked() {
        let social = [
            FeedPost(id: "keep", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "1m", text: "A", kudos: 0, stats: nil, image: nil, comments: []),
            FeedPost(id: "hide", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "1m", text: "B", kudos: 0, stats: nil, image: nil, comments: []),
            FeedPost(id: "block", programId: "", authorId: "user-9", kind: "note", pinned: nil, time: "1m", text: "C", kudos: 0, stats: nil, image: nil, comments: [])
        ]
        let merged = PostPhotos.mergedFeed(social: social, local: [], hidden: ["hide"], blocked: ["user-9"])
        XCTAssertEqual(merged.map(\.id), ["keep"])
    }

    func testMissingSchemaDetectsPhotoColumnErrors() {
        XCTAssertTrue(PostPhotos.missingSchema("Could not find the 'image_path' column of 'posts' in the schema cache"))
        XCTAssertTrue(PostPhotos.missingSchema("column posts.image_path does not exist"))
        XCTAssertFalse(PostPhotos.missingSchema("Could not reach the server."))
    }

    func testPublishRetriesWithoutImagePathWhenColumnMissing() async throws {
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 404, headers: [:], body: Data("{\"message\":\"missing rpc\"}".utf8))
        transport.enqueue(status: 400, json: ["message": "Could not find the 'image_path' column of 'posts' in the schema cache"], matching: { $0.url.path.contains("/posts") })
        transport.enqueue(status: 201, json: [], matching: { $0.url.path.contains("/posts") })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let social = makeSocial(transport, storage: storage)
        try await social.publishPost(id: "p1", authorId: "user-1", body: "Photo day", tag: "note", programId: nil, imagePath: "user-1/p1.jpg")
        XCTAssertEqual(transport.requests.filter { $0.url.path.contains("/posts") }.count, 2)
        let retry = try XCTUnwrap(transport.requests.last?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: retry) as? [[String: Any]])
        XCTAssertNil(json.first?["image_path"])
        XCTAssertEqual(json.first?["body"] as? String, "Photo day")
    }

    func testVisiblePostsMatchFollowedAuthorsRegardlessOfUUIDCase() {
        let post = SocialPostRow(id: "p1", authorId: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", body: "Hi", tag: "note", programId: nil, createdAt: 10)
        let visible = SocialFeed.visiblePosts(
            [post],
            followingIds: ["aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"],
            myId: "11111111-2222-3333-4444-555555555555"
        )
        XCTAssertEqual(visible.map(\.id), ["p1"])
        XCTAssertEqual(SocialID.inFilter(["BBBB", "aaaa"]), "in.(\"aaaa\",\"bbbb\")")
    }

    func testFetchFeedFallsBackWhenImagePathColumnIsMissing() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 400, json: ["message": "Could not find the 'image_path' column of 'posts' in the schema cache"], matching: { $0.url.absoluteString.contains("image_path") })
        transport.enqueue(status: 200, json: [[
            "id": "p-follow",
            "author_id": "USER-2",
            "body": "Squats",
            "tag": "workout",
            "created_at": "2026-12-24T03:07:00.000Z"
        ]], matching: { $0.url.path.contains("/posts") && !$0.url.absoluteString.contains("image_path") })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let social = makeSocial(transport, storage: storage)
        let rows = try await social.fetchFeed(authorIds: ["user-2"])
        XCTAssertEqual(rows.map(\.id), ["p-follow"])
        XCTAssertEqual(rows.first?.authorId, "user-2")
        XCTAssertEqual(rows.first?.body, "Squats")
    }

    func testPublishInsertsPostAndRetriesWithoutImagePath() async throws {
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 404, headers: [:], body: Data("{\"message\":\"Could not find the function public.publish_feed_post\"}".utf8))
        transport.enqueue(status: 400, json: ["message": "Could not find the 'image_path' column of 'posts' in the schema cache"], matching: { $0.url.path.contains("/posts") && $0.method == "POST" })
        transport.enqueue(status: 201, json: [], matching: { $0.url.path.contains("/posts") && $0.method == "POST" })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "USER-1", email: "matt@example.com"))
        let social = makeSocial(transport, storage: storage)
        try await social.publishPost(id: "p1", authorId: "USER-1", body: "Hello feed", tag: "note", programId: nil, imagePath: "user-1/p1.jpg")
        let postWrites = transport.requests.filter { $0.url.path.contains("/posts") && $0.method == "POST" }
        XCTAssertGreaterThanOrEqual(postWrites.count, 2)
        let last = try XCTUnwrap(postWrites.last?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [[String: Any]])
        XCTAssertNil(json.first?["image_path"])
        XCTAssertEqual(json.first?["author_id"] as? String, "user-1")
        XCTAssertEqual(json.first?["body"] as? String, "Hello feed")
    }

    func testFetchFeedParsesImagePathAndFallsBackWhenColumnMissing() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [[
            "id": "p1",
            "author_id": "user-2",
            "body": "PR",
            "tag": "pr",
            "program_id": "ember",
            "created_at": "2026-12-24T03:07:00.000Z",
            "image_path": "user-2/p1.jpg",
            "workout_summary": ["stats": [["label": "Lift", "value": "Bench"]]]
        ]], matching: { $0.url.absoluteString.contains("image_path") })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let social = makeSocial(transport, storage: storage)
        let rows = try await social.fetchFeed(authorIds: ["user-2"])
        XCTAssertEqual(rows.first?.imagePath, "user-2/p1.jpg")
        XCTAssertEqual(rows.first?.stats?.first?.value, "Bench")
        let feed = rows[0].asFeedPost(liked: false, likeCount: 0, comments: [])
        XCTAssertEqual(feed.imagePath, "user-2/p1.jpg")
        XCTAssertEqual(feed.stats?.first?.label, "Lift")
    }

    func testStorageUploadSendsJPEGToOwnerFolder() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: ["Key": "post-photos/user-1/p1.jpg"], matching: { $0.url.path.contains("/storage/v1/object/post-photos/") })
        let sessionStorage = MemorySessionStorage()
        sessionStorage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: sessionStorage)
        let client = SupabaseStorageClient(config: config, transport: transport, auth: auth)
        try await client.uploadJPEG(path: "user-1/p1.jpg", data: Data([0xFF, 0xD8, 0xFF, 0x00]))
        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(request.method, "POST")
        XCTAssertTrue(request.url.path.hasSuffix("/storage/v1/object/post-photos/user-1/p1.jpg"))
        XCTAssertEqual(request.headers["Content-Type"], "image/jpeg")
        XCTAssertEqual(request.headers["x-upsert"], "true")
    }

    private func makeSocial(_ transport: MockHTTPTransport, storage: SessionStorage) -> SocialClient {
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        return SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
    }
}

final class ProfileContentTests: XCTestCase {
    func testOwnPostsPreferLocalHistoryAndSkipHidden() {
        var state = AppState()
        state.userPosts = [
            FeedPost(id: "mine", programId: "", authorId: "me", kind: "note", pinned: nil, time: "Now", text: "Mine", kudos: 0, stats: nil, image: "a.jpg", comments: []),
            FeedPost(id: "gone", programId: "", authorId: "me", kind: "note", pinned: nil, time: "Now", text: "Hidden", kudos: 0, stats: nil, image: nil, comments: [])
        ]
        state.hiddenPostIds = ["gone"]
        let social = [
            FeedPost(id: "mine", programId: "", authorId: "me", kind: "note", pinned: nil, time: "1m", text: "Mine", kudos: 1, stats: nil, image: nil, comments: []),
            FeedPost(id: "other", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "1m", text: "Other", kudos: 0, stats: nil, image: nil, comments: [])
        ]
        let posts = ProfileContent.ownPosts(state, social: social)
        XCTAssertEqual(posts.map(\.id), ["mine"])
        XCTAssertEqual(posts.first?.image, "a.jpg")
        let mixed = ProfileContent.publicPosts(
            social: [FeedPost(id: "p2", programId: "", authorId: "USER-2", kind: "note", pinned: nil, time: "1m", text: "Hi", kudos: 0, stats: nil, image: nil, comments: [])],
            authorId: "user-2",
            hidden: [],
            blocked: []
        )
        XCTAssertEqual(mixed.map(\.id), ["p2"])
    }

    func testOwnProgramsListsOnlyPublishedDrafts() {
        var state = AppState()
        state.draft.title = "Public block"
        state.draft.published = true
        state.extraDrafts["secret"] = {
            var draft = CreatorDraft()
            draft.title = "Secret"
            draft.published = false
            return draft
        }()
        let programs = ProfileContent.ownPrograms(state)
        XCTAssertEqual(programs.map(\.title), ["Public block"])
    }

    func testPublicStatsParseSharedAndHiddenPayloads() {
        let hidden = PublicProfileStats.parse(["shared": false])
        XCTAssertFalse(hidden.shared)
        let shared = PublicProfileStats.parse([
            "shared": true,
            "sessions": 4,
            "cardio": 2,
            "prs": [["id": "pr1", "exercise": "Bench press", "weight": 185, "reps": 5, "detail": "Week 2"]],
            "activity": [["id": "w1", "kind": "workout", "title": "Session", "detail": "ember", "at": 200]]
        ] as [String: Any])
        XCTAssertTrue(shared.shared)
        XCTAssertEqual(shared.sessions, 4)
        XCTAssertEqual(shared.prs.first?.exercise, "Bench press")
        XCTAssertEqual(shared.activity.first?.id, "w1")
    }

    func testStreakCountsConsecutiveLoggedDays() {
        var state = AppState()
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = Date()
        let yesterday = Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: today)!
        state.cardioLogs = [
            CardioLog(id: "c1", date: formatter.string(from: today), activity: "Walk", minutes: 20, miles: nil, incline: nil, speed: nil, notes: "", sessionKey: nil),
            CardioLog(id: "c2", date: formatter.string(from: yesterday), activity: "Walk", minutes: 20, miles: nil, incline: nil, speed: nil, notes: "", sessionKey: nil)
        ]
        XCTAssertEqual(ProfileContent.streakDays(state, now: today), 2)
    }

    func testFollowCountsHitFollowsTable() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [["follower_id": "a"], ["follower_id": "b"]], matching: { $0.url.absoluteString.contains("following_id=eq.user-1") })
        transport.enqueue(status: 200, json: [["following_id": "c"]], matching: { $0.url.absoluteString.contains("follower_id=eq.user-1") })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        let social = SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
        let counts = try await social.followCounts(userId: "user-1")
        XCTAssertEqual(counts.followers, 2)
        XCTAssertEqual(counts.following, 1)
    }

    func testOwnFollowCountsRefreshFromSupabase() async {
        let store = AppStore(state: AppState(), persistence: nil)
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        transport.enqueue(status: 200, json: [["follower_id": "user-2"], ["follower_id": "user-3"]], matching: { $0.method == "GET" && $0.url.absoluteString.contains("following_id=eq.user-1") })
        transport.enqueue(status: 200, json: [["following_id": "user-2"]], matching: { $0.method == "GET" && $0.url.absoluteString.contains("follower_id=eq.user-1") })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.refreshOwnFollowCounts()
        XCTAssertEqual(account.ownFollowerCount, 2)
        XCTAssertEqual(account.ownFollowingCount, 1)
    }
}
