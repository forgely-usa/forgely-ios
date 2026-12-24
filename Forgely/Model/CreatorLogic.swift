import Foundation

// Port of creatorData.ts, creatorStats.ts and the draft helpers in data.ts.

func blankSession(name: String = "Day 1", focus: String = "") -> DraftSession {
    DraftSession(id: Logic.uid("sess"), name: name, focus: focus, exercises: [])
}

func blankDraft() -> CreatorDraft {
    var draft = CreatorDraft()
    draft.sessions = [blankSession(name: "Day 1", focus: "The first session.")]
    draft.mealPlan = []
    draft.customMeals = []
    draft.price = 0
    return draft
}

func blankMeal() -> DraftMeal { DraftMeal(id: Logic.uid("meal")) }

/// Turns a saved recipe-id grid into editable meals. Used only so an older draft can be edited without losing it.
func importedMeals(from plan: [[String]]) -> [DraftMeal] {
    var order: [String] = []
    var days: [String: Set<Int>] = [:]
    for (day, slots) in plan.enumerated() {
        for id in slots where Catalog.recipe(id) != nil {
            if days[id] == nil { order.append(id) }
            days[id, default: []].insert(day)
        }
    }
    return order.map { id in
        let recipe = Catalog.recipe(id)!
        let listed = (days[id] ?? []).sorted()
        let every = listed.count >= 7
        let lines = recipe.ingredients.map { "\(Logic.formatQty($0.amount, $0.unit)) \($0.name)" }
        return DraftMeal(id: "legacy-\(id)", name: recipe.name, calories: recipe.calories, protein: recipe.protein, carbs: recipe.carbs, fat: recipe.fat, ingredients: lines.joined(separator: "\n"), notes: recipe.blurb, everyDay: every, days: every ? [] : listed)
    }
}

func seedDraft() -> CreatorDraft { SampleData.shared.seedDraft }

func specialtyLabel(_ id: String) -> String { SampleData.shared.specialties.first { $0.id == id }?.label ?? id }

func goalFromTags(_ tags: [String], fallback: Goal = .muscle) -> Goal {
    for tag in tags {
        if tag == "muscle" { return .muscle }
        if tag == "strength" { return .strength }
        if tag == "fat-loss" { return .fat }
    }
    return fallback
}

func handleFrom(_ name: String) -> String {
    var slug = ""
    var lastDot = false
    for ch in name.lowercased() {
        if ch.isASCII && (ch.isLetter || ch.isNumber) {
            slug.append(ch)
            lastDot = false
        } else if !lastDot {
            slug.append(".")
            lastDot = true
        }
    }
    while slug.hasPrefix(".") { slug.removeFirst() }
    while slug.hasSuffix(".") { slug.removeLast() }
    return slug.isEmpty ? "@yourhandle" : "@\(slug)"
}

func normalizeHandle(_ raw: String) -> String {
    let body = raw.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") }
    return body.isEmpty ? "" : "@" + body
}

func hashOf(_ text: String) -> UInt32 {
    var h: UInt32 = 7
    for unit in text.utf16 { h = h &* 33 &+ UInt32(unit) }
    return h
}

private let COVERS: [CoverColors] = [
    CoverColors(from: "#0f766e", to: "#0b1f22"),
    CoverColors(from: "#4338ca", to: "#141226"),
    CoverColors(from: "#a16207", to: "#1f170a"),
    CoverColors(from: "#be185d", to: "#220f1a"),
    CoverColors(from: "#1d4ed8", to: "#0c1626"),
]

func coverFor(_ id: String) -> CoverColors {
    if id == DRAFT_ID { return CoverColors(from: "#9a3412", to: "#24120d") }
    var h: UInt32 = 0
    for unit in id.utf16 { h = h &* 31 &+ UInt32(unit) }
    return COVERS[Int(h % UInt32(COVERS.count))]
}

func programIncludes(_ weeks: Int, hasMeals: Bool) -> [String] {
    var lines = ["\(weeks) weeks of training"]
    if hasMeals {
        lines.append("Meals on the days the creator added them")
        lines.append("A shopping list from those meals")
    }
    lines.append("The feed of everyone on this program")
    return lines
}

func recipe(from meal: DraftMeal) -> Recipe {
    let lines = meal.ingredients.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let ingredients = lines.enumerated().map { index, line in
        Ingredient(id: "\(meal.id)-\(index)", name: line, amount: 1, unit: "count", aisle: "Other")
    }
    let note = meal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    return Recipe(id: meal.id, name: meal.name, blurb: note, minutes: 0, servings: 1, calories: meal.calories ?? 0, protein: meal.protein ?? 0, allergens: [], plate: ["#c4a484", "#8d9a6a", "#e6d3a3"], ingredients: ingredients, steps: note.isEmpty ? [] : [note], carbs: meal.carbs, fat: meal.fat)
}

func visibleMeals(_ meals: [DraftMeal]) -> [DraftMeal] {
    meals.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

func meals(on day: Int, _ meals: [DraftMeal]) -> [DraftMeal] {
    visibleMeals(meals).filter { $0.everyDay || $0.days.contains(day) }
}

func draftToProgram(_ id: String, _ draft: CreatorDraft, _ authorName: String, priced: Bool = true) -> Program {
    let trainDays = SampleData.shared.trainDays[String(min(7, max(1, draft.daysPerWeek)))] ?? [0, 2, 4]
    let sessions = draft.sessions.filter { !$0.exercises.isEmpty }
    let custom = draft.customMeals
    let publishedMeals = custom.map(visibleMeals) ?? []
    let extras = custom == nil ? nil : publishedMeals.map(recipe(from:))
    let days: [TrainingDay] = (0..<7).map { index in
        let meals = mealsForDay(index, draft: draft, programId: id, custom: publishedMeals)
        let order = trainDays.firstIndex(of: index)
        if let order, !sessions.isEmpty {
            let session = sessions[order % sessions.count]
            let built = session.exercises.flatMap { exercise -> [Exercise] in
                let note = exercise.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let cue = note.isEmpty ? exercise.cue : "\(exercise.cue) \(note)".trimmingCharacters(in: .whitespaces)
                let primary = Exercise(id: exercise.id, name: exercise.name, cue: cue, sets: max(1, exercise.sets), reps: exercise.reps, restSec: exercise.restSec, last: nil)
                guard exercise.hasPartner else { return [primary] }
                let groupId = "\(exercise.id):ss"
                var lead = primary
                lead.supersetId = groupId
                lead.supersetRole = "A"
                let partnerCue = (exercise.partnerCue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let partner = Exercise(
                    id: exercise.resolvedPartnerId,
                    name: (exercise.partnerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    cue: partnerCue,
                    sets: max(1, exercise.sets),
                    reps: exercise.resolvedPartnerReps,
                    restSec: exercise.restSec,
                    last: nil,
                    supersetId: groupId,
                    supersetRole: "B"
                )
                return [lead, partner]
            }
            return TrainingDay(name: session.name.isEmpty ? "Day \(order + 1)" : session.name, focus: session.focus.isEmpty ? "Today’s session." : session.focus, minutes: max(30, built.count * 12), rest: nil, exercises: built, meals: meals)
        }
        let prep = draft.mealPrep.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").first ?? ""
        let focus: String
        if index == 6 && !prep.isEmpty { focus = prep }
        else if order != nil { focus = meals.isEmpty ? "Session not built yet." : "Session not built yet. Meals are on the plan." }
        else { focus = meals.isEmpty ? "Recovery." : "Recovery. Meals stay on plan." }
        return TrainingDay(name: "Rest", focus: focus, minutes: 0, rest: true, exercises: [], meals: meals)
    }
    let hasMeals = days.contains { !$0.meals.isEmpty }
    let title = draft.title.trimmingCharacters(in: .whitespaces)
    let tagline = draft.tagline.trimmingCharacters(in: .whitespaces)
    let description = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
    let author = authorName.isEmpty ? "you" : authorName
    let price = priced ? max(0, draft.price) : 0
    return Program(id: id, title: title.isEmpty ? "Untitled program" : title,
                   tagline: tagline.isEmpty ? "A draft from \(author)." : tagline,
                   description: description.isEmpty ? "\(authorName.isEmpty ? "You" : authorName) is still building this program." : description,
                   creatorId: "me", goal: draft.goal, level: draft.level, weeks: draft.weeks, daysPerWeek: draft.daysPerWeek,
                   equipment: draft.equipment, price: price, includes: programIncludes(draft.weeks, hasMeals: hasMeals), cover: coverFor(id),
                   days: days, tags: draft.tags, mealPrep: draft.mealPrep.isEmpty ? nil : draft.mealPrep, freePreview: draft.freePreview, extraRecipes: extras)
}

private func mealsForDay(_ index: Int, draft: CreatorDraft, programId: String, custom: [DraftMeal]) -> [MealSlot] {
    if draft.customMeals != nil {
        return meals(on: index, custom).map { meal in
            MealSlot(id: "\(programId)-\(index)-\(meal.id)", slot: "Meal", recipeId: meal.id, swaps: nil)
        }
    }
    let picks = index < draft.mealPlan.count ? draft.mealPlan[index] : []
    let slotKeys = ["b", "l", "d", "s"]
    return picks.enumerated().compactMap { slotIndex, wanted in
        guard Catalog.recipe(wanted) != nil else { return nil }
        let name = slotIndex < SLOT_NAMES.count ? SLOT_NAMES[slotIndex] : "Meal"
        let key = slotIndex < slotKeys.count ? slotKeys[slotIndex] : "m\(slotIndex)"
        return MealSlot(id: "\(programId)-\(index)-\(key)", slot: name, recipeId: wanted, swaps: nil)
    }
}

func creatorSamplePosts(_ programId: String, _ title: String, _ draft: CreatorDraft?) -> [FeedPost] {
    let h = Int(hashOf(programId))
    func id(_ n: Int) -> String { "cs:\(programId):\(n)" }
    let trimmed = title.trimmingCharacters(in: .whitespaces)
    let name = trimmed.isEmpty ? "your program" : trimmed
    let week = draft.map { min($0.weeks, 2) } ?? 2
    return [
        FeedPost(id: id(1), programId: programId, authorId: "riley", kind: "workout", pinned: nil, time: "3h",
                 text: "Week \(week) is in for \(name). The first sets felt almost too easy, so I left a rep in the tank like the note said.",
                 kudos: 14 + h % 9, stats: [StatPair(label: "Session", value: "Day 1"), StatPair(label: "Sets", value: "14"), StatPair(label: "Volume", value: "9,840 lb")], image: nil,
                 comments: [Comment(id: id(1) + ":c1", authorId: "noor", text: "Is the first week supposed to feel this light?", time: "2h"),
                            Comment(id: id(1) + ":c2", authorId: "casey", text: "Same here. I’m trusting the plan.", time: "1h")]),
        FeedPost(id: id(2), programId: programId, authorId: "harper", kind: "pr", pinned: nil, time: "6h",
                 text: "New squat PR on the top set. Brace and pause did the work.", kudos: 22 + h % 13,
                 stats: [StatPair(label: "Lift", value: "Back squat"), StatPair(label: "Top set", value: "205 lb × 5")], image: nil,
                 comments: [Comment(id: id(2) + ":c1", authorId: "quinn", text: "What was your brace cue on the way down?", time: "4h")]),
        FeedPost(id: id(3), programId: programId, authorId: "blake", kind: "meal", pinned: nil, time: "Yesterday",
                 text: "Sunday prep done. Four bowls, overnight oats, and the grocery list got me out of the store in 20 minutes.", kudos: 9 + h % 7, stats: nil, image: nil,
                 comments: [Comment(id: id(3) + ":c1", authorId: "theo", text: "Do the bowls hold up through Thursday?", time: "20h")]),
        FeedPost(id: id(4), programId: programId, authorId: "mina", kind: "form", pinned: nil, time: "2d",
                 text: "Can someone look at my deadlift setup? It feels like my hips shoot up first.", kudos: 6 + h % 5, stats: nil, image: nil, comments: []),
    ]
}

// MARK: - Creator stats (sample numbers)

struct ProgramStat: Identifiable, Hashable {
    var id: String
    var title: String
    var published: Bool
    var price: Double
    var followers: Int
    var sales: Int
    var gross: Double
    var net: Double
    var completions: Int
    var kudos: Int
    var comments: Int
}

struct CreatorStats: Hashable {
    var programs: [ProgramStat]
    var followers: Int
    var sales: Int
    var gross: Double
    var fee: Double
    var net: Double
    var completions: Int
    var kudos: Int
    var weekly: [Double]
    var paidOut: Double
    var pending: Double
}

private func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }

func programStat(_ id: String, _ draft: CreatorDraft) -> ProgramStat {
    let h = Int(hashOf(id))
    let live = draft.published
    let followers = live ? 70 + h % 170 + (draft.price == 0 ? 90 : 0) : 0
    let sales = live && draft.price > 0 ? Int((Double(followers) * 0.58).rounded()) : 0
    let gross = round2(Double(sales) * draft.price)
    let net = round2(gross * (1 - PLATFORM_FEE))
    let posts = live ? creatorSamplePosts(id, draft.title, draft) : []
    let title = draft.title.trimmingCharacters(in: .whitespaces)
    return ProgramStat(id: id, title: title.isEmpty ? "Untitled program" : title, published: live, price: draft.price, followers: followers,
                       sales: sales, gross: gross, net: net, completions: Int((Double(followers) * 0.34).rounded()),
                       kudos: posts.reduce(0) { $0 + $1.kudos }, comments: posts.reduce(0) { $0 + $1.comments.count })
}

func creatorStats(_ list: [(id: String, draft: CreatorDraft)]) -> CreatorStats {
    let programs = list.map { programStat($0.id, $0.draft) }
    let net = round2(programs.reduce(0) { $0 + $1.net })
    let gross = round2(programs.reduce(0) { $0 + $1.gross })
    let paidOut = round2(net * 0.7)
    return CreatorStats(programs: programs, followers: programs.reduce(0) { $0 + $1.followers }, sales: programs.reduce(0) { $0 + $1.sales },
                        gross: gross, fee: round2(gross - net), net: net, completions: programs.reduce(0) { $0 + $1.completions },
                        kudos: programs.reduce(0) { $0 + $1.kudos }, weekly: [0.09, 0.12, 0.15, 0.18, 0.21, 0.25].map { round2(net * $0) },
                        paidOut: paidOut, pending: round2(net - paidOut))
}

struct SaleRow: Identifiable, Hashable { var id: String; var buyer: String; var program: String; var when: String; var gross: Double; var net: Double }
struct PayoutRow: Identifiable, Hashable { var id: String; var date: String; var amount: Double; var status: String }

private let BUYERS = ["Riley M.", "Noor E.", "Casey N.", "Harper L.", "Quinn A.", "Blake O.", "Mina B.", "Theo M."]
private let WHEN = ["2h ago", "Yesterday", "2d ago", "3d ago", "4d ago", "6d ago", "1w ago", "1w ago"]

func sampleSales(_ stats: CreatorStats) -> [SaleRow] {
    let paid = stats.programs.filter { $0.published && $0.price > 0 }
    if paid.isEmpty { return [] }
    return (0..<8).map { index in
        let stat = paid[index % paid.count]
        return SaleRow(id: "sale-\(index)", buyer: BUYERS[Int((UInt64(index) + UInt64(hashOf(stat.id))) % UInt64(BUYERS.count))], program: stat.title, when: WHEN[index], gross: stat.price, net: round2(stat.price * (1 - PLATFORM_FEE)))
    }
}

func samplePayouts(_ stats: CreatorStats, now: Date = Date()) -> [PayoutRow] {
    if stats.net <= 0 { return [] }
    let cal = Calendar(identifier: .gregorian)
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US")
    f.dateFormat = "MMM d"
    let comps = cal.dateComponents([.year, .month], from: now)
    func firstOf(_ offset: Int) -> String {
        var c = comps
        c.month = (c.month ?? 1) + offset
        c.day = 1
        return f.string(from: cal.date(from: c) ?? now)
    }
    let shares = [0.5, 0.3, 0.2]
    var past = shares.enumerated().map { index, share in PayoutRow(id: "payout-\(index)", date: firstOf(-index), amount: round2(stats.paidOut * share), status: "Paid") }
    let fix = round2(stats.paidOut - past.reduce(0) { $0 + $1.amount })
    past[0].amount = round2(past[0].amount + fix)
    return [PayoutRow(id: "payout-next", date: firstOf(1), amount: stats.pending, status: "Pending")] + past
}
