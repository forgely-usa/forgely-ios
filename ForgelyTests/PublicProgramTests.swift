import XCTest
@testable import Forgely

final class PublicProgramTests: XCTestCase {
    func testPublishAndUnpublishTransitions() {
        var draft = blankDraft()
        draft.title = "Garage"
        draft.price = 29
        ProgramPublish.apply(true, to: &draft, isCreator: false)
        XCTAssertTrue(draft.published)
        XCTAssertEqual(draft.price, 0, "non-creators publish free programs")
        let live = ProgramPublish.isPublicRow(published: draft.published)
        XCTAssertTrue(live.isPublic)
        XCTAssertEqual(live.visibility, "public")

        ProgramPublish.apply(false, to: &draft, isCreator: false)
        XCTAssertFalse(draft.published)
        let hidden = ProgramPublish.isPublicRow(published: draft.published)
        XCTAssertFalse(hidden.isPublic)
        XCTAssertEqual(hidden.visibility, "private")

        var paid = blankDraft()
        paid.price = 39
        ProgramPublish.apply(true, to: &paid, isCreator: true)
        XCTAssertEqual(paid.price, 39)
        let row = ProgramRow.from(id: "garage", draft: paid, ownerId: "USER-1", updatedAt: 10)
        XCTAssertTrue(row.isPublic)
        XCTAssertEqual(row.json()["published"] as? Bool, true)
        XCTAssertEqual(row.json()["is_public"] as? Bool, true)
        XCTAssertEqual(row.json()["visibility"] as? String, "public")
        XCTAssertEqual(row.json()["owner_id"] as? String, "user-1")
    }

    func testStorePublishKeepsDayOrderLocal() {
        let store = AppStore(state: AppState(), persistence: nil)
        var draft = blankDraft()
        draft.title = "Garage"
        draft.published = false
        store.addProgram("garage", draft)
        store.setPublished(true, id: "garage")
        XCTAssertTrue(store.state.extraDrafts["garage"]?.published == true)

        var imported = draftToProgram("user-2:remote", {
            var remote = blankDraft()
            remote.title = "Remote"
            remote.published = true
            return remote
        }(), "Nina", priced: false)
        imported.creatorId = "user-2"
        store.importProgram(imported)
        store.startProgram(imported.id, price: 0, weeks: imported.weeks)
        store.setExerciseOrder(programId: imported.id, slot: 0, ids: ["b", "a"])
        XCTAssertEqual(store.state.exerciseOrder[Logic.orderKey(imported.id, 0)], ["b", "a"])
        XCTAssertEqual(Logic.getProgram(store.state, imported.id)?.days.first?.exercises.map(\.id), imported.days.first?.exercises.map(\.id))

        let snap = CloudSync.snapshot(from: store.state, userId: "user-1")
        XCTAssertFalse(snap.programs.contains { $0.id == imported.id || $0.cloudId == imported.id })
        XCTAssertTrue(snap.exerciseOrders.contains { $0.programId == imported.id })
    }

    func testDiscoverMergeDedupesOwnAndCommunityPrograms() {
        var state = AppState()
        state.profile.name = "Matt"
        var draft = blankDraft()
        draft.title = "Garage"
        draft.published = true
        state.extraDrafts["garage"] = draft

        var community = draftToProgram("user-2:nina-plan", {
            var remote = blankDraft()
            remote.title = "Nina plan"
            remote.tagline = "Home strength"
            remote.published = true
            remote.goal = .muscle
            return remote
        }(), "Nina", priced: false)
        community.creatorId = "user-2"

        var duplicateOwn = community
        duplicateOwn.id = "garage"
        duplicateOwn.creatorId = "me"

        let feed = DiscoverCatalog.merge(
            localCatalog: Logic.catalog(state),
            community: [community, duplicateOwn, community]
        )
        XCTAssertEqual(feed.community.filter { $0.id == "garage" }.count, 1)
        XCTAssertEqual(feed.community.filter { $0.id == "user-2:nina-plan" }.count, 1)
        XCTAssertFalse(feed.catalog.contains { $0.id == "garage" })
        XCTAssertTrue(feed.catalog.contains { $0.id == "ember" })
        XCTAssertFalse(feed.community.contains { $0.creatorId == "me" && $0.id != "garage" && $0.title == "Nina plan" })
    }

    func testDiscoverFilterSearchAndGoal() {
        var state = AppState()
        var draft = blankDraft()
        draft.title = "Garage strength"
        draft.tagline = "Barbell days"
        draft.goal = .muscle
        draft.published = true
        state.extraDrafts["garage"] = draft

        var community = draftToProgram("user-2:cut", {
            var remote = blankDraft()
            remote.title = "Cut block"
            remote.tagline = "Easy deficit"
            remote.goal = .fat
            remote.published = true
            return remote
        }(), "Nina Park", priced: false)
        community.creatorId = "USER-2"
        let authors = [
            "user-2": PublicProfile(id: "user-2", handle: "nina", displayName: "Nina Park", bio: "", isCreator: false)
        ]

        let muscle = DiscoverCatalog.feed(state: state, community: [community], goal: .muscle, query: "", authors: authors)
        XCTAssertTrue(muscle.community.contains { $0.id == "garage" })
        XCTAssertFalse(muscle.community.contains { $0.id == "user-2:cut" })

        let searchCreator = DiscoverCatalog.feed(state: state, community: [community], goal: nil, query: "nina", authors: authors)
        XCTAssertEqual(searchCreator.community.map { $0.id }, ["user-2:cut"])

        let searchTitle = DiscoverCatalog.feed(state: state, community: [community], goal: nil, query: "garage", authors: authors)
        XCTAssertTrue(searchTitle.community.contains { $0.title == "Garage strength" })
        XCTAssertFalse(searchTitle.community.contains { $0.id == "user-2:cut" })
    }

    func testCreatorAttributionUsesNormalizedAuthorLookup() {
        var program = draftToProgram("user-2:cut", {
            var remote = blankDraft()
            remote.title = "Cut block"
            remote.published = true
            return remote
        }(), "Nina Park", priced: false)
        program.creatorId = "USER-2"
        let authors = [
            "user-2": PublicProfile(id: "user-2", handle: "nina", displayName: "Nina Park", bio: "", isCreator: false)
        ]
        let attribution = DiscoverCatalog.attribution(for: program, authors: authors)
        XCTAssertEqual(attribution.name, "Nina Park")
        XCTAssertEqual(attribution.handle, "@nina")
    }

    func testProgramRowParseNormalizesOwnerAndKeepsCloudId() throws {
        var draft = blankDraft()
        draft.title = "Remote"
        draft.published = true
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft))
        let row = try XCTUnwrap(ProgramRow.parse([
            "id": "USER-2:my-draft",
            "owner_id": "USER-2",
            "is_public": true,
            "published": true,
            "price_cents": 0,
            "draft": encoded,
            "updated_at": "2026-12-25T00:00:00Z"
        ]))
        XCTAssertEqual(row.ownerId, "user-2")
        XCTAssertEqual(row.id, "my-draft")
        XCTAssertEqual(row.cloudId, "USER-2:my-draft")
        XCTAssertTrue(DiscoverCatalog.isLivePublic(row))

        let mapped = DiscoverCatalog.program(from: row, viewerId: "user-1", ownerName: "Nina", priced: false)
        XCTAssertEqual(mapped.id, "USER-2:my-draft")
        XCTAssertEqual(mapped.creatorId, "user-2")

        let own = DiscoverCatalog.program(from: row, viewerId: "USER-2", ownerName: "Nina", priced: false)
        XCTAssertEqual(own.id, "my-draft")
        XCTAssertEqual(own.creatorId, "me")
    }

    func testPrivateRowsStayOutOfLiveCatalog() {
        var draft = blankDraft()
        draft.published = false
        let row = ProgramRow.from(id: "secret", draft: draft, ownerId: "user-2", updatedAt: 1)
        XCTAssertFalse(DiscoverCatalog.isLivePublic(row))
        XCTAssertTrue(DiscoverCatalog.programs(from: [row], viewerId: nil, authors: [:]).isEmpty)
    }

    func testDiscoverFetchQueriesPublishedPublicRowsAnonymously() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [] as [Any], matching: { $0.url.path.contains("/programs") })
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: MemorySessionStorage())
        let social = SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
        _ = try await social.fetchDiscoverPrograms()
        let request = try XCTUnwrap(transport.requests.first)
        let query = request.url.absoluteString
        XCTAssertTrue(query.contains("is_public=eq.true"))
        XCTAssertTrue(query.contains("published=eq.true"))
        XCTAssertTrue(query.contains("updated_at.desc"))
        XCTAssertEqual(request.headers["apikey"], "anon")
        XCTAssertEqual(request.headers["Authorization"], "Bearer anon")
    }

    func testPublicProfileProgramsNormalizeOwnerId() async throws {
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [] as [Any], matching: { $0.url.absoluteString.contains("owner_id=eq.user-2") })
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: MemorySessionStorage())
        let social = SocialClient(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth))
        _ = try await social.fetchPublicPrograms(ownerId: "USER-2")
        XCTAssertTrue(transport.requests.contains { $0.url.absoluteString.contains("owner_id=eq.user-2") })
        XCTAssertTrue(transport.requests.contains { $0.url.absoluteString.contains("published=eq.true") })
    }

    func testPublishEnsuresProfileThenUpsertsProgram() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        var draft = blankDraft()
        draft.title = "Garage"
        store.addProgram("garage", draft)
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 201, headers: [:], body: Data())
        transport.enqueue(status: 200, json: [] as [Any], matching: { $0.method == "GET" })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.setProgramPublished(true, id: "garage")
        XCTAssertTrue(store.state.extraDrafts["garage"]?.published == true)
        XCTAssertTrue(transport.requests.contains { $0.url.path.contains("/rpc/ensure_own_profile") })
        let upsert = try XCTUnwrap(transport.requests.last { $0.method == "POST" && $0.url.lastPathComponent == "programs" })
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(upsert.body)) as? [[String: Any]])
        XCTAssertEqual(rows.first?["id"] as? String, "user-1:garage")
        XCTAssertEqual(rows.first?["published"] as? Bool, true)
        XCTAssertEqual(rows.first?["is_public"] as? Bool, true)
    }

    func testUnpublishWritesPrivateRow() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        var draft = blankDraft()
        draft.title = "Garage"
        draft.published = true
        store.addProgram("garage", draft)
        let transport = MockHTTPTransport()
        transport.fallback = HTTPResponse(status: 201, headers: [:], body: Data())
        transport.enqueue(status: 200, json: [] as [Any], matching: { $0.method == "GET" })
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "matt@example.com"))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(store: store, config: config, transport: transport, storage: storage, queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json"))
        await account.setProgramPublished(false, id: "garage")
        XCTAssertFalse(store.state.extraDrafts["garage"]?.published == true)
        let upsert = try XCTUnwrap(transport.requests.last { $0.method == "POST" && $0.url.lastPathComponent == "programs" })
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(upsert.body)) as? [[String: Any]])
        XCTAssertEqual(rows.first?["published"] as? Bool, false)
        XCTAssertEqual(rows.first?["is_public"] as? Bool, false)
        XCTAssertEqual(rows.first?["visibility"] as? String, "private")
    }

    func testRefreshDiscoverLoadsOtherUsersProgramsSignedOut() async throws {
        let store = AppStore(state: AppState(), persistence: nil)
        var draft = blankDraft()
        draft.title = "Nina plan"
        draft.published = true
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft))
        let transport = MockHTTPTransport()
        transport.enqueue(status: 200, json: [[
            "id": "user-2:nina-plan",
            "owner_id": "USER-2",
            "is_public": true,
            "published": true,
            "price_cents": 0,
            "draft": encoded,
            "updated_at": "2026-12-25T12:00:00Z"
        ]], matching: { $0.url.path.contains("/programs") })
        transport.enqueue(status: 200, json: [[
            "id": "user-2",
            "handle": "nina",
            "display_name": "Nina Park",
            "bio": "",
            "is_creator": false
        ]], matching: { $0.url.path.contains("/public_profiles") })
        transport.fallback = HTTPResponse(status: 200, headers: [:], body: Data("[]".utf8))
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon", callbackURL: URL(string: "forgely://auth-callback")!)
        let account = AccountSession(
            store: store,
            config: config,
            transport: transport,
            storage: MemorySessionStorage(),
            queueURL: FileManager.default.temporaryDirectory.appendingPathComponent("q-\(UUID().uuidString).json")
        )
        await account.refreshDiscoverPrograms()
        XCTAssertEqual(account.communityPrograms.map(\.id), ["user-2:nina-plan"])
        XCTAssertEqual(account.communityPrograms.first?.creatorId, "user-2")
        XCTAssertEqual(account.person(for: "user-2").name, "Nina Park")
        XCTAssertEqual(account.person(for: "USER-2").handle, "@nina")
        XCTAssertNotNil(account.program(for: "user-2:nina-plan"))
    }

    func testRankPrefersNewerUpdatedAt() {
        var older = draftToProgram("a", blankDraft(), "A")
        older.title = "Older"
        var newer = draftToProgram("b", blankDraft(), "B")
        newer.title = "Newer"
        let ranked = DiscoverCatalog.rank([older, newer], updatedAt: ["a": 10, "b": 20])
        XCTAssertEqual(ranked.map(\.id), ["b", "a"])
    }
}
