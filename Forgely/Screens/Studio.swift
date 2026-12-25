import SwiftUI

private let REST_OPTIONS = [45, 60, 75, 90, 120, 150, 180, 240]

struct StudioView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var programId: String
    @State private var sessionIndex = 0
    @State private var libraryOpen = false
    @State private var partnerLibraryId: String?
    @State private var confirmDelete = false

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
        .numberPadDone()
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
                    Text(draft.published ? "Public" : "Private").font(.system(size: 15, weight: .bold)).foregroundStyle(draft.published ? theme.accent2 : theme.muted)
                    Text(draft.published ? "Live on your profile and in Discover." : "Only you can see it.").font(.system(size: 13)).foregroundStyle(theme.faint)
                }
                Spacer()
                Toggle("Public", isOn: Binding(get: { draft.published }, set: { on in
                    if on && !account.allow(.publishProgram) { return }
                    Task { await account.setProgramPublished(on, id: programId) }
                })).labelsHidden().tint(theme.accent)
                .accessibilityLabel(draft.published ? "Unpublish program" : "Publish program")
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
            sessionList(draft, selected: index)
            Button { patch { $0.sessions.append(blankSession(name: "Day \($0.sessions.count + 1)", focus: "")) }; sessionIndex = draft.sessions.count } label: {
                Label("Session", systemImage: "plus")
            }
            .buttonStyle(.ghostSmall)
            .accessibilityIdentifier("addSession")
            if index < draft.sessions.count {
                sessionEditor(draft.sessions[index], index: index)
            }

            mealSection(draft)
            LabeledField(label: "Meal-prep notes (optional)", placeholder: "e.g. Sunday: cook the stew and a tray of chicken", text: text(\.mealPrep), axis: .vertical)

            SectionHead("Price")
            if Logic.isCreator(store.state) {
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
            } else {
                Chip(label: "Free", on: true) {}
                Fine("Anyone can publish a free program to Discover. Become a creator to sell it.")
            }

            Button(publishTitle(draft)) {
                guard account.allow(.publishProgram) else { return }
                let name = draft.title.isEmpty ? "Untitled program" : draft.title
                Task {
                    await account.setProgramPublished(true, id: programId)
                    store.notify("\(name) is live in Discover.")
                }
            }
            .buttonStyle(.primaryFull)
            .accessibilityIdentifier("publish")
            if draft.published {
                Button("Unpublish") {
                    let name = draft.title.isEmpty ? "Untitled program" : draft.title
                    Task {
                        await account.setProgramPublished(false, id: programId)
                        store.notify("\(name) is private again.")
                    }
                }
                .buttonStyle(.ghostFull)
                .accessibilityIdentifier("unpublish")
            }
            Button("Preview as a lifter") { router.push(.program(programId)) }.buttonStyle(.ghostFull)
            if programId != DRAFT_ID {
                Button("Delete program") { confirmDelete = true }.buttonStyle(.dangerFull)
            }
        }
        .sheet(isPresented: $libraryOpen) {
            LibrarySheet { item in
                patch { d in
                    guard index < d.sessions.count else { return }
                    if let partnerLibraryId, let exerciseIndex = d.sessions[index].exercises.firstIndex(where: { $0.id == partnerLibraryId }) {
                        d.sessions[index].exercises[exerciseIndex].partnerName = item.name
                        d.sessions[index].exercises[exerciseIndex].partnerCue = item.cue
                        if (d.sessions[index].exercises[exerciseIndex].partnerReps ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            d.sessions[index].exercises[exerciseIndex].partnerReps = d.sessions[index].exercises[exerciseIndex].reps
                        }
                    } else {
                        d.sessions[index].exercises.append(DraftExercise(id: Logic.uid("ex"), name: item.name, cue: item.cue, sets: item.sets, reps: item.reps, restSec: item.restSec, note: nil))
                    }
                }
                partnerLibraryId = nil
                libraryOpen = false
            }
        }
        .onChange(of: libraryOpen) { _, open in
            if !open { partnerLibraryId = nil }
        }
        .confirmationDialog("Delete this program?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.deleteProgram(programId)
                store.notify("Program deleted.")
                router.pop()
            }
        } message: { Text("It disappears from Discover, your profile, and your studio.") }
    }

    private func publishTitle(_ draft: CreatorDraft) -> String {
        if draft.published { return "Save and keep live" }
        return "Publish to Discover"
    }

    private func editorMeals(_ draft: CreatorDraft) -> [DraftMeal] {
        draft.customMeals ?? importedMeals(from: draft.mealPlan)
    }

    private func writeMeals(_ meals: [DraftMeal]) {
        patch {
            $0.customMeals = meals
            $0.mealPlan = []
        }
    }

    @ViewBuilder private func mealSection(_ draft: CreatorDraft) -> some View {
        let meals = editorMeals(draft)
        SectionHead("Meals", trailing: meals.isEmpty ? "Optional" : "\(meals.count)")
        Fine("Optional. Add as many as you want, for every day or for certain days. A program with no meals can still be published.")
        if meals.isEmpty {
            Fine("No meals yet.")
        }
        if !meals.isEmpty {
            List {
                ForEach(Array(meals.enumerated()), id: \.element.id) { index, meal in
                    mealEditor(meal, index: index, count: meals.count, source: meals)
                        .accessibilityAction(named: "Delete") {
                            var next = meals
                            next.remove(at: index)
                            writeMeals(next)
                        }
                }
                .onDelete { offsets in
                    var next = meals
                    next.remove(atOffsets: offsets)
                    writeMeals(next)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .frame(minHeight: CGFloat(meals.count) * 360)
        }
        Button {
            var next = meals
            next.append(blankMeal())
            writeMeals(next)
        } label: { Label("Add a meal", systemImage: "plus") }
        .buttonStyle(.ghostSmall)
        .accessibilityIdentifier("addMeal")
    }

    private func mealEditor(_ meal: DraftMeal, index: Int, count: Int, source: [DraftMeal]) -> some View {
        func edit(_ update: @escaping (inout DraftMeal) -> Void) {
            var next = source
            guard index < next.count else { return }
            update(&next[index])
            writeMeals(next)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Meal name", text: Binding(get: { meal.name }, set: { v in edit { $0.name = v } }))
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                Button { var next = source; if index > 0 { next.swapAt(index, index - 1); writeMeals(next) } } label: { Image(systemName: "arrow.up") }
                    .disabled(index == 0).accessibilityLabel("Move meal up")
                Button { var next = source; if index < count - 1 { next.swapAt(index, index + 1); writeMeals(next) } } label: { Image(systemName: "arrow.down") }
                    .disabled(index == count - 1).accessibilityLabel("Move meal down")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.muted)
            if meal.name.trimmingCharacters(in: .whitespaces).isEmpty {
                Fine("Add a name to include this meal. The other fields can stay blank.")
            }
            optionalNumber("Calories", meal.calories) { value in edit { $0.calories = value } }
            HStack(spacing: 8) {
                optionalNumber("Protein", meal.protein) { value in edit { $0.protein = value } }
                optionalNumber("Carbs", meal.carbs) { value in edit { $0.carbs = value } }
                optionalNumber("Fat", meal.fat) { value in edit { $0.fat = value } }
            }
            TextField("Ingredients, one per line", text: Binding(get: { meal.ingredients }, set: { v in edit { $0.ingredients = v } }), axis: .vertical)
                .lineLimit(3...6).font(.system(size: 15)).foregroundStyle(theme.ink)
            TextField("Notes", text: Binding(get: { meal.notes }, set: { v in edit { $0.notes = v } }), axis: .vertical)
                .lineLimit(2...4).font(.system(size: 15)).foregroundStyle(theme.ink)
            ToggleRow(label: "Every day", on: Binding(get: { meal.everyDay }, set: { v in edit { $0.everyDay = v } }))
            if !meal.everyDay {
                FlowLayout {
                    ForEach(0..<7, id: \.self) { day in
                        let on = meal.days.contains(day)
                        Chip(label: WEEKDAY_SHORT[day], on: on) {
                            edit { meal in
                                if on { meal.days.removeAll { $0 == day } }
                                else { meal.days.append(day); meal.days.sort() }
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.bgDeep.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }

    private func optionalNumber(_ placeholder: String, _ value: Int?, _ set: @escaping (Int?) -> Void) -> some View {
        TextField(placeholder, text: Binding(get: { value.map(String.init) ?? "" }, set: { raw in
            let digits = raw.filter(\.isNumber)
            set(digits.isEmpty ? nil : Int(digits))
        }))
        .keyboardType(.numberPad)
        .font(.system(size: 15)).foregroundStyle(theme.ink)
        .padding(.horizontal, 10).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.bgDeep))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.line))
    }

    private func sessionList(_ draft: CreatorDraft, selected: Int) -> some View {
        List {
            ForEach(Array(draft.sessions.enumerated()), id: \.element.id) { i, session in
                HStack {
                    Button { sessionIndex = i } label: {
                        HStack {
                            Text(session.name.isEmpty ? "Day \(i + 1)" : session.name)
                                .font(.system(size: 17, weight: i == selected ? .bold : .regular))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            if i == selected { Image(systemName: "checkmark").foregroundStyle(theme.accent) }
                        }
                    }
                    .buttonStyle(.plain)
                    Button { moveSession(from: i, by: -1) } label: { Image(systemName: "arrow.up") }
                        .disabled(i == 0).accessibilityLabel("Move session up")
                    Button { moveSession(from: i, by: 1) } label: { Image(systemName: "arrow.down") }
                        .disabled(i == draft.sessions.count - 1).accessibilityLabel("Move session down")
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.muted)
                .accessibilityAction(named: "Delete") { deleteSessions(at: IndexSet(integer: i)) }
            }
            .onDelete { deleteSessions(at: $0) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .frame(minHeight: CGFloat(max(draft.sessions.count, 1)) * 52)
    }

    private func moveSession(from index: Int, by delta: Int) {
        patch { d in
            let next = index + delta
            guard d.sessions.indices.contains(index), d.sessions.indices.contains(next) else { return }
            d.sessions.swapAt(index, next)
        }
        let next = index + delta
        if sessionIndex == index { sessionIndex = next }
        else if sessionIndex == next { sessionIndex = index }
    }

    private func deleteSessions(at offsets: IndexSet) {
        patch { d in
            guard d.sessions.count - offsets.count >= 1 else { return }
            d.sessions.remove(atOffsets: offsets)
        }
        if let draft = Logic.draftById(store.state, programId) {
            sessionIndex = min(sessionIndex, max(0, draft.sessions.count - 1))
        }
    }

    @ViewBuilder private func sessionEditor(_ session: DraftSession, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledField(label: "Session name", placeholder: "Day \(index + 1)", text: Binding(get: { session.name }, set: { v in patch { if index < $0.sessions.count { $0.sessions[index].name = v } } }))
            LabeledField(label: "Focus", placeholder: "e.g. Squat, bench, row.", text: Binding(get: { session.focus }, set: { v in patch { if index < $0.sessions.count { $0.sessions[index].focus = v } } }))
            if !session.exercises.isEmpty {
                let labels = Logic.draftSlotLabels(session.exercises)
                List {
                    ForEach(Array(session.exercises.enumerated()), id: \.element.id) { i, exercise in
                        exerciseEditor(exercise, sessionIndex: index, index: i, count: session.exercises.count, labels: labels[i])
                            .accessibilityAction(named: "Delete") {
                                patch { d in
                                    guard index < d.sessions.count, i < d.sessions[index].exercises.count else { return }
                                    d.sessions[index].exercises.remove(at: i)
                                }
                            }
                    }
                    .onDelete { offsets in
                        patch { d in
                            guard index < d.sessions.count else { return }
                            d.sessions[index].exercises.remove(atOffsets: offsets)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(minHeight: session.exercises.reduce(CGFloat(0)) { $0 + ($1.isSupersetOn ? 430 : 250) })
                sessionPreview(session.exercises)
            }
            if session.exercises.isEmpty { EmptyStateView(title: "No lifts yet", message: "Add one from the library or write your own.") }
            HStack(spacing: 8) {
                Button("From library") {
                    partnerLibraryId = nil
                    libraryOpen = true
                }.buttonStyle(.ghostSmall)
                Button("Custom lift") {
                    patch { d in
                        guard index < d.sessions.count else { return }
                        d.sessions[index].exercises.append(DraftExercise(id: Logic.uid("ex"), name: "New lift", cue: "", sets: 3, reps: "8–10", restSec: 90, note: nil))
                    }
                }
                .buttonStyle(.ghostSmall)
                Spacer()
            }
        }
        .card()
    }

    private func exerciseEditor(_ exercise: DraftExercise, sessionIndex s: Int, index i: Int, count: Int, labels: (a: String, b: String?)) -> some View {
        func edit(_ update: @escaping (inout DraftExercise) -> Void) {
            patch { d in
                guard s < d.sessions.count, i < d.sessions[s].exercises.count else { return }
                update(&d.sessions[s].exercises[i])
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(labels.a).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.gold).frame(minWidth: 28, alignment: .leading)
                TextField("Lift name", text: Binding(get: { exercise.name }, set: { v in edit { $0.name = v } }))
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                Button { patch { d in if i > 0 { d.sessions[s].exercises.swapAt(i, i - 1) } } } label: { Image(systemName: "arrow.up") }.disabled(i == 0).accessibilityLabel("Move up")
                Button { patch { d in if i < count - 1 { d.sessions[s].exercises.swapAt(i, i + 1) } } } label: { Image(systemName: "arrow.down") }.disabled(i == count - 1).accessibilityLabel("Move down")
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
            Toggle(isOn: Binding(get: { exercise.isSupersetOn }, set: { on in
                edit { draft in
                    draft.superset = on
                    if on {
                        if (draft.partnerId ?? "").isEmpty { draft.partnerId = Logic.uid("ex") }
                        if draft.partnerName == nil { draft.partnerName = "" }
                        if (draft.partnerReps ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            draft.partnerReps = draft.reps
                        }
                    }
                }
            })) {
                Text("Superset").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
            }
            .tint(theme.accent)
            .accessibilityLabel("Superset")
            if exercise.isSupersetOn {
                if let partnerLabel = labels.b {
                    Text(partnerLabel).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.gold)
                }
                TextField("Paired lift", text: Binding(get: { exercise.partnerName ?? "" }, set: { v in edit { $0.partnerName = v } }))
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("supersetPartnerName")
                HStack(spacing: 8) {
                    Button("From library") {
                        partnerLibraryId = exercise.id
                        libraryOpen = true
                    }
                    .buttonStyle(.ghostSmall)
                    TextField("Partner reps", text: Binding(get: { exercise.partnerReps ?? exercise.reps }, set: { v in edit { $0.partnerReps = v } }))
                        .font(.system(size: 14)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 10).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 10).fill(theme.bgDeep))
                }
                TextField("Paired lift cue", text: Binding(get: { exercise.partnerCue ?? "" }, set: { v in edit { $0.partnerCue = v } }))
                    .font(.system(size: 14)).foregroundStyle(theme.muted)
                Fine("Same sets as the first lift. Leave partner reps blank to use \(exercise.reps).")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.bgDeep.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }

    @ViewBuilder private func sessionPreview(_ exercises: [DraftExercise]) -> some View {
        let published = exercises.flatMap { exercise -> [Exercise] in
            let primary = Exercise(id: exercise.id, name: exercise.name, cue: exercise.cue, sets: exercise.sets, reps: exercise.reps, restSec: exercise.restSec, last: nil)
            guard exercise.hasPartner else { return [primary] }
            var lead = primary
            lead.supersetId = "\(exercise.id):ss"
            lead.supersetRole = "A"
            let partner = Exercise(id: exercise.resolvedPartnerId, name: exercise.partnerName ?? "", cue: exercise.partnerCue ?? "", sets: exercise.sets, reps: exercise.resolvedPartnerReps, restSec: exercise.restSec, last: nil, supersetId: lead.supersetId, supersetRole: "B")
            return [lead, partner]
        }
        VStack(alignment: .leading, spacing: 4) {
            Kicker("How this session reads")
            ForEach(Array(Logic.sessionPreviewLines(published).enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.ink)
            }
        }
        .padding(.top, 4)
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
    @State private var query = ""
    @State private var muscle: String?
    @State private var custom = ""

    var body: some View {
        let items = ExerciseLibrary.matching(ExerciseLibrary.all(), query: query, muscle: muscle)
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Search exercises", text: $query)
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 14).fill(theme.bgDeep))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
                    .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(label: "All", on: muscle == nil) { muscle = nil }
                        ForEach(ExerciseLibrary.muscles, id: \.self) { group in
                            Chip(label: group, on: muscle == group) { muscle = muscle == group ? nil : group }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                HStack(spacing: 8) {
                    TextField("Custom exercise", text: $custom)
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.bgDeep))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
                    Button("Add") {
                        if let item = ExerciseLibrary.custom(name: custom) { onPick(item) }
                    }
                    .buttonStyle(.primarySmall)
                    .disabled(custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                List(items, id: \.name) { item in
                    Button { onPick(item) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).foregroundStyle(theme.ink)
                            Text(detail(item)).font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                    }
                    .listRowBackground(theme.card)
                }
                .scrollContentBackground(.hidden)
            }
            .background(theme.bg)
            .navigationTitle("Exercise library")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func detail(_ item: LibraryExercise) -> String {
        let bits = [item.muscle, item.equipment].compactMap { $0 }
        let meta = bits.isEmpty ? "" : bits.joined(separator: " · ") + " · "
        return "\(meta)\(item.sets) × \(item.reps) · rest \(Logic.formatRest(item.restSec))"
    }
}

