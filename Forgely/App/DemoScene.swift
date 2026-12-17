import Foundation

/// Launch with "-demo <scene>" to open a seeded, in-memory state (nothing is saved).
/// Used by CI to capture simulator screenshots.
enum DemoScene: String {
    case roleChoice, onboardingStats, today, discover, lifterProfile, profileWeight, profileWeightTable, profileStrength
    case creatorDashboard, creatorPrograms, studio, community, earnings, creatorProfile

    static func fromLaunchArguments(_ args: [String] = ProcessInfo.processInfo.arguments) -> DemoScene? {
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return nil }
        return DemoScene(rawValue: args[i + 1])
    }

    static func lifterState() -> AppState {
        let store = AppStore(state: AppState(), persistence: nil)
        var p = Profile()
        p.name = "Matt"
        p.goal = .muscle
        p.experience = .some
        p.daysPerWeek = 5
        p.gender = .nonbinary
        p.units = .imperial
        p.heightCm = 177.8
        p.weightKg = 78.02
        p.bodyStatsSet = true
        store.onboard(p)
        store.startProgram("ember", price: 49, weeks: 12, purchase: true)
        store.addWeight(date: BodyStats.daysAgo(3), kg: BodyStats.lbToKg(174))
        // A finished bench session yesterday, so the strength chart shows a "Workout" point.
        if let program = Logic.getProgram(store.state, "ember"), let dayIndex = program.days.firstIndex(where: { $0.exercises.contains { $0.name == "Bench press" } }) {
            let bench = program.days[dayIndex].exercises.first { $0.name == "Bench press" }!
            var log = Logic.makeSession(program.days[dayIndex]) { _ in (0, 0) }
            log.sets[bench.id] = [SetEntry(weight: 185, reps: 5, done: true), SetEntry(weight: 175, reps: 7, done: true)]
            log.completed = true
            log.finishedAt = Logic.nowMs() - 86_400_000
            store.state.logs[Logic.sessionKey("ember", store.state.week, dayIndex)] = log
        }
        return store.state
    }

    static func creatorState() -> AppState {
        let store = AppStore(state: AppState(), persistence: nil)
        var c = CreatorProfile()
        c.displayName = "Matt Vruno"
        c.bio = "Strength blocks with meals that repeat on purpose."
        c.goals = ["strength", "muscle", "fat-loss"]
        c.styles = ["barbell"]
        c.levels = [.beginner, .intermediate]
        store.completeCreatorSetup(c)
        return store.state
    }

    func build() -> (state: AppState, router: Router) {
        let router = Router()
        switch self {
        case .roleChoice:
            router.flow = .lifter
            return (AppState(), router)
        case .onboardingStats:
            router.flow = .lifter
            router.onboardingStartStep = 3
            return (AppState(), router)
        case .today:
            router.tab = .today
            return (DemoScene.lifterState(), router)
        case .discover:
            var state = DemoScene.lifterState()
            state.draft.published = false
            router.tab = .discover
            return (state, router)
        case .lifterProfile:
            router.tab = .profile
            router.profileAnchor = "links"
            return (DemoScene.lifterState(), router)
        case .profileWeight:
            router.tab = .profile
            router.profileAnchor = "weight"
            return (DemoScene.lifterState(), router)
        case .profileWeightTable:
            router.tab = .profile
            router.profileAnchor = "weightTable"
            return (DemoScene.lifterState(), router)
        case .profileStrength:
            router.tab = .profile
            router.profileAnchor = "strength"
            return (DemoScene.lifterState(), router)
        case .creatorDashboard:
            router.tab = .profile
            router.paths[.profile] = [.dashboard]
            return (DemoScene.creatorState(), router)
        case .creatorPrograms:
            router.tab = .profile
            router.profileAnchor = "links"
            return (DemoScene.creatorState(), router)
        case .studio:
            router.tab = .profile
            router.paths[.profile] = [.studio(SEED_PROGRAM_ID)]
            return (DemoScene.creatorState(), router)
        case .community:
            router.tab = .profile
            router.paths[.profile] = [.community]
            return (DemoScene.creatorState(), router)
        case .earnings:
            router.tab = .profile
            router.paths[.profile] = [.payouts]
            return (DemoScene.creatorState(), router)
        case .creatorProfile:
            router.tab = .profile
            return (DemoScene.creatorState(), router)
        }
    }
}
