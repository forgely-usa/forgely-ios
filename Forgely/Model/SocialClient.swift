import Foundation

struct PublicProfile: Equatable, Hashable, Identifiable, Codable {
    var id: String
    var handle: String
    var displayName: String
    var bio: String
    var isCreator: Bool
    var followerCount: Int = 0
    var followingCount: Int = 0
    var isFollowing: Bool = false

    var shownHandle: String { Username.display(handle) }
    var shownName: String { displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? shownHandle : displayName }

    static func parse(_ row: [String: Any]) -> PublicProfile? {
        guard let id = JSONValue.string(row["id"]), !id.isEmpty else { return nil }
        return PublicProfile(
            id: SocialID.normalize(id),
            handle: Username.normalize(JSONValue.string(row["handle"]) ?? ""),
            displayName: JSONValue.string(row["display_name"]) ?? "",
            bio: JSONValue.string(row["bio"]) ?? "",
            isCreator: JSONValue.bool(row["is_creator"]) ?? false,
            followerCount: JSONValue.int(row["follower_count"]) ?? 0,
            followingCount: JSONValue.int(row["following_count"]) ?? 0,
            isFollowing: JSONValue.bool(row["is_following"]) ?? false
        )
    }
}

struct SocialPostRow: Equatable {
    var id: String
    var authorId: String
    var body: String
    var tag: String?
    var programId: String?
    var createdAt: Double
    var imagePath: String? = nil
    var stats: [StatPair]? = nil

    static func parse(_ row: [String: Any]) -> SocialPostRow? {
        guard let id = JSONValue.string(row["id"]), let author = JSONValue.string(row["author_id"]) else { return nil }
        return SocialPostRow(
            id: id,
            authorId: SocialID.normalize(author),
            body: JSONValue.string(row["body"]) ?? "",
            tag: JSONValue.string(row["tag"]),
            programId: JSONValue.string(row["program_id"]),
            createdAt: ISO8601Stamp.ms(from: row["created_at"]),
            imagePath: JSONValue.string(row["image_path"]),
            stats: parseStats(row["workout_summary"])
        )
    }

    func asFeedPost(liked: Bool, likeCount: Int, comments: [Comment]) -> FeedPost {
        FeedPost(
            id: id,
            programId: programId ?? "",
            authorId: authorId,
            kind: tag ?? "note",
            pinned: nil,
            time: SocialFeed.relativeTime(createdAt),
            text: body,
            kudos: max(0, likeCount - (liked ? 1 : 0)),
            stats: stats,
            image: imagePath,
            imagePath: imagePath,
            comments: comments
        )
    }

    static func parseStats(_ value: Any?) -> [StatPair]? {
        let rows: [[String: Any]]
        if let list = value as? [[String: Any]] {
            rows = list
        } else if let object = value as? [String: Any], let list = object["stats"] as? [[String: Any]] {
            rows = list
        } else {
            return nil
        }
        let stats = rows.compactMap { item -> StatPair? in
            guard let label = JSONValue.string(item["label"]), let value = JSONValue.string(item["value"]) else { return nil }
            return StatPair(label: label, value: value)
        }
        return stats.isEmpty ? nil : stats
    }
}

enum SocialID {
    /// Supabase UUIDs can arrive in mixed case. Compare and query them in lowercase.
    static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func matches(_ lhs: String, _ rhs: String) -> Bool {
        normalize(lhs) == normalize(rhs)
    }

    /// PostgREST `in.()` values. Quote each id so UUID hyphens stay intact.
    static func inFilter(_ ids: [String]) -> String {
        let unique = Array(Set(ids.map(normalize).filter { !$0.isEmpty })).sorted()
        let quoted = unique.map { "\"\($0)\"" }.joined(separator: ",")
        return "in.(\(quoted))"
    }
}

enum SocialFeed {
    static func visiblePosts(
        _ posts: [SocialPostRow],
        followingIds: Set<String>,
        myId: String?,
        hidden: [String] = [],
        blocked: [String] = []
    ) -> [SocialPostRow] {
        let following = Set(followingIds.map(SocialID.normalize))
        let me = myId.map(SocialID.normalize)
        let hiddenSet = Set(hidden)
        let blockedSet = Set(blocked.map(SocialID.normalize))
        return posts
            .filter { row in
                if hiddenSet.contains(row.id) || blockedSet.contains(SocialID.normalize(row.authorId)) { return false }
                if let me, SocialID.matches(row.authorId, me) { return true }
                return following.contains(SocialID.normalize(row.authorId))
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func relativeTime(_ ms: Double) -> String {
        guard ms > 0 else { return "Just now" }
        let delta = Date().timeIntervalSince1970 - (ms / 1000)
        if delta < 60 { return "Just now" }
        if delta < 3600 { return "\(Int(delta / 60))m" }
        if delta < 86_400 { return "\(Int(delta / 3600))h" }
        return "\(Int(delta / 86_400))d"
    }
}

/// Username checks, people search, follows, and the followed-users feed.
final class SocialClient: @unchecked Sendable {
    let rest: SupabaseRESTClient

    init(rest: SupabaseRESTClient) {
        self.rest = rest
    }

    func updateOwnHandle(_ raw: String, userId: String) async throws {
        let handle = Username.normalize(raw)
        try await rest.update(
            table: "profiles",
            query: ["id": "eq.\(SocialID.normalize(userId))"],
            values: ["handle": handle]
        )
    }

    func isUsernameAvailable(_ raw: String) async throws -> Bool {
        let candidate = Username.normalize(raw)
        guard Username.isValid(candidate) else { return false }
        let value = try await rest.rpc("is_username_available", args: ["candidate": candidate], allowAnonymous: true)
        if let flag = value as? Bool { return flag }
        if let flag = JSONValue.bool(value) { return flag }
        if let text = JSONValue.string(value)?.lowercased() { return text == "true" }
        return false
    }

    func searchUsers(query: String, limit: Int = 20) async throws -> [PublicProfile] {
        let value = try await rest.rpc("search_users", args: ["query": query, "lim": limit], allowAnonymous: true)
        let rows = value as? [[String: Any]] ?? []
        return rows.compactMap(PublicProfile.parse)
    }

    func publicProfile(id: String) async throws -> PublicProfile? {
        let rows = try await rest.select(
            table: "public_profiles",
            query: ["id": "eq.\(SocialID.normalize(id))", "select": "id,handle,display_name,bio,is_creator"],
            allowAnonymous: true
        )
        return rows.first.flatMap(PublicProfile.parse)
    }

    func publicProfiles(ids: [String]) async throws -> [PublicProfile] {
        let unique = Array(Set(ids.map(SocialID.normalize).filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        let rows = try await rest.select(
            table: "public_profiles",
            query: ["id": SocialID.inFilter(unique), "select": "id,handle,display_name,bio,is_creator"],
            allowAnonymous: true
        )
        return rows.compactMap(PublicProfile.parse)
    }

    func followingIds(userId: String) async throws -> [String] {
        let rows = try await rest.select(table: "follows", query: ["follower_id": "eq.\(SocialID.normalize(userId))", "select": "following_id"])
        return rows.compactMap { JSONValue.string($0["following_id"]).map(SocialID.normalize) }
    }

    func followerIds(userId: String) async throws -> [String] {
        let rows = try await rest.select(table: "follows", query: ["following_id": "eq.\(SocialID.normalize(userId))", "select": "follower_id"])
        return rows.compactMap { JSONValue.string($0["follower_id"]).map(SocialID.normalize) }
    }

    /// Live follower and following totals from `public.follows`.
    func followCounts(userId: String) async throws -> (followers: Int, following: Int) {
        async let followers = followerIds(userId: userId)
        async let following = followingIds(userId: userId)
        return (try await followers.count, try await following.count)
    }

    func follow(followerId: String, followingId: String) async throws {
        let follower = SocialID.normalize(followerId)
        let following = SocialID.normalize(followingId)
        try await ensureOwnProfile(userId: follower)
        do {
            try await insertFollow(followerId: follower, followingId: following)
        } catch {
            if Self.isDuplicateFollow(error) { return }
            guard Self.isMissingProfileFK(error) else { throw error }
            try await ensureOwnProfile(userId: follower)
            do {
                try await insertFollow(followerId: follower, followingId: following)
            } catch {
                if Self.isDuplicateFollow(error) { return }
                throw error
            }
        }
    }

    func unfollow(followerId: String, followingId: String) async throws {
        try await rest.delete(table: "follows", query: [
            "follower_id": "eq.\(SocialID.normalize(followerId))",
            "following_id": "eq.\(SocialID.normalize(followingId))"
        ])
    }

    /// Creates `public.profiles` for the signed-in user when the sign-up trigger
    /// or the first cloud sync has not landed yet. Follows, likes, and comments
    /// all foreign-key to that row.
    func ensureOwnProfile(userId: String) async throws {
        do {
            _ = try await rest.rpc("ensure_own_profile", args: [:])
            return
        } catch {
            // Older projects may not have the RPC yet. Fall through to upsert.
        }
        try await ensureProfile(userId: userId)
    }

    func ensureProfile(userId: String) async throws {
        try await rest.upsert(table: "profiles", rows: [["id": SocialID.normalize(userId)]], onConflict: "id")
    }

    static func isDuplicateFollow(_ error: Error) -> Bool {
        let text = ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription).lowercased()
        return text.contains("duplicate") || text.contains("23505") || text.contains("already exists")
    }

    static func isMissingProfileFK(_ error: Error) -> Bool {
        let text = ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription).lowercased()
        return text.contains("foreign key") || text.contains("23503") || text.contains("follows_follower_id_fkey") || text.contains("is not present in table")
    }

    private func insertFollow(followerId: String, followingId: String) async throws {
        do {
            _ = try await rest.rpc("follow_user", args: ["target": followingId])
        } catch {
            if Self.isDuplicateFollow(error) { return }
            try await rest.insert(table: "follows", rows: [["follower_id": followerId, "following_id": followingId]])
        }
    }

    func publishPost(id: String, authorId: String, body: String, tag: String?, programId: String?, imagePath: String? = nil, stats: [StatPair]? = nil) async throws {
        let author = SocialID.normalize(authorId)
        _ = try? await rest.rpc("ensure_own_profile", args: [:])
        try? await ensureProfile(userId: author)
        var rpcArgs: [String: Any] = [
            "post_id": id,
            "post_body": body,
            "post_tag": (tag?.isEmpty == false ? tag! : NSNull()),
            "post_program_id": (programId?.isEmpty == false ? programId! : NSNull()),
            "post_image_path": (imagePath?.isEmpty == false ? imagePath! : NSNull()),
            "post_workout_summary": NSNull()
        ]
        if let stats, !stats.isEmpty {
            rpcArgs["post_workout_summary"] = ["stats": stats.map { ["label": $0.label, "value": $0.value] }]
        }
        if (try? await rest.rpc("publish_feed_post", args: rpcArgs)) != nil {
            return
        }
        var row: [String: Any] = [
            "id": id,
            "author_id": author,
            "body": body,
            "created_at": ISO8601Stamp.string(fromMs: Date().timeIntervalSince1970 * 1000),
            "updated_at": ISO8601Stamp.string(fromMs: Date().timeIntervalSince1970 * 1000)
        ]
        if let tag, !tag.isEmpty { row["tag"] = tag }
        if let programId, !programId.isEmpty { row["program_id"] = programId }
        if let imagePath, !imagePath.isEmpty { row["image_path"] = imagePath }
        if let stats, !stats.isEmpty {
            row["workout_summary"] = ["stats": stats.map { ["label": $0.label, "value": $0.value] }]
        }
        do {
            try await writePost(row)
        } catch let error as RESTError {
            guard case .server(let message) = error, row["image_path"] != nil, PostPhotos.missingSchema(message) || message.lowercased().contains("image_path") else {
                throw error
            }
            row.removeValue(forKey: "image_path")
            try await writePost(row)
        }
    }

    private func writePost(_ row: [String: Any]) async throws {
        do {
            try await rest.insert(table: "posts", rows: [row])
        } catch let error as RESTError {
            let message: String
            if case .server(let text) = error { message = text.lowercased() } else { throw error }
            if PostPhotos.missingSchema(message) { throw error }
            if message.contains("duplicate") || message.contains("23505") || message.contains("already exists") {
                try await rest.upsert(table: "posts", rows: [row], onConflict: "id")
                return
            }
            // Upsert can fail when UPDATE RLS is stricter than INSERT. Try it only after insert.
            try await rest.upsert(table: "posts", rows: [row], onConflict: "id")
        }
    }

    func deletePost(id: String, authorId: String) async throws {
        try await rest.delete(table: "posts", query: ["id": "eq.\(id)", "author_id": "eq.\(SocialID.normalize(authorId))"])
    }

    func fetchFeed(authorIds: [String]) async throws -> [SocialPostRow] {
        let unique = Array(Set(authorIds.map(SocialID.normalize).filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        let filter = SocialID.inFilter(unique)
        do {
            let rows = try await rest.select(
                table: "posts",
                query: [
                    "author_id": filter,
                    "select": "id,author_id,body,tag,program_id,created_at,image_path,workout_summary",
                    "order": "created_at.desc"
                ],
                allowAnonymous: true
            )
            return rows.compactMap(SocialPostRow.parse)
        } catch {
            // Existing projects may not have image_path yet. Fall back to the Phase 1 columns
            // so Feed and public profiles still load posts.
            let rows = try await rest.select(
                table: "posts",
                query: [
                    "author_id": filter,
                    "select": "id,author_id,body,tag,program_id,created_at",
                    "order": "created_at.desc"
                ],
                allowAnonymous: true
            )
            return rows.compactMap(SocialPostRow.parse)
        }
    }

    func fetchPublicPrograms(ownerId: String) async throws -> [ProgramRow] {
        let rows = try await rest.select(
            table: "programs",
            query: [
                "owner_id": "eq.\(SocialID.normalize(ownerId))",
                "is_public": "eq.true",
                "published": "eq.true",
                "select": "id,owner_id,title,tagline,description,is_public,published,price_cents,draft,days,meals,updated_at",
                "order": "updated_at.desc"
            ],
            allowAnonymous: true
        )
        return rows.compactMap(ProgramRow.parse).filter(DiscoverCatalog.isLivePublic)
    }

    /// Live community catalog. Anon and signed-in clients can read published public rows.
    func fetchDiscoverPrograms() async throws -> [ProgramRow] {
        let rows = try await rest.select(
            table: "programs",
            query: [
                "is_public": "eq.true",
                "published": "eq.true",
                "select": "id,owner_id,title,tagline,description,is_public,published,price_cents,draft,days,meals,updated_at",
                "order": "updated_at.desc"
            ],
            allowAnonymous: true
        )
        return rows.compactMap(ProgramRow.parse).filter(DiscoverCatalog.isLivePublic)
    }

    /// Upsert one owned program after ensuring `public.profiles` exists.
    func publishProgram(_ row: ProgramRow, userId: String) async throws {
        try await ensureOwnProfile(userId: userId)
        do {
            try await rest.upsert(table: "programs", rows: [row.json()], onConflict: "id")
        } catch {
            guard SocialClient.isMissingProfileFK(error) else { throw error }
            try await ensureOwnProfile(userId: userId)
            try await rest.upsert(table: "programs", rows: [row.json()], onConflict: "id")
        }
    }

    func fetchPublicStats(userId: String) async throws -> PublicProfileStats {
        let value = try await rest.rpc("public_profile_stats", args: ["target": userId], allowAnonymous: true)
        return PublicProfileStats.parse(value)
    }

    func fetchPosts(authorId: String) async throws -> [SocialPostRow] {
        try await fetchFeed(authorIds: [authorId])
    }

    func like(postId: String, userId: String) async throws {
        try await ensureOwnProfile(userId: userId)
        try await rest.insert(table: "post_likes", rows: [["post_id": postId, "user_id": SocialID.normalize(userId)]])
    }

    func unlike(postId: String, userId: String) async throws {
        try await rest.delete(table: "post_likes", query: ["post_id": "eq.\(postId)", "user_id": "eq.\(userId)"])
    }

    func likes(postIds: [String]) async throws -> [[String: Any]] {
        let unique = Array(Set(postIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        return try await rest.select(table: "post_likes", query: ["post_id": SocialID.inFilter(unique), "select": "post_id,user_id"], allowAnonymous: true)
    }

    func addComment(id: String, postId: String, authorId: String, body: String, replyTo: String?) async throws {
        try await ensureOwnProfile(userId: authorId)
        var row: [String: Any] = [
            "id": id,
            "post_id": postId,
            "author_id": SocialID.normalize(authorId),
            "body": body
        ]
        if let replyTo { row["reply_to"] = replyTo }
        try await rest.insert(table: "post_comments", rows: [row])
    }

    func comments(postIds: [String]) async throws -> [[String: Any]] {
        let unique = Array(Set(postIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        return try await rest.select(
            table: "post_comments",
            query: [
                "post_id": SocialID.inFilter(unique),
                "select": "id,post_id,author_id,body,reply_to,created_at",
                "order": "created_at.asc"
            ],
            allowAnonymous: true
        )
    }

    func fetchPost(id: String) async throws -> SocialPostRow? {
        do {
            let rows = try await rest.select(
                table: "posts",
                query: [
                    "id": "eq.\(id)",
                    "select": "id,author_id,body,tag,program_id,created_at,image_path,workout_summary"
                ],
                allowAnonymous: true
            )
            return rows.first.flatMap(SocialPostRow.parse)
        } catch {
            let rows = try await rest.select(
                table: "posts",
                query: [
                    "id": "eq.\(id)",
                    "select": "id,author_id,body,tag,program_id,created_at"
                ],
                allowAnonymous: true
            )
            return rows.first.flatMap(SocialPostRow.parse)
        }
    }

    /// Inbox for the signed-in user. Missing `notifications` table returns an empty list.
    func fetchNotifications(recipientId: String, limit: Int = 80) async throws -> [AppNotification] {
        do {
            let rows = try await rest.select(
                table: "notifications",
                query: [
                    "recipient_id": "eq.\(SocialID.normalize(recipientId))",
                    "select": "id,recipient_id,actor_id,kind,post_id,comment_preview,body,read_at,created_at",
                    "order": "created_at.desc",
                    "limit": "\(max(1, min(limit, 100)))"
                ]
            )
            let parsed = rows.compactMap(AppNotification.parse)
            let profiles = (try? await publicProfiles(ids: parsed.map(\.actorId))) ?? []
            return NotificationInbox.sorted(NotificationInbox.enrich(parsed, profiles: profiles))
        } catch let error as RESTError {
            if case .server(let message) = error, NotificationInbox.missingSchema(message) {
                return []
            }
            throw error
        }
    }

    func markNotificationRead(id: String, recipientId: String) async throws {
        do {
            try await rest.update(
                table: "notifications",
                query: [
                    "id": "eq.\(id)",
                    "recipient_id": "eq.\(SocialID.normalize(recipientId))"
                ],
                values: ["read_at": ISO8601Stamp.string(fromMs: Date().timeIntervalSince1970 * 1000)]
            )
        } catch let error as RESTError {
            if case .server(let message) = error, NotificationInbox.missingSchema(message) {
                return
            }
            throw error
        }
    }

    func markAllNotificationsRead(recipientId: String) async throws {
        do {
            try await rest.update(
                table: "notifications",
                query: [
                    "recipient_id": "eq.\(SocialID.normalize(recipientId))",
                    "read_at": "is.null"
                ],
                values: ["read_at": ISO8601Stamp.string(fromMs: Date().timeIntervalSince1970 * 1000)]
            )
        } catch let error as RESTError {
            if case .server(let message) = error, NotificationInbox.missingSchema(message) {
                return
            }
            throw error
        }
    }

    func submitReport(_ payload: ReportPayload) async throws {
        try await ensureOwnProfile(userId: payload.reporterId)
        do {
            try await rest.insert(table: "reports", rows: [payload.json()])
        } catch {
            guard SocialClient.isMissingProfileFK(error) else { throw error }
            try await ensureOwnProfile(userId: payload.reporterId)
            try await rest.insert(table: "reports", rows: [payload.json()])
        }
    }

    func fetchBlockedIds(blockerId: String) async throws -> [String] {
        do {
            let rows = try await rest.select(
                table: "blocks",
                query: [
                    "blocker_id": "eq.\(SocialID.normalize(blockerId))",
                    "select": "blocked_id"
                ]
            )
            return SafetyFilter.normalizeIds(rows.compactMap { JSONValue.string($0["blocked_id"]) })
        } catch {
            throw error
        }
    }

    func blockUser(blockerId: String, blockedId: String) async throws {
        let blocker = SocialID.normalize(blockerId)
        let blocked = SocialID.normalize(blockedId)
        guard blocker != blocked else { return }
        try await ensureOwnProfile(userId: blocker)
        do {
            try await rest.insert(table: "blocks", rows: [["blocker_id": blocker, "blocked_id": blocked]])
        } catch {
            if Self.isDuplicateFollow(error) { return }
            guard Self.isMissingProfileFK(error) else { throw error }
            try await ensureOwnProfile(userId: blocker)
            do {
                try await rest.insert(table: "blocks", rows: [["blocker_id": blocker, "blocked_id": blocked]])
            } catch {
                if Self.isDuplicateFollow(error) { return }
                throw error
            }
        }
        try? await unfollow(followerId: blocker, followingId: blocked)
        try? await unfollow(followerId: blocked, followingId: blocker)
    }

    func unblockUser(blockerId: String, blockedId: String) async throws {
        try await rest.delete(table: "blocks", query: [
            "blocker_id": "eq.\(SocialID.normalize(blockerId))",
            "blocked_id": "eq.\(SocialID.normalize(blockedId))"
        ])
    }

    func fetchHiddenPostIds(userId: String) async throws -> [String] {
        do {
            let rows = try await rest.select(
                table: "hidden_posts",
                query: [
                    "user_id": "eq.\(SocialID.normalize(userId))",
                    "select": "post_id"
                ]
            )
            return rows.compactMap { JSONValue.string($0["post_id"]) }.filter { !$0.isEmpty }
        } catch {
            throw error
        }
    }

    func hidePost(userId: String, postId: String) async throws {
        let uid = SocialID.normalize(userId)
        try await ensureOwnProfile(userId: uid)
        do {
            try await rest.insert(table: "hidden_posts", rows: [["user_id": uid, "post_id": postId]])
        } catch {
            if Self.isDuplicateFollow(error) { return }
            guard Self.isMissingProfileFK(error) else { throw error }
            try await ensureOwnProfile(userId: uid)
            do {
                try await rest.insert(table: "hidden_posts", rows: [["user_id": uid, "post_id": postId]])
            } catch {
                if Self.isDuplicateFollow(error) { return }
                throw error
            }
        }
    }

    func saveCommunityGuidelinesAccepted(userId: String, at date: Date) async throws {
        do {
            try await rest.update(
                table: "profiles",
                query: ["id": "eq.\(SocialID.normalize(userId))"],
                values: ["community_guidelines_accepted_at": ISO8601Stamp.string(fromMs: date.timeIntervalSince1970 * 1000)]
            )
        } catch let error as RESTError {
            if case .server(let message) = error, SafetyFilter.missingColumn(message, column: "community_guidelines_accepted_at") {
                return
            }
            throw error
        }
    }
}
