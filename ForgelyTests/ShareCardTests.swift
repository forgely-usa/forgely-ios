import XCTest
@testable import Forgely

final class ShareCardTests: XCTestCase {
    func testPRDeltaFormatting() {
        XCTAssertEqual(ShareCards.formatPRDelta(10), "+10 lb PR")
        XCTAssertEqual(ShareCards.formatPRDelta(2.5), "+2.5 lb PR")
        XCTAssertEqual(ShareCards.formatPRDelta(0), "New PR")
        XCTAssertEqual(ShareCards.formatPRDelta(-4), "New PR")

        let pr = PR(id: "pr-bench", exercise: "Bench Press", weight: 225, reps: 5, detail: "Week 4 · Push")
        let card = ShareCards.prCard(pr: pr, deltaLb: 10)
        XCTAssertEqual(card.liftName, "Bench Press")
        XCTAssertEqual(card.loadLine, "225 lb × 5")
        XCTAssertEqual(card.deltaLine, "+10 lb PR")
        XCTAssertEqual(card.headline, "Bench Press · 225 lb · +10 lb PR")
    }

    func testPRDeltaUsesEarlierRecordThenLiftLog() {
        let current = PR(id: "pr-new", exercise: "Bench press", weight: 225, reps: 3, detail: "Week 6")
        let older = PR(id: "pr-old", exercise: "Bench press", weight: 215, reps: 5, detail: "Week 3")
        XCTAssertEqual(ShareCards.prDelta(for: current, in: [current, older]), 10)

        let fromLog = ShareCards.prDelta(
            for: current,
            in: [current],
            liftLog: [LiftEntry(id: "l1", lift: .bench, date: "2026-12-01", weight: 205, reps: 5)]
        )
        XCTAssertEqual(fromLog, 20)
        XCTAssertEqual(ShareCards.prDelta(for: current, in: [current]), 0)
    }

    func testWorkoutVolumeStreakAndCompletionSummary() {
        var state = AppState()
        state.activeProgramId = "ember"
        state.week = 3
        let program = Logic.getProgram(state, "ember")!
        let dayIndex = program.days.firstIndex { !$0.exercises.isEmpty }!
        let day = program.days[dayIndex]
        let exercise = day.exercises[0]
        var sets: [String: [SetEntry]] = [:]
        sets[exercise.id] = [
            SetEntry(weight: 185, reps: 5, done: true),
            SetEntry(weight: 185, reps: 5, done: true),
            SetEntry(weight: 135, reps: 8, done: false),
        ]
        if day.exercises.count > 1 {
            sets[day.exercises[1].id] = [SetEntry(weight: 95, reps: 8, done: true)]
        }
        let key = Logic.sessionKey("ember", 3, dayIndex)
        let finished = Date()
        state.logs[key] = SessionLog(sets: sets, completed: true, startedAt: finished.timeIntervalSince1970 * 1000 - 3_000_000, finishedAt: finished.timeIntervalSince1970 * 1000)

        let card = ShareCards.workoutCard(from: state, sessionKey: key, now: finished)
        let expectedVolume = 185.0 * 5 * 2 + (day.exercises.count > 1 ? 95.0 * 8 : 0)
        XCTAssertEqual(card.volumeLb, expectedVolume, accuracy: 0.01)
        XCTAssertEqual(card.volumeLine, ShareCards.formatPounds(expectedVolume))
        XCTAssertEqual(card.programName, program.title)
        XCTAssertEqual(card.week, 3)
        XCTAssertEqual(card.weekLine, "\(program.title) · Week 3")
        XCTAssertEqual(card.setsCompleted, day.exercises.count > 1 ? 3 : 2)
        XCTAssertEqual(card.exercisesCompleted, day.exercises.count > 1 ? 2 : 1)
        XCTAssertEqual(card.streak, 1)
        XCTAssertEqual(card.sessionName, day.name)
        XCTAssertTrue(card.setsLine.contains("sets"))
        XCTAssertTrue(card.setsLine.contains("exercises"))
    }

    func testMealPrepStatsPreferLoggedMealsThenPlan() {
        var state = AppState()
        state.activeProgramId = "ember"
        state.week = 2
        let program = Logic.getProgram(state, "ember")!
        let planned = program.days.reduce(0) { $0 + $1.meals.count }
        XCTAssertGreaterThan(planned, 0)

        let empty = ShareCards.mealPrepCard(from: state, dayIndex: 0)
        XCTAssertEqual(empty.mealsPrepped, planned)
        XCTAssertEqual(empty.programWeek, 2)
        XCTAssertEqual(empty.programName, program.title)
        XCTAssertEqual(empty.dailyProtein, Logic.plannedProtein(program, state.profile, 0))
        XCTAssertEqual(empty.weekLine, "\(program.title) · Week 2")

        let meal = program.days[0].meals[0]
        state.meals[Logic.mealKey("ember", 2, meal.id)] = MealMark(eaten: true)
        state.meals[Logic.mealKey("ember", 1, meal.id)] = MealMark(eaten: true)
        let logged = ShareCards.mealPrepCard(from: state, dayIndex: 0)
        XCTAssertEqual(logged.mealsPrepped, 1)
        XCTAssertEqual(logged.mealsLine, "1 meal prepped")
        XCTAssertEqual(logged.proteinLine, "\(logged.dailyProtein)g daily protein")
    }

    func testProgramRecapAggregatesVolumePRsSessionsMealsAndStreak() {
        var state = AppState()
        state.activeProgramId = "ember"
        state.week = 4
        let program = Logic.getProgram(state, "ember")!
        let dayIndex = program.days.firstIndex { !$0.exercises.isEmpty }!
        let exercise = program.days[dayIndex].exercises[0]
        let finished = Date()
        let stamp = finished.timeIntervalSince1970 * 1000
        state.logs[Logic.sessionKey("ember", 4, dayIndex)] = SessionLog(
            sets: [exercise.id: [SetEntry(weight: 200, reps: 5, done: true)]],
            completed: true,
            startedAt: stamp - 2_000_000,
            finishedAt: stamp
        )
        state.logs[Logic.sessionKey("ember", 3, dayIndex)] = SessionLog(
            sets: [exercise.id: [SetEntry(weight: 100, reps: 10, done: true)]],
            completed: true,
            seeded: true,
            startedAt: stamp - 8_000_000,
            finishedAt: stamp - 7_000_000
        )
        state.logs[Logic.sessionKey("anvil", 1, 0)] = SessionLog(
            sets: ["x": [SetEntry(weight: 50, reps: 10, done: true)]],
            completed: true,
            startedAt: stamp - 1_000_000,
            finishedAt: stamp - 500_000
        )
        state.prs = [
            PR(id: "pr1", exercise: "Bench press", weight: 225, reps: 3, detail: "Week 4"),
            PR(id: "pr2", exercise: "Back squat", weight: 275, reps: 3, detail: "Week 4"),
        ]
        if let meal = program.days[0].meals.first {
            state.meals[Logic.mealKey("ember", 4, meal.id)] = MealMark(eaten: true)
            state.meals[Logic.mealKey("ember", 3, meal.id)] = MealMark(eaten: true)
        }

        let recap = ShareCards.recapCard(from: state, now: finished)
        XCTAssertEqual(recap.totalPounds, 1000, accuracy: 0.01)
        XCTAssertEqual(recap.poundsLine, "1,000 lb")
        XCTAssertEqual(recap.prsHit, 2)
        XCTAssertEqual(recap.sessionsCompleted, 1)
        XCTAssertEqual(recap.mealsLogged, program.days[0].meals.isEmpty ? 0 : 2)
        XCTAssertEqual(recap.streak, 1)
        XCTAssertEqual(recap.programName, program.title)
    }

    func testShareTextAndDefaultStyles() {
        var state = AppState()
        state.activeProgramId = "ember"
        state.prs = [PR(id: "pr1", exercise: "Bench Press", weight: 225, reps: 5, detail: "Week 2")]
        let launch = ShareCardLaunch(kind: .pr, prId: "pr1", prDeltaLb: 10)
        XCTAssertTrue(ShareCards.shareText(kind: .pr, state: state, launch: launch).contains("+10 lb PR"))
        XCTAssertEqual(ShareCards.defaultStyle(for: .mealPrep), .overlay)
        XCTAssertEqual(ShareCards.defaultStyle(for: .workout), .boldDark)
        XCTAssertEqual(ShareCardKind.allCases.count, 4)
        XCTAssertEqual(ShareCards.exportWidth, 1080)
        XCTAssertEqual(ShareCards.exportHeight, 1920)
    }

    func testWorkoutLaunchWithoutPRShowsWorkoutOnly() {
        let launch = ShareCardLaunch(kind: .workout, sessionKey: "ember:1:0", source: .finishedWorkout)
        XCTAssertEqual(ShareCards.availableKinds(for: launch, state: AppState()), [.workout])
    }

    func testWorkoutLaunchWithPRShowsWorkoutAndPR() {
        let launch = ShareCardLaunch(kind: .pr, prId: "pr1", sessionKey: "ember:1:0", prDeltaLb: 10, source: .finishedWorkout)
        XCTAssertEqual(ShareCards.availableKinds(for: launch, state: AppState()), [.workout, .pr])
        let fromWorkoutButton = ShareCardLaunch(kind: .workout, prId: "pr1", sessionKey: "ember:1:0", prDeltaLb: 10, source: .finishedWorkout)
        XCTAssertEqual(ShareCards.availableKinds(for: fromWorkoutButton, state: AppState()), [.workout, .pr])
    }

    func testMealLaunchShowsMealPrepOnly() {
        let launch = ShareCardLaunch(kind: .mealPrep, source: .mealPrep)
        XCTAssertEqual(ShareCards.availableKinds(for: launch, state: AppState()), [.mealPrep])
    }

    func testProgramLaunchShowsRecapOnly() {
        let launch = ShareCardLaunch(kind: .recap, source: .programRecap)
        XCTAssertEqual(ShareCards.availableKinds(for: launch, state: AppState()), [.recap])
    }

    func testProfileStatsShowsPRAndWorkoutWhenLogged() {
        var state = AppState()
        let launch = ShareCardLaunch(kind: .pr, prId: "pr1", source: .profileStats)
        XCTAssertEqual(ShareCards.availableKinds(for: launch, state: state), [.pr])

        state.logs["ember:1:0"] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)
        XCTAssertEqual(ShareCards.availableKinds(for: launch, state: state), [.pr, .workout])
        XCTAssertFalse(ShareCards.availableKinds(for: launch, state: state).contains(.mealPrep))
        XCTAssertFalse(ShareCards.availableKinds(for: launch, state: state).contains(.recap))
    }

    func testLaunchSourceIsInferredFromKindAndSession() {
        XCTAssertEqual(ShareCardLaunch(kind: .workout).source, .finishedWorkout)
        XCTAssertEqual(ShareCardLaunch(kind: .pr, prId: "pr1", sessionKey: "ember:1:0").source, .finishedWorkout)
        XCTAssertEqual(ShareCardLaunch(kind: .pr, prId: "pr1").source, .profileStats)
        XCTAssertEqual(ShareCardLaunch(kind: .mealPrep).source, .mealPrep)
        XCTAssertEqual(ShareCardLaunch(kind: .recap).source, .programRecap)
    }

    func testProfileShareLaunchesOpenTheMatchingCard() {
        var state = AppState()
        state.activeProgramId = "ember"
        state.prs = [PR(id: "pr-bench", exercise: "Bench press", weight: 225, reps: 5, detail: "Week 2")]
        state.logs["ember:1:0"] = SessionLog(sets: [:], completed: true, startedAt: 1, finishedAt: 2)

        let recap = ShareCardLaunch.profileRecap()
        XCTAssertEqual(recap.kind, .recap)
        XCTAssertEqual(recap.source, .programRecap)
        XCTAssertEqual(ShareCards.availableKinds(for: recap, state: state), [.recap])
        XCTAssertFalse(ShareCards.availableKinds(for: recap, state: state).isEmpty)

        let pr = ShareCardLaunch.profilePR(id: "pr-bench")
        XCTAssertEqual(pr.kind, .pr)
        XCTAssertEqual(pr.prId, "pr-bench")
        XCTAssertEqual(pr.source, .profileStats)
        XCTAssertEqual(ShareCards.availableKinds(for: pr, state: state), [.pr, .workout])
        XCTAssertEqual(ShareCards.prCard(from: state, prId: pr.prId).liftName, "Bench press")

        let workout = ShareCardLaunch.profileWorkout(sessionKey: "ember:1:0")
        XCTAssertEqual(workout.kind, .workout)
        XCTAssertEqual(workout.sessionKey, "ember:1:0")
        XCTAssertEqual(workout.source, .finishedWorkout)
        XCTAssertEqual(ShareCards.availableKinds(for: workout, state: state), [.workout])
        XCTAssertEqual(ShareCards.workoutCard(from: state, sessionKey: workout.sessionKey).week, 1)
    }

    func testProfileShareLaunchesStayScopedWhenStatsAreEmpty() {
        let empty = AppState()
        XCTAssertEqual(ShareCards.availableKinds(for: .profileRecap(), state: empty), [.recap])
        XCTAssertEqual(ShareCards.availableKinds(for: .profilePR(id: "missing"), state: empty), [.pr])
        XCTAssertEqual(ShareCards.availableKinds(for: .profileWorkout(sessionKey: "ember:1:0"), state: empty), [.workout])
        XCTAssertEqual(ShareCards.prCard(from: empty, prId: "missing").liftName, "No PR yet")
    }

    func testSharePayloadWritesNamedPNGFile() throws {
        let png = Data(ShareCards.pngSignature + [0x00, 0x01, 0x02, 0x03])
        XCTAssertTrue(ShareCards.isPNG(png))
        XCTAssertFalse(ShareCards.isPNG(Data([0x00, 0x01])))
        XCTAssertEqual(ShareCards.exportFilename(for: .workout), "Forgely-Workout.png")
        XCTAssertEqual(ShareCards.exportFilename(for: .pr), "Forgely-New-PR.png")
        XCTAssertEqual(ShareCards.exportFilename(for: .mealPrep), "Forgely-Meal-Prep.png")
        XCTAssertEqual(ShareCards.exportFilename(for: .recap), "Forgely-Recap.png")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-card-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let payload = try ShareCards.makeSharePayload(png: png, kind: .workout, directory: folder)
        XCTAssertEqual(payload.filename, "Forgely-Workout.png")
        XCTAssertEqual(payload.fileURL.lastPathComponent, "Forgely-Workout.png")
        XCTAssertEqual(payload.kind, .workout)
        XCTAssertTrue(FileManager.default.fileExists(atPath: payload.fileURL.path))
        XCTAssertEqual(try Data(contentsOf: payload.fileURL), png)

        XCTAssertThrowsError(try ShareCards.makeSharePayload(png: Data("not-a-png".utf8), kind: .workout, directory: folder))
    }
}
