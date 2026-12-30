import Foundation

/// Pulls and pushes AppState through PostgREST. Failures stay in a durable queue.
final class CloudSyncEngine: @unchecked Sendable {
    let rest: SupabaseRESTClient
    var queueURL: URL
    private(set) var queue: [SyncOp] = []

    init(rest: SupabaseRESTClient, queueURL: URL) {
        self.rest = rest
        self.queueURL = queueURL
        self.queue = Self.loadQueue(queueURL)
    }

    func pull(userId: String) async throws -> CloudSnapshot {
        // Fetch tables independently so one failure cannot cancel siblings and
        // get rewritten as a fake offline error.
        let profileRows = try await rest.select(table: "profiles", query: ["id": "eq.\(userId)"])
        let programs = try await rest.select(table: "programs", query: ["owner_id": "eq.\(userId)"])
        let logs = try await rest.select(table: "workout_logs", query: ["user_id": "eq.\(userId)"])
        let cardio = try await rest.select(table: "cardio_logs", query: ["user_id": "eq.\(userId)"])
        let orders = try await rest.select(table: "exercise_orders", query: ["user_id": "eq.\(userId)"])
        let metrics = try await rest.select(table: "body_metrics", query: ["user_id": "eq.\(userId)"])
        var extraJSON: Data?
        if let extra = profileRows.first?["extra"], JSONSerialization.isValidJSONObject(extra) {
            extraJSON = try? JSONSerialization.data(withJSONObject: extra)
        }
        return CloudSnapshot(
            profile: profileRows.first.map(ProfileRow.parse),
            programs: programs.compactMap(ProgramRow.parse),
            workoutLogs: logs.compactMap(WorkoutLogRow.parse),
            cardioLogs: cardio.compactMap(CardioLogRow.parse),
            exerciseOrders: orders.compactMap(ExerciseOrderRow.parse),
            bodyMetrics: metrics.compactMap(BodyMetricRow.parse),
            profileExtraJSON: extraJSON
        )
    }

    func push(state: AppState, userId: String) async throws {
        let snap = CloudSync.snapshot(from: state, userId: userId)
        var profileJSON = snap.profile?.json(userId: userId) ?? ["id": userId]
        profileJSON["extra"] = ProfileRow.extraObject(from: state)
        try await upsertProfile(profileJSON)
        // Profiles must exist before dependent tables (programs.owner_id, logs.user_id, …).
        try await rest.upsert(table: "programs", rows: snap.programs.map { $0.json() }, onConflict: "id")
        try await rest.upsert(table: "workout_logs", rows: snap.workoutLogs.map { $0.json() }, onConflict: "user_id,session_key")
        try await rest.upsert(table: "cardio_logs", rows: snap.cardioLogs.map { $0.json() }, onConflict: "id")
        try await rest.upsert(table: "exercise_orders", rows: snap.exerciseOrders.map { $0.json() }, onConflict: "user_id,program_id,slot")
        try await rest.upsert(table: "body_metrics", rows: snap.bodyMetrics.map { $0.json() }, onConflict: "id")
        for tomb in state.syncTombstones {
            try await apply(tomb: tomb, userId: userId)
        }
    }

    func enqueueFailure(state: AppState, userId: String) {
        let snap = CloudSync.snapshot(from: state, userId: userId)
        if let profile = snap.profile {
            var json = profile.json(userId: userId)
            json["extra"] = ProfileRow.extraObject(from: state)
            if let data = try? JSONSerialization.data(withJSONObject: json) {
                queue.removeAll { $0.table == "profiles" && $0.recordId == userId }
                queue.append(SyncOp(kind: .upsert, table: "profiles", recordId: userId, payload: data, updatedAt: profile.updatedAt))
            }
        }
        persistQueue()
    }

    func enqueueProgram(_ row: ProgramRow) {
        guard let data = try? JSONSerialization.data(withJSONObject: row.json()) else { return }
        queue.removeAll { $0.table == "programs" && $0.recordId == row.cloudId }
        queue.append(SyncOp(kind: .upsert, table: "programs", recordId: row.cloudId.isEmpty ? row.id : row.cloudId, payload: data, updatedAt: row.updatedAt))
        persistQueue()
    }

    func upsertProgram(_ row: ProgramRow) async throws {
        try await rest.upsert(table: "programs", rows: [row.json()], onConflict: "id")
    }

    /// Replay queued writes for `userId`. Stale rows from a previous account on
    /// this phone are dropped so they cannot fail RLS and abort the new sync.
    /// Failures stay queued; the caller still pushes the current local state.
    func flushQueue(userId: String) async throws {
        queue.removeAll { op in
            op.table == "profiles" && op.recordId != userId
        }
        persistQueue()
        guard !queue.isEmpty else { return }
        var remaining: [SyncOp] = []
        for op in queue {
            do {
                if op.kind == .upsert, let object = try JSONSerialization.jsonObject(with: op.payload) as? [String: Any] {
                    if op.table == "profiles" {
                        try await upsertProfile(object)
                    } else {
                        try await rest.upsert(table: op.table, rows: [object], onConflict: conflictKey(op.table))
                    }
                }
            } catch {
                if NetworkFailure.isCancellation(error) { throw error }
                remaining.append(op)
            }
        }
        queue = remaining
        persistQueue()
    }

    func clearQueue() {
        queue = []
        persistQueue()
    }

    func dropQueue(notMatching userId: String) {
        queue.removeAll { $0.recordId != userId }
        persistQueue()
    }

    static func applyExtra(_ extra: [String: Any]?, to state: inout AppState) {
        guard let extra else { return }
        let decoder = JSONDecoder()
        func decode<T: Decodable>(_ key: String, as type: T.Type) -> T? {
            guard let object = extra[key] else { return nil }
            guard JSONSerialization.isValidJSONObject(object),
                  let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
            return try? decoder.decode(T.self, from: data)
        }
        if let owned = extra["ownedIds"] as? [String] { state.ownedIds = mergeIds(state.ownedIds, owned) }
        if let joined = extra["joinedProgramIds"] as? [String] { state.joinedProgramIds = mergeIds(state.joinedProgramIds, joined) }
        if let meals: [String: MealMark] = decode("meals", as: [String: MealMark].self) {
            state.meals.merge(meals) { local, _ in local }
        }
        if let servings = extra["servings"] as? [String: Int] { state.servings.merge(servings) { local, _ in local } }
        if let checked = extra["groceryChecked"] as? [String: Bool] { state.groceryChecked.merge(checked) { local, _ in local } }
        if let removed = extra["groceryRemoved"] as? [String] { state.groceryRemoved = mergeIds(state.groceryRemoved, removed) }
        if let added: [AddedGrocery] = decode("groceryAdded", as: [AddedGrocery].self) {
            let ids = Set(state.groceryAdded.map(\.id))
            state.groceryAdded.append(contentsOf: added.filter { !ids.contains($0.id) })
        }
        if let kudos = extra["kudos"] as? [String: Bool] { state.kudos.merge(kudos) { _, cloud in cloud } }
        if let comments: [String: [Comment]] = decode("extraComments", as: [String: [Comment]].self) {
            state.extraComments.merge(comments) { local, _ in local }
        }
        if let hidden = extra["hiddenPostIds"] as? [String] { state.hiddenPostIds = mergeIds(state.hiddenPostIds, hidden) }
        if let hiddenPrograms = extra["hiddenProgramIds"] as? [String] { state.hiddenProgramIds = mergeIds(state.hiddenProgramIds, hiddenPrograms) }
        if let reported = extra["reportedProgramIds"] as? [String] { state.reportedProgramIds = mergeIds(state.reportedProgramIds, reported) }
        if let blocked = extra["blockedAuthorIds"] as? [String] { state.blockedAuthorIds = mergeIds(state.blockedAuthorIds, blocked) }
        if let posts: [FeedPost] = decode("userPosts", as: [FeedPost].self) {
            let ids = Set(state.userPosts.map(\.id))
            state.userPosts.append(contentsOf: posts.filter { !ids.contains($0.id) })
        }
        if let notifs: Notifs = decode("notifs", as: Notifs.self) { state.notifs = notifs }
        if let payout = extra["payoutConnected"] as? Bool { state.payoutConnected = payout }
        if let creator: CreatorProfile = decode("creator", as: CreatorProfile.self) { state.creator = creator }
        if let seeded = extra["creatorSeeded"] as? Bool { state.creatorSeeded = seeded || state.creatorSeeded }
        if let stats = extra["statsSeeded"] as? Bool { state.statsSeeded = stats || state.statsSeeded }
        if let allergies = extra["allergies"] as? [String] { state.profile.allergies = allergies }
        if let role = (extra["role"] as? String).flatMap(Role.init(rawValue:)) { state.profile.role = role }
        if let body = extra["bodyStatsSet"] as? Bool { state.profile.bodyStatsSet = body || state.profile.bodyStatsSet }
        if let share = extra["shareStats"] as? Bool { state.profile.shareStats = share }
        if let accepted = extra["communityGuidelinesAcceptedAt"] as? Double, accepted > 0 {
            let date = Date(timeIntervalSince1970: accepted / 1000)
            if state.communityGuidelinesAcceptedAt == nil {
                state.communityGuidelinesAcceptedAt = date
            }
        }
        AppState.reconcileIdentity(&state.profile, &state.creator)
    }

    /// `profiles.handle` is UNIQUE. Empty handles go up as NULL. If another account
    /// on this device already claimed the same handle, retry with NULL so sync can finish.
    private func upsertProfile(_ row: [String: Any]) async throws {
        do {
            try await rest.upsert(table: "profiles", rows: [row], onConflict: "id")
        } catch let error as RESTError {
            let handle = row["handle"] as? String
            if case .server(let message) = error, PostPhotos.missingSchema(message), row["share_stats"] != nil {
                var retry = row
                retry.removeValue(forKey: "share_stats")
                try await upsertProfile(retry)
                return
            }
            if case .server(let message) = error,
               SafetyFilter.missingColumn(message, column: "community_guidelines_accepted_at"),
               row["community_guidelines_accepted_at"] != nil {
                var retry = row
                retry.removeValue(forKey: "community_guidelines_accepted_at")
                try await upsertProfile(retry)
                return
            }
            guard case .server(let message) = error, Self.isHandleConflict(message), let handle, !handle.isEmpty else {
                throw error
            }
            var retry = row
            retry["handle"] = NSNull()
            try await rest.upsert(table: "profiles", rows: [retry], onConflict: "id")
        }
    }

    static func isHandleConflict(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("handle") && (text.contains("unique") || text.contains("duplicate") || text.contains("23505") || text.contains("already exists"))
    }

    private func apply(tomb: SyncTombstone, userId: String) async throws {
        switch tomb.table {
        case "cardio_logs":
            try await deleteOwned(table: "cardio_logs", userId: userId, localId: tomb.recordId, ownerColumn: "user_id")
        case "workout_logs":
            try await rest.delete(table: "workout_logs", query: ["session_key": "eq.\(tomb.recordId)", "user_id": "eq.\(userId)"])
        case "body_metrics":
            try await deleteOwned(table: "body_metrics", userId: userId, localId: tomb.recordId, ownerColumn: "user_id")
        case "programs":
            try await deleteOwned(table: "programs", userId: userId, localId: tomb.recordId, ownerColumn: "owner_id")
        default:
            break
        }
    }

    private func deleteOwned(table: String, userId: String, localId: String, ownerColumn: String) async throws {
        let cloudId = CloudSync.cloudRecordId(userId: userId, localId: localId)
        try await rest.delete(table: table, query: ["id": "eq.\(cloudId)", ownerColumn: "eq.\(userId)"])
        if cloudId != localId {
            try await rest.delete(table: table, query: ["id": "eq.\(localId)", ownerColumn: "eq.\(userId)"])
        }
    }

    private func conflictKey(_ table: String) -> String {
        switch table {
        case "workout_logs": return "user_id,session_key"
        case "exercise_orders": return "user_id,program_id,slot"
        default: return "id"
        }
    }

    private func persistQueue() {
        try? FileManager.default.createDirectory(at: queueURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(queue) {
            try? data.write(to: queueURL, options: .atomic)
        }
    }

    private static func loadQueue(_ url: URL) -> [SyncOp] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SyncOp].self, from: data)) ?? []
    }

    private static func mergeIds(_ local: [String], _ cloud: [String]) -> [String] {
        var seen = Set(local)
        var next = local
        for id in cloud where !seen.contains(id) {
            next.append(id)
            seen.insert(id)
        }
        return next
    }
}
