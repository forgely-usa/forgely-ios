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
}
