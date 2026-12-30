import Foundation

/// Why a person is reporting a post, comment, or account.
enum ReportReason: String, CaseIterable, Identifiable, Equatable {
    case spam = "Spam"
    case harassment = "Harassment or abuse"
    case hate = "Hate speech"
    case inappropriate = "Inappropriate content"
    case impersonation = "Impersonation"
    case other = "Other"

    var id: String { rawValue }
}

enum ReportTargetType: String, Equatable {
    case post
    case comment
    case user
}

/// Payload written to `public.reports`.
struct ReportPayload: Equatable {
    var reporterId: String
    var targetType: ReportTargetType
    var targetId: String
    var reason: String
    var details: String?

    static let allowedReasons = Set(ReportReason.allCases.map(\.rawValue))

    static func make(
        reporterId: String,
        targetType: ReportTargetType,
        targetId: String,
        reason: String,
        details: String?
    ) -> ReportPayload? {
        let reporter = SocialID.normalize(reporterId)
        let target = targetId.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reporter.isEmpty, !target.isEmpty, allowedReasons.contains(chosen) else { return nil }
        if targetType == .user {
            let normalizedTarget = SocialID.normalize(target)
            guard !normalizedTarget.isEmpty, normalizedTarget != reporter else { return nil }
            return ReportPayload(
                reporterId: reporter,
                targetType: targetType,
                targetId: normalizedTarget,
                reason: chosen,
                details: cleanedDetails(details)
            )
        }
        return ReportPayload(
            reporterId: reporter,
            targetType: targetType,
            targetId: target,
            reason: chosen,
            details: cleanedDetails(details)
        )
    }

    func json() -> [String: Any] {
        var row: [String: Any] = [
            "reporter_id": reporterId,
            "target_type": targetType.rawValue,
            "target_id": targetId,
            "reason": reason,
            "status": "open"
        ]
        if let details, !details.isEmpty {
            row["details"] = details
        }
        return row
    }

    private static func cleanedDetails(_ details: String?) -> String? {
        let trimmed = details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Conservative word-boundary filter for posts and comments.
/// Gym and nutrition phrases such as "assault bike", "snatch", "clean and jerk",
/// "chicken breast", and "killer leg day" stay allowed.
enum ContentFilter {
    static let violationMessage =
        "This post or comment violates Forgely's Community Guidelines. Please keep Forgely a respectful training community."

    /// Severe slurs, hate speech, threats, self-harm incitement, and explicit harassment.
    /// Matched as whole tokens so ordinary lifting language is not flagged.
    private static let blockedTokens: Set<String> = [
        "nigger", "nigga", "niggas", "negroes",
        "faggot", "faggots", "fag", "fags",
        "dyke", "dykes",
        "tranny", "trannies",
        "kike", "kikes",
        "spic", "spics",
        "wetback", "wetbacks",
        "chink", "chinks",
        "gook", "gooks",
        "raghead", "ragheads",
        "towelhead",
        "retard", "retards", "retarded",
        "kys"
    ]

    private static let blockedPhrases: [[String]] = [
        ["kill", "yourself"],
        ["kill", "urself"],
        ["go", "kill", "yourself"],
        ["you", "should", "kill", "yourself"],
        ["hang", "yourself"],
        ["commit", "suicide"],
        ["neck", "yourself"],
        ["i", "will", "kill", "you"],
        ["i", "will", "murder", "you"],
        ["i", "am", "going", "to", "kill", "you"],
        ["im", "going", "to", "kill", "you"],
        ["rape", "you"],
        ["i", "will", "rape"],
        ["gas", "the"],
        ["heil", "hitler"],
        ["white", "power"],
        ["sieg", "heil"]
    ]

    static func tokens(in text: String) -> [String] {
        let lowered = text.lowercased()
        var current = ""
        var out: [String] = []
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.append(Character(scalar))
            } else if !current.isEmpty {
                out.append(current)
                current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    static func isAllowed(_ text: String) -> Bool {
        violation(in: text) == nil
    }

    static func violation(in text: String) -> String? {
        let words = tokens(in: text)
        guard !words.isEmpty else { return nil }
        if words.contains(where: { blockedTokens.contains($0) }) {
            return violationMessage
        }
        for phrase in blockedPhrases where containsPhrase(words, phrase) {
            return violationMessage
        }
        return nil
    }

    private static func containsPhrase(_ words: [String], _ phrase: [String]) -> Bool {
        guard !phrase.isEmpty, words.count >= phrase.count else { return false }
        let lastStart = words.count - phrase.count
        for start in 0...lastStart {
            if Array(words[start..<(start + phrase.count)]) == phrase {
                return true
            }
        }
        return false
    }
}

enum CommunityGuidelines {
    static func needsAcceptance(_ acceptedAt: Date?) -> Bool {
        acceptedAt == nil
    }

    static let title = "Community Guidelines"
    static let agreeTitle = "I Agree"
    static let body = """
    Forgely is a respectful training community. Share workouts, meals, and progress without harassment, hate speech, spam, or explicit content.

    Abusive behavior has zero tolerance. You can report posts, comments, and people, hide posts, and block accounts. We review reports and may remove content or accounts.

    By tapping I Agree, you confirm you will follow these guidelines.
    """
}

/// Cross-device hide/block filtering. UUID comparisons are case-insensitive.
enum SafetyFilter {
    static func normalizeIds(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for id in ids {
            let normalized = SocialID.normalize(id)
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { continue }
            out.append(normalized)
        }
        return out
    }

    static func isBlocked(_ authorId: String, blocked: [String]) -> Bool {
        let needle = SocialID.normalize(authorId)
        guard !needle.isEmpty, needle != "me" else { return false }
        return blocked.contains { SocialID.matches($0, needle) }
    }

    static func isHidden(_ postId: String, hidden: [String]) -> Bool {
        hidden.contains(postId)
    }

    static func visiblePosts(_ posts: [FeedPost], hidden: [String], blocked: [String]) -> [FeedPost] {
        posts.filter { post in
            !isHidden(post.id, hidden: hidden) && !isBlocked(post.authorId, blocked: blocked)
        }
    }

    static func visibleComments(_ comments: [Comment], blocked: [String]) -> [Comment] {
        comments.filter { !isBlocked($0.authorId, blocked: blocked) }
    }

    static func visibleNotifications(_ items: [AppNotification], blocked: [String]) -> [AppNotification] {
        items.filter { !isBlocked($0.actorId, blocked: blocked) }
    }

    static func visibleProfiles(_ people: [PublicProfile], blocked: [String], excluding mine: String? = nil) -> [PublicProfile] {
        people.filter { person in
            if let mine, SocialID.matches(person.id, mine) { return false }
            return !isBlocked(person.id, blocked: blocked)
        }
    }

    static func missingSchema(_ message: String, table: String) -> Bool {
        let text = message.lowercased()
        let mentions = text.contains(table.lowercased())
        if mentions && (
            text.contains("does not exist")
                || text.contains("schema cache")
                || text.contains("could not find")
                || text.contains("pgrst205")
                || text.contains("42p01")
        ) {
            return true
        }
        return text.contains("could not find the table") && mentions
    }

    static func missingColumn(_ message: String, column: String) -> Bool {
        let text = message.lowercased()
        return text.contains(column.lowercased()) && (
            text.contains("does not exist")
                || text.contains("schema cache")
                || text.contains("could not find")
                || text.contains("pgrst204")
        )
    }
}

enum SupportContact {
    static let email = "mattvruno@icloud.com"
    static var mailtoURL: URL { URL(string: "mailto:\(email)")! }
}
