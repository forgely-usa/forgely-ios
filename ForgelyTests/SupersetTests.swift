import XCTest
@testable import Forgely

final class SupersetTests: XCTestCase {
    func testLegacyExerciseJSONDecodesWithoutSupersetFields() throws {
        let json = #"{"id":"ex1","name":"Bench press","cue":"Pause","sets":3,"reps":"8","restSec":90}"#
        let exercise = try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
        XCTAssertEqual(exercise.name, "Bench press")
        XCTAssertEqual(exercise.sets, 3)
        XCTAssertNil(exercise.supersetId)
        XCTAssertNil(exercise.supersetRole)
        XCTAssertNil(exercise.last)
    }

    func testLegacyDraftExerciseJSONDecodesWithoutSupersetFields() throws {
        let json = #"{"id":"d1","name":"Row","cue":"","sets":3,"reps":"8–10","restSec":90}"#
        let draft = try JSONDecoder().decode(DraftExercise.self, from: Data(json.utf8))
        XCTAssertEqual(draft.name, "Row")
        XCTAssertNil(draft.superset)
        XCTAssertFalse(draft.isSupersetOn)
        XCTAssertFalse(draft.hasPartner)
        XCTAssertEqual(draft.resolvedPartnerId, "d1-b")
    }

    func testSupersetDraftAndExerciseRoundTrip() throws {
        var draft = DraftExercise(id: "ohp", name: "Barbell Overhead Press", cue: "Brace", sets: 3, reps: "8", restSec: 90, note: nil)
        draft.superset = true
        draft.partnerId = "row"
        draft.partnerName = "Single Arm Bent Over Row"
        draft.partnerCue = "Hinge"
        draft.partnerReps = "10"
        let encoded = try JSONEncoder().encode(draft)
        let decoded = try JSONDecoder().decode(DraftExercise.self, from: encoded)
        XCTAssertEqual(decoded, draft)
        XCTAssertTrue(decoded.hasPartner)
        XCTAssertEqual(decoded.resolvedPartnerReps, "10")

        let exercise = Exercise(id: "ohp", name: "Barbell Overhead Press", cue: "Brace", sets: 3, reps: "8", restSec: 90, last: nil, supersetId: "ohp:ss", supersetRole: "A")
        let exerciseDecoded = try JSONDecoder().decode(Exercise.self, from: JSONEncoder().encode(exercise))
        XCTAssertEqual(exerciseDecoded.supersetId, "ohp:ss")
        XCTAssertEqual(exerciseDecoded.supersetRole, "A")
    }

    func testLegacyProgramAndWorkoutLogStillDecode() throws {
        let programJSON = """
        {"id":"old","title":"Old","tagline":"","description":"","creatorId":"me","goal":"muscle","level":"beginner","weeks":4,"daysPerWeek":1,"equipment":"full","price":0,"includes":[],"cover":{"from":"#000","to":"#111"},"days":[{"name":"Day 1","focus":"Push","minutes":30,"exercises":[{"id":"ex1","name":"Bench press","cue":"","sets":3,"reps":"8","restSec":90}],"meals":[]}]}
        """
        let program = try JSONDecoder().decode(Program.self, from: Data(programJSON.utf8))
        XCTAssertEqual(program.days[0].exercises.count, 1)
        XCTAssertNil(program.days[0].exercises[0].supersetId)

        let logJSON = #"{"sets":{"ex1":[{"weight":135,"reps":8,"done":true}]},"completed":true}"#
        let log = try JSONDecoder().decode(SessionLog.self, from: Data(logJSON.utf8))
        XCTAssertEqual(log.sets["ex1"]?.first?.weight, 135)
        XCTAssertEqual(Logic.sessionStats(log).volume, 1080)
    }

    func testDraftPublishesSupersetAsPairedExercises() {
        var draft = blankDraft()
        draft.daysPerWeek = 1
        var lift = DraftExercise(id: "ohp", name: "Barbell Overhead Press", cue: "Brace", sets: 3, reps: "8", restSec: 90, note: nil)
        lift.superset = true
        lift.partnerId = "row"
        lift.partnerName = "Single Arm Bent Over Row"
        lift.partnerReps = ""
        draft.sessions[0].exercises = [
            DraftExercise(id: "squat", name: "Back squat", cue: "", sets: 3, reps: "5", restSec: 120, note: nil),
            lift,
            DraftExercise(id: "curl", name: "Curl", cue: "", sets: 3, reps: "12", restSec: 60, note: nil),
        ]
        let program = draftToProgram("ss", draft, "Matt", priced: false)
        let day = program.days.first { !$0.exercises.isEmpty }!
        XCTAssertEqual(day.exercises.map(\.name), ["Back squat", "Barbell Overhead Press", "Single Arm Bent Over Row", "Curl"])
        XCTAssertEqual(day.exercises[1].supersetId, "ohp:ss")
        XCTAssertEqual(day.exercises[1].supersetRole, "A")
        XCTAssertEqual(day.exercises[2].id, "row")
        XCTAssertEqual(day.exercises[2].supersetRole, "B")
        XCTAssertEqual(day.exercises[2].reps, "8", "blank partner reps keep the same target")
        XCTAssertNil(day.exercises[0].supersetId)
    }

    func testSlotNumberingMatchesTesterExample() {
        let exercises = sampleSupersetSession()
        let slots = Logic.sessionSlots(exercises)
        XCTAssertEqual(slots.map(\.number), [1, 2, 3])
        XCTAssertEqual(slots[0].lifts.map(\.label), ["1"])
        XCTAssertEqual(slots[1].lifts.map(\.label), ["2A", "2B"])
        XCTAssertEqual(slots[1].lifts.map(\.exercise.name), ["Barbell Overhead Press", "Single Arm Bent Over Row"])
        XCTAssertEqual(slots[2].lifts.map(\.label), ["3"])
        XCTAssertEqual(Logic.sessionPreviewLines(exercises), [
            "1 Back squat",
            "3×8",
            "2A Barbell Overhead Press",
            "2B Single Arm Bent Over Row",
            "3 Curl",
        ])
        XCTAssertEqual(Logic.draftSlotLabels([
            DraftExercise(id: "a", name: "Back squat", cue: "", sets: 3, reps: "5", restSec: 90, note: nil),
            {
                var lift = DraftExercise(id: "b", name: "Press", cue: "", sets: 3, reps: "8", restSec: 90, note: nil)
                lift.superset = true
                return lift
            }(),
        ]).map { [$0.a, $0.b].compactMap { $0 } }, [["1"], ["2A", "2B"]])
    }

    func testReorderKeepsSupersetTogetherAndRenumbers() {
        let exercises = sampleSupersetSession()
        let moved = Logic.moveSessionSlot(exercises, slotIndex: 1, delta: -1)
        XCTAssertEqual(moved.map(\.name), ["Barbell Overhead Press", "Single Arm Bent Over Row", "Back squat", "Curl"])
        let slots = Logic.sessionSlots(moved)
        XCTAssertEqual(slots[0].lifts.map(\.label), ["1A", "1B"])
        XCTAssertEqual(slots[1].lifts.map(\.label), ["2"])

        let split = [exercises[0], exercises[2], exercises[3], exercises[1]]
        let regrouped = Logic.keepSupersetsTogether(split)
        XCTAssertEqual(regrouped.map(\.name), ["Back squat", "Barbell Overhead Press", "Single Arm Bent Over Row", "Curl"])
        XCTAssertEqual(Logic.sessionSlots(regrouped)[1].lifts.map(\.label), ["2A", "2B"])

        let day = TrainingDay(name: "Push", focus: "", minutes: 40, rest: nil, exercises: exercises, meals: [])
        let ordered = Logic.orderedExercises(day, [exercises[3].id, exercises[2].id, exercises[0].id])
        XCTAssertEqual(ordered.map(\.name), ["Curl", "Barbell Overhead Press", "Single Arm Bent Over Row", "Back squat"])
    }

    func testSupersetLoggingCountsVolumeAndPRsForBothMovements() {
        let day = TrainingDay(name: "Upper", focus: "", minutes: 40, rest: nil, exercises: sampleSupersetSession(), meals: [])
        var log = Logic.makeSession(day) { _ in (95, 8) }
        XCTAssertEqual(Set(log.sets.keys), Set(day.exercises.map(\.id)))
        XCTAssertEqual(log.sets["row"]?.count, 3)

        log.sets["ohp"] = [
            SetEntry(weight: 95, reps: 8, done: true),
            SetEntry(weight: 95, reps: 8, done: true),
            SetEntry(weight: 100, reps: 8, done: true),
        ]
        log.sets["row"] = [
            SetEntry(weight: 40, reps: 10, done: true),
            SetEntry(weight: 40, reps: 10, done: true),
            SetEntry(weight: 45, reps: 10, done: true),
        ]
        log.sets["squat"] = Array(repeating: SetEntry(weight: 185, reps: 5, done: true), count: 3)
        log.sets["curl"] = Array(repeating: SetEntry(weight: 0, reps: 12, done: true), count: 3)

        let stats = Logic.sessionStats(log)
        XCTAssertEqual(stats.done, 12)
        XCTAssertEqual(stats.total, 12)
        let pressVolume = 95.0 * 8 * 2 + 100.0 * 8
        let rowVolume = 40.0 * 10 * 2 + 45.0 * 10
        let squatVolume = 185.0 * 5 * 3
        XCTAssertEqual(stats.volume, pressVolume + rowVolume + squatVolume)

        var history: [String: SessionLog] = [:]
        history[Logic.sessionKey("ss", 1, 0)] = SessionLog(sets: [
            "ohp": [SetEntry(weight: 95, reps: 8, done: true)],
            "row": [SetEntry(weight: 40, reps: 10, done: true)],
            "squat": [SetEntry(weight: 185, reps: 5, done: true)],
            "curl": [SetEntry(weight: 0, reps: 12, done: true)],
        ], completed: true, startedAt: 1, finishedAt: 2)
        let prs = Logic.detectPRs(day, log, history, "ss", 2, 0, .some)
        XCTAssertTrue(prs.contains { $0.pr.exercise == "Barbell Overhead Press" && $0.pr.weight == 100 })
        XCTAssertTrue(prs.contains { $0.pr.exercise == "Single Arm Bent Over Row" && $0.pr.weight == 45 })
    }

    func testCloudDraftRoundTripKeepsSupersetFields() throws {
        var draft = blankDraft()
        var lift = DraftExercise(id: "ohp", name: "Press", cue: "", sets: 3, reps: "8", restSec: 90, note: nil)
        lift.superset = true
        lift.partnerId = "row"
        lift.partnerName = "Row"
        draft.sessions[0].exercises = [lift]
        let row = ProgramRow.from(id: "ss", draft: draft, ownerId: "user", updatedAt: 1)
        let encoded = row.json()
        let parsed = ProgramRow.parse(encoded)
        XCTAssertEqual(parsed?.draft.sessions[0].exercises[0].partnerName, "Row")
        XCTAssertEqual(parsed?.draft.sessions[0].exercises[0].superset, true)
    }

    private func sampleSupersetSession() -> [Exercise] {
        [
            Exercise(id: "squat", name: "Back squat", cue: "", sets: 3, reps: "5", restSec: 120, last: nil),
            Exercise(id: "ohp", name: "Barbell Overhead Press", cue: "", sets: 3, reps: "8", restSec: 90, last: nil, supersetId: "ohp:ss", supersetRole: "A"),
            Exercise(id: "row", name: "Single Arm Bent Over Row", cue: "", sets: 3, reps: "8", restSec: 90, last: nil, supersetId: "ohp:ss", supersetRole: "B"),
            Exercise(id: "curl", name: "Curl", cue: "", sets: 3, reps: "12", restSec: 60, last: nil),
        ]
    }
}
