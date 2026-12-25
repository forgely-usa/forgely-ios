import Foundation

enum ProfileTab: String, CaseIterable, Identifiable, Hashable {
    case posts, stats, programs
    var id: String { rawValue }
    var label: String {
        switch self {
        case .posts: "Posts"
        case .stats: "Stats"
        case .programs: "Programs"
        }
    }
}

struct PublicPR: Equatable, Hashable, Identifiable {
    var id: String
    var exercise: String
    var weight: Double
    var reps: Int
    var detail: String
}

struct PublicActivity: Equatable, Hashable, Identifiable {
    var id: String
    var kind: String
    var title: String
    var detail: String
    var at: Double
}

struct PublicProfileStats: Equatable {
    var shared: Bool
    var sessions: Int = 0
    var cardio: Int = 0
    var prs: [PublicPR] = []
    var activity: [PublicActivity] = []

    static let hidden = PublicProfileStats(shared: false)

    static func parse(_ value: Any) -> PublicProfileStats {
        let row: [String: Any]
        if let object = value as? [String: Any] {
            row = object
        } else if let text = value as? String, let data = text.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            row = object
        } else {
            return .hidden
        }
        let shared = JSONValue.bool(row["shared"]) ?? false
        guard shared else { return .hidden }
        let prs = (row["prs"] as? [[String: Any]] ?? []).compactMap { item -> PublicPR? in
            let exercise = JSONValue.string(item["exercise"]) ?? ""
            guard !exercise.isEmpty else { return nil }
            return PublicPR(
                id: JSONValue.string(item["id"]) ?? exercise,
                exercise: exercise,
                weight: JSONValue.double(item["weight"]) ?? 0,
                reps: JSONValue.int(item["reps"]) ?? 0,
                detail: JSONValue.string(item["detail"]) ?? ""
            )
        }
        let activity = (row["activity"] as? [[String: Any]] ?? []).compactMap { item -> PublicActivity? in
            guard let id = JSONValue.string(item["id"]) else { return nil }
            return PublicActivity(
                id: id,
                kind: JSONValue.string(item["kind"]) ?? "workout",
                title: JSONValue.string(item["title"]) ?? "Session",
                detail: JSONValue.string(item["detail"]) ?? "",
                at: JSONValue.double(item["at"]) ?? 0
            )
        }
        return PublicProfileStats(
            shared: true,
            sessions: JSONValue.int(row["sessions"]) ?? 0,
            cardio: JSONValue.int(row["cardio"]) ?? 0,
            prs: prs,
            activity: activity.sorted { $0.at > $1.at }
        )
    }
}

enum ProfileContent {
    static func ownPosts(_ state: AppState, social: [FeedPost]) -> [FeedPost] {
        PostPhotos.mergedFeed(
            social: social.filter { $0.authorId == "me" },
            local: state.userPosts,
            hidden: state.hiddenPostIds,
            blocked: state.blockedAuthorIds
        )
        .filter { $0.authorId == "me" }
    }

    static func publicPosts(social: [FeedPost], authorId: String, hidden: [String], blocked: [String]) -> [FeedPost] {
        social.filter { post in
            SocialID.matches(post.authorId, authorId) && !hidden.contains(post.id) && !blocked.contains(where: { SocialID.matches($0, post.authorId) })
        }
    }

    static func ownPrograms(_ state: AppState) -> [Program] {
        Logic.publishedMine(state).filter { !state.hiddenProgramIds.contains($0.id) }
    }

    static func recentWorkouts(_ state: AppState, limit: Int = 6) -> [(key: String, log: SessionLog)] {
        state.logs
            .filter { $0.value.completed && $0.value.seeded != true }
            .sorted { ($0.value.finishedAt ?? $0.value.startedAt ?? 0) > ($1.value.finishedAt ?? $1.value.startedAt ?? 0) }
            .prefix(limit)
            .map { (key: $0.key, log: $0.value) }
    }

    static func recentCardio(_ state: AppState, limit: Int = 6) -> [CardioLog] {
        Array(state.cardioLogs.prefix(limit))
    }

    static func streakDays(_ state: AppState, now: Date = Date()) -> Int {
        var days = Set<String>()
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for (_, log) in state.logs where log.completed && log.seeded != true {
            if let finished = log.finishedAt {
                days.insert(formatter.string(from: Date(timeIntervalSince1970: finished / 1000)))
            }
        }
        for entry in state.cardioLogs { days.insert(entry.date) }
        var streak = 0
        var cursor = now
        let today = formatter.string(from: now)
        if !days.contains(today) {
            cursor = Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: now) ?? now
        }
        while days.contains(formatter.string(from: cursor)) {
            streak += 1
            guard let previous = Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    static func programs(from rows: [ProgramRow], ownerId: String, ownerName: String, priced: Bool, viewerId: String? = nil) -> [Program] {
        rows.filter(DiscoverCatalog.isLivePublic).map { row in
            DiscoverCatalog.program(from: row, viewerId: viewerId, ownerName: ownerName, priced: priced)
        }
    }

    static func ownProgramRows(_ state: AppState) -> [(id: String, draft: CreatorDraft)] {
        Logic.draftList(state).filter { item in
            if item.id == DRAFT_ID && item.draft.title.trimmingCharacters(in: .whitespaces).isEmpty && !item.draft.published {
                return false
            }
            return true
        }
    }
}
