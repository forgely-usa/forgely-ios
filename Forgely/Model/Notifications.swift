import Foundation

enum NotificationKind: String, Codable, Equatable, CaseIterable {
    case like
    case comment
    case follow
    case post
}

/// One row from `public.notifications`, optionally enriched with the actor's public profile.
struct AppNotification: Equatable, Identifiable, Hashable {
    var id: String
    var recipientId: String
    var actorId: String
    var kind: NotificationKind
    var postId: String?
    var commentPreview: String?
    var body: String?
    /// Milliseconds since epoch. `nil` means unread.
    var readAt: Double?
    var createdAt: Double
    var actorHandle: String = ""
    var actorDisplayName: String = ""

    var isUnread: Bool { readAt == nil }

    var actorShownHandle: String {
        let shown = Username.display(actorHandle)
        return shown.isEmpty ? "@lifter" : shown
    }

    var actorShownName: String {
        let name = actorDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? actorShownHandle : name
    }

    var snippet: String {
        let raw = (commentPreview?.isEmpty == false ? commentPreview : body) ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Clear sentence for the notifications feed.
    var sentence: String {
        let who = actorShownHandle
        switch kind {
        case .like:
            return "\(who) liked your post"
        case .comment:
            if snippet.isEmpty { return "\(who) commented on your post" }
            return "\(who) commented: \(snippet)"
        case .follow:
            return "\(who) started following you"
        case .post:
            return "\(who) shared a new post"
        }
    }

    var opensProfile: Bool { kind == .follow }

    static func parse(_ row: [String: Any]) -> AppNotification? {
        guard let id = JSONValue.string(row["id"]), !id.isEmpty,
              let recipient = JSONValue.string(row["recipient_id"]), !recipient.isEmpty,
              let actor = JSONValue.string(row["actor_id"]), !actor.isEmpty,
              let kindRaw = JSONValue.string(row["kind"]),
              let kind = NotificationKind(rawValue: kindRaw) else { return nil }
        return AppNotification(
            id: id,
            recipientId: SocialID.normalize(recipient),
            actorId: SocialID.normalize(actor),
            kind: kind,
            postId: JSONValue.string(row["post_id"]),
            commentPreview: JSONValue.string(row["comment_preview"]),
            body: JSONValue.string(row["body"]),
            readAt: parsedReadAt(row["read_at"]),
            createdAt: ISO8601Stamp.ms(from: row["created_at"])
        )
    }

    func enriched(with profile: PublicProfile?) -> AppNotification {
        guard let profile else { return self }
        var next = self
        next.actorHandle = profile.handle
        next.actorDisplayName = profile.displayName
        return next
    }

    private static func parsedReadAt(_ value: Any?) -> Double? {
        if value == nil || value is NSNull { return nil }
        if let text = JSONValue.string(value), text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        let ms = ISO8601Stamp.ms(from: value)
        return ms > 0 ? ms : nil
    }
}

enum NotificationInbox {
    static func unreadCount(_ items: [AppNotification]) -> Int {
        items.filter(\.isUnread).count
    }

    static func sorted(_ items: [AppNotification]) -> [AppNotification] {
        items.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id > rhs.id
        }
    }

    static func markingRead(
        _ items: [AppNotification],
        id: String,
        at ms: Double = Date().timeIntervalSince1970 * 1000
    ) -> [AppNotification] {
        items.map { item in
            guard item.id == id, item.isUnread else { return item }
            var next = item
            next.readAt = ms
            return next
        }
    }

    static func markingAllRead(
        _ items: [AppNotification],
        at ms: Double = Date().timeIntervalSince1970 * 1000
    ) -> [AppNotification] {
        items.map { item in
            guard item.isUnread else { return item }
            var next = item
            next.readAt = ms
            return next
        }
    }

    /// True when PostgREST cannot see `public.notifications` yet (migration not applied).
    static func missingSchema(_ message: String) -> Bool {
        let text = message.lowercased()
        let mentionsTable = text.contains("notifications")
        if mentionsTable && (
            text.contains("does not exist")
                || text.contains("schema cache")
                || text.contains("could not find")
                || text.contains("pgrst205")
                || text.contains("42p01")
        ) {
            return true
        }
        return text.contains("could not find the table") && mentionsTable
    }

    static func enrich(_ items: [AppNotification], profiles: [PublicProfile]) -> [AppNotification] {
        let byId = Dictionary(uniqueKeysWithValues: profiles.map { (SocialID.normalize($0.id), $0) })
        return items.map { $0.enriched(with: byId[$0.actorId]) }
    }
}
