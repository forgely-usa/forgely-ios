import Foundation

/// The fictional catalog bundled with the app: creators, lifters, recipes, programs, feed posts and
/// creator-mode sample data. Exported from the React prototype's data.ts so both builds match.
struct SampleData: Decodable {
    var people: [Person]
    var recipes: [Recipe]
    var programs: [Program]
    var posts: [FeedPost]
    var exerciseLibrary: [LibraryExercise]
    var specialties: [Specialty]
    var styles: [Specialty]
    var creatorEquipment: [Specialty]
    var seedDraft: CreatorDraft
    var defaultDraft: CreatorDraft
    var trainDays: [String: [Int]]

    nonisolated(unsafe) private static var cached: SampleData?
    static var shared: SampleData {
        get {
            if let cached { return cached }
            let loaded = loadBundled()
            cached = loaded
            return loaded
        }
        set { cached = newValue }
    }

    static func load(from url: URL) throws -> SampleData {
        try JSONDecoder().decode(SampleData.self, from: Data(contentsOf: url))
    }

    static func loadBundled() -> SampleData {
        // Check the app bundle first; the other bundle lists are only consulted (lazily) as a fallback.
        let candidates: [() -> [Bundle]] = [{ [Bundle.main] }, { Bundle.allBundles }, { Bundle.allFrameworks }]
        for list in candidates {
            for bundle in list() {
                if let url = bundle.url(forResource: "SampleData", withExtension: "json"), let data = try? load(from: url) {
                    return data
                }
            }
        }
        fatalError("SampleData.json is missing from the app bundle")
    }

    lazy var recipesById: [String: Recipe] = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
}

enum Catalog {
    static var people: [Person] { SampleData.shared.people + LifterSamples.people }
    static var programs: [Program] { SampleData.shared.programs + LifterSamples.programs }
    static var posts: [FeedPost] { SampleData.shared.posts + LifterSamples.posts }
    static var recipes: [Recipe] { SampleData.shared.recipes }
    static func recipe(_ id: String) -> Recipe? { recipeIndex[id] }
    nonisolated(unsafe) private static var cachedIndex: [String: Recipe]?
    static var recipeIndex: [String: Recipe] {
        if let cachedIndex { return cachedIndex }
        let built = Dictionary(SampleData.shared.recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        cachedIndex = built
        return built
    }
}

/// Two lifters with free programs. They stay off Discover and show up on that lifter’s profile.
enum LifterSamples {
    static let people: [Person] = [
        Person(id: "nina-park", name: "Nina Park", handle: "@nina", hue: 198, kind: "lifter", focus: "Home training", bio: "Three short days a week, with the bar in the living room."),
        Person(id: "omar-reid", name: "Omar Reid", handle: "@omar", hue: 132, kind: "lifter", focus: "Getting back", bio: "A free plan for the weeks when the gym isn’t the point."),
    ]

    static let programs: [Program] = [homePlan, easyReturn]

    static let posts: [FeedPost] = [
        FeedPost(id: "nina-free-plan", programId: "ember", authorId: "nina-park", kind: "note", pinned: nil, time: "1d",
                 text: "I put a free three-day home plan on my profile if anyone wants something smaller than this block.", kudos: 4, stats: nil, image: nil, comments: []),
    ]

    private static let homePlan = make(id: "nina-home", title: "Living Room Three", tagline: "Three short full-body days. No meals.", creator: "nina-park", days: [0, 2, 4], lift: "Goblet squat")
    private static let easyReturn = make(id: "omar-return", title: "Easy Return", tagline: "Two days to start again. Free.", creator: "omar-reid", days: [0, 3], lift: "Bodyweight squat")

    private static func make(id: String, title: String, tagline: String, creator: String, days: [Int], lift: String) -> Program {
        let built = (0..<7).map { index -> TrainingDay in
            if days.contains(index) {
                let exercise = Exercise(id: "\(id)-ex", name: lift, cue: "Smooth reps. Stop before it gets ugly.", sets: 3, reps: "8", restSec: 90, last: nil)
                return TrainingDay(name: "Full body", focus: "A short session.", minutes: 30, rest: nil, exercises: [exercise], meals: [])
            }
            return TrainingDay(name: "Rest", focus: "Walk if you want.", minutes: 0, rest: true, exercises: [], meals: [])
        }
        return Program(id: id, title: title, tagline: tagline, description: "A free program from a lifter. It is on their profile, not in Discover.", creatorId: creator, goal: .strength, level: .beginner, weeks: 4, daysPerWeek: days.count, equipment: .home, price: 0, includes: ["\(4) weeks of training", "The feed of everyone on this program"], cover: CoverColors(from: "#334155", to: "#0f172a"), days: built, tags: ["strength"], mealPrep: nil, freePreview: true, extraRecipes: nil)
    }
}
