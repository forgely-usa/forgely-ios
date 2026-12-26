import Foundation

enum ShareCardKind: String, CaseIterable, Identifiable, Hashable {
    case pr
    case workout
    case mealPrep
    case recap

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pr: "New PR"
        case .workout: "Workout"
        case .mealPrep: "Meal Prep"
        case .recap: "Recap"
        }
    }
}

enum ShareCardStyle: String, CaseIterable, Identifiable, Hashable {
    case boldDark
    case overlay

    var id: String { rawValue }

    var label: String {
        switch self {
        case .boldDark: "Bold dark"
        case .overlay: "Overlay"
        }
    }
}

enum ShareCardSource: String, Hashable {
    case finishedWorkout
    case profileStats
    case mealPrep
    case programRecap

    static func inferred(kind: ShareCardKind, sessionKey: String?) -> ShareCardSource {
        switch kind {
        case .workout:
            return .finishedWorkout
        case .pr:
            return (sessionKey?.isEmpty == false) ? .finishedWorkout : .profileStats
        case .mealPrep:
            return .mealPrep
        case .recap:
            return .programRecap
        }
    }
}

struct ShareCardLaunch: Identifiable, Hashable {
    var id = UUID()
    var kind: ShareCardKind
    var prId: String? = nil
    var sessionKey: String? = nil
    var prDeltaLb: Double? = nil
    var source: ShareCardSource

    init(
        kind: ShareCardKind,
        prId: String? = nil,
        sessionKey: String? = nil,
        prDeltaLb: Double? = nil,
        source: ShareCardSource? = nil,
        id: UUID = UUID()
    ) {
        self.id = id
        self.kind = kind
        self.prId = prId
        self.sessionKey = sessionKey
        self.prDeltaLb = prDeltaLb
        self.source = source ?? ShareCardSource.inferred(kind: kind, sessionKey: sessionKey)
    }

    static func profileRecap() -> ShareCardLaunch {
        ShareCardLaunch(kind: .recap, source: .programRecap)
    }

    static func profilePR(id: String) -> ShareCardLaunch {
        ShareCardLaunch(kind: .pr, prId: id, source: .profileStats)
    }

    static func profileWorkout(sessionKey: String) -> ShareCardLaunch {
        ShareCardLaunch(kind: .workout, sessionKey: sessionKey, source: .finishedWorkout)
    }
}

struct SharePayload: Identifiable, Equatable {
    var id = UUID()
    var fileURL: URL
    var filename: String
    var kind: ShareCardKind
}

struct PRShareCard: Equatable {
    var liftName: String
    var weight: Double
    var reps: Int
    var deltaLb: Double
    var loadLine: String
    var deltaLine: String
    var headline: String
}

struct WorkoutShareCard: Equatable {
    var volumeLb: Double
    var volumeLine: String
    var programName: String
    var week: Int
    var weekLine: String
    var streak: Int
    var setsCompleted: Int
    var exercisesCompleted: Int
    var setsLine: String
    var sessionName: String
}

struct MealPrepShareCard: Equatable {
    var mealsPrepped: Int
    var dailyProtein: Int
    var programWeek: Int
    var programName: String
    var mealsLine: String
    var proteinLine: String
    var weekLine: String
}

struct RecapShareCard: Equatable {
    var totalPounds: Double
    var poundsLine: String
    var prsHit: Int
    var sessionsCompleted: Int
    var mealsLogged: Int
    var streak: Int
    var programName: String
}

enum ShareCards {
    static let canvasWidth = 360.0
    static let canvasHeight = 640.0
    static let exportWidth = 1080
    static let exportHeight = 1920
    static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    static func availableKinds(for launch: ShareCardLaunch, state: AppState) -> [ShareCardKind] {
        switch launch.source {
        case .finishedWorkout:
            return launchHasNewPR(launch) ? [.workout, .pr] : [.workout]
        case .profileStats:
            var kinds: [ShareCardKind] = [.pr]
            if hasLoggedWorkout(state) { kinds.append(.workout) }
            return kinds
        case .mealPrep:
            return [.mealPrep]
        case .programRecap:
            return [.recap]
        }
    }

    static func launchHasNewPR(_ launch: ShareCardLaunch) -> Bool {
        guard let prId = launch.prId?.trimmingCharacters(in: .whitespacesAndNewlines), !prId.isEmpty else { return false }
        return true
    }

    static func hasLoggedWorkout(_ state: AppState) -> Bool {
        Logic.loggedSessions(state.logs) > 0
    }

    static func exportFilename(for kind: ShareCardKind) -> String {
        switch kind {
        case .pr: "Forgely-New-PR.png"
        case .workout: "Forgely-Workout.png"
        case .mealPrep: "Forgely-Meal-Prep.png"
        case .recap: "Forgely-Recap.png"
        }
    }

    static func isPNG(_ data: Data) -> Bool {
        data.count >= pngSignature.count && Array(data.prefix(pngSignature.count)) == pngSignature
    }

    static func makeSharePayload(
        png: Data,
        kind: ShareCardKind,
        directory: URL? = nil
    ) throws -> SharePayload {
        guard isPNG(png) else {
            throw ShareCardExportError.invalidPNG
        }
        let filename = exportFilename(for: kind)
        let folder = directory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("ForgelyShare", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileURL = folder.appendingPathComponent(filename)
        try png.write(to: fileURL, options: .atomic)
        return SharePayload(fileURL: fileURL, filename: filename, kind: kind)
    }

    static func formatPRDelta(_ deltaLb: Double) -> String {
        if deltaLb > 0 { return "+\(Logic.trimNumber(deltaLb)) lb PR" }
        return "New PR"
    }

    static func formatPounds(_ pounds: Double) -> String {
        "\(Logic.number(pounds.rounded())) lb"
    }

    static func prDelta(for pr: PR, in prs: [PR], liftLog: [LiftEntry] = []) -> Double {
        let earlierPR = prs
            .filter { $0.exercise.caseInsensitiveCompare(pr.exercise) == .orderedSame && $0.id != pr.id && $0.weight < pr.weight }
            .map(\.weight)
            .max()
        if let earlierPR { return max(0, pr.weight - earlierPR) }
        let lift = liftId(for: pr.exercise)
        if let lift {
            let earlierLift = liftLog.filter { $0.lift == lift && $0.weight < pr.weight }.map(\.weight).max()
            if let earlierLift { return max(0, pr.weight - earlierLift) }
        }
        return 0
    }

    static func prCard(pr: PR, deltaLb: Double? = nil, allPRs: [PR] = [], liftLog: [LiftEntry] = []) -> PRShareCard {
        let delta = deltaLb ?? prDelta(for: pr, in: allPRs, liftLog: liftLog)
        let load = pr.weight <= 0 ? "\(pr.reps) reps" : "\(Logic.trimNumber(pr.weight)) lb × \(pr.reps)"
        let deltaLine = formatPRDelta(delta)
        return PRShareCard(
            liftName: pr.exercise,
            weight: pr.weight,
            reps: pr.reps,
            deltaLb: delta,
            loadLine: load,
            deltaLine: deltaLine,
            headline: "\(pr.exercise) · \(pr.weight <= 0 ? "\(pr.reps) reps" : "\(Logic.trimNumber(pr.weight)) lb") · \(deltaLine)"
        )
    }

    static func prCard(from state: AppState, prId: String? = nil, deltaLb: Double? = nil) -> PRShareCard {
        let pr = state.prs.first { $0.id == prId } ?? state.prs.first
        guard let pr else {
            return PRShareCard(liftName: "No PR yet", weight: 0, reps: 0, deltaLb: 0, loadLine: "Log a heavier set", deltaLine: "New PR", headline: "No PR yet")
        }
        return prCard(pr: pr, deltaLb: deltaLb, allPRs: state.prs, liftLog: state.liftLog)
    }

    static func workoutCard(from state: AppState, sessionKey: String? = nil, now: Date = Date()) -> WorkoutShareCard {
        let program = Logic.getProgram(state, state.activeProgramId)
        let resolved = resolveSession(state, sessionKey: sessionKey)
        let log = resolved?.log
        let stats = log.map(Logic.sessionStats) ?? (done: 0, total: 0, volume: 0)
        let exercises = exercisesCompleted(log: log, day: resolved?.day)
        let week = resolved?.week ?? state.week
        let programName = program?.title ?? "Forgely"
        let sessionName = resolved?.day?.name ?? "Session"
        let volumeLine = stats.volume > 0 ? formatPounds(stats.volume) : "Bodyweight"
        return WorkoutShareCard(
            volumeLb: stats.volume,
            volumeLine: volumeLine,
            programName: programName,
            week: week,
            weekLine: "\(programName) · Week \(week)",
            streak: ProfileContent.streakDays(state, now: now),
            setsCompleted: stats.done,
            exercisesCompleted: exercises,
            setsLine: "\(stats.done) sets · \(exercises) exercises",
            sessionName: sessionName
        )
    }

    static func mealPrepCard(from state: AppState, dayIndex: Int? = nil) -> MealPrepShareCard {
        let program = Logic.getProgram(state, state.activeProgramId)
        let week = state.week
        let meals = mealsLogged(state, programId: program?.id, week: week)
        let planned = plannedMeals(program)
        let mealsPrepped = meals > 0 ? meals : planned
        let slot = dayIndex ?? todaySlot(program, state)
        let protein = program.map { Logic.plannedProtein($0, state.profile, slot) } ?? 0
        let programName = program?.title ?? "Forgely"
        return MealPrepShareCard(
            mealsPrepped: mealsPrepped,
            dailyProtein: protein,
            programWeek: week,
            programName: programName,
            mealsLine: mealsPrepped == 1 ? "1 meal prepped" : "\(mealsPrepped) meals prepped",
            proteinLine: "\(protein)g daily protein",
            weekLine: "\(programName) · Week \(week)"
        )
    }

    static func recapCard(from state: AppState, now: Date = Date()) -> RecapShareCard {
        let program = Logic.getProgram(state, state.activeProgramId)
        let programId = program?.id
        let pounds = totalPounds(state, programId: programId)
        return RecapShareCard(
            totalPounds: pounds,
            poundsLine: formatPounds(pounds),
            prsHit: state.prs.count,
            sessionsCompleted: Logic.loggedSessions(state.logs, programId: programId),
            mealsLogged: mealsLogged(state, programId: programId, week: nil),
            streak: ProfileContent.streakDays(state, now: now),
            programName: program?.title ?? "Forgely"
        )
    }

    static func shareText(kind: ShareCardKind, state: AppState, launch: ShareCardLaunch) -> String {
        switch kind {
        case .pr:
            let card = prCard(from: state, prId: launch.prId, deltaLb: launch.prDeltaLb)
            return "\(card.headline) on Forgely."
        case .workout:
            let card = workoutCard(from: state, sessionKey: launch.sessionKey)
            return "\(card.sessionName) is in. \(card.volumeLine) · \(card.setsLine) · \(card.weekLine)."
        case .mealPrep:
            let card = mealPrepCard(from: state)
            return "Meal prep: \(card.mealsLine), \(card.proteinLine), \(card.weekLine)."
        case .recap:
            let card = recapCard(from: state)
            return "\(card.programName) recap: \(card.poundsLine) lifted, \(card.prsHit) PRs, \(card.sessionsCompleted) sessions, \(card.mealsLogged) meals, \(card.streak)-day streak."
        }
    }

    static func defaultStyle(for kind: ShareCardKind) -> ShareCardStyle {
        kind == .mealPrep ? .overlay : .boldDark
    }

    static func totalPounds(_ state: AppState, programId: String?) -> Double {
        state.logs.reduce(0) { sum, item in
            guard item.value.completed, item.value.seeded != true else { return sum }
            if let programId, !item.key.hasPrefix("\(programId):") { return sum }
            return sum + Logic.sessionStats(item.value).volume
        }
    }

    static func mealsLogged(_ state: AppState, programId: String?, week: Int?) -> Int {
        state.meals.filter { key, mark in
            guard mark.eaten else { return false }
            let parts = key.split(separator: ":")
            guard parts.count >= 3 else { return programId == nil }
            if let programId, String(parts[0]) != programId { return false }
            if let week, Int(parts[1]) != week { return false }
            return true
        }.count
    }

    private static func plannedMeals(_ program: Program?) -> Int {
        program?.days.reduce(0) { $0 + $1.meals.count } ?? 0
    }

    private static func todaySlot(_ program: Program?, _ state: AppState) -> Int {
        guard let program else { return 0 }
        let today = Logic.weekdayIndex()
        return Logic.trainingSlot(program, weekday: today, state.profile) ?? today
    }

    private static func exercisesCompleted(log: SessionLog?, day: TrainingDay?) -> Int {
        guard let log else { return 0 }
        if let day {
            return day.exercises.filter { exercise in
                (log.sets[exercise.id] ?? []).contains { $0.done && $0.reps > 0 }
            }.count
        }
        return log.sets.values.filter { sets in sets.contains { $0.done && $0.reps > 0 } }.count
    }

    private static func resolveSession(_ state: AppState, sessionKey: String?) -> (key: String, log: SessionLog, week: Int, day: TrainingDay?)? {
        if let sessionKey, let log = state.logs[sessionKey] {
            return sessionParts(state, key: sessionKey, log: log)
        }
        let latest = ProfileContent.recentWorkouts(state, limit: 1).first
        guard let latest else { return nil }
        return sessionParts(state, key: latest.key, log: latest.log)
    }

    private static func sessionParts(_ state: AppState, key: String, log: SessionLog) -> (key: String, log: SessionLog, week: Int, day: TrainingDay?) {
        let parts = key.split(separator: ":")
        let programId = parts.first.map(String.init)
        let week = parts.count > 1 ? Int(parts[1]) ?? state.week : state.week
        let dayIndex = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
        let program = Logic.getProgram(state, programId) ?? Logic.getProgram(state, state.activeProgramId)
        let day = program.flatMap { $0.days.indices.contains(dayIndex) ? $0.days[dayIndex] : nil }
        return (key, log, week, day)
    }

    enum ShareCardExportError: Error, Equatable {
        case invalidPNG
    }

    private static func liftId(for exercise: String) -> LiftId? {
        let name = exercise.lowercased()
        if name.contains("bench") { return .bench }
        if name.contains("squat") { return .squat }
        if name.contains("deadlift") { return .deadlift }
        if name.contains("overhead") || name.contains("ohp") || name.contains("shoulder press") { return .ohp }
        return nil
    }
}
