import Foundation
import Observation

@Observable
final class AppStore {
    var state: AppState {
        didSet {
            if !stamping && !applyingRemote {
                var stamped = state
                CloudSync.stampChanges(from: oldValue, to: &stamped)
                if stamped != state {
                    stamping = true
                    state = stamped
                    stamping = false
                    return
                }
            }
            persist()
            scheduleReminders(from: oldValue, to: state)
            if !applyingRemote { onLocalChange?(oldValue, state) }
        }
    }
    var toast: String?
    var celebration: Celebration?
    var storageWarning = false
    @ObservationIgnored let persistence: StatePersistence?
    @ObservationIgnored private var toastToken = 0
    @ObservationIgnored private var stamping = false
    @ObservationIgnored private var applyingRemote = false
    /// Called after a local persist so cloud sync can debounce an upload.
    @ObservationIgnored var onLocalChange: ((AppState, AppState) -> Void)?

    init(persistence: StatePersistence? = StatePersistence(fileURL: StatePersistence.defaultURL())) {
        self.persistence = persistence
        self.state = persistence?.load() ?? AppState()
    }

    init(state: AppState, persistence: StatePersistence? = nil) {
        self.persistence = persistence
        self.state = state
        persist()
    }

    private func scheduleReminders(from old: AppState, to new: AppState) {
        guard DailyReminders.needsSync(from: old, to: new) else { return }
        let turnedOn = new.notifs.plan && !old.notifs.plan
        let timeChanged = old.notifs.morningHour != new.notifs.morningHour || old.notifs.morningMinute != new.notifs.morningMinute
        DailyReminders.sync(new, prompt: new.notifs.plan && (turnedOn || timeChanged))
    }

    private func persist() {
        guard let persistence else { return }
        do {
            try persistence.save(state)
            storageWarning = false
        } catch {
            storageWarning = true
        }
    }

    func notify(_ message: String) {
        toast = message
        toastToken += 1
        let token = toastToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            guard let self, self.toastToken == token else { return }
            self.toast = nil
        }
    }

    // MARK: Onboarding and body stats

    private func seed(for profile: Profile) -> (weightLog: [WeightEntry], liftLog: [LiftEntry]) {
        BodyStats.seedSample(profile.experience, kg: profile.weightKg > 0 ? profile.weightKg : state.profile.weightKg)
    }

    func onboard(_ profile: Profile) {
        var s = state
        var next = profile
        next.name = profile.name.trimmingCharacters(in: .whitespaces)
        next.bio = s.profile.bio.trimmingCharacters(in: .whitespaces).isEmpty ? Logic.defaultBio(profile.goal) : s.profile.bio
        next.photosPrivate = s.onboarded ? s.profile.photosPrivate : true
        next.shareStats = s.onboarded ? s.profile.shareStats : true
        s.prs = s.prs.filter { !$0.id.hasPrefix("seed-") } + Logic.seedPrs(profile.experience)
        if !s.statsSeeded {
            let sample = seed(for: next)
            s.weightLog += sample.weightLog
            s.liftLog += sample.liftLog
            s.statsSeeded = true
        }
        if next.bodyStatsSet {
            let real = s.weightLog.filter { $0.sample != true }.sorted { $0.date < $1.date }
            if let latest = real.last {
                if abs(latest.kg - next.weightKg) > 0.04 { s.weightLog = BodyStats.upsertWeight(s.weightLog, date: BodyStats.todayStr(), kg: next.weightKg) }
            } else {
                s.weightLog = BodyStats.upsertWeight(s.weightLog, date: BodyStats.todayStr(), kg: next.weightKg, id: "w-onboard")
            }
        }
        s.onboarded = true
        s.profile = next
        if !next.handle.isEmpty {
            s.creator.handle = Username.display(next.handle)
        }
        state = s
    }

    func setBody(gender: Gender? = nil, units: Units? = nil, heightCm: Double? = nil, weightKg: Double? = nil) {
        var s = state
        let wasSet = s.profile.bodyStatsSet
        let previousKg = s.profile.weightKg
        if let gender { s.profile.gender = gender }
        if let units { s.profile.units = units }
        if let heightCm { s.profile.heightCm = heightCm }
        if let weightKg { s.profile.weightKg = weightKg }
        s.profile.bodyStatsSet = true
        if !s.statsSeeded {
            let sample = seed(for: s.profile)
            s.weightLog += sample.weightLog
            s.liftLog += sample.liftLog
            s.statsSeeded = true
        }
        if let weightKg, abs(weightKg - previousKg) > 0.04 || !wasSet {
            let hasReal = s.weightLog.contains { $0.sample != true }
            s.weightLog = BodyStats.upsertWeight(s.weightLog, date: BodyStats.todayStr(), kg: weightKg, id: hasReal ? nil : "w-onboard")
        }
        state = s
    }

    private func syncLatestWeight(_ s: inout AppState) {
        if let latest = s.weightLog.sorted(by: { $0.date < $1.date }).last { s.profile.weightKg = latest.kg }
    }

    func addWeight(date: String, kg: Double) {
        var s = state
        s.weightLog = BodyStats.upsertWeight(s.weightLog, date: date, kg: kg)
        syncLatestWeight(&s)
        state = s
    }

    func deleteWeight(_ id: String) {
        var s = state
        s.weightLog.removeAll { $0.id == id }
        syncLatestWeight(&s)
        state = s
    }

    func addLift(_ lift: LiftId, date: String, weightLb: Double, reps: Int) {
        state.liftLog.append(LiftEntry(id: Logic.uid("lift"), lift: lift, date: date, weight: (weightLb * 10).rounded() / 10, reps: reps, sample: nil))
    }

    func deleteLift(_ id: String) { state.liftLog.removeAll { $0.id == id } }

    func clearSampleStats() {
        var s = state
        s.weightLog.removeAll { $0.sample == true }
        s.liftLog.removeAll { $0.sample == true }
        s.statsSeeded = true
        state = s
    }

    func seedStats() {
        guard !state.statsSeeded else { return }
        var s = state
        let sample = seed(for: s.profile)
        s.weightLog += sample.weightLog
        s.liftLog += sample.liftLog
        s.statsSeeded = true
        state = s
    }

    func setUnits(_ units: Units) { state.profile.units = units }

    func patchProfile(_ update: (inout Profile) -> Void) {
        update(&state.profile)
        if !state.profile.handle.isEmpty {
            state.creator.handle = Username.display(state.profile.handle)
        }
    }

    // MARK: Programs and training

    func joinCommunity(_ programId: String) {
        guard getProgramExists(programId) else { return }
        if state.ownedIds.contains(programId) || state.joinedProgramIds.contains(programId) { return }
        if Logic.isMine(state, programId) { return }
        state.joinedProgramIds.append(programId)
    }

    private func getProgramExists(_ id: String) -> Bool { Logic.getProgram(state, id) != nil }

    func startProgram(_ programId: String, price: Double, weeks: Int, purchase: Bool = false) {
        var s = state
        let owned = s.ownedIds.contains(programId) || Logic.isMine(s, programId)
        if price > 0 && !owned && !purchase { return }
        let program = Logic.getProgram(s, programId)
        let hasLogs = s.logs.keys.contains { $0.hasPrefix("\(programId):") }
        // A new program starts at week 1. Seeded history is only for weeks already behind that start.
        let week = 1
        let seeded = !hasLogs && program != nil ? Logic.seedHistory(program!, week, s.profile.experience) : [:]
        if !s.ownedIds.contains(programId) { s.ownedIds.append(programId) }
        s.activeProgramId = programId
        s.week = min(weeks, week)
        s.logs = seeded.merging(s.logs) { _, current in current }
        if !hasLogs || s.weekAnchor.isEmpty { s.weekAnchor = Logic.mondayString() }
        state = s
        reconcileProgress()
    }

    /// Keep the program week aligned with the real Monday–Sunday calendar week.
    /// Skipped sessions stay catch-up work inside that week; they do not pin Today
    /// to an earlier weekday or block the week from advancing on Monday.
    func reconcileProgress(today: String = BodyStats.todayStr()) {
        guard let id = state.activeProgramId, let program = Logic.getProgram(state, id) else { return }
        let rolled = Logic.rolledWeek(from: state.week, anchor: state.weekAnchor, today: today, maxWeeks: program.weeks)
        if rolled.week != state.week || state.weekAnchor != rolled.anchor {
            state.week = rolled.week
            state.weekAnchor = rolled.anchor
        }
    }

    func setExerciseOrder(programId: String, slot: Int, ids: [String]) {
        state.exerciseOrder[Logic.orderKey(programId, slot)] = ids
    }

    func saveCardio(_ log: CardioLog) {
        var next = log
        next.activity = log.activity.trimmingCharacters(in: .whitespacesAndNewlines)
        next.notes = log.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !next.activity.isEmpty, next.minutes > 0 else { return }
        if let index = state.cardioLogs.firstIndex(where: { $0.id == next.id }) {
            state.cardioLogs[index] = next
        } else {
            state.cardioLogs.insert(next, at: 0)
        }
    }

    func deleteCardio(_ id: String) {
        state.cardioLogs.removeAll { $0.id == id }
    }

    func setWeek(_ week: Int) {
        let max = Logic.getProgram(state, state.activeProgramId)?.weeks ?? 12
        state.week = min(max, Swift.max(1, week))
    }

    func patchSet(key: String, exerciseId: String, index: Int, seed: SessionLog, update: (inout SetEntry) -> Void) {
        var log = state.logs[key] ?? seed
        var sets = log.sets[exerciseId] ?? []
        guard index < sets.count else { return }
        update(&sets[index])
        log.sets[exerciseId] = sets
        if log.startedAt == nil { log.startedAt = Logic.nowMs() }
        state.logs[key] = log
    }

    func addSet(key: String, exerciseId: String, seed: SessionLog) {
        var log = state.logs[key] ?? seed
        var sets = log.sets[exerciseId] ?? []
        let last = sets.last ?? SetEntry(weight: 0, reps: 0, done: false)
        sets.append(SetEntry(weight: last.weight, reps: last.reps, done: false))
        log.sets[exerciseId] = sets
        state.logs[key] = log
    }

    func finishSession(key: String, seed: SessionLog, prs: [PR]) {
        var s = state
        var log = s.logs[key] ?? seed
        if log.completed {
            s.logs[key] = log
            state = s
            return
        }
        log.completed = true
        log.finishedAt = Logic.nowMs()
        s.logs[key] = log
        s.prs = prs + s.prs
        state = s
        reconcileProgress()
    }

    // MARK: Meals and grocery

    func toggleMeal(_ key: String) {
        let eaten = state.meals[key]?.eaten ?? false
        state.meals[key] = MealMark(eaten: !eaten)
    }

    func setServings(_ recipeId: String, _ servings: Int) { state.servings[recipeId] = min(8, max(1, servings)) }

    func toggleGrocery(_ key: String) { state.groceryChecked[key] = !(state.groceryChecked[key] ?? false) }

    func removeGrocery(_ key: String) {
        if key.hasPrefix("added:") {
            let id = String(key.dropFirst("added:".count))
            state.groceryAdded.removeAll { $0.id == id }
        } else if !state.groceryRemoved.contains(key) {
            state.groceryRemoved.append(key)
        }
    }

    func addGrocery(_ name: String, weekKey: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        state.groceryAdded.append(AddedGrocery(id: Logic.uid("item"), weekKey: weekKey, name: trimmed, aisle: "Other"))
    }

    // MARK: Feed

    func toggleKudos(_ postId: String) { state.kudos[postId] = !(state.kudos[postId] ?? false) }

    @discardableResult
    func addComment(_ postId: String, _ text: String, replyTo: String? = nil, id: String? = nil) -> Comment? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        if ContentFilter.violation(in: body) != nil { return nil }
        let comment = Comment(id: id ?? Logic.uid("c"), authorId: "me", text: body, time: "Just now", replyTo: replyTo)
        state.extraComments[postId, default: []].append(comment)
        return comment
    }

    func hidePost(_ postId: String) { if !state.hiddenPostIds.contains(postId) { state.hiddenPostIds.append(postId) } }

    func unhidePost(_ postId: String) { state.hiddenPostIds.removeAll { $0 == postId } }

    func hideProgram(_ programId: String) {
        if !state.hiddenProgramIds.contains(programId) { state.hiddenProgramIds.append(programId) }
    }

    func reportProgram(_ programId: String) {
        if !state.reportedProgramIds.contains(programId) { state.reportedProgramIds.append(programId) }
    }

    func blockAuthor(_ authorId: String) {
        let id = SocialID.normalize(authorId)
        guard id != "me", !id.isEmpty, !SafetyFilter.isBlocked(id, blocked: state.blockedAuthorIds) else { return }
        state.blockedAuthorIds.append(id)
        state.followingIds.removeAll { SocialID.matches($0, id) }
    }

    func unblockAuthor(_ authorId: String) {
        state.blockedAuthorIds.removeAll { SocialID.matches($0, authorId) }
    }

    func acceptCommunityGuidelines(at date: Date = Date()) {
        if state.communityGuidelinesAcceptedAt == nil {
            state.communityGuidelinesAcceptedAt = date
        }
    }

    func addPost(_ post: FeedPost) {
        guard !state.userPosts.contains(where: { $0.id == post.id }) else { return }
        state.userPosts.insert(post, at: 0)
    }

    // MARK: Creator

    func updateDraft(_ id: String, _ update: (inout CreatorDraft) -> Void) {
        if id == DRAFT_ID {
            update(&state.draft)
        } else if var found = state.extraDrafts[id] {
            update(&found)
            state.extraDrafts[id] = found
        }
    }

    func setPublished(_ published: Bool, id: String) {
        updateDraft(id) { ProgramPublish.apply(published, to: &$0, isCreator: Logic.isCreator(state)) }
    }

    /// Keep a started community program on this phone. Day-order edits stay in `exerciseOrder`.
    func importProgram(_ program: Program) {
        guard !Logic.isMine(state, program.id) else { return }
        if Catalog.programs.contains(where: { $0.id == program.id }) { return }
        state.importedPrograms[program.id] = program
    }

    /// Refresh cached copies of already-started community programs without kicking a cloud upload.
    func refreshImportedPrograms(_ programs: [Program]) {
        var next = state
        var changed = false
        for program in programs where next.importedPrograms[program.id] != nil {
            if next.importedPrograms[program.id] != program {
                next.importedPrograms[program.id] = program
                changed = true
            }
        }
        if changed { applyRemote(next) }
    }

    func addProgram(_ id: String, _ draft: CreatorDraft) { state.extraDrafts[id] = draft }

    func deleteProgram(_ id: String) {
        guard id != DRAFT_ID, state.extraDrafts[id] != nil else { return }
        var s = state
        s.extraDrafts[id] = nil
        if s.activeProgramId == id { s.activeProgramId = nil }
        state = s
    }

    func patchCreator(_ update: (inout CreatorProfile) -> Void) { update(&state.creator) }

    func completeCreatorSetup(_ creator: CreatorProfile) {
        var s = state
        let trimmed = creator.displayName.trimmingCharacters(in: .whitespaces)
        let name = trimmed.isEmpty ? s.profile.name : trimmed
        if !s.creatorSeeded { s.extraDrafts[SEED_PROGRAM_ID] = seedDraft() }
        let levels = creator.levels
        let level: Experience = levels == [.advanced] ? .advanced : levels == [.beginner] ? .new : .some
        var next = creator
        next.setup = true
        next.displayName = name
        next.avatarFile = s.profile.avatarFile ?? s.creator.avatarFile
        let bio = creator.bio.trimmingCharacters(in: .whitespaces)
        if !bio.isEmpty { next.bio = bio }
        // An application and approval step will go here. The upgrade is instant until that exists.
        s.profile.isCreator = true
        s.profile.role = .lifter
        s.profile.name = name
        if !bio.isEmpty { s.profile.bio = bio }
        s.profile.avatarFile = next.avatarFile
        next.displayName = s.profile.name
        next.bio = s.profile.bio
        s.creator = next
        s.creatorSeeded = true
        if !s.onboarded {
            s.profile.experience = level
            s.prs = Logic.seedPrs(level)
        }
        s.onboarded = true
        state = s
    }

    func setRole(_ role: Role) { state.profile.role = role }

    func setAccent(_ accent: AccentColor) { state.accent = accent }

    func setAppearance(_ appearance: AppearanceMode) { state.appearance = appearance }

    func setAvatar(_ filename: String?, creator: Bool) {
        var s = state
        let previous = [s.profile.avatarFile, s.creator.avatarFile]
        for old in previous where old != nil && old != filename {
            MediaFiles.delete(old)
        }
        s.profile.avatarFile = filename
        s.creator.avatarFile = filename
        _ = creator
        state = s
    }

    func deletePost(_ postId: String) {
        guard let post = state.userPosts.first(where: { $0.id == postId }) else { return }
        MediaFiles.delete(post.image)
        state.userPosts.removeAll { $0.id == postId }
        state.extraComments[postId] = nil
        state.kudos[postId] = nil
        state.hiddenPostIds.removeAll { $0 == postId }
    }

    func reset() {
        celebration = nil
        toast = nil
        MediaFiles.deleteAll()
        persistence?.clear()
        state = AppState()
    }

    /// Apply a merged cloud snapshot without treating it as a new local edit.
    func applyRemote(_ next: AppState) {
        applyingRemote = true
        state = next
        applyingRemote = false
    }
}
