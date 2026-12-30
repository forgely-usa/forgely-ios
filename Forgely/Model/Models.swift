import Foundation

// MARK: - Enums (raw values match the React prototype's persisted strings)

enum Goal: String, Codable, CaseIterable, Identifiable { case muscle, strength, fat; var id: String { rawValue } }
enum Level: String, Codable, CaseIterable, Identifiable { case beginner, intermediate, advanced; var id: String { rawValue } }
enum Equipment: String, Codable, CaseIterable, Identifiable { case full, barbell, home; var id: String { rawValue } }
enum Diet: String, Codable, CaseIterable, Identifiable {
    case any
    case highProtein = "high-protein"
    case vegetarian, vegan
    var id: String { rawValue }
}
enum Experience: String, Codable, CaseIterable, Identifiable { case new, some, advanced; var id: String { rawValue } }
enum Role: String, Codable { case lifter, creator }
enum Gender: String, Codable, CaseIterable, Identifiable { case male, female, nonbinary, na; var id: String { rawValue } }
enum Units: String, Codable, CaseIterable { case imperial, metric }
enum LiftId: String, Codable, CaseIterable, Identifiable { case bench, squat, deadlift, ohp; var id: String { rawValue } }
enum PayoutCadence: String, Codable { case weekly, monthly }

/// Accent presets. Ember is the original orange. Stored by raw value so older saves fall back to it.
enum AccentColor: String, Codable, CaseIterable, Identifiable {
    case ember, copper, gold, sage, teal, ocean, berry, violet
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ember: "Ember"
        case .copper: "Copper"
        case .gold: "Gold"
        case .sage: "Sage"
        case .teal: "Teal"
        case .ocean: "Ocean"
        case .berry: "Berry"
        case .violet: "Violet"
        }
    }
}

/// Dark is the default so existing installs stay as they look today until the user changes it.
enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// Which program day shows on each calendar weekday.
/// `slots[0]` is Monday's program-day index. Identity is the program as written (Monday through Sunday),
/// which is what every existing save keeps.
struct WeekSchedule: Codable, Hashable {
    var slots: [Int]

    static let standard = WeekSchedule(slots: [0, 1, 2, 3, 4, 5, 6])

    var isStandard: Bool { normalized().slots == Self.standard.slots }

    func normalized() -> WeekSchedule {
        guard slots.count == 7, Set(slots) == Set(0..<7) else { return .standard }
        return self
    }

    func programDay(on weekday: Int) -> Int {
        let slots = normalized().slots
        guard slots.indices.contains(weekday) else { return min(max(weekday, 0), 6) }
        return slots[weekday]
    }

    func weekday(forProgramDay day: Int) -> Int {
        normalized().slots.firstIndex(of: day) ?? min(max(day, 0), 6)
    }

    /// Swap two weekdays, so a session (and its meals) moves to another day of the week.
    func swapping(_ weekday: Int, _ other: Int) -> WeekSchedule {
        var next = normalized()
        guard next.slots.indices.contains(weekday), next.slots.indices.contains(other), weekday != other else { return next }
        next.slots.swapAt(weekday, other)
        return next
    }
}

// MARK: - Sample catalog types

struct Ingredient: Codable, Hashable { var id: String; var name: String; var amount: Double; var unit: String; var aisle: String }

struct Recipe: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var blurb: String
    var minutes: Int
    var servings: Int
    var calories: Int
    var protein: Int
    var allergens: [String]
    var plate: [String]
    var ingredients: [Ingredient]
    var steps: [String]
    var carbs: Int? = nil
    var fat: Int? = nil
}

struct MealSwaps: Codable, Hashable { var vegetarian: String?; var vegan: String? }

struct MealSlot: Codable, Hashable, Identifiable { var id: String; var slot: String; var recipeId: String; var swaps: MealSwaps? }

struct LastSet: Codable, Hashable { var weight: Double; var reps: Int }

struct Exercise: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var cue: String
    var sets: Int
    var reps: String
    var restSec: Int
    var last: LastSet?
    /// Shared id for a superset pair. Nil on a standalone lift and on every older save.
    var supersetId: String? = nil
    /// `"A"` or `"B"` when this lift is one half of a superset.
    var supersetRole: String? = nil
}

struct TrainingDay: Codable, Hashable {
    var name: String
    var focus: String
    var minutes: Int
    var rest: Bool?
    var exercises: [Exercise]
    var meals: [MealSlot]
}

struct CoverColors: Codable, Hashable { var from: String; var to: String }

struct Program: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var tagline: String
    var description: String
    var creatorId: String
    var goal: Goal
    var level: Level
    var weeks: Int
    var daysPerWeek: Int
    var equipment: Equipment
    var price: Double
    var includes: [String]
    var cover: CoverColors
    var days: [TrainingDay]
    var tags: [String]?
    var mealPrep: String?
    var freePreview: Bool?
    /// Recipes written in the program builder. Catalog programs leave this nil.
    var extraRecipes: [Recipe]? = nil
}

struct Person: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var handle: String
    var hue: Double
    var kind: String
    var focus: String
    var bio: String
}

struct Comment: Codable, Hashable, Identifiable { var id: String; var authorId: String; var text: String; var time: String; var replyTo: String? }

struct StatPair: Codable, Hashable { var label: String; var value: String }

struct FeedPost: Codable, Hashable, Identifiable {
    var id: String
    var programId: String
    var authorId: String
    var kind: String
    var pinned: Bool?
    var time: String
    var text: String
    var kudos: Int
    var stats: [StatPair]?
    var image: String?
    /// Storage object path (`{userId}/{postId}.jpg`) when the photo is in the cloud.
    var imagePath: String? = nil
    var comments: [Comment]
}

struct DraftExercise: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var cue: String
    var sets: Int
    var reps: String
    var restSec: Int
    var note: String?
    /// Nil or false keeps this slot a single lift, which is what every older draft stores.
    var superset: Bool? = nil
    /// Stable id for the paired B movement so workout logs stay attached across edits.
    var partnerId: String? = nil
    var partnerName: String? = nil
    var partnerCue: String? = nil
    /// Nil or blank means the B movement uses the same rep target as A.
    var partnerReps: String? = nil

    var isSupersetOn: Bool { superset == true }

    var hasPartner: Bool {
        isSupersetOn && !(partnerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var resolvedPartnerId: String {
        let trimmed = (partnerId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "\(id)-b" : trimmed
    }

    var resolvedPartnerReps: String {
        let custom = (partnerReps ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? reps : custom
    }
}

struct LibraryExercise: Codable, Hashable {
    var name: String
    var cue: String
    var sets: Int
    var reps: String
    var restSec: Int
    var note: String?
    var muscle: String? = nil
    var equipment: String? = nil
}

struct DraftSession: Codable, Hashable, Identifiable { var id: String; var name: String; var focus: String; var exercises: [DraftExercise] }

struct Specialty: Codable, Hashable, Identifiable { var id: String; var label: String; var blurb: String }

/// A meal the creator typed in. Name is the only field that publishes the meal. Nil macros mean “not set”.
struct DraftMeal: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var calories: Int?
    var protein: Int?
    var carbs: Int?
    var fat: Int?
    var ingredients: String
    var notes: String
    /// When true, the meal is on every day. Otherwise it is only on `days` (0 = Monday).
    var everyDay: Bool
    var days: [Int]

    init(id: String, name: String = "", calories: Int? = nil, protein: Int? = nil, carbs: Int? = nil, fat: Int? = nil, ingredients: String = "", notes: String = "", everyDay: Bool = true, days: [Int] = []) {
        self.id = id
        self.name = name
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.ingredients = ingredients
        self.notes = notes
        self.everyDay = everyDay
        self.days = days
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? Logic.uid("meal")
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        calories = try c.decodeIfPresent(Int.self, forKey: .calories)
        protein = try c.decodeIfPresent(Int.self, forKey: .protein)
        carbs = try c.decodeIfPresent(Int.self, forKey: .carbs)
        fat = try c.decodeIfPresent(Int.self, forKey: .fat)
        ingredients = (try? c.decode(String.self, forKey: .ingredients)) ?? ""
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
        everyDay = (try? c.decode(Bool.self, forKey: .everyDay)) ?? true
        days = (try? c.decode([Int].self, forKey: .days)) ?? []
    }
}

// MARK: - Persisted state

struct CreatorDraft: Codable, Hashable {
    var title = ""
    var tagline = ""
    var description = ""
    var goal: Goal = .muscle
    var tags: [String] = []
    var level: Level = .beginner
    var weeks = 8
    var daysPerWeek = 3
    var equipment: Equipment = .full
    var price: Double = 0
    var published = false
    var freePreview = true
    var discountCode = ""
    var sessions: [DraftSession] = []
    var mealPlan: [[String]] = []
    var mealPrep = ""
    var recipeName = ""
    var recipeMinutes = 30
    var recipeServings = 4
    var recipeIngredients = ""
    var recipeSteps = ""
    /// Nil means an older draft that still uses `mealPlan`. An empty array means the program has no meals.
    var customMeals: [DraftMeal]? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CreatorDraft()
        title = c.value(.title, d.title)
        tagline = c.value(.tagline, d.tagline)
        description = c.value(.description, d.description)
        goal = c.value(.goal, d.goal)
        tags = c.value(.tags, d.tags)
        level = c.value(.level, d.level)
        weeks = c.value(.weeks, d.weeks)
        daysPerWeek = c.value(.daysPerWeek, d.daysPerWeek)
        equipment = c.value(.equipment, d.equipment)
        price = c.value(.price, d.price)
        published = c.value(.published, d.published)
        freePreview = c.value(.freePreview, d.freePreview)
        discountCode = c.value(.discountCode, d.discountCode)
        sessions = c.value(.sessions, d.sessions)
        mealPlan = c.value(.mealPlan, d.mealPlan)
        mealPrep = c.value(.mealPrep, d.mealPrep)
        recipeName = c.value(.recipeName, d.recipeName)
        recipeMinutes = c.value(.recipeMinutes, d.recipeMinutes)
        recipeServings = c.value(.recipeServings, d.recipeServings)
        recipeIngredients = c.value(.recipeIngredients, d.recipeIngredients)
        recipeSteps = c.value(.recipeSteps, d.recipeSteps)
        if c.contains(.customMeals) {
            customMeals = (try? c.decodeIfPresent([DraftMeal].self, forKey: .customMeals)) ?? []
        } else {
            customMeals = nil
        }
    }
}

struct CreatorProfile: Codable, Hashable {
    var setup = false
    var displayName = ""
    var handle = ""
    var bio = ""
    var goals: [String] = []
    var styles: [String] = []
    var equipment: [String] = []
    var levels: [Level] = [.beginner, .intermediate]
    var payoutName = ""
    var payoutCadence: PayoutCadence = .monthly
    /// Filename in Application Support, not image bytes.
    var avatarFile: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CreatorProfile()
        setup = c.value(.setup, d.setup)
        displayName = c.value(.displayName, d.displayName)
        handle = c.value(.handle, d.handle)
        bio = c.value(.bio, d.bio)
        goals = c.value(.goals, d.goals)
        styles = c.value(.styles, d.styles)
        equipment = c.value(.equipment, d.equipment)
        levels = c.value(.levels, d.levels)
        payoutName = c.value(.payoutName, d.payoutName)
        payoutCadence = c.value(.payoutCadence, d.payoutCadence)
        avatarFile = c.value(.avatarFile, d.avatarFile)
    }
}

struct Profile: Codable, Hashable {
    var name = ""
    var role: Role = .lifter
    var goal: Goal = .muscle
    var experience: Experience = .some
    var daysPerWeek = 4
    var equipment: Equipment = .full
    var diet: Diet = .any
    var allergies: [String] = []
    var bio = ""
    var photosPrivate = true
    /// When false, public profiles hide PRs, recent activity, and session counts.
    var shareStats = true
    var gender: Gender = BodyDefaults.gender
    var units: Units = BodyDefaults.units
    var heightCm: Double = BodyDefaults.heightCm
    var weightKg: Double = BodyDefaults.weightKg
    var bodyStatsSet = false
    /// Filename in Application Support, not image bytes.
    var avatarFile: String?
    var weekSchedule = WeekSchedule.standard
    /// Unlocks pricing, Discover featuring, and the earnings dashboard. Not a separate account.
    var isCreator = false
    /// Public username without a leading `@`.
    var handle = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Profile()
        name = c.value(.name, d.name)
        role = c.value(.role, d.role)
        goal = c.value(.goal, d.goal)
        experience = c.value(.experience, d.experience)
        daysPerWeek = c.value(.daysPerWeek, d.daysPerWeek)
        equipment = c.value(.equipment, d.equipment)
        diet = c.value(.diet, d.diet)
        allergies = c.value(.allergies, d.allergies)
        bio = c.value(.bio, d.bio)
        photosPrivate = c.value(.photosPrivate, d.photosPrivate)
        shareStats = c.value(.shareStats, d.shareStats)
        gender = c.value(.gender, d.gender)
        units = c.value(.units, d.units)
        heightCm = c.value(.heightCm, d.heightCm)
        weightKg = c.value(.weightKg, d.weightKg)
        bodyStatsSet = c.value(.bodyStatsSet, d.bodyStatsSet)
        avatarFile = c.value(.avatarFile, d.avatarFile)
        weekSchedule = c.value(.weekSchedule, d.weekSchedule).normalized()
        isCreator = c.value(.isCreator, d.isCreator)
        handle = Username.normalize(c.value(.handle, d.handle))
    }
}

struct SetEntry: Codable, Hashable { var weight: Double; var reps: Int; var done: Bool }

struct SessionLog: Codable, Hashable {
    var sets: [String: [SetEntry]]
    var completed: Bool
    var seeded: Bool?
    /// Milliseconds since 1970, like the web prototype.
    var startedAt: Double?
    var finishedAt: Double?
    /// Milliseconds since 1970. Used for last-write-wins cloud sync.
    var updatedAt: Double? = nil
}

struct AddedGrocery: Codable, Hashable, Identifiable { var id: String; var weekKey: String; var name: String; var aisle: String }

struct PR: Codable, Hashable, Identifiable {
    var id: String
    var exercise: String
    var weight: Double
    var reps: Int
    var detail: String
    var updatedAt: Double? = nil
}

struct MealMark: Codable, Hashable { var eaten: Bool }

/// One cardio entry. `sessionKey` is set when it was logged inside a lifting session.
struct CardioLog: Codable, Hashable, Identifiable {
    var id: String
    var date: String
    var activity: String
    var minutes: Double
    var miles: Double?
    var incline: Double?
    var speed: Double?
    var notes: String
    var sessionKey: String?
    /// Milliseconds since 1970. Used for last-write-wins cloud sync.
    var updatedAt: Double? = nil
}

struct Notifs: Codable, Hashable {
    var plan = true
    var social = true
    var updates = true
    var grocery = true
    /// Local morning reminder. 7:00 until the user picks another time.
    var morningHour = 7
    var morningMinute = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Notifs()
        plan = c.value(.plan, d.plan)
        social = c.value(.social, d.social)
        updates = c.value(.updates, d.updates)
        grocery = c.value(.grocery, d.grocery)
        morningHour = Self.clamp(c.value(.morningHour, d.morningHour), 0, 23)
        morningMinute = Self.clamp(c.value(.morningMinute, d.morningMinute), 0, 59)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(plan, forKey: .plan)
        try c.encode(social, forKey: .social)
        try c.encode(updates, forKey: .updates)
        try c.encode(grocery, forKey: .grocery)
        try c.encode(morningHour, forKey: .morningHour)
        try c.encode(morningMinute, forKey: .morningMinute)
    }

    private enum CodingKeys: String, CodingKey {
        case plan, social, updates, grocery, morningHour, morningMinute
    }

    private static func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int { min(high, max(low, value)) }
}

struct WeightEntry: Codable, Hashable, Identifiable {
    var id: String
    var date: String
    var kg: Double
    var sample: Bool?
    var updatedAt: Double? = nil
}

/// Lift weights are stored in pounds, the unit the workout logger uses.
struct LiftEntry: Codable, Hashable, Identifiable {
    var id: String
    var lift: LiftId
    var date: String
    var weight: Double
    var reps: Int
    var sample: Bool?
    var updatedAt: Double? = nil
}

/// A record removed locally that still needs a matching cloud delete.
struct SyncTombstone: Codable, Hashable {
    var table: String
    var recordId: String
    var deletedAt: Double
}

struct AppState: Codable, Hashable {
    var version = 1
    var onboarded = false
    var profile = Profile()
    var activeProgramId: String?
    var ownedIds: [String] = []
    /// Program feeds the user joined without starting the program.
    var joinedProgramIds: [String] = []
    var week = 1
    var logs: [String: SessionLog] = [:]
    var meals: [String: MealMark] = [:]
    var servings: [String: Int] = [:]
    var groceryChecked: [String: Bool] = [:]
    var groceryRemoved: [String] = []
    var groceryAdded: [AddedGrocery] = []
    var kudos: [String: Bool] = [:]
    var extraComments: [String: [Comment]] = [:]
    var hiddenPostIds: [String] = []
    var hiddenProgramIds: [String] = []
    var reportedProgramIds: [String] = []
    var blockedAuthorIds: [String] = []
    var userPosts: [FeedPost] = []
    var prs: [PR] = []
    var notifs = Notifs()
    var payoutConnected = false
    var draft: CreatorDraft = SampleData.shared.defaultDraft
    var extraDrafts: [String: CreatorDraft] = [:]
    /// Local copies of other people’s public programs, kept so Today still works offline.
    var importedPrograms: [String: Program] = [:]
    var creator = CreatorProfile()
    var creatorSeeded = false
    var weightLog: [WeightEntry] = []
    var liftLog: [LiftEntry] = []
    var statsSeeded = false
    var accent: AccentColor = .ember
    var appearance: AppearanceMode = .dark
    /// Lift order for a program session, keyed by `programId:slot`. Sets stay keyed by exercise id.
    var exerciseOrder: [String: [String]] = [:]
    /// Date the current program week became active. Later sessions stay closed until their weekday on or after this date.
    var weekAnchor = ""
    var cardioLogs: [CardioLog] = []
    /// Cloud user ids this account follows. Kept locally so a background sync cannot snap follows back.
    var followingIds: [String] = []
    /// When the lifter accepted Community Guidelines before their first post or comment.
    var communityGuidelinesAcceptedAt: Date? = nil
    /// Per-record last-write timestamps (milliseconds). Keys look like `profile`, `log:ember:1:0`.
    var syncStamps: [String: Double] = [:]
    var syncTombstones: [SyncTombstone] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppState()
        version = c.value(.version, d.version)
        onboarded = c.value(.onboarded, d.onboarded)
        profile = c.value(.profile, d.profile)
        activeProgramId = c.value(.activeProgramId, d.activeProgramId)
        ownedIds = c.value(.ownedIds, d.ownedIds)
        joinedProgramIds = c.value(.joinedProgramIds, d.joinedProgramIds)
        week = c.value(.week, d.week)
        logs = c.value(.logs, d.logs)
        meals = c.value(.meals, d.meals)
        servings = c.value(.servings, d.servings)
        groceryChecked = c.value(.groceryChecked, d.groceryChecked)
        groceryRemoved = c.value(.groceryRemoved, d.groceryRemoved)
        groceryAdded = c.value(.groceryAdded, d.groceryAdded)
        kudos = c.value(.kudos, d.kudos)
        extraComments = c.value(.extraComments, d.extraComments)
        hiddenPostIds = c.value(.hiddenPostIds, d.hiddenPostIds)
        hiddenProgramIds = c.value(.hiddenProgramIds, d.hiddenProgramIds)
        reportedProgramIds = c.value(.reportedProgramIds, d.reportedProgramIds)
        blockedAuthorIds = c.value(.blockedAuthorIds, d.blockedAuthorIds)
        userPosts = c.value(.userPosts, d.userPosts)
        prs = c.value(.prs, d.prs)
        notifs = c.value(.notifs, d.notifs)
        payoutConnected = c.value(.payoutConnected, d.payoutConnected)
        draft = AppState.normalize(c.value(.draft, d.draft))
        extraDrafts = c.value(.extraDrafts, d.extraDrafts).mapValues(AppState.normalize)
        importedPrograms = c.value(.importedPrograms, d.importedPrograms)
        creator = c.value(.creator, d.creator)
        creatorSeeded = c.value(.creatorSeeded, d.creatorSeeded)
        weightLog = c.value(.weightLog, d.weightLog)
        liftLog = c.value(.liftLog, d.liftLog)
        statsSeeded = c.value(.statsSeeded, d.statsSeeded)
        accent = c.value(.accent, d.accent)
        appearance = c.value(.appearance, d.appearance)
        exerciseOrder = c.value(.exerciseOrder, d.exerciseOrder)
        weekAnchor = c.value(.weekAnchor, d.weekAnchor)
        cardioLogs = c.value(.cardioLogs, d.cardioLogs)
        followingIds = c.value(.followingIds, d.followingIds)
        communityGuidelinesAcceptedAt = c.value(.communityGuidelinesAcceptedAt, d.communityGuidelinesAcceptedAt)
        syncStamps = c.value(.syncStamps, d.syncStamps)
        syncTombstones = c.value(.syncTombstones, d.syncTombstones)
        AppState.reconcileIdentity(&profile, &creator)
    }

    /// One person, one name, photo, and bio. Lifter fields win; creator fields fill the gaps.
    /// Anyone who already had creator setup or the creator role stays a creator.
    static func reconcileIdentity(_ profile: inout Profile, _ creator: inout CreatorProfile) {
        if profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            profile.name = creator.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if profile.bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            profile.bio = creator.bio
        }
        if profile.avatarFile == nil || profile.avatarFile?.isEmpty == true {
            profile.avatarFile = creator.avatarFile
        }
        if creator.setup || profile.role == .creator {
            profile.isCreator = true
        }
        if profile.handle.isEmpty {
            profile.handle = Username.normalize(creator.handle)
        } else if creator.handle.isEmpty {
            creator.handle = Username.display(profile.handle)
        }
    }

    /// Older saves may omit sessions. Meals are optional and are never filled in with samples.
    static func normalize(_ draft: CreatorDraft) -> CreatorDraft {
        var next = draft
        if next.sessions.isEmpty { next.sessions = [blankSession(name: "Day 1", focus: "The first session.")] }
        return next
    }
}

extension KeyedDecodingContainer {
    /// Decodes a value or falls back to a default, so older saved state keeps loading.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        guard let decoded = try? decodeIfPresent(T.self, forKey: key) else { return fallback }
        return decoded
    }
}
