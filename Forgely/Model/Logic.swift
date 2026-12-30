import Foundation

let DRAFT_ID = "my-draft"
let SEED_PROGRAM_ID = "cp-foundations"
let PLATFORM_FEE = 0.2
let WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
let WEEKDAY_SHORT = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
let SLOT_NAMES = ["Breakfast", "Lunch", "Dinner", "Snack"]
let AISLES = ["Produce", "Meat & seafood", "Dairy & eggs", "Dry goods", "Pantry", "Frozen", "Other"]
let ALLERGENS: [(id: String, label: String)] = [("dairy", "Dairy"), ("gluten", "Gluten"), ("eggs", "Eggs"), ("nuts", "Nuts"), ("shellfish", "Shellfish")]

extension Goal { var label: String { switch self { case .muscle: "Build muscle"; case .strength: "Get stronger"; case .fat: "Lose fat" } } }
extension Level { var label: String { switch self { case .beginner: "Beginner"; case .intermediate: "Intermediate"; case .advanced: "Advanced" } } }
extension Equipment { var label: String { switch self { case .full: "Full gym"; case .barbell: "Barbell & rack"; case .home: "Home dumbbells" } } }
extension Diet { var label: String { switch self { case .any: "No preference"; case .highProtein: "High protein"; case .vegetarian: "Vegetarian"; case .vegan: "Vegan" } } }
extension Experience {
    var label: String { switch self { case .new: "New to the bar"; case .some: "Some experience"; case .advanced: "Years of training" } }
    var copy: String { switch self { case .new: "The lifts are still new."; case .some: "You know the main patterns."; case .advanced: "You’ve trained for years." } }
}

enum Logic {
    static func weekdayIndex(_ date: Date = Date()) -> Int {
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date) // 1 = Sunday
        return (weekday + 5) % 7
    }

    static func formatToday(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE, MMM d"
        return f.string(from: date)
    }

    static func uid(_ prefix: String = "id") -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let random = String((0..<6).map { _ in chars.randomElement()! })
        let stamp = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36).suffix(3)
        return "\(prefix)-\(random)\(stamp)"
    }

    static func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    static let cardioPresets = ["Incline walk", "Walk", "Run", "Bike", "Stairmaster", "Row", "Elliptical"]

    /// Required duration, and optional distance, incline, and speed. Nil means the text is not a usable number.
    static func parseCardioNumber(_ text: String, max: Double) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite, value > 0, value <= max else { return nil }
        return (value * 10).rounded() / 10
    }

    struct CalorieEstimate: Equatable {
        var kcal: Int
        var usedDefaults: Bool
    }

    static func calorieLabel(_ estimate: CalorieEstimate) -> String {
        "Est. \(estimate.kcal) kcal"
    }

    /// Mifflin-St Jeor at age 30. Prefer-not-to-say and non-binary use the midpoint of the male and female equations.
    static func restingKcal(_ profile: Profile) -> Double {
        let kg = profile.bodyStatsSet ? profile.weightKg : BodyDefaults.weightKg
        let cm = profile.bodyStatsSet ? profile.heightCm : BodyDefaults.heightCm
        let gender = profile.bodyStatsSet ? profile.gender : BodyDefaults.gender
        let base = 10 * kg + 6.25 * cm - 5 * 30
        switch gender {
        case .male: return base + 5
        case .female: return base - 161
        case .nonbinary, .na: return base - 78
        }
    }

    /// Height and sex change the estimate only through resting burn, relative to the default body.
    static func statureFactor(_ profile: Profile) -> Double {
        let reference = restingKcal(Profile())
        guard reference > 0 else { return 1 }
        return min(1.25, max(0.8, restingKcal(profile) / reference))
    }

    static func bodyKg(_ profile: Profile) -> Double {
        profile.bodyStatsSet ? profile.weightKg : BodyDefaults.weightKg
    }

    /// ACSM walking or running VO2 when speed is known. Grade is incline percent / 100.
    static func acsmVO2(speedMph: Double, inclinePercent: Double, running: Bool) -> Double {
        let metersPerMinute = speedMph * 26.8224
        let grade = max(0, inclinePercent) / 100
        if running {
            return 3.5 + 0.2 * metersPerMinute + 0.9 * metersPerMinute * grade
        }
        return 3.5 + 0.1 * metersPerMinute + 1.8 * metersPerMinute * grade
    }

    static func cardioMET(_ log: CardioLog) -> Double {
        let name = log.activity.lowercased()
        if name.contains("run") { return 8.3 }
        if name.contains("bike") || name.contains("cycle") { return 7.0 }
        if name.contains("stair") { return 9.0 }
        if name.contains("row") { return 7.0 }
        if name.contains("elliptical") { return 5.0 }
        if name.contains("incline") { return 4.3 }
        if name.contains("walk") { return 3.5 }
        return 5.0
    }

    /// Cardio estimate: ACSM when speed is set, otherwise a MET value for the activity. Incline raises the MET a little when speed is missing.
    static func cardioCalories(_ log: CardioLog, profile: Profile) -> CalorieEstimate {
        let kg = bodyKg(profile)
        let minutes = max(0, log.minutes)
        let kcal: Double
        if let speed = log.speed, speed > 0 {
            let running = log.activity.lowercased().contains("run")
            let vo2 = acsmVO2(speedMph: speed, inclinePercent: log.incline ?? 0, running: running)
            kcal = vo2 * kg / 1000 * 5 * minutes
        } else {
            var met = cardioMET(log)
            if let incline = log.incline, incline > 0 { met += min(3, incline * 0.15) }
            kcal = met * 3.5 * kg / 200 * minutes
        }
        let scaled = kcal * statureFactor(profile)
        return CalorieEstimate(kcal: max(0, Int(scaled.rounded())), usedDefaults: !profile.bodyStatsSet)
    }

    static func isCompound(_ name: String) -> Bool {
        let lower = name.lowercased()
        return ["squat", "deadlift", "bench", "press", "row", "pull", "lunge", "clean"].contains { lower.contains($0) }
    }

    /// Lifting estimate from completed sets. MET rises with load relative to body weight and with compound lifts, then scales with session time.
    static func liftingCalories(_ day: TrainingDay, log: SessionLog, profile: Profile) -> CalorieEstimate {
        var completed = 0
        var loadSum = 0.0
        var compound = 0
        var restSum = 0.0
        let bodyLb = BodyStats.kgToLb(bodyKg(profile))
        for exercise in day.exercises {
            let sets = (log.sets[exercise.id] ?? []).filter { $0.done && $0.reps > 0 }
            for set in sets {
                completed += 1
                loadSum += max(0, set.weight)
                if isCompound(exercise.name) { compound += 1 }
                restSum += Double(exercise.restSec)
            }
        }
        guard completed > 0 else { return CalorieEstimate(kcal: 0, usedDefaults: !profile.bodyStatsSet) }
        let minutes: Double
        if let start = log.startedAt, let end = log.finishedAt, end > start {
            minutes = min(180, max(8, (end - start) / 60000))
        } else {
            minutes = min(120, max(12, Double(completed) * 0.6 + restSum / 60))
        }
        let avgRatio = bodyLb > 0 ? (loadSum / Double(completed)) / bodyLb : 0
        let met = 3.5 + min(2.0, avgRatio * 1.1) + 0.8 * (Double(compound) / Double(completed))
        let kcal = met * 3.5 * bodyKg(profile) / 200 * minutes * statureFactor(profile)
        return CalorieEstimate(kcal: max(0, Int(kcal.rounded())), usedDefaults: !profile.bodyStatsSet)
    }

    static func cardioSummary(_ log: CardioLog) -> String {
        var bits = ["\(trimNumber(log.minutes)) min"]
        if let miles = log.miles { bits.append("\(trimNumber(miles)) mi") }
        if let incline = log.incline { bits.append("\(trimNumber(incline))% incline") }
        if let speed = log.speed { bits.append("\(trimNumber(speed)) mph") }
        return bits.joined(separator: " · ")
    }

    static func sessionKey(_ programId: String, _ week: Int, _ dayIndex: Int) -> String { "\(programId):\(week):\(dayIndex)" }
    static func mealKey(_ programId: String, _ week: Int, _ mealId: String) -> String { "\(programId):\(week):\(mealId)" }
    static func weekKey(_ programId: String, _ week: Int) -> String { "\(programId):\(week)" }

    static func defaultBio(_ goal: Goal) -> String {
        switch goal {
        case .strength: return "Here to get stronger on the big lifts."
        case .fat: return "Here to lose fat and keep the muscle."
        case .muscle: return "Here to build muscle and eat like it matters."
        }
    }

    static func scaleWeight(_ weight: Double, _ experience: Experience) -> Double {
        if weight <= 0 { return 0 }
        let factor = experience == .new ? 0.7 : experience == .advanced ? 1.15 : 1
        return (weight * factor / 5).rounded() * 5
    }

    static func usd(_ amount: Double) -> String {
        let cents = Int((amount * 100).rounded()) % 100
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = cents == 0 ? 0 : 2
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: amount)) ?? "$\(amount)"
    }

    static func number(_ value: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = 1
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func payoutSplit(_ price: Double) -> (fee: Double, creator: Double) {
        let fee = (price * PLATFORM_FEE * 100).rounded() / 100
        let creator = ((price - fee) * 100).rounded() / 100
        return (fee, creator)
    }

    static func formatRest(_ seconds: Int) -> String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

    static func formatQty(_ amount: Double, _ unit: String) -> String {
        let rounded = amount >= 20 ? amount.rounded() : (amount * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        if unit == "count" { return text }
        let plural = (unit == "cup" || unit == "clove") ? (rounded > 1.05 ? unit + "s" : unit) : unit
        return "\(text) \(plural)"
    }

    static func trimNumber(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    /// Typed workout weight. Empty, negative, non-numeric, and values over 2000 lb are rejected.
    static func parseWeight(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite, value >= 0, value <= 2000 else { return nil }
        return (value * 10).rounded() / 10
    }

    /// Typed workout reps. Empty, non-numeric, and values over 999 are rejected.
    static func parseReps(_ text: String) -> Int? {
        let trimmed = sanitizeRepsDraft(text)
        guard !trimmed.isEmpty, let value = Int(trimmed), value >= 0, value <= 999 else { return nil }
        return value
    }

    /// `0`, `0.0`, `0.`, and blank drafts are placeholders the logger should clear on focus.
    static func isZeroPlaceholder(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if trimmed.isEmpty { return true }
        if trimmed == "." { return false }
        guard let value = Double(trimmed), value.isFinite else { return false }
        return value == 0
    }

    /// Draft shown when a weight or reps field gains focus. Zero placeholders become empty so the next digit replaces them.
    static func draftOnFocus(_ text: String) -> String {
        isZeroPlaceholder(text) ? "" : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Live weight typing. Keeps one decimal point, allows `0.5`, and strips a leading `0` before a non-zero digit (`0135` → `135`).
    static func sanitizeWeightDraft(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        var filtered = ""
        var sawDot = false
        for character in normalized {
            if character.isNumber {
                filtered.append(character)
            } else if character == ".", !sawDot {
                filtered.append(character)
                sawDot = true
            }
        }
        if filtered.hasPrefix(".") { filtered = "0" + filtered }
        guard !filtered.isEmpty else { return "" }

        let parts = filtered.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        var whole = String(parts[0])
        while whole.count > 1, whole.hasPrefix("0") {
            whole.removeFirst()
        }
        if parts.count == 2 {
            return whole + "." + String(parts[1])
        }
        return whole
    }

    /// Live reps typing. Digits only, and a leading `0` is stripped once a non-zero digit is entered (`08` → `8`).
    static func sanitizeRepsDraft(_ raw: String) -> String {
        var digits = String(raw.filter(\.isNumber))
        while digits.count > 1, digits.hasPrefix("0") {
            digits.removeFirst()
        }
        return digits
    }

    /// Empty or invalid weight drafts restore the previous value so blur/Done never writes a blank load.
    static func committedWeight(draft: String, fallback: Double) -> Double {
        parseWeight(sanitizeWeightDraft(draft)) ?? fallback
    }

    /// Empty or invalid reps drafts restore the previous count so blur/Done never writes a blank rep field.
    static func committedReps(draft: String, fallback: Int) -> Int {
        parseReps(draft) ?? fallback
    }

    static func loadLine(_ weight: Double, _ reps: Int) -> String {
        weight <= 0 ? "\(reps) reps" : "\(trimNumber(weight)) lb × \(reps)"
    }

    static func seedPrs(_ experience: Experience) -> [PR] {
        [
            PR(id: "seed-bench", exercise: "Bench press", weight: scaleWeight(155, experience), reps: 8, detail: "Week 2 · Push"),
            PR(id: "seed-squat", exercise: "Back squat", weight: scaleWeight(185, experience), reps: 6, detail: "Week 3 · Legs"),
            PR(id: "seed-row", exercise: "Barbell row", weight: scaleWeight(125, experience), reps: 8, detail: "Week 3 · Pull"),
        ]
    }

    // MARK: Programs and drafts

    static func draftList(_ state: AppState) -> [(id: String, draft: CreatorDraft)] {
        [(DRAFT_ID, state.draft)] + state.extraDrafts.keys.sorted().map { ($0, state.extraDrafts[$0]!) }
    }

    static func draftById(_ state: AppState, _ id: String) -> CreatorDraft? {
        id == DRAFT_ID ? state.draft : state.extraDrafts[id]
    }

    static func isMine(_ state: AppState, _ id: String) -> Bool { draftById(state, id) != nil }

    /// Creator setup, not the current athlete/creator tab. Creators are featured in Discover and can set a price.
    static func isCreator(_ state: AppState) -> Bool { state.profile.isCreator }

    static func authorIsCreator(_ creatorId: String) -> Bool {
        if creatorId == "me" { return false }
        return Catalog.people.first { $0.id == creatorId }?.kind == "creator"
    }

    /// Discover local slice: every published program the user owns, plus sample programs by creators.
    /// Live community programs from other people are merged in `DiscoverCatalog`.
    static func catalog(_ state: AppState) -> [Program] {
        let mine = publishedMine(state)
        let sample = Catalog.programs.filter { authorIsCreator($0.creatorId) }
        return (mine + sample).filter { !state.hiddenProgramIds.contains($0.id) }
    }

    static func publishedMine(_ state: AppState) -> [Program] {
        draftList(state).filter(\.draft.published).map { draftToProgram($0.id, $0.draft, state.profile.name, priced: isCreator(state)) }
    }

    enum ForgeSection: String, Equatable {
        case becomeCreator
        case myPrograms
        case dashboard
        case earnings
        case creatorSettings
        case storefront
    }

    /// What The Forge shows. Creator tools appear only after the upgrade.
    static func forgeSections(isCreator: Bool) -> [ForgeSection] {
        if isCreator {
            return [.myPrograms, .dashboard, .earnings, .creatorSettings, .storefront]
        }
        return [.myPrograms, .becomeCreator]
    }

    struct CommunityListing: Equatable, Identifiable, Hashable {
        var id: String
        var title: String
        var owned: Bool
        var hue: Double
    }

    /// Communities the user runs, then ones they joined or started. Owned programs come first.
    static func myCommunities(_ state: AppState) -> [CommunityListing] {
        var result: [CommunityListing] = []
        var seen = Set<String>()
        for item in draftList(state) where item.draft.published && !state.hiddenProgramIds.contains(item.id) {
            let title = item.draft.title.trimmingCharacters(in: .whitespaces)
            result.append(CommunityListing(id: item.id, title: title.isEmpty ? "Untitled" : title, owned: true, hue: 22))
            seen.insert(item.id)
        }
        let memberships = state.ownedIds + state.joinedProgramIds
        for id in memberships where !seen.contains(id) && !state.hiddenProgramIds.contains(id) {
            guard let program = getProgram(state, id), !isMine(state, id) else { continue }
            let person = getPerson(state.profile, program.creatorId)
            result.append(CommunityListing(id: program.id, title: program.title, owned: false, hue: person.hue))
            seen.insert(id)
        }
        return result
    }

    /// Programs with a feed the user has not joined yet.
    static func communitiesToJoin(_ state: AppState) -> [CommunityListing] {
        let joined = Set(myCommunities(state).map(\.id))
        var result: [CommunityListing] = []
        var seen = Set<String>()
        for program in Catalog.programs where !joined.contains(program.id) && !state.hiddenProgramIds.contains(program.id) && seen.insert(program.id).inserted {
            let person = getPerson(state.profile, program.creatorId)
            result.append(CommunityListing(id: program.id, title: program.title, owned: false, hue: person.hue))
        }
        return result
    }

    /// Programs listed on a person’s profile, including free programs from lifters.
    static func programsForPerson(_ personId: String, _ state: AppState) -> [Program] {
        let mine = personId == "me" ? publishedMine(state) : []
        let sample = Catalog.programs.filter { $0.creatorId == personId }
        return (mine + sample).filter { !state.hiddenProgramIds.contains($0.id) }
    }

    static func getProgram(_ state: AppState, _ id: String?) -> Program? {
        guard let id else { return nil }
        if let draft = draftById(state, id) { return draftToProgram(id, draft, state.profile.name, priced: isCreator(state)) }
        if let imported = state.importedPrograms[id] { return imported }
        return Catalog.programs.first { $0.id == id }
    }

    static func programsForCreator(_ creatorId: String, _ state: AppState) -> [Program] {
        programsForPerson(creatorId, state)
    }

    static func getPerson(_ profile: Profile, _ id: String) -> Person {
        if id == "me" {
            return Person(id: "me", name: profile.name.isEmpty ? "You" : profile.name, handle: Username.display(profile.handle).isEmpty ? "@you" : Username.display(profile.handle), hue: 22,
                          kind: profile.isCreator ? "creator" : "lifter",
                          focus: profile.isCreator ? "Your studio" : "Lifter", bio: profile.bio)
        }
        return Catalog.people.first { $0.id == id } ?? Person(id: id, name: "Lifter", handle: "@lifter", hue: 24, kind: "lifter", focus: "Lifter", bio: "")
    }

    static func levelFor(_ experience: Experience) -> Level {
        switch experience { case .new: .beginner; case .advanced: .advanced; case .some: .intermediate }
    }

    static func suggestPrograms(_ profile: Profile, _ list: [Program] = Catalog.programs) -> [Program] {
        let list = list.filter { authorIsCreator($0.creatorId) }
        let scored = list.map { program -> (Program, Double) in
            var score = 0.0
            if program.goal == profile.goal { score += 5 }
            if program.level == levelFor(profile.experience) { score += 3 }
            if profile.experience == .advanced && program.level == .intermediate { score += 2 }
            if profile.experience == .new && program.level == .beginner { score += 1 }
            if program.equipment == profile.equipment { score += 3 }
            if profile.equipment == .full && program.equipment != .home { score += 1 }
            if profile.equipment == .home { score += program.equipment == .home ? 2 : -2 }
            score -= Double(abs(program.daysPerWeek - profile.daysPerWeek)) * 0.5
            return (program, score)
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title < $1.0.title }.prefix(3).map { $0.0 }
    }

    static func matchReason(_ program: Program, _ profile: Profile) -> String {
        var bits = [program.goal == profile.goal ? "Matches your goal" : program.goal.label, program.level.label]
        if program.equipment == profile.equipment { bits.append(program.equipment.label) }
        bits.append(program.price == 0 ? "Free" : usd(program.price))
        return bits.joined(separator: " · ")
    }

    static func hasMeals(_ program: Program) -> Bool { program.days.contains { !$0.meals.isEmpty } }

    static func recipeForMeal(_ meal: MealSlot, _ profile: Profile, extras: [Recipe]? = nil) -> Recipe {
        if let extra = extras?.first(where: { $0.id == meal.recipeId }) { return extra }
        let preferred: String
        switch profile.diet {
        case .vegan: preferred = meal.swaps?.vegan ?? meal.swaps?.vegetarian ?? meal.recipeId
        case .vegetarian: preferred = meal.swaps?.vegetarian ?? meal.recipeId
        default: preferred = meal.recipeId
        }
        let order: [String?] = [preferred, meal.swaps?.vegan, meal.swaps?.vegetarian, meal.recipeId, "maple-rice", "tofu-scramble", "greens-bowl", "lentil-stew", "chia-cup"]
        var seen = Set<String>()
        var fallback: Recipe?
        for case let id? in order where !seen.contains(id) {
            seen.insert(id)
            guard let recipe = Catalog.recipe(id) else { continue }
            if fallback == nil { fallback = recipe }
            if !recipe.allergens.contains(where: { profile.allergies.contains($0) }) { return recipe }
        }
        return fallback ?? Catalog.recipes[0]
    }

    struct GroceryLine: Identifiable, Hashable {
        var key: String
        var ingredientId: String
        var name: String
        var aisle: String
        var amount: Double
        var unit: String
        var added = false
        var id: String { key }
    }

    static func buildGrocery(_ program: Program, _ state: AppState, currentWeekKey: String) -> [GroceryLine] {
        var order: [String] = []
        var map: [String: GroceryLine] = [:]
        // Walk the user's week so combined quantities follow the days they actually see.
        // A reorder keeps the same meals, so totals stay the same and only the first-seen order moves.
        let dayIndexes = weekdayOrder(program, state.profile)
        for index in dayIndexes {
            let day = program.days[index]
            for meal in day.meals {
                let recipe = recipeForMeal(meal, state.profile, extras: program.extraRecipes)
                let chosen = Double(state.servings[recipe.id] ?? recipe.servings)
                let multiplier = chosen / Double(max(1, recipe.servings))
                for item in recipe.ingredients {
                    if var existing = map[item.id] {
                        if existing.unit == item.unit { existing.amount += item.amount * multiplier }
                        map[item.id] = existing
                    } else {
                        order.append(item.id)
                        map[item.id] = GroceryLine(key: "\(currentWeekKey):\(item.id)", ingredientId: item.id, name: item.name, aisle: item.aisle, amount: item.amount * multiplier, unit: item.unit)
                    }
                }
            }
        }
        var lines = order.compactMap { map[$0] }.filter { !state.groceryRemoved.contains($0.key) }
        for item in state.groceryAdded where item.weekKey == currentWeekKey {
            lines.append(GroceryLine(key: "added:\(item.id)", ingredientId: item.id, name: item.name, aisle: item.aisle.isEmpty ? "Other" : item.aisle, amount: 1, unit: "count", added: true))
        }
        return lines
    }

    /// Program-day indexes in calendar order (Monday first), after the user's week arrangement.
    static func weekdayOrder(_ program: Program, _ profile: Profile) -> [Int] {
        guard program.days.count == 7 else { return Array(program.days.indices) }
        return (0..<7).map { profile.weekSchedule.normalized().programDay(on: $0) }
    }

    static func trainingSlot(_ program: Program, weekday: Int, _ profile: Profile) -> Int? {
        guard !program.days.isEmpty else { return nil }
        let slot = program.days.count == 7 ? profile.weekSchedule.normalized().programDay(on: weekday) : min(max(weekday, 0), program.days.count - 1)
        return program.days.indices.contains(slot) ? slot : nil
    }

    static func trainingDay(_ program: Program, weekday: Int, _ profile: Profile) -> TrainingDay? {
        guard let slot = trainingSlot(program, weekday: weekday, profile) else { return nil }
        return program.days[slot]
    }

    /// Filename for the signed-in person's picture. Other people stay on their initials.
    static func avatarFile(for authorId: String, _ state: AppState) -> String? {
        guard authorId == "me" else { return nil }
        return state.profile.avatarFile ?? state.creator.avatarFile
    }

    // MARK: Training

    static func previousBest(_ logs: [String: SessionLog], _ programId: String, _ week: Int, _ dayIndex: Int, _ exercise: Exercise, _ experience: Experience) -> (weight: Double, reps: Int, fromHistory: Bool)? {
        var cursor = week - 1
        while cursor >= 1 {
            let done = (logs[sessionKey(programId, cursor, dayIndex)]?.sets[exercise.id] ?? []).filter { $0.done && $0.reps > 0 }
            if let best = done.reduce(nil as SetEntry?, { current, set in
                guard let current else { return set }
                if set.weight > current.weight { return set }
                if set.weight == current.weight && set.reps > current.reps { return set }
                return current
            }) {
                return (best.weight, best.reps, true)
            }
            cursor -= 1
        }
        guard let last = exercise.last else { return nil }
        return (scaleWeight(last.weight, experience), last.reps, false)
    }

    static func isPR(_ weight: Double, _ reps: Int, _ last: (weight: Double, reps: Int)?) -> Bool {
        guard reps > 0, let last else { return false }
        if last.weight <= 0 && weight <= 0 { return reps > last.reps }
        if weight > last.weight && reps >= last.reps { return true }
        if weight == last.weight && reps > last.reps { return true }
        return false
    }

    static func makeSession(_ day: TrainingDay, lastFor: (Exercise) -> (weight: Double, reps: Int)?) -> SessionLog {
        var sets: [String: [SetEntry]] = [:]
        for exercise in day.exercises {
            let last = lastFor(exercise)
            sets[exercise.id] = Array(repeating: SetEntry(weight: last?.weight ?? 0, reps: last?.reps ?? 0, done: false), count: max(1, exercise.sets))
        }
        return SessionLog(sets: sets, completed: false, startedAt: nowMs())
    }

    static func seedHistory(_ program: Program, _ week: Int, _ experience: Experience) -> [String: SessionLog] {
        if week <= 1 { return [:] }
        let when = nowMs() - 7 * 24 * 60 * 60 * 1000
        var logs: [String: SessionLog] = [:]
        for (dayIndex, day) in program.days.enumerated() where !day.exercises.isEmpty {
            var sets: [String: [SetEntry]] = [:]
            for exercise in day.exercises {
                let weight = exercise.last.map { scaleWeight($0.weight, experience) } ?? 0
                let reps = exercise.last?.reps ?? 8
                sets[exercise.id] = Array(repeating: SetEntry(weight: weight, reps: reps, done: true), count: exercise.sets)
            }
            logs[sessionKey(program.id, week - 1, dayIndex)] = SessionLog(sets: sets, completed: true, seeded: true, startedAt: when, finishedAt: when + 50 * 60 * 1000)
        }
        return logs
    }

    struct DetectedPR: Hashable { var pr: PR; var previousWeight: Double; var previousReps: Int }

    static func detectPRs(_ day: TrainingDay, _ log: SessionLog, _ logs: [String: SessionLog], _ programId: String, _ week: Int, _ dayIndex: Int, _ experience: Experience) -> [DetectedPR] {
        var found: [DetectedPR] = []
        for exercise in day.exercises {
            guard let last = previousBest(logs, programId, week, dayIndex, exercise, experience) else { continue }
            let beating = (log.sets[exercise.id] ?? []).filter { $0.done && isPR($0.weight, $0.reps, (last.weight, last.reps)) }
            guard let first = beating.first else { continue }
            let best = beating.reduce(first) { current, set in
                set.weight > current.weight || (set.weight == current.weight && set.reps > current.reps) ? set : current
            }
            found.append(DetectedPR(pr: PR(id: uid("pr"), exercise: exercise.name, weight: best.weight, reps: best.reps, detail: "Week \(week) · \(day.name)"), previousWeight: last.weight, previousReps: last.reps))
        }
        return found
    }

    /// The set that started the rest, and the next set still to do after it.
    struct RestAnchor: Equatable {
        var exerciseIndex: Int
        var setIndex: Int
        var nextExerciseIndex: Int?
        var nextSetIndex: Int?
    }

    /// Where the rest timer is drawn: immediately above the next set, or under the last set of the session.
    enum RestTimerRow: Equatable {
        case beforeSet(exerciseIndex: Int, setIndex: Int)
        case afterSet(exerciseIndex: Int, setIndex: Int)
    }

    /// `done[exercise][set]` is whether that set is logged. `completedExercise` / `completedSet` is the set just checked off.
    /// The next set is the first not-done set after that one, including the first set of a later exercise.
    static func restAnchor(done: [[Bool]], completedExercise: Int, completedSet: Int) -> RestAnchor? {
        guard done.indices.contains(completedExercise), done[completedExercise].indices.contains(completedSet) else { return nil }
        var exercise = completedExercise
        var set = completedSet + 1
        var nextExercise: Int?
        var nextSet: Int?
        while exercise < done.count {
            if set < done[exercise].count {
                if !done[exercise][set] {
                    nextExercise = exercise
                    nextSet = set
                    break
                }
                set += 1
            } else {
                exercise += 1
                set = 0
            }
        }
        return RestAnchor(exerciseIndex: completedExercise, setIndex: completedSet, nextExerciseIndex: nextExercise, nextSetIndex: nextSet)
    }

    static func restTimerRow(for anchor: RestAnchor) -> RestTimerRow {
        if let exerciseIndex = anchor.nextExerciseIndex, let setIndex = anchor.nextSetIndex {
            return .beforeSet(exerciseIndex: exerciseIndex, setIndex: setIndex)
        }
        return .afterSet(exerciseIndex: anchor.exerciseIndex, setIndex: anchor.setIndex)
    }

    static func sessionStats(_ log: SessionLog) -> (done: Int, total: Int, volume: Double) {
        var done = 0, total = 0, volume = 0.0
        for sets in log.sets.values {
            for set in sets {
                total += 1
                if !set.done { continue }
                done += 1
                volume += set.weight * Double(set.reps)
            }
        }
        return (done, total, volume)
    }

    static func loggedSessions(_ logs: [String: SessionLog], programId: String? = nil) -> Int {
        logs.filter { key, log in
            if !log.completed || log.seeded == true { return false }
            if let programId, !key.hasPrefix("\(programId):") { return false }
            return true
        }.count
    }

    static func weekProgress(_ program: Program, _ logs: [String: SessionLog], _ week: Int) -> (done: Int, total: Int) {
        var total = 0, done = 0
        for (index, day) in program.days.enumerated() where !day.exercises.isEmpty {
            total += 1
            if logs[sessionKey(program.id, week, index)]?.completed == true { done += 1 }
        }
        return (done, total)
    }

    static func weekIsComplete(_ program: Program, _ logs: [String: SessionLog], _ week: Int) -> Bool {
        let progress = weekProgress(program, logs, week)
        return progress.total > 0 && progress.done == progress.total
    }

    /// Training sessions in the user's week order. Rest days are not sessions.
    static func sessionSlots(_ program: Program, _ profile: Profile) -> [Int] {
        weekdayOrder(program, profile).filter { program.days.indices.contains($0) && !program.days[$0].exercises.isEmpty }
    }

    /// Next session that is not finished, walking forward from `week`. Nil when the program is done.
    static func nextSession(_ program: Program, week: Int, logs: [String: SessionLog], _ profile: Profile) -> UpcomingSession? {
        var cursor = max(1, week)
        while cursor <= program.weeks {
            for slot in sessionSlots(program, profile) where logs[sessionKey(program.id, cursor, slot)]?.completed != true {
                let weekday = profile.weekSchedule.normalized().weekday(forProgramDay: slot)
                return UpcomingSession(weekday: weekday, slot: slot, name: program.days[slot].name, week: cursor)
            }
            cursor += 1
        }
        return nil
    }

    /// Clamp the stored program week. Calendar rollover advances it on Monday.
    static func currentWeek(_ program: Program, from week: Int, logs: [String: SessionLog], _ profile: Profile) -> Int {
        _ = (logs, profile)
        return min(max(1, week), max(1, program.weeks))
    }

    /// Whole Monday–Sunday weeks from `anchor` to `today`. Negative spans count as zero.
    static func calendarWeeksElapsed(anchor: String, today: String) -> Int {
        let start = BodyStats.date(mondayString(containing: BodyStats.date(resolvedAnchor(anchor, today: BodyStats.date(today)))))
        let end = BodyStats.date(mondayString(containing: BodyStats.date(today)))
        let days = Calendar(identifier: .gregorian).dateComponents([.day], from: start, to: end).day ?? 0
        return max(0, days / 7)
    }

    /// Advance the program week when the real calendar week rolls over on Monday.
    static func rolledWeek(from week: Int, anchor: String, today: String, maxWeeks: Int) -> (week: Int, anchor: String) {
        let monday = mondayString(containing: BodyStats.date(today))
        let elapsed = calendarWeeksElapsed(anchor: anchor, today: today)
        let nextWeek = min(max(1, maxWeeks), max(1, week) + elapsed)
        return (nextWeek, monday)
    }

    static func orderKey(_ programId: String, _ slot: Int) -> String { "\(programId):\(slot)" }

    /// Saved lift order for a session. Unknown ids are dropped and new lifts stay at the end.
    /// Superset partners stay next to each other, with A before B.
    static func orderedExercises(_ day: TrainingDay, _ ids: [String]?) -> [Exercise] {
        guard let ids, !ids.isEmpty else { return keepSupersetsTogether(day.exercises) }
        var remaining = day.exercises
        var result: [Exercise] = []
        for id in ids {
            if let index = remaining.firstIndex(where: { $0.id == id }) {
                result.append(remaining.remove(at: index))
            }
        }
        result.append(contentsOf: remaining)
        return keepSupersetsTogether(result)
    }

    struct SessionLift: Hashable, Identifiable {
        var exercise: Exercise
        /// Index in the flattened session list, used by set logging and the rest timer.
        var exerciseIndex: Int
        /// `1`, `2A`, or `2B`.
        var label: String
        var id: String { exercise.id }
    }

    /// One numbered slot in a session. A standalone lift is one slot; a superset is one slot with A and B.
    struct SessionSlot: Hashable, Identifiable {
        var number: Int
        var lifts: [SessionLift]
        var id: String { lifts.map(\.id).joined(separator: "+") }
        var isSuperset: Bool { lifts.count > 1 }
    }

    /// Groups a session into numbered slots (`1`, `2A`/`2B`, `3`).
    static func sessionSlots(_ exercises: [Exercise]) -> [SessionSlot] {
        let grouped = keepSupersetsTogether(exercises)
        var slots: [SessionSlot] = []
        var index = 0
        var number = 1
        while index < grouped.count {
            let current = grouped[index]
            if let groupId = current.supersetId, !groupId.isEmpty,
               index + 1 < grouped.count,
               grouped[index + 1].supersetId == groupId {
                let first = SessionLift(exercise: grouped[index], exerciseIndex: index, label: "\(number)A")
                let second = SessionLift(exercise: grouped[index + 1], exerciseIndex: index + 1, label: "\(number)B")
                slots.append(SessionSlot(number: number, lifts: [first, second]))
                index += 2
            } else {
                slots.append(SessionSlot(number: number, lifts: [
                    SessionLift(exercise: current, exerciseIndex: index, label: "\(number)")
                ]))
                index += 1
            }
            number += 1
        }
        return slots
    }

    /// Slot labels for the program builder, one pair per draft lift.
    static func draftSlotLabels(_ exercises: [DraftExercise]) -> [(a: String, b: String?)] {
        exercises.enumerated().map { index, exercise in
            let number = index + 1
            if exercise.isSupersetOn { return ("\(number)A", "\(number)B") }
            return ("\(number)", nil)
        }
    }

    /// Tester-style preview: `3×8`, then `2A` / `2B` names.
    static func sessionPreviewLines(_ exercises: [Exercise]) -> [String] {
        sessionSlots(exercises).flatMap { slot -> [String] in
            if slot.isSuperset, let lead = slot.lifts.first {
                var lines = ["\(lead.exercise.sets)×\(lead.exercise.reps)"]
                lines.append(contentsOf: slot.lifts.map { "\($0.label) \($0.exercise.name)" })
                return lines
            }
            guard let lift = slot.lifts.first else { return [] }
            return ["\(lift.label) \(lift.exercise.name)"]
        }
    }

    /// Compact names for a week row, keeping `2A` / `2B` when a slot is a superset.
    static func sessionNameSummary(_ exercises: [Exercise], limit: Int = 3) -> String {
        let names = sessionSlots(exercises).flatMap { slot in
            slot.lifts.map { "\($0.label) \($0.exercise.name)" }
        }
        return names.prefix(limit).joined(separator: ", ")
    }

    /// Moves a whole slot, so a superset pair stays together.
    static func moveSessionSlot(_ exercises: [Exercise], slotIndex: Int, delta: Int) -> [Exercise] {
        var slots = sessionSlots(exercises)
        let other = slotIndex + delta
        guard slots.indices.contains(slotIndex), slots.indices.contains(other) else { return keepSupersetsTogether(exercises) }
        slots.swapAt(slotIndex, other)
        return slots.flatMap { $0.lifts.map(\.exercise) }
    }

    /// Pulls each B movement next to its A, and puts A first.
    static func keepSupersetsTogether(_ exercises: [Exercise]) -> [Exercise] {
        var remaining = exercises
        var result: [Exercise] = []
        while !remaining.isEmpty {
            var next = remaining.removeFirst()
            guard let groupId = next.supersetId, !groupId.isEmpty,
                  let partnerIndex = remaining.firstIndex(where: { $0.supersetId == groupId }) else {
                result.append(next)
                continue
            }
            var partner = remaining.remove(at: partnerIndex)
            if supersetRank(partner) < supersetRank(next) {
                swap(&next, &partner)
            }
            result.append(next)
            result.append(partner)
        }
        return result
    }

    private static func supersetRank(_ exercise: Exercise) -> Int {
        (exercise.supersetRole ?? "").uppercased() == "B" ? 1 : 0
    }

    static func nextTrainingWeekday(_ program: Program, from weekday: Int, _ profile: Profile) -> Int {
        for step in 1...7 {
            let index = (weekday + step) % 7
            if let day = trainingDay(program, weekday: index, profile), !day.exercises.isEmpty { return index }
        }
        return weekday
    }

    struct UpcomingSession: Equatable {
        var weekday: Int
        var slot: Int
        var name: String
        var week: Int = 1
    }

    static let restDayTrainingNote = "Today is a rest day. Move this rest day in your training week to train today."
    static let laterSessionNote = "This session opens on its scheduled day."

    /// Monday of the calendar week that contains `date`, as yyyy-MM-dd.
    static func mondayString(containing date: Date = Date()) -> String {
        let weekday = weekdayIndex(date)
        let monday = Calendar(identifier: .gregorian).date(byAdding: .day, value: -weekday, to: date) ?? date
        return BodyStats.dateStr(monday)
    }

    static func dayAfter(_ day: String) -> String {
        let next = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: BodyStats.date(day)) ?? BodyStats.date(day)
        return BodyStats.dateStr(next)
    }

    /// First date on or after `anchor` that falls on this session's weekday.
    static func sessionDueDate(weekday: Int, anchor: String) -> String {
        let start = BodyStats.date(anchor)
        let startWeekday = weekdayIndex(start)
        let delta = (weekday - startWeekday + 7) % 7
        let due = Calendar(identifier: .gregorian).date(byAdding: .day, value: delta, to: start) ?? start
        return BodyStats.dateStr(due)
    }

    /// A session opens on its due date and stays open after that until it is logged.
    static func sessionIsOpen(weekday: Int, anchor: String, today: String) -> Bool {
        today >= sessionDueDate(weekday: weekday, anchor: anchor)
    }

    static func resolvedAnchor(_ anchor: String, today: Date = Date()) -> String {
        anchor.isEmpty ? mondayString(containing: today) : anchor
    }

    /// The next unfinished session. Rest-day previews use this, so a skipped day does not skip a session.
    static func nextWorkout(_ program: Program, from weekday: Int, _ profile: Profile, week: Int = 1, logs: [String: SessionLog] = [:]) -> UpcomingSession? {
        _ = weekday
        return nextSession(program, week: week, logs: logs, profile)
    }

    /// Set logging stays off while the day on the calendar today has no lifts.
    static func canLogSession(_ program: Program, today: Int, _ profile: Profile) -> Bool {
        trainingDay(program, weekday: today, profile)?.exercises.isEmpty == false
    }

    /// Today's calendar session, or a later preview / rest-day card. Missed earlier
    /// weekdays stay on This week and never replace today's slot.
    enum TodayFocus: Equatable {
        case rest(preview: UpcomingSession?)
        case session(UpcomingSession, loggable: Bool)
        case preview(UpcomingSession)
        case complete
    }

    static func calendarSession(_ program: Program, weekday: Int, week: Int, _ profile: Profile) -> UpcomingSession? {
        guard let slot = trainingSlot(program, weekday: weekday, profile), program.days.indices.contains(slot) else { return nil }
        return UpcomingSession(weekday: weekday, slot: slot, name: program.days[slot].name, week: week)
    }

    static func todayFocus(_ program: Program, weekday: Int, week: Int, logs: [String: SessionLog], _ profile: Profile, anchor: String = "", on day: String = "") -> TodayFocus {
        let todayString = day.isEmpty ? BodyStats.todayStr() : day
        guard let current = calendarSession(program, weekday: weekday, week: week, profile) else { return .complete }
        let training = program.days.indices.contains(current.slot) && !program.days[current.slot].exercises.isEmpty
        if !training {
            return .rest(preview: nextSession(program, week: week, logs: logs, profile))
        }
        if logs[sessionKey(program.id, week, current.slot)]?.completed != true {
            let loggable = canLog(program, today: weekday, week: week, slot: current.slot, logs: logs, profile, anchor: anchor, on: todayString)
            return .session(current, loggable: loggable)
        }
        if weekday < 6 {
            for later in (weekday + 1)...6 {
                guard let upcoming = calendarSession(program, weekday: later, week: week, profile),
                      program.days.indices.contains(upcoming.slot),
                      !program.days[upcoming.slot].exercises.isEmpty else { continue }
                return .preview(upcoming)
            }
        }
        return .complete
    }

    /// Today's mapped workout is loggable on its calendar day. Earlier weekdays stay
    /// loggable for catch-up. Future weekdays stay closed. A finished session can be reopened.
    static func canLog(_ program: Program, today: Int, week: Int, slot: Int, logs: [String: SessionLog], _ profile: Profile, anchor: String = "", on day: String = "") -> Bool {
        guard program.days.indices.contains(slot), !program.days[slot].exercises.isEmpty else { return false }
        if logs[sessionKey(program.id, week, slot)]?.completed == true { return true }
        let sessionWeekday = profile.weekSchedule.normalized().weekday(forProgramDay: slot)
        let todayString = day.isEmpty ? BodyStats.todayStr() : day
        guard sessionIsOpen(weekday: sessionWeekday, anchor: resolvedAnchor(anchor, today: BodyStats.date(todayString)), today: todayString) else { return false }
        if sessionWeekday == today {
            return canLogSession(program, today: today, profile)
        }
        return sessionWeekday < today
    }

    static func plannedProtein(_ program: Program, _ profile: Profile, _ dayIndex: Int) -> Int {
        guard dayIndex < program.days.count else { return 0 }
        return program.days[dayIndex].meals.reduce(0) { $0 + recipeForMeal($1, profile, extras: program.extraRecipes).protein }
    }

    // MARK: Feed

    /// Comments shown on a post: the copy stored on the post, plus local extras
    /// that have not landed on that copy yet. Optimistic social comments used to
    /// keep a different id than the Supabase row, so a naive concatenate doubled
    /// every submitted comment after refresh.
    static func allComments(_ post: FeedPost, _ state: AppState) -> [Comment] {
        post.comments + leftoverExtraComments(posted: post.comments, extras: state.extraComments[post.id] ?? [])
    }

    /// Local extras that are not already represented on the post. Matching is
    /// by id first, then 1:1 by author/text/reply for older optimistic copies
    /// whose ids never matched the server row.
    static func leftoverExtraComments(posted: [Comment], extras: [Comment]) -> [Comment] {
        var unmatched = posted
        var leftover: [Comment] = []
        for extra in extras {
            if let index = unmatched.firstIndex(where: { commentsRepresentSame($0, extra) }) {
                unmatched.remove(at: index)
            } else {
                leftover.append(extra)
            }
        }
        return leftover
    }

    static func commentsRepresentSame(_ posted: Comment, _ extra: Comment) -> Bool {
        if posted.id == extra.id { return true }
        return extra.authorId == "me"
            && posted.authorId == "me"
            && posted.text == extra.text
            && posted.replyTo == extra.replyTo
    }

    static func feedFor(_ state: AppState, _ programId: String) -> [FeedPost] {
        let draft = draftById(state, programId)
        let sample = draft?.published == true ? creatorSamplePosts(programId, draft!.title, draft) : []
        let merged = state.userPosts.filter { $0.programId == programId } + sample + Catalog.posts.filter { $0.programId == programId }
        let visible = merged.filter { !state.hiddenPostIds.contains($0.id) && !SafetyFilter.isBlocked($0.authorId, blocked: state.blockedAuthorIds) }
        // Stable sort: pinned first, original order otherwise.
        return visible.enumerated().sorted { a, b in
            let pa = a.element.pinned == true, pb = b.element.pinned == true
            return pa != pb ? pa : a.offset < b.offset
        }.map { $0.element }
    }

    static func findPost(_ state: AppState, _ id: String) -> FeedPost? {
        if let own = state.userPosts.first(where: { $0.id == id }) ?? Catalog.posts.first(where: { $0.id == id }) { return own }
        guard id.hasPrefix("cs:") else { return nil }
        let programId = id.split(separator: ":").dropFirst().first.map(String.init) ?? ""
        let draft = draftById(state, programId)
        return creatorSamplePosts(programId, draft?.title ?? "", draft).first { $0.id == id }
    }
}
