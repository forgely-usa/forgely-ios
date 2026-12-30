import XCTest
@testable import Forgely

final class ContentFilterTests: XCTestCase {
    func testSevereHarassmentAndThreatsAreBlocked() {
        XCTAssertFalse(ContentFilter.isAllowed("you are a retard"))
        XCTAssertFalse(ContentFilter.isAllowed("kill yourself"))
        XCTAssertFalse(ContentFilter.isAllowed("KYS"))
        XCTAssertFalse(ContentFilter.isAllowed("I will kill you after this"))
        XCTAssertFalse(ContentFilter.isAllowed("go kill yourself"))
        XCTAssertNotNil(ContentFilter.violation(in: "white power"))
        XCTAssertEqual(
            ContentFilter.violation(in: "kill yourself"),
            ContentFilter.violationMessage
        )
    }

    func testGymAndNutritionLanguageStaysAllowed() {
        let allowed = [
            "assault bike",
            "Assault Bike intervals",
            "snatch",
            "hit a snatch PR",
            "clean and jerk",
            "Clean and Jerk 225",
            "chicken breast",
            "grilled chicken breast and rice",
            "breast",
            "killer leg day",
            "crushed it",
            "hell yeah",
            "butt",
            "cocktail",
            "Nice work on the assault bike, killer leg day."
        ]
        for phrase in allowed {
            XCTAssertTrue(ContentFilter.isAllowed(phrase), phrase)
            XCTAssertNil(ContentFilter.violation(in: phrase), phrase)
        }
    }

    func testWordBoundariesDoNotFlagInnocentSubstrings() {
        XCTAssertTrue(ContentFilter.isAllowed("classic pump"))
        XCTAssertTrue(ContentFilter.isAllowed("snatched the win"))
        XCTAssertTrue(ContentFilter.isAllowed("assistant coach"))
    }
}

final class ReportPayloadTests: XCTestCase {
    func testValidPostReportNormalizesReporterAndKeepsPostId() throws {
        let payload = try XCTUnwrap(ReportPayload.make(
            reporterId: "USER-1",
            targetType: .post,
            targetId: "post-abc",
            reason: ReportReason.spam.rawValue,
            details: "  repeated ads  "
        ))
        XCTAssertEqual(payload.reporterId, "user-1")
        XCTAssertEqual(payload.targetType, .post)
        XCTAssertEqual(payload.targetId, "post-abc")
        XCTAssertEqual(payload.reason, "Spam")
        XCTAssertEqual(payload.details, "repeated ads")
        let json = payload.json()
        XCTAssertEqual(json["reporter_id"] as? String, "user-1")
        XCTAssertEqual(json["target_type"] as? String, "post")
        XCTAssertEqual(json["target_id"] as? String, "post-abc")
        XCTAssertEqual(json["reason"] as? String, "Spam")
        XCTAssertEqual(json["details"] as? String, "repeated ads")
        XCTAssertEqual(json["status"] as? String, "open")
    }

    func testUserReportNormalizesTargetAndRejectsSelfReports() {
        let payload = ReportPayload.make(
            reporterId: "user-1",
            targetType: .user,
            targetId: "USER-2",
            reason: ReportReason.harassment.rawValue,
            details: "   "
        )
        XCTAssertEqual(payload?.targetId, "user-2")
        XCTAssertNil(payload?.details)
        XCTAssertNil(ReportPayload.make(
            reporterId: "user-1",
            targetType: .user,
            targetId: "USER-1",
            reason: ReportReason.other.rawValue,
            details: nil
        ))
    }

    func testRejectsUnknownReasonAndEmptyTarget() {
        XCTAssertNil(ReportPayload.make(
            reporterId: "user-1",
            targetType: .comment,
            targetId: "c1",
            reason: "Not a real reason",
            details: nil
        ))
        XCTAssertNil(ReportPayload.make(
            reporterId: "user-1",
            targetType: .comment,
            targetId: "  ",
            reason: ReportReason.hate.rawValue,
            details: nil
        ))
        XCTAssertNil(ReportPayload.make(
            reporterId: "",
            targetType: .post,
            targetId: "p1",
            reason: ReportReason.spam.rawValue,
            details: nil
        ))
    }
}

final class SafetyFilterTests: XCTestCase {
    func testBlockedAuthorsAreFilteredAcrossPostsCommentsNotificationsAndSearch() {
        let posts = [
            FeedPost(id: "keep", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "1m", text: "A", kudos: 0, stats: nil, image: nil, comments: []),
            FeedPost(id: "gone", programId: "", authorId: "USER-9", kind: "note", pinned: nil, time: "1m", text: "B", kudos: 0, stats: nil, image: nil, comments: []),
            FeedPost(id: "hidden", programId: "", authorId: "user-2", kind: "note", pinned: nil, time: "1m", text: "C", kudos: 0, stats: nil, image: nil, comments: [])
        ]
        let visible = SafetyFilter.visiblePosts(posts, hidden: ["hidden"], blocked: ["user-9"])
        XCTAssertEqual(visible.map(\.id), ["keep"])

        let comments = [
            Comment(id: "c1", authorId: "user-2", text: "ok", time: "1m", replyTo: nil),
            Comment(id: "c2", authorId: "USER-9", text: "nope", time: "1m", replyTo: nil),
            Comment(id: "c3", authorId: "me", text: "mine", time: "1m", replyTo: nil)
        ]
        XCTAssertEqual(SafetyFilter.visibleComments(comments, blocked: ["user-9"]).map(\.id), ["c1", "c3"])

        let notes = [
            AppNotification(id: "n1", recipientId: "me", actorId: "USER-9", kind: .like, postId: "p", commentPreview: nil, body: nil, readAt: nil, createdAt: 1),
            AppNotification(id: "n2", recipientId: "me", actorId: "user-2", kind: .follow, postId: nil, commentPreview: nil, body: nil, readAt: nil, createdAt: 2)
        ]
        XCTAssertEqual(SafetyFilter.visibleNotifications(notes, blocked: ["user-9"]).map(\.id), ["n2"])

        let people = [
            PublicProfile(id: "USER-9", handle: "blocked", displayName: "Blocked", bio: "", isCreator: false),
            PublicProfile(id: "user-2", handle: "ok", displayName: "OK", bio: "", isCreator: false),
            PublicProfile(id: "me-id", handle: "me", displayName: "Me", bio: "", isCreator: false)
        ]
        let searched = SafetyFilter.visibleProfiles(people, blocked: ["user-9"], excluding: "ME-ID")
        XCTAssertEqual(searched.map(\.id), ["user-2"])
    }

    func testUuidComparisonsAreCaseInsensitive() {
        XCTAssertTrue(SafetyFilter.isBlocked("AbC-123", blocked: ["abc-123"]))
        XCTAssertTrue(SocialID.matches("AbC-123", "abc-123"))
        XCTAssertEqual(SafetyFilter.normalizeIds(["USER-1", "user-1", "User-1"]), ["user-1"])
        let merged = PostPhotos.mergedFeed(
            social: [FeedPost(id: "p1", programId: "", authorId: "USER-9", kind: "note", pinned: nil, time: "1m", text: "Hi", kudos: 0, stats: nil, image: nil, comments: [])],
            local: [],
            hidden: [],
            blocked: ["user-9"]
        )
        XCTAssertTrue(merged.isEmpty)
    }

    func testMissingSafetySchemaIsDetected() {
        XCTAssertTrue(SafetyFilter.missingSchema("Could not find the table 'public.blocks' in the schema cache", table: "blocks"))
        XCTAssertTrue(SafetyFilter.missingSchema("relation \"hidden_posts\" does not exist", table: "hidden_posts"))
        XCTAssertFalse(SafetyFilter.missingSchema("Could not reach the server.", table: "reports"))
        XCTAssertTrue(SafetyFilter.missingColumn("Could not find the 'community_guidelines_accepted_at' column of 'profiles' in the schema cache", column: "community_guidelines_accepted_at"))
    }
}

final class CommunityGuidelinesGateTests: XCTestCase {
    func testFirstPostRequiresAcceptanceAndLaterPostsDoNot() {
        XCTAssertTrue(CommunityGuidelines.needsAcceptance(nil))
        XCTAssertFalse(CommunityGuidelines.needsAcceptance(Date()))
        var state = AppState()
        XCTAssertTrue(CommunityGuidelines.needsAcceptance(state.communityGuidelinesAcceptedAt))
        state.communityGuidelinesAcceptedAt = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(CommunityGuidelines.needsAcceptance(state.communityGuidelinesAcceptedAt))
    }

    func testStoreRecordsAcceptanceOnce() {
        let store = AppStore(state: AppState(), persistence: nil)
        XCTAssertNil(store.state.communityGuidelinesAcceptedAt)
        let first = Date(timeIntervalSince1970: 100)
        store.acceptCommunityGuidelines(at: first)
        XCTAssertEqual(store.state.communityGuidelinesAcceptedAt, first)
        store.acceptCommunityGuidelines(at: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(store.state.communityGuidelinesAcceptedAt, first)
    }

    func testSupportContactIsPublished() {
        XCTAssertEqual(SupportContact.email, "mattvruno@icloud.com")
        XCTAssertEqual(SupportContact.mailtoURL.absoluteString, "mailto:mattvruno@icloud.com")
    }
}

final class ReportSubmitTests: XCTestCase {
    func testSubmitReportEnsuresProfileThenInsertsRow() async throws {
        let transport = ReportTransport()
        let social = makeSocial(transport)
        let payload = try XCTUnwrap(ReportPayload.make(
            reporterId: "USER-1",
            targetType: .post,
            targetId: "post-1",
            reason: ReportReason.spam.rawValue,
            details: "ads"
        ))
        try await social.submitReport(payload)
        XCTAssertTrue(transport.paths.contains { $0.contains("/rpc/ensure_own_profile") })
        let insert = try XCTUnwrap(transport.requests.last { $0.url.path.hasSuffix("/reports") && $0.method == "POST" })
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(insert.body)) as? [[String: Any]])
        XCTAssertEqual(rows.first?["reporter_id"] as? String, "user-1")
        XCTAssertEqual(rows.first?["target_id"] as? String, "post-1")
        XCTAssertEqual(rows.first?["reason"] as? String, "Spam")
    }

    func testBlockWritesNormalizedIds() async throws {
        let transport = ReportTransport()
        let social = makeSocial(transport)
        try await social.blockUser(blockerId: "USER-1", blockedId: "USER-9")
        let insert = try XCTUnwrap(transport.requests.last { $0.url.path.hasSuffix("/blocks") && $0.method == "POST" })
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(insert.body)) as? [[String: Any]])
        XCTAssertEqual(rows.first?["blocker_id"] as? String, "user-1")
        XCTAssertEqual(rows.first?["blocked_id"] as? String, "user-9")
    }

    private func makeSocial(_ transport: ReportTransport) -> SocialClient {
        let config = SupabaseConfig(url: URL(string: "https://example.supabase.co")!, anonKey: "anon-test-key", callbackURL: URL(string: "forgely://auth-callback")!)
        let storage = MemorySessionStorage()
        storage.save(AuthSession(accessToken: "access", refreshToken: "refresh", expiresAt: Date().addingTimeInterval(3600), userId: "user-1", email: "a@b.c"))
        let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
        let rest = SupabaseRESTClient(config: config, transport: transport, auth: auth)
        return SocialClient(rest: rest)
    }
}

private final class ReportTransport: HTTPTransport, @unchecked Sendable {
    var requests: [HTTPRequest] = []
    var paths: [String] { requests.map(\.url.path) }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        if request.url.path.contains("/rpc/ensure_own_profile") {
            return json(200, NSNull())
        }
        if request.method == "POST" {
            return HTTPResponse(status: 201, headers: [:], body: Data())
        }
        if request.method == "DELETE" {
            return HTTPResponse(status: 204, headers: [:], body: Data())
        }
        return json(200, [])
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
