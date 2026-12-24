import Foundation

enum SyncStatus: Equatable {
    case localOnly
    case signedOut
    case idle
    case syncing
    case synced(Date)
    case offline
    case error(String)

    var label: String {
        switch self {
        case .localOnly: return "Local mode (backend not configured)"
        case .signedOut: return "Signed out — saved locally"
        case .idle: return "Ready to sync"
        case .syncing: return "Syncing…"
        case .synced: return "Synced"
        case .offline: return "Offline — saved locally"
        case .error(let message): return message
        }
    }
}

struct SyncOp: Codable, Equatable {
    enum Kind: String, Codable { case upsert, delete }
    var kind: Kind
    var table: String
    var recordId: String
    var payload: Data
    var updatedAt: Double
}

/// Last-write-wins merge and payload mapping between AppState and PostgREST rows.
enum CloudSync {
    static func stampChanges(from old: AppState, to new: inout AppState, now: Double = Logic.nowMs()) {
        if profileSignature(old) != profileSignature(new) {
            new.syncStamps["profile"] = now
        }
        stampPrograms(old: old, new: &new, now: now)
        stampLogs(old: old, new: &new, now: now)
        stampCardio(old: old, new: &new, now: now)
        stampOrders(old: old, new: &new, now: now)
        stampMetrics(old: old, new: &new, now: now)
    }

    /// Merge cloud snapshot into local state. Local-only records are kept and marked for upload.
    static func merge(local: AppState, cloud: CloudSnapshot) -> (state: AppState, upload: Bool) {
        var next = local
        var upload = false

        if let profile = cloud.profile {
            let localStamp = local.syncStamps["profile"] ?? 0
            if profile.updatedAt > localStamp {
                applyProfile(profile, to: &next)
                next.syncStamps["profile"] = profile.updatedAt
            } else if localStamp > profile.updatedAt || cloud.profile == nil {
                upload = true
            } else if localStamp > 0 && profile.updatedAt == localStamp {
                // same stamp: keep local
            } else if localStamp == 0 {
                applyProfile(profile, to: &next)
                next.syncStamps["profile"] = profile.updatedAt
            }
        } else if local.onboarded || !local.profile.name.isEmpty {
            upload = true
        }

        upload = mergePrograms(local: local, cloud: cloud.programs, into: &next) || upload
        upload = mergeLogs(local: local, cloud: cloud.workoutLogs, into: &next) || upload
        upload = mergeCardio(local: local, cloud: cloud.cardioLogs, into: &next) || upload
        upload = mergeOrders(local: local, cloud: cloud.exerciseOrders, into: &next) || upload
        upload = mergeMetrics(local: local, cloud: cloud.bodyMetrics, into: &next) || upload

        // Tombstones win when they are newer than the cloud row.
        for tomb in local.syncTombstones {
            switch tomb.table {
            case "cardio_logs":
                if let cloudRow = cloud.cardioLogs.first(where: { $0.id == tomb.recordId }), cloudRow.updatedAt > tomb.deletedAt {
                    break
                }
                next.cardioLogs.removeAll { $0.id == tomb.recordId }
            case "workout_logs":
                next.logs[tomb.recordId] = nil
            case "body_metrics":
                next.weightLog.removeAll { $0.id == tomb.recordId }
                next.liftLog.removeAll { $0.id == tomb.recordId }
                next.prs.removeAll { $0.id == tomb.recordId }
            case "programs":
                if tomb.recordId != DRAFT_ID { next.extraDrafts[tomb.recordId] = nil }
            default:
                break
            }
        }

        return (next, upload)
    }

    static func snapshot(from state: AppState, userId: String) -> CloudSnapshot {
        let profileStamp = state.syncStamps["profile"] ?? Logic.nowMs()
        let profile = ProfileRow.from(state: state, userId: userId, updatedAt: profileStamp)
        var programs: [ProgramRow] = []
        for item in Logic.draftList(state) {
            let stamp = state.syncStamps["program:\(item.id)"] ?? profileStamp
            programs.append(ProgramRow.from(id: item.id, draft: item.draft, ownerId: userId, updatedAt: stamp))
        }
        var logs: [WorkoutLogRow] = []
        for (key, log) in state.logs {
            let parts = key.split(separator: ":")
            let programId = parts.first.map(String.init) ?? ""
            let week = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
            let day = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
            let stamp = log.updatedAt ?? state.syncStamps["log:\(key)"] ?? profileStamp
            logs.append(WorkoutLogRow(id: "\(userId):\(key)", userId: userId, programId: programId, week: week, dayIndex: day, sessionKey: key, log: log, updatedAt: stamp))
        }
        let cardio = state.cardioLogs.map { log in
            CardioLogRow(log: log, userId: userId, updatedAt: log.updatedAt ?? state.syncStamps["cardio:\(log.id)"] ?? profileStamp)
        }
        var orders: [ExerciseOrderRow] = []
        for (key, ids) in state.exerciseOrder {
            let parts = key.split(separator: ":")
            guard parts.count >= 2, let slot = Int(parts.last!) else { continue }
            let programId = parts.dropLast().joined(separator: ":")
            let stamp = state.syncStamps["order:\(key)"] ?? profileStamp
            orders.append(ExerciseOrderRow(userId: userId, programId: programId, slot: slot, exerciseIds: ids, updatedAt: stamp))
        }
        var metrics: [BodyMetricRow] = []
        for entry in state.weightLog {
            metrics.append(BodyMetricRow.weight(entry, userId: userId, updatedAt: entry.updatedAt ?? state.syncStamps["weight:\(entry.id)"] ?? profileStamp))
        }
        for entry in state.liftLog {
            metrics.append(BodyMetricRow.lift(entry, userId: userId, updatedAt: entry.updatedAt ?? state.syncStamps["lift:\(entry.id)"] ?? profileStamp))
        }
        for pr in state.prs {
            metrics.append(BodyMetricRow.pr(pr, userId: userId, updatedAt: pr.updatedAt ?? state.syncStamps["pr:\(pr.id)"] ?? profileStamp))
        }
        return CloudSnapshot(profile: profile, programs: programs, workoutLogs: logs, cardioLogs: cardio, exerciseOrders: orders, bodyMetrics: metrics)
    }

    // MARK: - Merge helpers

    private static func mergePrograms(local: AppState, cloud: [ProgramRow], into next: inout AppState) -> Bool {
        var upload = false
        let localDrafts = Dictionary(uniqueKeysWithValues: Logic.draftList(local).map { ($0.id, $0.draft) })
        let cloudById = Dictionary(uniqueKeysWithValues: cloud.map { ($0.id, $0) })
        let ids = Set(localDrafts.keys).union(cloudById.keys)
        for id in ids {
            let localStamp = local.syncStamps["program:\(id)"] ?? 0
            if let row = cloudById[id] {
                if localDrafts[id] == nil || row.updatedAt > localStamp {
                    if id == DRAFT_ID { next.draft = row.draft } else { next.extraDrafts[id] = row.draft }
                    next.syncStamps["program:\(id)"] = row.updatedAt
                } else if localStamp > row.updatedAt {
                    upload = true
                }
            } else if localDrafts[id] != nil {
                upload = true
            }
        }
        return upload
    }

    private static func mergeLogs(local: AppState, cloud: [WorkoutLogRow], into next: inout AppState) -> Bool {
        var upload = false
        let cloudByKey = Dictionary(uniqueKeysWithValues: cloud.map { ($0.sessionKey, $0) })
        let keys = Set(local.logs.keys).union(cloudByKey.keys)
        for key in keys {
            let localLog = local.logs[key]
            let localStamp = localLog?.updatedAt ?? local.syncStamps["log:\(key)"] ?? 0
            if let row = cloudByKey[key] {
                if localLog == nil || row.updatedAt > localStamp {
                    var log = row.log
                    log.updatedAt = row.updatedAt
                    next.logs[key] = log
                    next.syncStamps["log:\(key)"] = row.updatedAt
                } else if localStamp >= row.updatedAt && localLog != nil {
                    if localStamp > row.updatedAt { upload = true }
                }
            } else if localLog != nil {
                upload = true
            }
        }
        return upload
    }

    private static func mergeCardio(local: AppState, cloud: [CardioLogRow], into next: inout AppState) -> Bool {
        var upload = false
        let localById = Dictionary(uniqueKeysWithValues: local.cardioLogs.map { ($0.id, $0) })
        let cloudById = Dictionary(uniqueKeysWithValues: cloud.map { ($0.id, $0) })
        let ids = Set(localById.keys).union(cloudById.keys)
        var merged: [CardioLog] = []
        for id in ids {
            let localLog = localById[id]
            let localStamp = localLog?.updatedAt ?? local.syncStamps["cardio:\(id)"] ?? 0
            if let row = cloudById[id] {
                if localLog == nil || row.updatedAt > localStamp {
                    var log = row.log
                    log.updatedAt = row.updatedAt
                    merged.append(log)
                    next.syncStamps["cardio:\(id)"] = row.updatedAt
                } else if let localLog {
                    merged.append(localLog)
                    if localStamp > row.updatedAt { upload = true }
                }
            } else if let localLog {
                merged.append(localLog)
                upload = true
            }
        }
        next.cardioLogs = merged.sorted { $0.date > $1.date }
        return upload
    }

    private static func mergeOrders(local: AppState, cloud: [ExerciseOrderRow], into next: inout AppState) -> Bool {
        var upload = false
        let cloudByKey = Dictionary(uniqueKeysWithValues: cloud.map { (Logic.orderKey($0.programId, $0.slot), $0) })
        let keys = Set(local.exerciseOrder.keys).union(cloudByKey.keys)
        for key in keys {
            let localStamp = local.syncStamps["order:\(key)"] ?? 0
            if let row = cloudByKey[key] {
                if local.exerciseOrder[key] == nil || row.updatedAt > localStamp {
                    next.exerciseOrder[key] = row.exerciseIds
                    next.syncStamps["order:\(key)"] = row.updatedAt
                } else if localStamp > row.updatedAt {
                    upload = true
                }
            } else if local.exerciseOrder[key] != nil {
                upload = true
            }
        }
        return upload
    }

    private static func mergeMetrics(local: AppState, cloud: [BodyMetricRow], into next: inout AppState) -> Bool {
        var upload = false
        let cloudById = Dictionary(uniqueKeysWithValues: cloud.map { ($0.id, $0) })

        func stamp(_ id: String, prefix: String, localUpdated: Double?) -> Double {
            localUpdated ?? local.syncStamps["\(prefix):\(id)"] ?? 0
        }

        var weights = Dictionary(uniqueKeysWithValues: local.weightLog.map { ($0.id, $0) })
        var lifts = Dictionary(uniqueKeysWithValues: local.liftLog.map { ($0.id, $0) })
        var prs = Dictionary(uniqueKeysWithValues: local.prs.map { ($0.id, $0) })

        for row in cloud {
            switch row.kind {
            case "weight":
                let localStamp = stamp(row.id, prefix: "weight", localUpdated: weights[row.id]?.updatedAt)
                if weights[row.id] == nil || row.updatedAt > localStamp, let entry = row.asWeight() {
                    weights[row.id] = entry
                    next.syncStamps["weight:\(row.id)"] = row.updatedAt
                } else if localStamp > row.updatedAt {
                    upload = true
                }
            case "lift":
                let localStamp = stamp(row.id, prefix: "lift", localUpdated: lifts[row.id]?.updatedAt)
                if lifts[row.id] == nil || row.updatedAt > localStamp, let entry = row.asLift() {
                    lifts[row.id] = entry
                    next.syncStamps["lift:\(row.id)"] = row.updatedAt
                } else if localStamp > row.updatedAt {
                    upload = true
                }
            case "pr":
                let localStamp = stamp(row.id, prefix: "pr", localUpdated: prs[row.id]?.updatedAt)
                if prs[row.id] == nil || row.updatedAt > localStamp, let entry = row.asPR() {
                    prs[row.id] = entry
                    next.syncStamps["pr:\(row.id)"] = row.updatedAt
                } else if localStamp > row.updatedAt {
                    upload = true
                }
            default:
                break
            }
        }
        for entry in local.weightLog where cloudById[entry.id] == nil { upload = true }
        for entry in local.liftLog where cloudById[entry.id] == nil { upload = true }
        for pr in local.prs where cloudById[pr.id] == nil { upload = true }

        next.weightLog = weights.values.sorted { $0.date < $1.date }
        next.liftLog = lifts.values.sorted { $0.date < $1.date }
        next.prs = Array(prs.values)
        return upload
    }

    private static func applyProfile(_ row: ProfileRow, to state: inout AppState) {
        state.profile.name = row.displayName
        state.profile.bio = row.bio
        if let height = row.heightCm { state.profile.heightCm = height }
        if let weight = row.weightKg { state.profile.weightKg = weight }
        if let gender = row.gender.flatMap(Gender.init(rawValue:)) { state.profile.gender = gender }
        if let experience = row.experience.flatMap(Experience.init(rawValue:)) { state.profile.experience = experience }
        if let goal = row.goal.flatMap(Goal.init(rawValue:)) { state.profile.goal = goal }
        if let equipment = row.equipment.flatMap(Equipment.init(rawValue:)) { state.profile.equipment = equipment }
        if let days = row.weeklyFrequency { state.profile.daysPerWeek = days }
        state.profile.isCreator = row.isCreator
        if let accent = row.accent.flatMap(AccentColor.init(rawValue:)) { state.accent = accent }
        if let appearance = row.appearance.flatMap(AppearanceMode.init(rawValue:)) { state.appearance = appearance }
        state.activeProgramId = row.activeProgramId
        state.week = row.currentWeek
        if let slots = row.weekSchedule { state.profile.weekSchedule = WeekSchedule(slots: slots).normalized() }
        state.weekAnchor = row.weekAnchor
        if let diet = row.diet.flatMap(Diet.init(rawValue:)) { state.profile.diet = diet }
        if let units = row.units.flatMap(Units.init(rawValue:)) { state.profile.units = units }
        state.profile.photosPrivate = row.photosPrivate
        state.onboarded = row.onboarded || state.onboarded
        row.applyExtra(to: &state)
        if !row.handle.isEmpty { state.creator.handle = row.handle.hasPrefix("@") ? row.handle : "@\(row.handle)" }
        AppState.reconcileIdentity(&state.profile, &state.creator)
    }

    // MARK: - Diff stamping

    private static func profileSignature(_ state: AppState) -> String {
        let extra = ProfileRow.extraObject(from: state)
        let extraData = (try? JSONSerialization.data(withJSONObject: extra, options: [.sortedKeys])) ?? Data()
        return [
            state.profile.name, state.profile.bio, state.profile.gender.rawValue, state.profile.experience.rawValue,
            state.profile.goal.rawValue, state.profile.equipment.rawValue, "\(state.profile.daysPerWeek)",
            "\(state.profile.heightCm)", "\(state.profile.weightKg)", "\(state.profile.isCreator)",
            state.accent.rawValue, state.appearance.rawValue, state.activeProgramId ?? "", "\(state.week)",
            state.weekAnchor, "\(state.onboarded)", String(data: extraData, encoding: .utf8) ?? ""
        ].joined(separator: "|")
    }

    private static func stampPrograms(old: AppState, new: inout AppState, now: Double) {
        let oldMap = Dictionary(uniqueKeysWithValues: Logic.draftList(old).map { ($0.id, $0.draft) })
        let newMap = Dictionary(uniqueKeysWithValues: Logic.draftList(new).map { ($0.id, $0.draft) })
        for (id, draft) in newMap where oldMap[id] != draft {
            new.syncStamps["program:\(id)"] = now
        }
        for id in oldMap.keys where newMap[id] == nil {
            new.syncTombstones.append(SyncTombstone(table: "programs", recordId: id, deletedAt: now))
        }
    }

    private static func stampLogs(old: AppState, new: inout AppState, now: Double) {
        for (key, log) in new.logs where old.logs[key] != log {
            var stamped = log
            stamped.updatedAt = now
            new.logs[key] = stamped
            new.syncStamps["log:\(key)"] = now
        }
        for key in old.logs.keys where new.logs[key] == nil {
            new.syncTombstones.append(SyncTombstone(table: "workout_logs", recordId: key, deletedAt: now))
        }
    }

    private static func stampCardio(old: AppState, new: inout AppState, now: Double) {
        let oldMap = Dictionary(uniqueKeysWithValues: old.cardioLogs.map { ($0.id, $0) })
        for index in new.cardioLogs.indices {
            let log = new.cardioLogs[index]
            if oldMap[log.id] != log {
                new.cardioLogs[index].updatedAt = now
                new.syncStamps["cardio:\(log.id)"] = now
            }
        }
        let newIds = Set(new.cardioLogs.map(\.id))
        for id in oldMap.keys where !newIds.contains(id) {
            new.syncTombstones.append(SyncTombstone(table: "cardio_logs", recordId: id, deletedAt: now))
        }
    }

    private static func stampOrders(old: AppState, new: inout AppState, now: Double) {
        for (key, ids) in new.exerciseOrder where old.exerciseOrder[key] != ids {
            new.syncStamps["order:\(key)"] = now
        }
    }

    private static func stampMetrics(old: AppState, new: inout AppState, now: Double) {
        let oldW = Dictionary(uniqueKeysWithValues: old.weightLog.map { ($0.id, $0) })
        for index in new.weightLog.indices where oldW[new.weightLog[index].id] != new.weightLog[index] {
            new.weightLog[index].updatedAt = now
            new.syncStamps["weight:\(new.weightLog[index].id)"] = now
        }
        let newW = Set(new.weightLog.map(\.id))
        for id in oldW.keys where !newW.contains(id) {
            new.syncTombstones.append(SyncTombstone(table: "body_metrics", recordId: id, deletedAt: now))
        }

        let oldL = Dictionary(uniqueKeysWithValues: old.liftLog.map { ($0.id, $0) })
        for index in new.liftLog.indices where oldL[new.liftLog[index].id] != new.liftLog[index] {
            new.liftLog[index].updatedAt = now
            new.syncStamps["lift:\(new.liftLog[index].id)"] = now
        }
        let newL = Set(new.liftLog.map(\.id))
        for id in oldL.keys where !newL.contains(id) {
            new.syncTombstones.append(SyncTombstone(table: "body_metrics", recordId: id, deletedAt: now))
        }

        let oldP = Dictionary(uniqueKeysWithValues: old.prs.map { ($0.id, $0) })
        for index in new.prs.indices where oldP[new.prs[index].id] != new.prs[index] {
            new.prs[index].updatedAt = now
            new.syncStamps["pr:\(new.prs[index].id)"] = now
        }
    }
}

// MARK: - Snapshot rows

struct CloudSnapshot: Equatable {
    var profile: ProfileRow?
    var programs: [ProgramRow]
    var workoutLogs: [WorkoutLogRow]
    var cardioLogs: [CardioLogRow]
    var exerciseOrders: [ExerciseOrderRow]
    var bodyMetrics: [BodyMetricRow]
    /// Encoded `profiles.extra` JSON. Applied after a winning cloud profile merge.
    var profileExtraJSON: Data? = nil

    var profileExtra: [String: Any]? {
        guard let profileExtraJSON else { return nil }
        return (try? JSONSerialization.jsonObject(with: profileExtraJSON)) as? [String: Any]
    }
}

struct ProfileRow: Equatable {
    var id: String
    var handle: String
    var displayName: String
    var bio: String
    var heightCm: Double?
    var weightKg: Double?
    var gender: String?
    var experience: String?
    var goal: String?
    var equipment: String?
    var weeklyFrequency: Int?
    var isCreator: Bool
    var accent: String?
    var appearance: String?
    var activeProgramId: String?
    var currentWeek: Int
    var weekSchedule: [Int]?
    var weekAnchor: String
    var diet: String?
    var units: String?
    var photosPrivate: Bool
    var onboarded: Bool
    var extra: [String: String]
    var updatedAt: Double

    static func from(state: AppState, userId: String, updatedAt: Double) -> ProfileRow {
        ProfileRow(
            id: userId,
            handle: state.creator.handle.replacingOccurrences(of: "@", with: ""),
            displayName: state.profile.name,
            bio: state.profile.bio,
            heightCm: state.profile.heightCm,
            weightKg: state.profile.weightKg,
            gender: state.profile.gender.rawValue,
            experience: state.profile.experience.rawValue,
            goal: state.profile.goal.rawValue,
            equipment: state.profile.equipment.rawValue,
            weeklyFrequency: state.profile.daysPerWeek,
            isCreator: state.profile.isCreator,
            accent: state.accent.rawValue,
            appearance: state.appearance.rawValue,
            activeProgramId: state.activeProgramId,
            currentWeek: state.week,
            weekSchedule: state.profile.weekSchedule.normalized().slots,
            weekAnchor: state.weekAnchor,
            diet: state.profile.diet.rawValue,
            units: state.profile.units.rawValue,
            photosPrivate: state.profile.photosPrivate,
            onboarded: state.onboarded,
            extra: [:],
            updatedAt: updatedAt
        )
    }

    func json(userId: String) -> [String: Any] {
        [

            "id": userId,
            "handle": handle.isEmpty ? NSNull() : handle,
            "display_name": displayName,
            "bio": bio,
            "height_cm": heightCm ?? NSNull(),
            "weight_kg": weightKg ?? NSNull(),
            "gender": gender ?? NSNull(),
            "experience": experience ?? NSNull(),
            "goals": goal.map { [$0] } ?? [],
            "equipment": equipment ?? NSNull(),
            "weekly_frequency": weeklyFrequency ?? NSNull(),
            "is_creator": isCreator,
            "accent": accent ?? NSNull(),
            "appearance": appearance ?? NSNull(),
            "active_program_id": activeProgramId ?? NSNull(),
            "current_week": currentWeek,
            "week_schedule": weekSchedule ?? [0, 1, 2, 3, 4, 5, 6],
            "week_anchor": weekAnchor,
            "diet": diet ?? NSNull(),
            "units": units ?? NSNull(),
            "photos_private": photosPrivate,
            "onboarded": onboarded,
            "updated_at": ISO8601Stamp.string(fromMs: updatedAt)
        ]
    }

    static func extraObject(from state: AppState) -> [String: Any] {
        let encoder = JSONEncoder()
        func encode<T: Encodable>(_ value: T) -> Any {
            guard let data = try? encoder.encode(value),
                  let object = try? JSONSerialization.jsonObject(with: data) else { return NSNull() }
            return object
        }
        return [
            "ownedIds": state.ownedIds,
            "joinedProgramIds": state.joinedProgramIds,
            "meals": encode(state.meals),
            "servings": state.servings,
            "groceryChecked": state.groceryChecked,
            "groceryRemoved": state.groceryRemoved,
            "groceryAdded": encode(state.groceryAdded),
            "kudos": state.kudos,
            "extraComments": encode(state.extraComments),
            "hiddenPostIds": state.hiddenPostIds,
            "hiddenProgramIds": state.hiddenProgramIds,
            "reportedProgramIds": state.reportedProgramIds,
            "blockedAuthorIds": state.blockedAuthorIds,
            "userPosts": encode(state.userPosts),
            "notifs": encode(state.notifs),
            "payoutConnected": state.payoutConnected,
            "creator": encode(state.creator),
            "creatorSeeded": state.creatorSeeded,
            "statsSeeded": state.statsSeeded,
            "allergies": state.profile.allergies,
            "role": state.profile.role.rawValue,
            "bodyStatsSet": state.profile.bodyStatsSet
        ]
    }

    func applyExtra(to state: inout AppState) {
        // Extra is applied from the raw JSON row in CloudSyncEngine, not from this stub.
    }

    static func parse(_ row: [String: Any]) -> ProfileRow {
        let goals = row["goals"] as? [String]
        return ProfileRow(
            id: row["id"] as? String ?? "",
            handle: row["handle"] as? String ?? "",
            displayName: row["display_name"] as? String ?? "",
            bio: row["bio"] as? String ?? "",
            heightCm: row["height_cm"] as? Double,
            weightKg: row["weight_kg"] as? Double,
            gender: row["gender"] as? String,
            experience: row["experience"] as? String,
            goal: goals?.first ?? row["goal"] as? String,
            equipment: row["equipment"] as? String,
            weeklyFrequency: row["weekly_frequency"] as? Int,
            isCreator: row["is_creator"] as? Bool ?? false,
            accent: row["accent"] as? String,
            appearance: row["appearance"] as? String,
            activeProgramId: row["active_program_id"] as? String,
            currentWeek: row["current_week"] as? Int ?? 1,
            weekSchedule: row["week_schedule"] as? [Int],
            weekAnchor: row["week_anchor"] as? String ?? "",
            diet: row["diet"] as? String,
            units: row["units"] as? String,
            photosPrivate: row["photos_private"] as? Bool ?? true,
            onboarded: row["onboarded"] as? Bool ?? false,
            extra: [:],
            updatedAt: ISO8601Stamp.ms(from: row["updated_at"])
        )
    }
}

struct ProgramRow: Equatable {
    var id: String
    var ownerId: String
    var draft: CreatorDraft
    var isPublic: Bool
    var priceCents: Int
    var updatedAt: Double

    static func from(id: String, draft: CreatorDraft, ownerId: String, updatedAt: Double) -> ProgramRow {
        ProgramRow(id: id, ownerId: ownerId, draft: draft, isPublic: draft.published, priceCents: Int((draft.price * 100).rounded()), updatedAt: updatedAt)
    }

    func json() -> [String: Any] {
        let encoder = JSONEncoder()
        let draftObject: Any = {
            guard let data = try? encoder.encode(draft), let object = try? JSONSerialization.jsonObject(with: data) else { return [:] }
            return object
        }()
        return [
            "id": id,
            "owner_id": ownerId,
            "title": draft.title,
            "tagline": draft.tagline,
            "description": draft.description,
            "visibility": isPublic ? "public" : "private",
            "is_public": isPublic,
            "published": draft.published,
            "price_cents": priceCents,
            "metadata": [
                "goal": draft.goal.rawValue,
                "level": draft.level.rawValue,
                "weeks": draft.weeks,
                "daysPerWeek": draft.daysPerWeek,
                "equipment": draft.equipment.rawValue,
                "tags": draft.tags
            ],
            "days": (try? JSONSerialization.jsonObject(with: encoder.encode(draft.sessions))) ?? [],
            "meals": (try? JSONSerialization.jsonObject(with: encoder.encode(draft.customMeals ?? []))) ?? [],
            "draft": draftObject,
            "updated_at": ISO8601Stamp.string(fromMs: updatedAt)
        ]
    }

    static func parse(_ row: [String: Any]) -> ProgramRow? {
        guard let id = row["id"] as? String else { return nil }
        let decoder = JSONDecoder()
        var draft = CreatorDraft()
        if let draftObject = row["draft"], JSONSerialization.isValidJSONObject(draftObject),
           let data = try? JSONSerialization.data(withJSONObject: draftObject),
           let decoded = try? decoder.decode(CreatorDraft.self, from: data) {
            draft = decoded
        } else {
            draft.title = row["title"] as? String ?? ""
            draft.tagline = row["tagline"] as? String ?? ""
            draft.description = row["description"] as? String ?? ""
            draft.published = row["published"] as? Bool ?? false
            if let cents = row["price_cents"] as? Int { draft.price = Double(cents) / 100 }
        }
        return ProgramRow(
            id: id,
            ownerId: row["owner_id"] as? String ?? "",
            draft: draft,
            isPublic: row["is_public"] as? Bool ?? false,
            priceCents: row["price_cents"] as? Int ?? 0,
            updatedAt: ISO8601Stamp.ms(from: row["updated_at"])
        )
    }
}

struct WorkoutLogRow: Equatable {
    var id: String
    var userId: String
    var programId: String
    var week: Int
    var dayIndex: Int
    var sessionKey: String
    var log: SessionLog
    var updatedAt: Double

    func json() -> [String: Any] {
        let encoder = JSONEncoder()
        let sets: Any = {
            guard let data = try? encoder.encode(log.sets), let object = try? JSONSerialization.jsonObject(with: data) else { return [:] }
            return object
        }()
        return [
            "id": id,
            "user_id": userId,
            "program_id": programId,
            "week": week,
            "day_index": dayIndex,
            "session_key": sessionKey,
            "sets": sets,
            "completed": log.completed,
            "seeded": log.seeded ?? NSNull(),
            "started_at": log.startedAt ?? NSNull(),
            "completed_at": log.finishedAt ?? NSNull(),
            "updated_at": ISO8601Stamp.string(fromMs: updatedAt)
        ]
    }

    static func parse(_ row: [String: Any]) -> WorkoutLogRow? {
        guard let sessionKey = row["session_key"] as? String else { return nil }
        var sets: [String: [SetEntry]] = [:]
        if let object = row["sets"], JSONSerialization.isValidJSONObject(object),
           let data = try? JSONSerialization.data(withJSONObject: object) {
            sets = (try? JSONDecoder().decode([String: [SetEntry]].self, from: data)) ?? [:]
        }
        let log = SessionLog(
            sets: sets,
            completed: row["completed"] as? Bool ?? false,
            seeded: row["seeded"] as? Bool,
            startedAt: row["started_at"] as? Double,
            finishedAt: row["completed_at"] as? Double,
            updatedAt: ISO8601Stamp.ms(from: row["updated_at"])
        )
        return WorkoutLogRow(
            id: row["id"] as? String ?? sessionKey,
            userId: row["user_id"] as? String ?? "",
            programId: row["program_id"] as? String ?? "",
            week: row["week"] as? Int ?? 1,
            dayIndex: row["day_index"] as? Int ?? 0,
            sessionKey: sessionKey,
            log: log,
            updatedAt: ISO8601Stamp.ms(from: row["updated_at"])
        )
    }
}

struct CardioLogRow: Equatable {
    var id: String
    var log: CardioLog
    var userId: String
    var updatedAt: Double

    init(log: CardioLog, userId: String, updatedAt: Double) {
        self.id = log.id
        self.log = log
        self.userId = userId
        self.updatedAt = updatedAt
    }

    func json() -> [String: Any] {
        [
            "id": log.id,
            "user_id": userId,
            "date": log.date,
            "session_key": log.sessionKey ?? NSNull(),
            "activity": log.activity,
            "duration_min": log.minutes,
            "distance": log.miles ?? NSNull(),
            "incline": log.incline ?? NSNull(),
            "speed": log.speed ?? NSNull(),
            "notes": log.notes,
            "updated_at": ISO8601Stamp.string(fromMs: updatedAt)
        ]
    }

    static func parse(_ row: [String: Any]) -> CardioLogRow? {
        guard let id = row["id"] as? String else { return nil }
        let log = CardioLog(
            id: id,
            date: row["date"] as? String ?? "",
            activity: row["activity"] as? String ?? "",
            minutes: row["duration_min"] as? Double ?? 0,
            miles: row["distance"] as? Double,
            incline: row["incline"] as? Double,
            speed: row["speed"] as? Double,
            notes: row["notes"] as? String ?? "",
            sessionKey: row["session_key"] as? String,
            updatedAt: ISO8601Stamp.ms(from: row["updated_at"])
        )
        return CardioLogRow(log: log, userId: row["user_id"] as? String ?? "", updatedAt: ISO8601Stamp.ms(from: row["updated_at"]))
    }
}

struct ExerciseOrderRow: Equatable {
    var userId: String
    var programId: String
    var slot: Int
    var exerciseIds: [String]
    var updatedAt: Double

    func json() -> [String: Any] {
        [
            "user_id": userId,
            "program_id": programId,
            "slot": slot,
            "exercise_ids": exerciseIds,
            "updated_at": ISO8601Stamp.string(fromMs: updatedAt)
        ]
    }

    static func parse(_ row: [String: Any]) -> ExerciseOrderRow? {
        guard let programId = row["program_id"] as? String, let slot = row["slot"] as? Int else { return nil }
        return ExerciseOrderRow(
            userId: row["user_id"] as? String ?? "",
            programId: programId,
            slot: slot,
            exerciseIds: row["exercise_ids"] as? [String] ?? [],
            updatedAt: ISO8601Stamp.ms(from: row["updated_at"])
        )
    }
}

struct BodyMetricRow: Equatable {
    var id: String
    var userId: String
    var kind: String
    var recordedOn: String?
    var payload: [String: String]
    var updatedAt: Double
    var rawPayload: Data

    static func weight(_ entry: WeightEntry, userId: String, updatedAt: Double) -> BodyMetricRow {
        let payload: [String: Any] = ["id": entry.id, "date": entry.date, "kg": entry.kg, "sample": entry.sample ?? NSNull()]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        return BodyMetricRow(id: entry.id, userId: userId, kind: "weight", recordedOn: entry.date, payload: [:], updatedAt: updatedAt, rawPayload: data)
    }

    static func lift(_ entry: LiftEntry, userId: String, updatedAt: Double) -> BodyMetricRow {
        let payload: [String: Any] = ["id": entry.id, "lift": entry.lift.rawValue, "date": entry.date, "weight": entry.weight, "reps": entry.reps, "sample": entry.sample ?? NSNull()]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        return BodyMetricRow(id: entry.id, userId: userId, kind: "lift", recordedOn: entry.date, payload: [:], updatedAt: updatedAt, rawPayload: data)
    }

    static func pr(_ entry: PR, userId: String, updatedAt: Double) -> BodyMetricRow {
        let payload: [String: Any] = ["id": entry.id, "exercise": entry.exercise, "weight": entry.weight, "reps": entry.reps, "detail": entry.detail]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        return BodyMetricRow(id: entry.id, userId: userId, kind: "pr", recordedOn: nil, payload: [:], updatedAt: updatedAt, rawPayload: data)
    }

    func json() -> [String: Any] {
        let payloadObject = (try? JSONSerialization.jsonObject(with: rawPayload)) ?? [:]
        return [
            "id": id,
            "user_id": userId,
            "kind": kind,
            "recorded_on": recordedOn ?? NSNull(),
            "payload": payloadObject,
            "updated_at": ISO8601Stamp.string(fromMs: updatedAt)
        ]
    }

    static func parse(_ row: [String: Any]) -> BodyMetricRow? {
        guard let id = row["id"] as? String, let kind = row["kind"] as? String else { return nil }
        let payloadObject = row["payload"] ?? [:]
        let data = JSONSerialization.isValidJSONObject(payloadObject) ? ((try? JSONSerialization.data(withJSONObject: payloadObject)) ?? Data()) : Data()
        return BodyMetricRow(id: id, userId: row["user_id"] as? String ?? "", kind: kind, recordedOn: row["recorded_on"] as? String, payload: [:], updatedAt: ISO8601Stamp.ms(from: row["updated_at"]), rawPayload: data)
    }

    func asWeight() -> WeightEntry? {
        guard let object = try? JSONSerialization.jsonObject(with: rawPayload) as? [String: Any] else { return nil }
        return WeightEntry(id: id, date: object["date"] as? String ?? recordedOn ?? "", kg: object["kg"] as? Double ?? 0, sample: object["sample"] as? Bool, updatedAt: updatedAt)
    }

    func asLift() -> LiftEntry? {
        guard let object = try? JSONSerialization.jsonObject(with: rawPayload) as? [String: Any],
              let lift = (object["lift"] as? String).flatMap(LiftId.init(rawValue:)) else { return nil }
        return LiftEntry(id: id, lift: lift, date: object["date"] as? String ?? recordedOn ?? "", weight: object["weight"] as? Double ?? 0, reps: object["reps"] as? Int ?? 0, sample: object["sample"] as? Bool, updatedAt: updatedAt)
    }

    func asPR() -> PR? {
        guard let object = try? JSONSerialization.jsonObject(with: rawPayload) as? [String: Any] else { return nil }
        return PR(id: id, exercise: object["exercise"] as? String ?? "", weight: object["weight"] as? Double ?? 0, reps: object["reps"] as? Int ?? 0, detail: object["detail"] as? String ?? "", updatedAt: updatedAt)
    }
}
