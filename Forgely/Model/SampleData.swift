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
    static var people: [Person] { SampleData.shared.people }
    static var programs: [Program] { SampleData.shared.programs }
    static var posts: [FeedPost] { SampleData.shared.posts }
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
