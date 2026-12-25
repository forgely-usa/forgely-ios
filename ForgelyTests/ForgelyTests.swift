import XCTest
@testable import Forgely

final class BodyStatsTests: XCTestCase {
    func testEpley() {
        XCTAssertEqual(BodyStats.epley(200, 5), 233.333, accuracy: 0.01)
        XCTAssertEqual(BodyStats.epley(315, 1), 315)
        XCTAssertEqual(BodyStats.epley(225, 3), 247.5, accuracy: 0.001)
        XCTAssertEqual(BodyStats.epley(100, 10), 133.333, accuracy: 0.01)
    }

    func testConversions() {
        XCTAssertEqual(BodyStats.kgToLb(75), 165.35, accuracy: 0.01)
        XCTAssertEqual(BodyStats.lbToKg(165), 74.84, accuracy: 0.01)
        let parts = BodyStats.cmToFtIn(175.26)
        XCTAssertEqual(parts.ft, 5)
        XCTAssertEqual(parts.inch, 9)
        XCTAssertEqual(BodyStats.ftInToCm(5, 10), 177.8, accuracy: 0.001)
        XCTAssertEqual(BodyStats.formatHeight(175.26, .imperial), "5′ 9″")
        XCTAssertEqual(BodyStats.formatHeight(175.26, .metric), "175 cm")
        XCTAssertEqual(BodyStats.formatWeight(75, .metric), "75 kg")
        XCTAssertEqual(BodyStats.formatWeight(75, .imperial), "165.3 lb")
        XCTAssertEqual(BodyStats.liftValue(225, .metric), 102)
    }

    func testValidationRanges() {
        let base = BodyStats.Form(gender: .male, units: .imperial, ft: "5", inch: "9", cm: "", wt: "170")
        guard case let .ok(heightCm, weightKg) = BodyStats.parse(base) else { return XCTFail("valid form rejected") }
        XCTAssertEqual(heightCm, 175.3, accuracy: 0.05)
        XCTAssertEqual(weightKg, 77.11, accuracy: 0.01)

        var form = base
        form.wt = "20"
        XCTAssertEqual(BodyStats.parse(form).weightError, "Enter a weight between 66 and 660 lb.")
        form.wt = "900"
        XCTAssertFalse(BodyStats.parse(form).isOK)
        form = base
        form.ft = "2"
        XCTAssertEqual(BodyStats.parse(form).heightError, "Enter a height between 4′0″ and 7′6″.")
        form.ft = "9"
        XCTAssertFalse(BodyStats.parse(form).isOK)
        form = base
        form.inch = "12"
        XCTAssertEqual(BodyStats.parse(form).heightError, "Enter feet and inches (inches 0–11).")
        form = base
        form.wt = ""
        XCTAssertEqual(BodyStats.parse(form).weightError, "Enter your weight in lb.")

        let metric = BodyStats.Form(gender: .female, units: .metric, ft: "", inch: "", cm: "175", wt: "80")
        XCTAssertTrue(BodyStats.parse(metric).isOK)
        var bad = metric
        bad.cm = "90"
        XCTAssertEqual(BodyStats.parse(bad).heightError, "Enter a height between 122 and 229 cm.")
        bad = metric
        bad.wt = "400"
        XCTAssertEqual(BodyStats.parse(bad).weightError, "Enter a weight between 30 and 300 kg.")
    }

    func testUnitToggleConvertsForm() {
        let form = BodyStats.Form(gender: .male, units: .imperial, ft: "5", inch: "10", cm: "", wt: "172")
        let metric = BodyStats.switchUnits(form, to: .metric)
        XCTAssertEqual(metric.cm, "178")
        XCTAssertEqual(metric.wt, "78")
        let back = BodyStats.switchUnits(metric, to: .imperial)
        XCTAssertEqual(back.ft, "5")
        XCTAssertEqual(back.inch, "10")
    }

    func testWeightRowsChange() {
        let rows = BodyStats.weightRows([
            WeightEntry(id: "b", date: "2026-12-08", kg: 80),
            WeightEntry(id: "a", date: "2026-12-01", kg: 81),
            WeightEntry(id: "c", date: "2026-12-15", kg: 79.5),
        ])
        XCTAssertEqual(rows.map(\.id), ["a", "b", "c"])
        XCTAssertNil(rows[0].change)
        XCTAssertEqual(rows[1].change ?? 0, -1, accuracy: 0.001)
        XCTAssertEqual(rows[2].change ?? 0, -0.5, accuracy: 0.001)
    }

    func testLiftNamesAndSamples() {
        XCTAssertEqual(BodyStats.liftId(forName: "Bench press"), .bench)
        XCTAssertNil(BodyStats.liftId(forName: "Dumbbell bench press"))
        XCTAssertNil(BodyStats.liftId(forName: "Romanian deadlift"))
        XCTAssertEqual(BodyStats.liftId(forName: "Overhead press"), .ohp)
        let sample = BodyStats.seedSample(.some, kg: 75)
        XCTAssertEqual(sample.weightLog.count, 6)
        XCTAssertEqual(sample.liftLog.count, 24)
        XCTAssertTrue(sample.weightLog.allSatisfy { $0.sample == true && $0.date < BodyStats.todayStr() })
    }
}

final class StoreTests: XCTestCase {
    private func tempPersistence() -> StatePersistence {
        StatePersistence(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("forgely-test-\(UUID().uuidString)").appendingPathComponent("state.json"))
    }

    private func lifter() -> Profile {
        var p = Profile()
        p.name = "Matt"
        p.gender = .nonbinary
        p.heightCm = 177.8
        p.weightKg = 78
        p.bodyStatsSet = true
        return p
    }

    func testPersistenceRoundTrip() throws {
        let persistence = tempPersistence()
        let store = AppStore(persistence: persistence)
        store.onboard(lifter())
        store.addWeight(date: BodyStats.daysAgo(3), kg: 79)
        store.addLift(.squat, date: BodyStats.todayStr(), weightLb: 200, reps: 5)
        store.startProgram("ember", price: 49, weeks: 12, purchase: true)

        let reloaded = AppStore(persistence: persistence)
        XCTAssertEqual(reloaded.state, store.state)
        XCTAssertTrue(reloaded.state.onboarded)
        XCTAssertEqual(reloaded.state.profile.gender, .nonbinary)
        XCTAssertEqual(reloaded.state.activeProgramId, "ember")
        XCTAssertTrue(reloaded.state.weightLog.contains { $0.id == "w-onboard" })
        XCTAssertTrue(reloaded.state.liftLog.contains { $0.lift == .squat && $0.sample == nil })
        persistence.clear()
    }

    func testLegacyStateGetsSafeDefaults() {
        let legacy = #"{"version":1,"onboarded":true,"profile":{"name":"Old","role":"lifter","goal":"muscle"},"draft":{"title":"Old Block"}}"#
        let state = StatePersistence.decode(Data(legacy.utf8))
        XCTAssertNotNil(state)
        XCTAssertEqual(state?.profile.heightCm, 175)
        XCTAssertEqual(state?.profile.weightKg, 75)
        XCTAssertEqual(state?.profile.gender, .na)
        XCTAssertEqual(state?.profile.units, .imperial)
        XCTAssertEqual(state?.profile.bodyStatsSet, false)
        XCTAssertEqual(state?.draft.title, "Old Block")
        XCTAssertEqual(state?.draft.mealPlan.count, 0)
        XCTAssertNil(state?.draft.customMeals)
        let program = draftToProgram("old", state!.draft, "Old", priced: false)
        XCTAssertFalse(Logic.hasMeals(program))
        XCTAssertEqual(program.price, 0)
        XCTAssertFalse(state?.draft.sessions.isEmpty ?? true)
        XCTAssertEqual(state?.weightLog, [])
        XCTAssertEqual(state?.profile.weekSchedule, .standard)
        XCTAssertNil(state?.profile.avatarFile)
        XCTAssertNil(state?.creator.avatarFile)
        XCTAssertEqual(state?.accent, .ember)
        XCTAssertEqual(state?.appearance, .dark)
        XCTAssertEqual(state?.notifs.morningHour, 7)
        XCTAssertEqual(state?.notifs.morningMinute, 0)
        let partial = #"{"version":1,"notifs":{"plan":false,"morningHour":99,"morningMinute":-4}}"#
        let decoded = StatePersistence.decode(Data(partial.utf8))
        XCTAssertEqual(decoded?.notifs.plan, false)
        XCTAssertEqual(decoded?.notifs.social, true)
        XCTAssertEqual(decoded?.notifs.morningHour, 23)
        XCTAssertEqual(decoded?.notifs.morningMinute, 0)
        XCTAssertEqual(state?.cardioLogs, [])
        XCTAssertEqual(state?.profile.bodyStatsSet, false)
        XCTAssertEqual(state?.profile.gender, .na)
    }

    func testCardioLogsAddEditDeleteAndStaySeparateFromSessions() {
        let store = AppStore(state: AppState(), persistence: nil)
        let session = CardioLog(id: "c1", date: "2026-12-21", activity: "Incline walk", minutes: 30, miles: 1.5, incline: 8, speed: 3, notes: "After legs", sessionKey: "five-day:1:0")
        let standalone = CardioLog(id: "c2", date: "2026-12-21", activity: "Walk", minutes: 20, miles: nil, incline: nil, speed: nil, notes: "", sessionKey: nil)
        store.saveCardio(session)
        store.saveCardio(standalone)
        XCTAssertEqual(store.state.cardioLogs.map(\.id), ["c2", "c1"])
        XCTAssertEqual(store.state.cardioLogs.first { $0.id == "c1" }?.sessionKey, "five-day:1:0")
        XCTAssertNil(store.state.cardioLogs.first { $0.id == "c2" }?.sessionKey)
        var edited = session
        edited.minutes = 35
        edited.notes = "Longer"
        store.saveCardio(edited)
        XCTAssertEqual(store.state.cardioLogs.first { $0.id == "c1" }?.minutes, 35)
        store.deleteCardio("c2")
        XCTAssertEqual(store.state.cardioLogs.map(\.id), ["c1"])
        XCTAssertTrue(store.state.logs.isEmpty)
        let program = Catalog.programs.first { $0.id == "five-day" }!
        XCTAssertFalse(Logic.canLog(program, today: 0, week: 1, slot: 1, logs: store.state.logs, store.state.profile, anchor: "2026-12-14", on: "2026-12-14"))
    }

    func testCalorieEstimatesUseBodyStatsAndCardioInputs() {
        var light = Profile()
        light.bodyStatsSet = true
        light.weightKg = 60
        light.heightCm = 165
        light.gender = .female
        var heavy = light
        heavy.weightKg = 95
        heavy.gender = .male
        heavy.heightCm = 185

        let walk = CardioLog(id: "w", date: "2026-12-21", activity: "Walk", minutes: 30, miles: nil, incline: nil, speed: nil, notes: "", sessionKey: nil)
        let lightWalk = Logic.cardioCalories(walk, profile: light)
        let heavyWalk = Logic.cardioCalories(walk, profile: heavy)
        XCTAssertGreaterThan(heavyWalk.kcal, lightWalk.kcal)
        XCTAssertFalse(lightWalk.usedDefaults)

        var incline = walk
        incline.activity = "Incline walk"
        incline.speed = 3.2
        incline.incline = 10
        let flat = Logic.cardioCalories(walk, profile: heavy)
        let climbed = Logic.cardioCalories(incline, profile: heavy)
        XCTAssertGreaterThan(climbed.kcal, flat.kcal)

        let unset = Profile()
        XCTAssertTrue(Logic.cardioCalories(walk, profile: unset).usedDefaults)
        XCTAssertGreaterThan(Logic.cardioCalories(walk, profile: unset).kcal, 0)

        let day = Catalog.programs.first { $0.id == "five-day" }!.days[0]
        var log = Logic.makeSession(day) { _ in (135, 5) }
        for exercise in day.exercises {
            log.sets[exercise.id] = (log.sets[exercise.id] ?? []).map { SetEntry(weight: $0.weight, reps: 5, done: true) }
        }
        log.startedAt = 0
        log.finishedAt = 45 * 60 * 1000
        let lightLift = Logic.liftingCalories(day, log: log, profile: light)
        let heavyLift = Logic.liftingCalories(day, log: log, profile: heavy)
        XCTAssertGreaterThan(heavyLift.kcal, lightLift.kcal)
        XCTAssertGreaterThan(lightLift.kcal, 80)
        XCTAssertLessThan(heavyLift.kcal, 900)

        let saved = #"{"version":1,"profile":{"name":"Matt","gender":"female","heightCm":165,"weightKg":60,"bodyStatsSet":true}}"#
        let decoded = StatePersistence.decode(Data(saved.utf8))
        XCTAssertEqual(decoded?.profile.gender, .female)
        XCTAssertEqual(decoded?.profile.heightCm, 165)
        XCTAssertEqual(decoded?.profile.weightKg, 60)
        XCTAssertEqual(decoded?.profile.bodyStatsSet, true)
    }

    func testOnboardingKeepsTheDefaultWeekAndALaterReorder() {
        let store = AppStore(state: AppState(), persistence: nil)
        var first = lifter()
        first.daysPerWeek = 4
        first.equipment = .home
        XCTAssertEqual(first.weekSchedule, .standard)
        store.onboard(first)
        XCTAssertEqual(store.state.profile.weekSchedule, .standard)
        XCTAssertEqual(store.state.profile.daysPerWeek, 4)
        XCTAssertEqual(store.state.profile.equipment, .home)

        let moved = WeekSchedule.standard.swapping(0, 2)
        store.patchProfile { $0.weekSchedule = moved }
        var again = store.state.profile
        again.daysPerWeek = 5
        again.equipment = .full
        store.onboard(again)
        XCTAssertEqual(store.state.profile.daysPerWeek, 5)
        XCTAssertEqual(store.state.profile.equipment, .full)
        XCTAssertEqual(store.state.profile.weekSchedule, moved)
    }

    func testCustomWeekMovesSessionAndKeepsGroceryTotals() {
        let program = Catalog.programs.first { $0.id == "ember" }!
        var state = AppState()
        state.week = 4
        let before = Logic.buildGrocery(program, state, currentWeekKey: Logic.weekKey(program.id, state.week))
        state.profile.weekSchedule = WeekSchedule.standard.swapping(2, 3)
        XCTAssertEqual(Logic.trainingDay(program, weekday: 3, state.profile)?.name, "Legs")
        XCTAssertEqual(Logic.trainingDay(program, weekday: 2, state.profile)?.name, "Upper")
        XCTAssertEqual(state.profile.weekSchedule.weekday(forProgramDay: 2), 3)
        let after = Logic.buildGrocery(program, state, currentWeekKey: Logic.weekKey(program.id, state.week))
        func totals(_ lines: [Logic.GroceryLine]) -> [String: Double] {
            var map: [String: Double] = [:]
            for line in lines { map[line.ingredientId, default: 0] += line.amount }
            return map
        }
        let left = totals(before)
        let right = totals(after)
        XCTAssertEqual(Set(left.keys), Set(right.keys))
        for key in left.keys {
            XCTAssertEqual(left[key] ?? 0, right[key] ?? 0, accuracy: 0.001, "quantity for \(key)")
        }
        XCTAssertEqual(Logic.weekdayOrder(program, Profile()), [0, 1, 2, 3, 4, 5, 6])
        XCTAssertEqual(WeekSchedule(slots: [0, 0, 0, 0, 0, 0, 0]).normalized(), .standard)
    }

    func testCustomWeekRoundTripsAndLogsStayOnTheSession() throws {
        let persistence = tempPersistence()
        let store = AppStore(persistence: persistence)
        store.onboard(lifter())
        store.patchProfile { $0.weekSchedule = WeekSchedule.standard.swapping(4, 6) }
        store.setAccent(.ocean)
        store.setAppearance(.light)
        store.state.profile.avatarFile = "avatar.jpg"
        let program = Logic.getProgram(store.state, "ember") ?? Catalog.programs[0]
        store.startProgram(program.id, price: program.price, weeks: program.weeks, purchase: true)
        let legs = program.days.firstIndex { $0.name == "Legs" } ?? 2
        let key = Logic.sessionKey(program.id, store.state.week, legs)
        store.state.logs[key] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        let reloaded = AppStore(persistence: persistence)
        XCTAssertEqual(reloaded.state.profile.weekSchedule, store.state.profile.weekSchedule)
        XCTAssertEqual(reloaded.state.profile.avatarFile, "avatar.jpg")
        XCTAssertEqual(reloaded.state.accent, .ocean)
        XCTAssertEqual(reloaded.state.appearance, .light)
        XCTAssertEqual(reloaded.state.logs[key]?.completed, true)
        XCTAssertEqual(Logic.trainingDay(program, weekday: reloaded.state.profile.weekSchedule.weekday(forProgramDay: legs), reloaded.state.profile)?.name, "Legs")
        persistence.clear()
    }

    func testDeletingAPostRemovesItsPhotoFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("forgely-media-\(UUID().uuidString)", isDirectory: true)
        MediaFiles.rootOverride = folder
        defer { MediaFiles.rootOverride = nil; try? FileManager.default.removeItem(at: folder) }
        let name = try MediaFiles.write(Data("jpeg".utf8), name: "post.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: MediaFiles.fileURL(name).path))
        let store = AppStore(state: AppState(), persistence: nil)
        store.addPost(FeedPost(id: "p1", programId: "ember", authorId: "me", kind: "note", pinned: nil, time: "Now", text: "Photo", kudos: 0, stats: nil, image: name, comments: []))
        store.deletePost("p1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: MediaFiles.fileURL(name).path))
        XCTAssertTrue(store.state.userPosts.isEmpty)
        let avatar = try MediaFiles.write(Data("face".utf8), name: "../avatar.jpg")
        XCTAssertFalse(avatar.contains("/"))
        store.setAvatar(avatar, creator: false)
        store.reset()
        XCTAssertNil(store.state.profile.avatarFile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: MediaFiles.directory().path))
    }

    func testOnboardingSeedsSampleAndStartEntry() {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard(lifter())
        XCTAssertEqual(store.state.weightLog.filter { $0.sample == true }.count, 6)
        XCTAssertEqual(store.state.liftLog.count, 24)
        XCTAssertEqual(store.state.weightLog.filter { $0.sample != true }.map(\.id), ["w-onboard"])
        store.addWeight(date: BodyStats.todayStr(), kg: 77.5)
        XCTAssertEqual(store.state.weightLog.filter { $0.sample != true }.map(\.id), ["w-onboard"], "same-day entry updates in place")
        XCTAssertEqual(store.state.profile.weightKg, 77.5)
        store.clearSampleStats()
        XCTAssertFalse(store.state.weightLog.contains { $0.sample == true })
        XCTAssertFalse(store.state.liftLog.contains { $0.sample == true })
        store.seedStats()
        XCTAssertFalse(store.state.weightLog.contains { $0.sample == true }, "cleared samples are not re-seeded")
    }

    func testWorkoutSetsMergeIntoStrength() {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard(lifter())
        store.startProgram("ember", price: 49, weeks: 12, purchase: true)
        let program = Logic.getProgram(store.state, "ember")!
        let dayIndex = program.days.firstIndex { $0.exercises.contains { $0.name == "Bench press" } }!
        let bench = program.days[dayIndex].exercises.first { $0.name == "Bench press" }!
        var log = Logic.makeSession(program.days[dayIndex]) { _ in (0, 0) }
        log.sets[bench.id] = [SetEntry(weight: 225, reps: 3, done: true), SetEntry(weight: 205, reps: 6, done: true)]
        log.completed = true
        log.finishedAt = Logic.nowMs()
        store.state.logs[Logic.sessionKey("ember", store.state.week, dayIndex)] = log
        let rows = BodyStats.liftRows(store.state).filter { $0.lift == .bench && $0.source == .workout }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.e1rm ?? 0, 247.5, accuracy: 0.01)
    }

    func testJoinCommunityOnce() {
        let store = AppStore(state: AppState(), persistence: nil)
        store.joinCommunity("nina-home")
        store.joinCommunity("nina-home")
        store.joinCommunity("missing")
        XCTAssertEqual(store.state.joinedProgramIds, ["nina-home"])
        XCTAssertTrue(Logic.myCommunities(store.state).contains { $0.id == "nina-home" && $0.owned == false })
        XCTAssertFalse(Logic.communitiesToJoin(store.state).contains { $0.id == "nina-home" })
    }

    func testOnboardingStaysAStandardUser() {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard(lifter())
        XCTAssertFalse(store.state.profile.isCreator)
        XCTAssertFalse(Logic.isCreator(store.state))
        XCTAssertEqual(store.state.profile.name, "Matt")
    }

    func testProfileMergePrefersLifterAndKeepsCreators() {
        let legacy = #"{"version":1,"onboarded":true,"profile":{"name":"Matt","role":"creator","bio":"Lifter bio","avatarFile":"lifter.jpg","goal":"muscle"},"creator":{"setup":true,"displayName":"Coach","bio":"Studio bio","avatarFile":"creator.jpg"}}"#
        let state = StatePersistence.decode(Data(legacy.utf8))
        XCTAssertEqual(state?.profile.name, "Matt")
        XCTAssertEqual(state?.profile.bio, "Lifter bio")
        XCTAssertEqual(state?.profile.avatarFile, "lifter.jpg")
        XCTAssertTrue(state?.profile.isCreator == true)
        XCTAssertEqual(state?.creator.displayName, "Coach")

        let fallback = #"{"version":1,"onboarded":true,"profile":{"name":"","role":"lifter","bio":"","goal":"muscle"},"creator":{"setup":true,"displayName":"Coach","bio":"Studio bio","avatarFile":"creator.jpg"}}"#
        let filled = StatePersistence.decode(Data(fallback.utf8))
        XCTAssertEqual(filled?.profile.name, "Coach")
        XCTAssertEqual(filled?.profile.bio, "Studio bio")
        XCTAssertEqual(filled?.profile.avatarFile, "creator.jpg")
        XCTAssertTrue(filled?.profile.isCreator == true)
    }

    func testCreatorSetupUnlocksPricingAndDiscover() {
        let store = AppStore(state: AppState(), persistence: nil)
        store.onboard(lifter())
        var draft = blankDraft()
        draft.title = "Garage"
        draft.published = true
        draft.price = 29
        store.addProgram("garage", draft)
        XCTAssertTrue(Logic.catalog(store.state).contains { $0.id == "garage" }, "any published program is listed in Discover")
        XCTAssertEqual(Logic.getProgram(store.state, "garage")?.price, 0)

        var c = CreatorProfile()
        c.displayName = "Coach Test"
        c.goals = ["mobility", "fat-loss"]
        c.levels = [.beginner, .intermediate, .advanced]
        store.completeCreatorSetup(c)
        XCTAssertTrue(store.state.profile.isCreator)
        XCTAssertTrue(store.state.creator.setup)
        XCTAssertEqual(store.state.profile.name, "Coach Test")
        XCTAssertNotNil(store.state.extraDrafts[SEED_PROGRAM_ID])
        XCTAssertTrue(Logic.catalog(store.state).contains { $0.id == SEED_PROGRAM_ID }, "seed program is published to Discover")
        XCTAssertTrue(Logic.catalog(store.state).contains { $0.id == "garage" })
        XCTAssertEqual(Logic.getProgram(store.state, "garage")?.price, 29)
    }
}

final class LogicTests: XCTestCase {
    func testRestTimerAnchorsAboveTheNextSet() {
        let open = [[true, false, false], [false, false]]
        let first = Logic.restAnchor(done: open, completedExercise: 0, completedSet: 0)
        XCTAssertEqual(first?.nextExerciseIndex, 0)
        XCTAssertEqual(first?.nextSetIndex, 1)
        XCTAssertEqual(first.map(Logic.restTimerRow(for:)), .beforeSet(exerciseIndex: 0, setIndex: 1))

        let endOfLift = [[true, true, true], [false, false]]
        let across = Logic.restAnchor(done: endOfLift, completedExercise: 0, completedSet: 2)
        XCTAssertEqual(across?.nextExerciseIndex, 1)
        XCTAssertEqual(across?.nextSetIndex, 0)
        XCTAssertEqual(across.map(Logic.restTimerRow(for:)), .beforeSet(exerciseIndex: 1, setIndex: 0))

        let skipped = [[true, true, false], [false]]
        let later = Logic.restAnchor(done: skipped, completedExercise: 0, completedSet: 0)
        XCTAssertEqual(later?.nextSetIndex, 2)
        XCTAssertEqual(later.map(Logic.restTimerRow(for:)), .beforeSet(exerciseIndex: 0, setIndex: 2))

        let finished = [[true, true], [true]]
        let last = Logic.restAnchor(done: finished, completedExercise: 1, completedSet: 0)
        XCTAssertNil(last?.nextExerciseIndex)
        XCTAssertNil(last?.nextSetIndex)
        XCTAssertEqual(last.map(Logic.restTimerRow(for:)), .afterSet(exerciseIndex: 1, setIndex: 0))

        XCTAssertNil(Logic.restAnchor(done: open, completedExercise: 3, completedSet: 0))
        XCTAssertNil(Logic.restAnchor(done: open, completedExercise: 0, completedSet: 9))
    }

    func testMealsAreOptionalAndEmptyByDefault() {
        let fresh = blankMeal()
        XCTAssertEqual(fresh.name, "")
        XCTAssertNil(fresh.calories)
        XCTAssertNil(fresh.protein)
        XCTAssertNil(fresh.carbs)
        XCTAssertNil(fresh.fat)
        XCTAssertEqual(fresh.ingredients, "")
        XCTAssertTrue(fresh.everyDay)

        let draft = blankDraft()
        XCTAssertEqual(draft.customMeals, [])
        XCTAssertEqual(draft.price, 0)
        var published = draft
        published.title = "Lifts only"
        published.published = true
        let program = draftToProgram("lifts", published, "Matt", priced: false)
        XCTAssertFalse(Logic.hasMeals(program))
        XCTAssertTrue(Logic.buildGrocery(program, AppState(), currentWeekKey: "lifts:1").isEmpty)

        var named = blankMeal()
        named.name = "Oats"
        named.ingredients = "Rolled oats\nMilk"
        named.everyDay = false
        named.days = [0, 2]
        var withMeals = draft
        withMeals.customMeals = [blankMeal(), named]
        let fed = draftToProgram("fed", withMeals, "Matt")
        XCTAssertEqual(fed.days[0].meals.map(\.recipeId), [named.id])
        XCTAssertTrue(fed.days[1].meals.isEmpty)
        XCTAssertEqual(fed.days[2].meals.count, 1)
        XCTAssertEqual(Logic.buildGrocery(fed, AppState(), currentWeekKey: "fed:1").map(\.name).sorted(), ["Milk", "Rolled oats"])
    }

    func testLegacyMealPlanStillPublishes() {
        var draft = blankDraft()
        draft.customMeals = nil
        draft.mealPlan = [["forge-oats"], [], [], [], [], [], []]
        let program = draftToProgram("legacy", draft, "Coach")
        XCTAssertEqual(program.days[0].meals.map(\.recipeId), ["forge-oats"])
        XCTAssertTrue(program.days[1].meals.isEmpty)
        XCTAssertTrue(Logic.hasMeals(program))
    }

    func testPublishedProgramsAppearInDiscoverForAnyLifter() {
        var state = AppState()
        state.profile.role = .lifter
        state.creator.setup = false
        var draft = blankDraft()
        draft.title = "Garage days"
        draft.published = true
        draft.price = 49
        state.extraDrafts["garage"] = draft
        let discover = Logic.catalog(state)
        XCTAssertTrue(discover.contains { $0.id == "garage" })
        XCTAssertEqual(discover.first { $0.id == "garage" }?.price, 0)
        XCTAssertFalse(discover.contains { $0.id == "nina-home" || $0.id == "omar-return" })
        let mine = Logic.programsForPerson("me", state)
        XCTAssertEqual(mine.map(\.id), ["garage"])
        XCTAssertEqual(mine.first?.price, 0)
        let nina = Logic.programsForPerson("nina-park", state)
        XCTAssertEqual(nina.map(\.id), ["nina-home"])
        XCTAssertEqual(nina.first?.price, 0)
        XCTAssertFalse(Logic.isCreator(state))

        state.profile.isCreator = true
        state.creator.setup = true
        XCTAssertTrue(Logic.catalog(state).contains { $0.id == "garage" })
        XCTAssertEqual(Logic.getProgram(state, "garage")?.price, 49)
        XCTAssertTrue(Logic.catalog(state).contains { $0.id == "ember" })
        XCTAssertFalse(Logic.catalog(state).contains { $0.id == "nina-home" })
    }

    func testForgeSectionsFollowCreatorUpgrade() {
        XCTAssertEqual(Logic.forgeSections(isCreator: false), [.myPrograms, .becomeCreator])
        XCTAssertEqual(
            Logic.forgeSections(isCreator: true),
            [.myPrograms, .dashboard, .earnings, .creatorSettings, .storefront]
        )
        XCTAssertFalse(Logic.forgeSections(isCreator: false).contains(.dashboard))
        XCTAssertFalse(Logic.forgeSections(isCreator: false).contains(.earnings))
    }

    func testCommunitiesOwnedThenJoinedAndBrowse() {
        var state = AppState()
        state.profile.isCreator = false
        var draft = blankDraft()
        draft.title = "Garage"
        draft.published = false
        state.extraDrafts["garage"] = draft
        XCTAssertTrue(Logic.myCommunities(state).isEmpty, "a draft is not a community until it is published")
        draft.published = true
        state.extraDrafts["garage"] = draft
        state.ownedIds = ["ember"]
        let mine = Logic.myCommunities(state)
        XCTAssertEqual(mine.map(\.id), ["garage", "ember"])
        XCTAssertEqual(mine.map(\.owned), [true, false])
        XCTAssertTrue(Logic.catalog(state).contains { $0.id == "garage" })
        let browse = Logic.communitiesToJoin(state)
        XCTAssertFalse(browse.contains { $0.id == "ember" || $0.id == "garage" })
        XCTAssertTrue(browse.contains { $0.id == "nina-home" })
        state.profile.isCreator = true
        XCTAssertTrue(Logic.catalog(state).contains { $0.id == "garage" })
        XCTAssertEqual(Logic.myCommunities(state).first?.owned, true)
    }

    func testFiveDayDefaultProgram() {
        guard let program = Catalog.programs.first(where: { $0.id == "five-day" }) else {
            return XCTFail("five-day is missing from the catalog")
        }
        XCTAssertEqual(program.title, "5-Day Muscle & Strength")
        XCTAssertEqual(program.creatorId, "avery")
        XCTAssertEqual(program.goal, .muscle)
        XCTAssertEqual(program.level, .intermediate)
        XCTAssertEqual(program.weeks, 16)
        XCTAssertEqual(program.daysPerWeek, 5)
        XCTAssertEqual(program.equipment, .full)
        XCTAssertEqual(program.price, 0)
        XCTAssertEqual(program.days.count, 7)
        XCTAssertEqual(program.days.filter { !$0.exercises.isEmpty }.count, 5)
        XCTAssertEqual(program.days.filter { $0.exercises.isEmpty }.count, 2)
        XCTAssertEqual(program.days.map(\.name), [
            "Back & Biceps (with Deadlift)", "Chest, Shoulders & Triceps", "Legs", "Active Rest",
            "Back & Biceps", "Upper Balanced", "Rest & Flexibility",
        ])
        let deadlift = program.days[0].exercises.first
        XCTAssertEqual(deadlift?.name, "Deadlift")
        XCTAssertEqual(deadlift?.sets, 3)
        XCTAssertEqual(deadlift?.reps, "5")
        XCTAssertEqual(deadlift?.restSec, 150)
        XCTAssertNil(deadlift?.last)
        XCTAssertTrue(program.days.allSatisfy { $0.exercises.allSatisfy { $0.last == nil } })
        XCTAssertEqual(program.days[2].exercises.first { $0.name == "Quad Extension" }?.sets, 4)
        XCTAssertFalse(program.days[4].exercises.contains { $0.name == "Deadlift" })
        XCTAssertEqual(program.days[5].exercises.first?.sets, 3)
        XCTAssertEqual(program.days[5].exercises.first?.reps, "5")
        XCTAssertEqual(program.days[5].exercises.first?.restSec, 120)
        XCTAssertTrue(program.days[0].focus.contains("30-minute incline walk"))
        XCTAssertTrue(program.days[3].focus.contains("30-minute walk"))
        XCTAssertTrue(program.days[6].focus.contains("flexibility"))
        XCTAssertFalse(Logic.hasMeals(program))

        var profile = Profile()
        profile.daysPerWeek = 5
        XCTAssertTrue(Logic.suggestPrograms(profile).contains { $0.id == "five-day" })
        let state = AppState()
        XCTAssertTrue(Logic.catalog(state).contains { $0.id == "five-day" })
        XCTAssertTrue(Logic.programsForPerson("avery", state).contains { $0.id == "five-day" })

        let store = AppStore(state: AppState(), persistence: nil)
        var starter = Profile()
        starter.name = "Matt"
        starter.bodyStatsSet = true
        store.onboard(starter)
        store.startProgram("five-day", price: 0, weeks: 16)
        XCTAssertEqual(store.state.activeProgramId, "five-day")
        XCTAssertGreaterThanOrEqual(store.state.week, 1)
        XCTAssertLessThanOrEqual(store.state.week, 16)
        guard let active = Logic.getProgram(store.state, store.state.activeProgramId) else {
            return XCTFail("started program is missing")
        }
        XCTAssertEqual(Logic.trainingDay(active, weekday: 0, store.state.profile)?.name, "Back & Biceps (with Deadlift)")
        XCTAssertEqual(Logic.weekdayOrder(active, store.state.profile), [0, 1, 2, 3, 4, 5, 6])
        XCTAssertEqual(Logic.weekProgress(active, store.state.logs, store.state.week).total, 5)
        XCTAssertTrue(Logic.buildGrocery(active, store.state, currentWeekKey: Logic.weekKey(active.id, store.state.week)).isEmpty)
    }

    func testRestDayPreviewBlocksLoggingUntilTheWeekMoves() {
        let program = Catalog.programs.first { $0.id == "five-day" }!
        var profile = Profile()
        XCTAssertFalse(Logic.canLogSession(program, today: 3, profile))
        XCTAssertTrue(Logic.canLogSession(program, today: 0, profile))
        let first = Logic.nextSession(program, week: 1, logs: [:], profile)
        XCTAssertEqual(first?.slot, 0)
        XCTAssertEqual(first?.name, "Back & Biceps (with Deadlift)")
        XCTAssertTrue(Logic.canLog(program, today: 3, week: 1, slot: 0, logs: [:], profile, anchor: "2026-12-14", on: "2026-12-17"), "a missed Monday session stays loggable from This week on Thursday")
        XCTAssertTrue(Logic.canLog(program, today: 0, week: 1, slot: 0, logs: [:], profile, anchor: "2026-12-14", on: "2026-12-14"))
        XCTAssertFalse(Logic.canLog(program, today: 0, week: 1, slot: 1, logs: [:], profile, anchor: "2026-12-14", on: "2026-12-14"))
        XCTAssertFalse(Logic.restDayTrainingNote.isEmpty)

        profile.weekSchedule = WeekSchedule.standard.swapping(3, 4)
        XCTAssertTrue(Logic.canLogSession(program, today: 3, profile))
        XCTAssertEqual(Logic.trainingDay(program, weekday: 3, profile)?.name, "Back & Biceps")
        XCTAssertFalse(Logic.canLogSession(program, today: 4, profile))
        XCTAssertEqual(Logic.nextSession(program, week: 1, logs: [:], profile)?.slot, 0)
        let allRest = Program(id: "empty", title: "", tagline: "", description: "", creatorId: "avery", goal: .muscle, level: .beginner, weeks: 1, daysPerWeek: 0, equipment: .full, price: 0, includes: [], cover: CoverColors(from: "#000", to: "#111"), days: (0..<7).map { _ in TrainingDay(name: "Rest", focus: "Off", minutes: 0, rest: true, exercises: [], meals: []) }, tags: nil, mealPrep: nil, freePreview: nil)
        XCTAssertNil(Logic.nextSession(allRest, week: 1, logs: [:], Profile()))
        XCTAssertFalse(Logic.canLogSession(allRest, today: 0, Profile()))
    }

    func testSessionsAdvanceInOrderAndRollIntoTheNextWeek() {
        let program = Catalog.programs.first { $0.id == "five-day" }!
        let profile = Profile()
        var logs: [String: SessionLog] = [:]
        XCTAssertEqual(Logic.nextSession(program, week: 1, logs: logs, profile)?.slot, 0)

        logs[Logic.sessionKey(program.id, 1, 0)] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        XCTAssertEqual(Logic.nextSession(program, week: 1, logs: logs, profile)?.slot, 1, "a finished session advances even if the calendar day has not")
        XCTAssertEqual(Logic.currentWeek(program, from: 1, logs: logs, profile), 1)

        for slot in Logic.sessionSlots(program, profile) {
            logs[Logic.sessionKey(program.id, 1, slot)] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        }
        XCTAssertTrue(Logic.weekIsComplete(program, logs, 1))
        XCTAssertEqual(Logic.currentWeek(program, from: 1, logs: logs, profile), 1, "finishing the week early does not skip ahead of the calendar")
        XCTAssertEqual(Logic.nextSession(program, week: 2, logs: logs, profile)?.slot, 0)

        let store = AppStore(state: AppState(), persistence: nil)
        store.startProgram(program.id, price: 0, weeks: program.weeks)
        XCTAssertEqual(store.state.week, 1)
        store.state.logs[Logic.sessionKey(program.id, 1, 0)] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        XCTAssertEqual(Logic.nextSession(program, week: store.state.week, logs: store.state.logs, store.state.profile)?.name, "Chest, Shoulders & Triceps")
        for slot in Logic.sessionSlots(program, store.state.profile) {
            store.finishSession(key: Logic.sessionKey(program.id, 1, slot), seed: SessionLog(sets: [:], completed: false, startedAt: 1), prs: [])
        }
        XCTAssertEqual(store.state.week, 1)
        store.state.weekAnchor = "2026-12-21"
        store.reconcileProgress(today: "2026-12-28")
        XCTAssertEqual(store.state.week, 2)
        XCTAssertEqual(store.state.weekAnchor, "2026-12-28")
    }

    func testThursdayShowsThursdayEvenWhenEarlierDaysAreUnfinished() {
        let program = Catalog.programs.first { $0.id == "five-day" }!
        var profile = Profile()
        profile.weekSchedule = WeekSchedule.standard.swapping(3, 4) // move Friday's workout onto Thursday
        let anchor = "2026-12-21" // Monday
        let logs: [String: SessionLog] = [:]
        XCTAssertEqual(Logic.weekdayIndex(BodyStats.date("2026-12-24")), 3)
        let thursday = Logic.todayFocus(program, weekday: 3, week: 1, logs: logs, profile, anchor: anchor, on: "2026-12-24")
        guard case .session(let session, let loggable) = thursday else {
            return XCTFail("Thursday should show Thursday's mapped session, not Monday")
        }
        XCTAssertEqual(session.weekday, 3)
        XCTAssertEqual(session.name, "Back & Biceps")
        XCTAssertTrue(loggable)
        XCTAssertTrue(Logic.canLog(program, today: 3, week: 1, slot: session.slot, logs: logs, profile, anchor: anchor, on: "2026-12-24"))

        var standard = Profile()
        let fiveDayThursday = Logic.trainingDay(program, weekday: 3, standard)
        XCTAssertEqual(fiveDayThursday?.exercises.isEmpty, true, "standard five-day Thursday is rest")
        standard.weekSchedule = WeekSchedule.standard.swapping(2, 3) // put Wednesday's Legs onto Thursday
        let moved = Logic.todayFocus(program, weekday: 3, week: 1, logs: [:], standard, anchor: anchor, on: "2026-12-24")
        guard case .session(let movedSession, let movedLoggable) = moved else {
            return XCTFail("moving a workout onto Thursday should make it Today's session")
        }
        XCTAssertEqual(movedSession.name, "Legs")
        XCTAssertTrue(movedLoggable)
    }

    func testLoggingThursdayPreviewsFridayAndTuesdayCatchUpStaysOpen() {
        let program = Catalog.programs.first { $0.id == "ember" }!
        let profile = Profile()
        let anchor = "2026-12-21"
        var logs: [String: SessionLog] = [:]
        let thursdaySlot = Logic.trainingSlot(program, weekday: 3, profile)!
        logs[Logic.sessionKey(program.id, 1, thursdaySlot)] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        let focus = Logic.todayFocus(program, weekday: 3, week: 1, logs: logs, profile, anchor: anchor, on: "2026-12-24")
        guard case .preview(let friday) = focus else {
            return XCTFail("after Thursday is logged, Today should preview Friday")
        }
        XCTAssertEqual(friday.weekday, 4)
        XCTAssertFalse(Logic.canLog(program, today: 3, week: 1, slot: friday.slot, logs: logs, profile, anchor: anchor, on: "2026-12-24"))

        let tuesdaySlot = Logic.trainingSlot(program, weekday: 1, profile)!
        XCTAssertTrue(Logic.canLog(program, today: 3, week: 1, slot: tuesdaySlot, logs: logs, profile, anchor: anchor, on: "2026-12-24"), "Tuesday can be opened from This week to catch up")
        XCTAssertEqual(Logic.todayFocus(program, weekday: 3, week: 1, logs: logs, profile, anchor: anchor, on: "2026-12-24"), focus, "catch-up days do not hijack Today")
    }

    func testCalendarWeekRolloverAdvancesToWeekTwo() {
        let rolled = Logic.rolledWeek(from: 1, anchor: "2026-12-21", today: "2026-12-24", maxWeeks: 12)
        XCTAssertEqual(rolled.week, 1)
        XCTAssertEqual(rolled.anchor, "2026-12-21")
        let next = Logic.rolledWeek(from: 1, anchor: "2026-12-21", today: "2026-12-28", maxWeeks: 12)
        XCTAssertEqual(next.week, 2)
        XCTAssertEqual(next.anchor, "2026-12-28")

        let store = AppStore(state: AppState(), persistence: nil)
        store.startProgram("ember", price: 49, weeks: 12, purchase: true)
        store.state.week = 1
        store.state.weekAnchor = "2026-12-21"
        store.reconcileProgress(today: "2026-12-27")
        XCTAssertEqual(store.state.week, 1, "Sunday is still the same calendar week")
        store.reconcileProgress(today: "2026-12-28")
        XCTAssertEqual(store.state.week, 2)
        XCTAssertEqual(store.state.weekAnchor, "2026-12-28")
    }

    func testLaterSessionStaysPreviewUntilItsDay() {
        let program = Catalog.programs.first { $0.id == "five-day" }!
        let profile = Profile()
        let anchor = "2026-12-14" // Monday
        var logs: [String: SessionLog] = [:]
        logs[Logic.sessionKey(program.id, 1, 0)] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        XCTAssertEqual(Logic.nextSession(program, week: 1, logs: logs, profile)?.slot, 1)
        XCTAssertFalse(Logic.canLog(program, today: 0, week: 1, slot: 1, logs: logs, profile, anchor: anchor, on: "2026-12-14"), "Tuesday's session stays preview-only on Monday")
        XCTAssertTrue(Logic.canLog(program, today: 1, week: 1, slot: 1, logs: logs, profile, anchor: anchor, on: "2026-12-15"), "Tuesday's session opens on Tuesday")
        XCTAssertTrue(Logic.canLog(program, today: 2, week: 1, slot: 0, logs: [:], profile, anchor: anchor, on: "2026-12-16"), "a missed Monday session is still loggable on Wednesday")
        XCTAssertEqual(Logic.sessionDueDate(weekday: 1, anchor: "2026-12-20"), "2026-12-22")
        XCTAssertFalse(Logic.sessionIsOpen(weekday: 0, anchor: "2026-12-20", today: "2026-12-19"), "next week's Monday stays closed on Saturday")
    }

    func testTypedWeightAndSavedLiftOrder() {
        XCTAssertEqual(Logic.parseWeight("135"), 135)
        XCTAssertEqual(Logic.parseWeight(" 62.5 "), 62.5)
        XCTAssertEqual(Logic.parseWeight("62,5"), 62.5)
        XCTAssertNil(Logic.parseWeight(""))
        XCTAssertNil(Logic.parseWeight("heavy"))
        XCTAssertNil(Logic.parseWeight("-10"))
        XCTAssertNil(Logic.parseWeight("2001"))

        let program = Catalog.programs.first { $0.id == "five-day" }!
        let day = program.days[0]
        let reversed = day.exercises.map(\.id).reversed()
        let ordered = Logic.orderedExercises(day, Array(reversed))
        XCTAssertEqual(ordered.map(\.id), Array(reversed))
        XCTAssertEqual(Set(ordered.map(\.id)), Set(day.exercises.map(\.id)))
        let partial = Logic.orderedExercises(day, [day.exercises[2].id, "missing"])
        XCTAssertEqual(partial.first?.id, day.exercises[2].id)
        XCTAssertEqual(partial.count, day.exercises.count)

        let store = AppStore(state: AppState(), persistence: nil)
        store.setExerciseOrder(programId: program.id, slot: 0, ids: Array(reversed))
        XCTAssertEqual(store.state.exerciseOrder[Logic.orderKey(program.id, 0)], Array(reversed))
    }

    func testMorningRemindersFollowTheSplitAndTheWeek() {
        var state = AppState()
        XCTAssertTrue(DailyReminders.schedule(state).isEmpty)
        state.notifs.plan = false
        state.activeProgramId = "five-day"
        XCTAssertTrue(DailyReminders.schedule(state).isEmpty)
        state.notifs.plan = true
        state.activeProgramId = "missing"
        XCTAssertTrue(DailyReminders.schedule(state).isEmpty)

        state.activeProgramId = "five-day"
        state.notifs.morningHour = 6
        state.notifs.morningMinute = 30
        let reminders = DailyReminders.schedule(state)
        XCTAssertEqual(reminders.map(\.weekday), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(reminders.map(\.identifier), (1...7).map { "forgely.daily.\($0)" })
        XCTAssertTrue(reminders.allSatisfy { $0.title == "Forgely" })
        XCTAssertEqual(reminders.map(\.body), [
            "Today: Rest & Flexibility. Rest and flexibility. Mobility work, then leave the gym alone.",
            "Today: Back & Biceps (with Deadlift)",
            "Today: Chest, Shoulders & Triceps",
            "Today: Legs",
            "Today: Active Rest. A 30-minute walk. No lifting.",
            "Today: Back & Biceps",
            "Today: Upper Balanced",
        ])

        state.profile.weekSchedule = WeekSchedule.standard.swapping(0, 3)
        let moved = DailyReminders.schedule(state)
        XCTAssertEqual(moved.first { $0.weekday == 2 }?.body, "Today: Active Rest. A 30-minute walk. No lifting.")
        XCTAssertEqual(moved.first { $0.weekday == 5 }?.body, "Today: Back & Biceps (with Deadlift)")
        XCTAssertFalse(DailyReminders.needsSync(from: state, to: state))
        var next = state
        next.notifs.plan = false
        XCTAssertTrue(DailyReminders.needsSync(from: state, to: next))
        next = state
        next.notifs.morningHour = 8
        XCTAssertTrue(DailyReminders.needsSync(from: state, to: next))
        next = state
        next.activeProgramId = "ember"
        XCTAssertTrue(DailyReminders.needsSync(from: state, to: next))
    }

    func testExerciseLibraryCoversGroupsAndFilters() {
        let library = ExerciseLibrary.all()
        XCTAssertGreaterThanOrEqual(library.count, 120)
        XCTAssertEqual(Set(library.map { $0.name.lowercased() }).count, library.count)
        for group in ExerciseLibrary.muscles {
            XCTAssertTrue(library.contains { $0.muscle == group }, "missing \(group)")
        }
        let equipment = Set(library.compactMap(\.equipment))
        for kind in ["Barbell", "Dumbbell", "Cable", "Machine", "Bodyweight", "Kettlebell", "Smith Machine", "EZ-Bar", "Bands"] {
            XCTAssertTrue(equipment.contains(kind), "missing \(kind)")
        }
        XCTAssertTrue(library.contains { $0.name == "Back squat" })
        XCTAssertTrue(library.contains { $0.name == "Incline barbell press" })
        let chest = ExerciseLibrary.matching(library, query: "", muscle: "Chest")
        XCTAssertFalse(chest.isEmpty)
        XCTAssertTrue(chest.allSatisfy { $0.muscle == "Chest" })
        let search = ExerciseLibrary.matching(library, query: "pulldown", muscle: nil)
        XCTAssertTrue(search.contains { $0.name.localizedCaseInsensitiveContains("pulldown") })
        XCTAssertTrue(ExerciseLibrary.matching(library, query: "pulldown", muscle: "Chest").isEmpty)
        XCTAssertNil(ExerciseLibrary.custom(name: "   "))
        XCTAssertEqual(ExerciseLibrary.custom(name: " Sled drag ")?.name, "Sled drag")
        XCTAssertEqual(SampleData.shared.exerciseLibrary.count, 12)
    }

    func testSampleDataLoads() {
        XCTAssertEqual(SampleData.shared.programs.count, 5)
        XCTAssertEqual(SampleData.shared.people.count, 12)
        XCTAssertEqual(SampleData.shared.recipes.count, 17)
    }

    func testCreatorStatsMatchWebPrototype() {
        let stats = creatorStats([(DRAFT_ID, SampleData.shared.defaultDraft), (SEED_PROGRAM_ID, SampleData.shared.seedDraft)])
        XCTAssertEqual(stats.followers, 137)
        XCTAssertEqual(stats.sales, 79)
        XCTAssertEqual(stats.net, 1832.8, accuracy: 0.001)
        XCTAssertEqual(Logic.usd(39), "$39")
        XCTAssertEqual(Logic.usd(31.2), "$31.20")
        XCTAssertEqual(handleFrom("  Matt  Vruno! "), "@matt.vruno")
    }
}
