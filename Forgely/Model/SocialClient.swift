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
            id: id,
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

    static func parse(_ row: [String: Any]) -> SocialPostRow? {
        guard let id = JSONValue.string(row["id"]), let author = JSONValue.string(row["author_id"]) else { return nil }
        return SocialPostRow(
            id: id,
            authorId: author,
            body: JSONValue.string(row["body"]) ?? "",
            tag: JSONValue.string(row["tag"]),
            programId: JSONValue.string(row["program_id"]),
            createdAt: ISO8601Stamp.ms(from: row["created_at"])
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
            stats: nil,
            image: nil,
            comments: comments
        )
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
        posts
            .filter { row in
                if hidden.contains(row.id) || blocked.contains(row.authorId) { return false }
                if let myId, row.authorId == myId { return true }
                return followingIds.contains(row.authorId)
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
            query: ["id": "eq.\(id)", "select": "id,handle,display_name,bio,is_creator"],
            allowAnonymous: true
        )
        return rows.first.flatMap(PublicProfile.parse)
    }

    func publicProfiles(ids: [String]) async throws -> [PublicProfile] {
        let unique = Array(Set(ids.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        let list = unique.joined(separator: ",")
        let rows = try await rest.select(
            table: "public_profiles",
            query: ["id": "in.(\(list))", "select": "id,handle,display_name,bio,is_creator"],
            allowAnonymous: true
        )
        return rows.compactMap(PublicProfile.parse)
    }

    func followingIds(userId: String) async throws -> [String] {
        let rows = try await rest.select(table: "follows", query: ["follower_id": "eq.\(userId)", "select": "following_id"])
        return rows.compactMap { JSONValue.string($0["following_id"]) }
    }

    func followerIds(userId: String) async throws -> [String] {
        let rows = try await rest.select(table: "follows", query: ["following_id": "eq.\(userId)", "select": "follower_id"])
        return rows.compactMap { JSONValue.string($0["follower_id"]) }
    }

    func follow(followerId: String, followingId: String) async throws {
        try await rest.insert(table: "follows", rows: [["follower_id": followerId, "following_id": followingId]])
    }

    func unfollow(followerId: String, followingId: String) async throws {
        try await rest.delete(table: "follows", query: [
            "follower_id": "eq.\(followerId)",
            "following_id": "eq.\(followingId)"
        ])
    }

    func publishPost(id: String, authorId: String, body: String, tag: String?, programId: String?) async throws {
        var row: [String: Any] = [
            "id": id,
            "author_id": authorId,
            "body": body,
            "created_at": ISO8601Stamp.string(fromMs: Date().timeIntervalSince1970 * 1000),
            "updated_at": ISO8601Stamp.string(fromMs: Date().timeIntervalSince1970 * 1000)
        ]
        if let tag, !tag.isEmpty { row["tag"] = tag }
        if let programId, !programId.isEmpty { row["program_id"] = programId }
        try await rest.upsert(table: "posts", rows: [row], onConflict: "id")
    }

    func deletePost(id: String, authorId: String) async throws {
        try await rest.delete(table: "posts", query: ["id": "eq.\(id)", "author_id": "eq.\(authorId)"])
    }

    func fetchFeed(authorIds: [String]) async throws -> [SocialPostRow] {
        let unique = Array(Set(authorIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        let list = unique.joined(separator: ",")
        let rows = try await rest.select(
            table: "posts",
            query: [
                "author_id": "in.(\(list))",
                "select": "id,author_id,body,tag,program_id,created_at",
                "order": "created_at.desc"
            ]
        )
        return rows.compactMap(SocialPostRow.parse)
    }

    func fetchPosts(authorId: String) async throws -> [SocialPostRow] {
        try await fetchFeed(authorIds: [authorId])
    }

    func like(postId: String, userId: String) async throws {
        try await rest.insert(table: "post_likes", rows: [["post_id": postId, "user_id": userId]])
    }

    func unlike(postId: String, userId: String) async throws {
        try await rest.delete(table: "post_likes", query: ["post_id": "eq.\(postId)", "user_id": "eq.\(userId)"])
    }

    func likes(postIds: [String]) async throws -> [[String: Any]] {
        let unique = Array(Set(postIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        return try await rest.select(table: "post_likes", query: ["post_id": "in.(\(unique.joined(separator: ",")))", "select": "post_id,user_id"])
    }

    func addComment(id: String, postId: String, authorId: String, body: String, replyTo: String?) async throws {
        var row: [String: Any] = [
            "id": id,
            "post_id": postId,
            "author_id": authorId,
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
                "post_id": "in.(\(unique.joined(separator: ",")))",
                "select": "id,post_id,author_id,body,reply_to,created_at",
                "order": "created_at.asc"
            ]
        )
    }
}
