import SwiftUI

private let REST_OPTIONS = [45, 60, 75, 90, 120, 150, 180, 240]

struct StudioView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var programId: String
    @State private var sessionIndex = 0
    @State private var libraryOpen = false
    @State private var mealPick: MealPick?
    @State private var confirmDelete = false

    struct MealPick: Identifiable, Hashable { var day: Int; var slot: Int; var id: String { "\(day)-\(slot)" } }

    var body: some View {
        Group {
            if let draft = Logic.draftById(store.state, programId) {
                builder(draft)
            } else {
                Screen { EmptyStateView(title: "Program not found", message: "It may have been deleted.") }
            }
        }
        .navigationTitle("Program builder")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func patch(_ update: (inout CreatorDraft) -> Void) { store.updateDraft(programId, update) }

    private func text(_ key: WritableKeyPath<CreatorDraft, String>) -> Binding<String> {
        Binding(get: { Logic.draftById(store.state, programId)?[keyPath: key] ?? "" }, set: { value in patch { $0[keyPath: key] = value } })
    }

    @ViewBuilder private func builder(_ draft: CreatorDraft) -> some View {
        let creatorGoals = store.state.creator.goals.isEmpty ? SampleData.shared.specialties.map(\.id) : store.state.creator.goals
        let index = min(sessionIndex, max(0, draft.sessions.count - 1))
        Screen {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.published ? "Published" : "Draft").font(.system(size: 15, weight: .bold)).foregroundStyle(draft.published ? theme.accent2 : theme.muted)
                    Text(draft.published ? "Live in Discover on this phone." : "Only you can see it.").font(.system(size: 13)).foregroundStyle(theme.faint)
                }
                Spacer()
                Toggle("Published", isOn: Binding(get: { draft.published }, set: { on in patch { $0.published = on } })).labelsHidden().tint(theme.accent)
            }
            .card(padding: 14)

            SectionHead("Basics")
            LabeledField(label: "Title", placeholder: "Name your program", text: text(\.title)).accessibilityIdentifier("programTitle")
            LabeledField(label: "Tagline", placeholder: "One line on what it does", text: text(\.tagline))
            LabeledField(label: "Description", placeholder: "Who it’s for and how the weeks go", text: text(\.description), axis: .vertical)
            Kicker("Goals this program targets")
            FlowLayout {
                ForEach(creatorGoals, id: \.self) { goal in
                    let on = draft.tags.contains(goal)
                    Chip(label: specialtyLabel(goal), on: on) {
                        patch { d in
                            if on { d.tags.removeAll { $0 == goal } } else { d.tags.append(goal) }
                            d.goal = goalFromTags(d.tags, fallback: d.goal)
                        }
                    }
                }
            }
            Kicker("Level")
            SegmentedPills(options: Level.allCases.map { ($0, $0.label) }, selection: Binding(get: { draft.level }, set: { v in patch { $0.level = v } }), mini: true)
            Kicker("Equipment")
            SegmentedPills(options: Equipment.allCases.map { ($0, $0.label) }, selection: Binding(get: { draft.equipment }, set: { v in patch { $0.equipment = v } }), mini: true)
            HStack(spacing: 12) {
                numberStepper("Weeks", value: draft.weeks, range: 1...16) { v in patch { $0.weeks = v } }
                numberStepper("Days per week", value: draft.daysPerWeek, range: 1...7) { v in patch { $0.daysPerWeek = v } }
            }

            SectionHead("Training", trailing: "\(draft.sessions.count) session\(draft.sessions.count == 1 ? "" : "s")")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(draft.sessions.enumerated()), id: \.element.id) { i, session in
                        Chip(label: session.name.isEmpty ? "Day \(i + 1)" : session.name, on: i == index) { sessionIndex = i }
                    }
                    Button { patch { $0.sessions.append(blankSession(name: "Day \($0.sessions.count + 1)", focus: "")) }; sessionIndex = draft.sessions.count } label: {
                        Label("Session", systemImage: "plus")
                    }
                    .buttonStyle(.ghostSmall)
                    .accessibilityIdentifier("addSession")
                }
            }
            if index < draft.sessions.count {
                sessionEditor(draft.sessions[index], index: index, count: draft.sessions.count)
            }

            SectionHead("Meals")
            Fine("A 7-day plan from the recipe library. Tap a meal to swap it.")
            ForEach(0..<7, id: \.self) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Text(WEEKDAYS[day]).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.gold)
                    ForEach(0..<4, id: \.self) { slot in
                        let id = day < draft.mealPlan.count && slot < draft.mealPlan[day].count ? draft.mealPlan[day][slot] : ""
                        Button { mealPick = MealPick(day: day, slot: slot) } label: {
                            HStack {
                                Text(SLOT_NAMES[slot]).font(.system(size: 13)).foregroundStyle(theme.muted).frame(width: 74, alignment: .leading)
                                Text(Catalog.recipe(id)?.name ?? "Pick a recipe").foregroundStyle(theme.ink).font(.system(size: 15))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(theme.faint)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 12)
            }
            LabeledField(label: "Meal-prep notes", placeholder: "e.g. Sunday: cook the stew and a tray of chicken", text: text(\.mealPrep), axis: .vertical)

            SectionHead("Your recipe")
            LabeledField(label: "Recipe name", placeholder: "Your signature meal", text: text(\.recipeName))
            HStack(spacing: 12) {
                numberStepper("Minutes", value: draft.recipeMinutes, range: 5...180, step: 5) { v in patch { $0.recipeMinutes = v } }
                numberStepper("Servings", value: draft.recipeServings, range: 1...12) { v in patch { $0.recipeServings = v } }
            }
            LabeledField(label: "Ingredients (one per line)", placeholder: "1.5 lb chicken breast", text: text(\.recipeIngredients), axis: .vertical)
            LabeledField(label: "Steps (one per line)", placeholder: "Heat the oven to 425°F.", text: text(\.recipeSteps), axis: .vertical)

            SectionHead("Price")
            let split = Logic.payoutSplit(draft.price)
            HStack(spacing: 10) {
                Chip(label: "Free", on: draft.price == 0) { patch { $0.price = 0 } }
                Chip(label: "Paid", on: draft.price > 0) { patch { if $0.price == 0 { $0.price = 39 } } }
            }
            if draft.price > 0 {
                LabeledField(label: "Price (USD)", placeholder: "39", text: Binding(get: { Logic.trimNumber(draft.price) }, set: { raw in
                    let value = Double(raw.filter { $0.isNumber || $0 == "." }) ?? 1
                    patch { $0.price = min(500, max(1, value)) }
                }), keyboard: .decimalPad, suffix: "$")
                Fine("You receive \(Logic.usd(split.creator)) per sale after the 20% fee (\(Logic.usd(split.fee))).")
                ToggleRow(label: "Free preview of week 1", on: Binding(get: { draft.freePreview }, set: { v in patch { $0.freePreview = v } }))
                LabeledField(label: "Discount code (optional)", placeholder: "e.g. LAUNCH20", text: Binding(get: { draft.discountCode }, set: { v in patch { $0.discountCode = v.uppercased() } }))
            }

            Button(draft.published ? "Save and keep live" : "Publish to Discover") {
                patch { $0.published = true }
                store.notify("\(draft.title.isEmpty ? "Untitled program" : draft.title) is live in Discover.")
            }
            .buttonStyle(.primaryFull)
            .accessibilityIdentifier("publish")
            Button("Preview as a lifter") { router.push(.program(programId)) }.buttonStyle(.ghostFull)
            if programId != DRAFT_ID {
                Button("Delete program") { confirmDelete = true }.buttonStyle(.dangerFull)
            }
        }
        .sheet(isPresented: $libraryOpen) {
            LibrarySheet { item in
                patch { d in
                    guard index < d.sessions.count else { return }
                    d.sessions[index].exercises.append(DraftExercise(id: Logic.uid("ex"), name: item.name, cue: item.cue, sets: item.sets, reps: item.reps, restSec: item.restSec, note: nil))
                }
                libraryOpen = false
            }
        }
        .sheet(item: $mealPick) { pick in
            MealPickerSheet(title: "\(WEEKDAY_SHORT[pick.day]) · \(SLOT_NAMES[pick.slot])") { recipeId in
                patch { d in
                    if d.mealPlan.count != 7 { d.mealPlan = defaultMealPlan() }
                    d.mealPlan[pick.day][pick.slot] = recipeId
                }
                mealPick = nil
            }
        }
        .confirmationDialog("Delete this program?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.deleteProgram(programId)
                store.notify("Program deleted.")
                router.pop()
            }
        } message: { Text("It disappears from Discover and your studio on this phone.") }
    }

    @ViewBuilder private func sessionEditor(_ session: DraftSession, index: Int, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledField(label: "Session name", placeholder: "Day \(index + 1)", text: Binding(get: { session.name }, set: { v in patch { if index < $0.sessions.count { $0.sessions[index].name = v } } }))
            LabeledField(label: "Focus", placeholder: "e.g. Squat, bench, row.", text: Binding(get: { session.focus }, set: { v in patch { if index < $0.sessions.count { $0.sessions[index].focus = v } } }))
            ForEach(Array(session.exercises.enumerated()), id: \.element.id) { i, exercise in
                exerciseEditor(exercise, sessionIndex: index, index: i, count: session.exercises.count)
            }
            if session.exercises.isEmpty { EmptyStateView(title: "No lifts yet", message: "Add one from the library or write your own.") }
            HStack(spacing: 8) {
                Button("From library") { libraryOpen = true }.buttonStyle(.ghostSmall)
                Button("Custom lift") {
                    patch { d in
                        guard index < d.sessions.count else { return }
                        d.sessions[index].exercises.append(DraftExercise(id: Logic.uid("ex"), name: "New lift", cue: "", sets: 3, reps: "8–10", restSec: 90, note: nil))
                    }
                }
                .buttonStyle(.ghostSmall)
                Spacer()
                if count > 1 {
                    Button("Remove session") {
                        patch { d in if index < d.sessions.count { d.sessions.remove(at: index) } }
                        sessionIndex = max(0, index - 1)
                    }
                    .buttonStyle(GhostButtonStyle(small: true, danger: true))
                }
            }
        }
        .card()
    }

    private func exerciseEditor(_ exercise: DraftExercise, sessionIndex s: Int, index i: Int, count: Int) -> some View {
        func edit(_ update: @escaping (inout DraftExercise) -> Void) {
            patch { d in
                guard s < d.sessions.count, i < d.sessions[s].exercises.count else { return }
                update(&d.sessions[s].exercises[i])
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Lift name", text: Binding(get: { exercise.name }, set: { v in edit { $0.name = v } }))
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                Button { patch { d in if i > 0 { d.sessions[s].exercises.swapAt(i, i - 1) } } } label: { Image(systemName: "arrow.up") }.disabled(i == 0).accessibilityLabel("Move up")
                Button { patch { d in if i < count - 1 { d.sessions[s].exercises.swapAt(i, i + 1) } } } label: { Image(systemName: "arrow.down") }.disabled(i == count - 1).accessibilityLabel("Move down")
                Button { patch { d in d.sessions[s].exercises.remove(at: i) } } label: { Image(systemName: "trash") }.accessibilityLabel("Remove lift")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.muted)
            TextField("Short form cue", text: Binding(get: { exercise.cue }, set: { v in edit { $0.cue = v } }))
                .font(.system(size: 14)).foregroundStyle(theme.muted)
            HStack(spacing: 10) {
                Stepper("\(exercise.sets) sets", value: Binding(get: { exercise.sets }, set: { v in edit { $0.sets = v } }), in: 1...10)
                    .font(.system(size: 14)).foregroundStyle(theme.ink)
            }
            HStack(spacing: 10) {
                TextField("Reps", text: Binding(get: { exercise.reps }, set: { v in edit { $0.reps = v } }))
                    .font(.system(size: 14)).foregroundStyle(theme.ink)
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.bgDeep))
                Picker("Rest", selection: Binding(get: { exercise.restSec }, set: { v in edit { $0.restSec = v } })) {
                    ForEach(REST_OPTIONS, id: \.self) { Text("Rest \(Logic.formatRest($0))").tag($0) }
                }
                .tint(theme.accent2)
            }
            TextField("Target weight or effort, e.g. RPE 8", text: Binding(get: { exercise.note ?? "" }, set: { v in edit { $0.note = v } }))
                .font(.system(size: 14)).foregroundStyle(theme.muted)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.bgDeep.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }

    private func numberStepper(_ label: String, value: Int, range: ClosedRange<Int>, step: Int = 1, onChange: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Kicker(label)
            HStack {
                Button { onChange(max(range.lowerBound, value - step)) } label: { Image(systemName: "minus") }.buttonStyle(.plain)
                Spacer()
                Text("\(value)").font(Fonts.display(20)).foregroundStyle(theme.ink)
                Spacer()
                Button { onChange(min(range.upperBound, value + step)) } label: { Image(systemName: "plus") }.buttonStyle(.plain)
            }
            .foregroundStyle(theme.accent2)
            .padding(.horizontal, 14).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(theme.bgDeep))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct LibrarySheet: View {
    @Environment(\.theme) private var theme
    var onPick: (LibraryExercise) -> Void
    var body: some View {
        NavigationStack {
            List(SampleData.shared.exerciseLibrary, id: \.name) { item in
                Button { onPick(item) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).foregroundStyle(theme.ink)
                        Text("\(item.sets) × \(item.reps) · rest \(Logic.formatRest(item.restSec))").font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                }
                .listRowBackground(theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("Exercise library")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct MealPickerSheet: View {
    @Environment(\.theme) private var theme
    var title: String
    var onPick: (String) -> Void
    var body: some View {
        NavigationStack {
            List(Catalog.recipes) { recipe in
                Button { onPick(recipe.id) } label: {
                    HStack(spacing: 12) {
                        PlateView(colors: recipe.plate, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipe.name).foregroundStyle(theme.ink)
                            Text("\(recipe.protein)g protein · \(recipe.minutes) min").font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                    }
                }
                .listRowBackground(theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
