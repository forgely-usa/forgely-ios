import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UserNotifications)
import UserNotifications
#endif

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme

    private func greeting() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        return hour < 12 ? "Good morning" : hour < 17 ? "Good afternoon" : "Good evening"
    }

    var body: some View {
        let state = store.state
        Screen {
            HStack {
                Wordmark()
                Spacer()
                Button { router.push(.notifications) } label: {
                    Image(systemName: "bell").font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.ink)
                        .frame(width: 42, height: 42).background(Circle().fill(theme.card))
                        .overlay(alignment: .topTrailing) {
                            if state.notifs.plan || state.notifs.social || state.notifs.updates || state.notifs.grocery {
                                Circle().fill(theme.accent).frame(width: 9, height: 9).offset(x: -6, y: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notifications")
            }
            if let program = Logic.getProgram(state, state.activeProgramId) {
                content(program, state)
            } else {
                EmptyStateView(title: "No program yet", message: "Pick one to put today’s workout and meals on this screen.", actionTitle: "Browse programs") { router.go(.discover) }
                    .card()
                CardioTodaySection()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { store.reconcileProgress() }
    }

    @ViewBuilder private func content(_ program: Program, _ state: AppState) -> some View {
        let today = Logic.weekdayIndex()
        let slot = Logic.trainingSlot(program, weekday: today, state.profile) ?? today
        let day = program.days[slot]
        let focus = Logic.todayFocus(program, weekday: today, week: state.week, logs: state.logs, state.profile, anchor: state.weekAnchor, on: BodyStats.todayStr())
        let progress = Logic.weekProgress(program, state.logs, state.week)
        Text(Logic.formatToday()).font(.system(size: 15)).foregroundStyle(theme.muted)
        Headline("\(greeting()), \(state.profile.name.split(separator: " ").first.map(String.init) ?? "lifter").", size: 30)
        Button { router.push(.program(program.id)) } label: {
            HStack(spacing: 4) { Text(program.title); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)) }
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.accent2)
        }
        .buttonStyle(.plain)
        Button { router.push(.week) } label: {
            HStack(alignment: .top, spacing: 12) {
                RingView(done: progress.done, total: progress.total)
                VStack(alignment: .leading, spacing: 6) {
                    Kicker("Week \(state.week) of \(program.weeks)")
                    Text("\(progress.done) of \(progress.total) sessions logged").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                    HStack(spacing: 6) {
                        ForEach(0..<7, id: \.self) { index in
                            let daySlot = Logic.trainingSlot(program, weekday: index, state.profile) ?? index
                            let done = state.logs[Logic.sessionKey(program.id, state.week, daySlot)]?.completed == true
                            let rest = program.days[daySlot].exercises.isEmpty
                            VStack(spacing: 4) {
                                Text(WEEKDAY_SHORT[index]).font(.system(size: 10, weight: index == today ? .bold : .regular))
                                    .foregroundStyle(index == today ? theme.ink : theme.muted)
                                Circle().fill(done ? theme.accent : rest ? Color.clear : theme.card2)
                                    .overlay(Circle().stroke(index == today ? theme.accent : theme.line))
                                    .frame(width: 12, height: 12)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.faint)
                    .padding(.top, 6)
            }
            .card()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Program progress, Week \(state.week) of \(program.weeks). Double-tap to edit training week.")
        .accessibilityAddTraits(.isButton)
        todayCard(program, state, day: day, focus: focus)
        if !day.meals.isEmpty {
            SectionHead("Today’s meals", trailing: "\(Logic.plannedProtein(program, state.profile, slot))g protein planned")
            MealList(program: program, dayIndex: slot)
        }
        if Logic.hasMeals(program) { ShoppingListLink() }
        CardioTodaySection()
        dayBurn(program, state)
    }

    @ViewBuilder private func todayCard(_ program: Program, _ state: AppState, day: TrainingDay, focus: Logic.TodayFocus) -> some View {
        switch focus {
        case .rest(let preview):
            VStack(alignment: .leading, spacing: 8) {
                Kicker("Today")
                Text("Rest").font(Fonts.display(24)).foregroundStyle(theme.ink)
                Text(day.focus).foregroundStyle(theme.muted)
                Text(Logic.restDayTrainingNote).font(.system(size: 15)).foregroundStyle(theme.ink)
                Button("Edit training week") {
                    router.weekStartsEditing = true
                    router.push(.week)
                }
                .buttonStyle(.primaryFull)
                .accessibilityIdentifier("editTrainingWeek")
                if let preview, program.days.indices.contains(preview.slot) {
                    let nextDay = program.days[preview.slot]
                    let lifts = Logic.orderedExercises(nextDay, state.exerciseOrder[Logic.orderKey(program.id, preview.slot)])
                    Kicker("Next session")
                    Text(nextDay.name).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.ink)
                    Text("Preview only. Sets stay locked until today is a training day.").font(.system(size: 14)).foregroundStyle(theme.muted)
                    ForEach(lifts) { exercise in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(exercise.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                            Text("\(exercise.sets) × \(exercise.reps) · rest \(Logic.formatRest(exercise.restSec))").font(.system(size: 14)).foregroundStyle(theme.muted)
                            Text(exercise.cue).font(.system(size: 14)).foregroundStyle(theme.faint)
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .card()
        case .session(let current, let loggable):
            sessionCard(program, state, session: current, loggable: loggable, preview: false)
        case .preview(let upcoming):
            sessionCard(program, state, session: upcoming, loggable: false, preview: true)
        case .complete:
            VStack(alignment: .leading, spacing: 8) {
                Kicker("Program")
                Text("Every session is logged.").font(Fonts.display(24)).foregroundStyle(theme.ink)
                Text("Open This week to review a finished session.").foregroundStyle(theme.muted)
            }
            .card()
        }
    }

    @ViewBuilder private func sessionCard(_ program: Program, _ state: AppState, session: Logic.UpcomingSession, loggable: Bool, preview: Bool) -> some View {
        let lifts = Logic.orderedExercises(program.days[session.slot], state.exerciseOrder[Logic.orderKey(program.id, session.slot)])
        let trainingDay = program.days[session.slot]
        VStack(alignment: .leading, spacing: 8) {
            Kicker(preview ? "Preview" : "Today")
            Text(trainingDay.name).font(Fonts.display(24)).foregroundStyle(theme.ink)
            Text(trainingDay.focus).foregroundStyle(theme.muted)
            Text("\(lifts.count) lifts · about \(trainingDay.minutes) min").font(.system(size: 14)).foregroundStyle(theme.faint)
            ForEach(lifts.prefix(loggable ? 4 : lifts.count)) { exercise in
                Text("• \(exercise.name)").font(.system(size: 15)).foregroundStyle(theme.ink)
            }
            if loggable {
                Button("Start session") {
                    router.push(.workout(programId: program.id, week: state.week, day: session.slot))
                }
                .buttonStyle(.primaryFull)
                .padding(.top, 6)
            } else {
                Text(Logic.laterSessionNote).font(.system(size: 15)).foregroundStyle(theme.ink)
                Button("Preview session") {
                    router.push(.workout(programId: program.id, week: state.week, day: session.slot))
                }
                .buttonStyle(.ghostFull)
            }
        }
        .card()
    }

    @ViewBuilder private func dayBurn(_ program: Program, _ state: AppState) -> some View {
        let today = BodyStats.todayStr()
        let cardio = state.cardioLogs.filter { $0.date == today }.reduce(0) { $0 + Logic.cardioCalories($1, profile: state.profile).kcal }
        let lifting = state.logs.reduce(0) { sum, item in
            guard item.key.hasPrefix("\(program.id):"), item.value.completed, item.value.seeded != true, let finished = item.value.finishedAt else { return sum }
            let date = BodyStats.dateStr(Date(timeIntervalSince1970: finished / 1000))
            guard date == today else { return sum }
            let slot = Int(item.key.split(separator: ":").last ?? "") ?? -1
            guard program.days.indices.contains(slot) else { return sum }
            return sum + Logic.liftingCalories(program.days[slot], log: item.value, profile: state.profile).kcal
        }
        let total = cardio + lifting
        if total > 0 {
            Text("Est. \(total) kcal today").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
            if !state.profile.bodyStatsSet {
                Fine("Add height and weight in You for a closer estimate.")
            }
        }
    }
}

struct MealList: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var program: Program
    var dayIndex: Int
    var body: some View {
        let state = store.state
        VStack(spacing: 10) {
            ForEach(program.days[dayIndex].meals) { meal in
                let recipe = Logic.recipeForMeal(meal, state.profile, extras: program.extraRecipes)
                let key = Logic.mealKey(program.id, state.week, meal.id)
                let eaten = state.meals[key]?.eaten == true
                HStack(spacing: 12) {
                    Button { router.push(.recipe(recipe.id)) } label: {
                        HStack(spacing: 12) {
                            PlateView(colors: recipe.plate, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(meal.slot.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1).foregroundStyle(theme.gold)
                                Text(recipe.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink).strikethrough(eaten)
                                Text("\(recipe.protein)g protein · \(recipe.minutes) min").font(.system(size: 13)).foregroundStyle(theme.muted)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                    Button { store.toggleMeal(key) } label: {
                        Image(systemName: eaten ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 26)).foregroundStyle(eaten ? theme.accent : theme.faint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(eaten ? "Mark \(recipe.name) not eaten" : "Mark \(recipe.name) eaten")
                }
                .card(padding: 12)
                .opacity(eaten ? 0.7 : 1)
            }
        }
    }
}

private struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct WeekView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @State private var editing = false

    var body: some View {
        let state = store.state
        let program = Logic.getProgram(state, state.activeProgramId)
        Screen {
            if let program {
                HStack {
                    Button { store.setWeek(state.week - 1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.ghostSmall).disabled(state.week <= 1 || editing)
                    Spacer()
                    Text("Week \(state.week) of \(program.weeks)").font(Fonts.display(20)).foregroundStyle(theme.ink)
                    Spacer()
                    Button { store.setWeek(state.week + 1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.ghostSmall).disabled(state.week >= program.weeks || editing)
                }
                if Logic.hasMeals(program) { ShoppingListLink() }
                if editing {
                    Fine("Move a day up or down. The workout, its meals, and anything you’ve logged move with it.")
                }
                let schedule = state.profile.weekSchedule.normalized()
                ForEach(0..<7, id: \.self) { index in
                    let daySlot = schedule.programDay(on: index)
                    let day = program.days[min(daySlot, program.days.count - 1)]
                    let done = state.logs[Logic.sessionKey(program.id, state.week, daySlot)]?.completed == true
                    weekRow(index: index, day: day, done: done, schedule: schedule)
                }
                if editing, !schedule.isStandard {
                    Button("Reset to Monday–Sunday") {
                        store.patchProfile { $0.weekSchedule = .standard }
                    }
                    .buttonStyle(.ghostFull)
                }
            } else {
                EmptyStateView(title: "No program yet", message: "Start a program to see the week.")
            }
        }
        .navigationTitle("This week")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if router.weekStartsEditing {
                editing = true
                router.weekStartsEditing = false
            }
        }
        .toolbar {
            if program != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? "Done" : "Edit") {
                        withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() }
                    }
                    .accessibilityLabel(editing ? "Done editing training week" : "Edit training week")
                }
            }
        }
    }

    @ViewBuilder private func weekRow(index: Int, day: TrainingDay, done: Bool, schedule: WeekSchedule) -> some View {
        if editing {
            daySummary(index: index, day: day, done: done, schedule: schedule)
        } else {
            Button { router.push(.day(index)) } label: {
                daySummary(index: index, day: day, done: done, schedule: schedule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(WEEKDAYS[index]), \(day.name)")
        }
    }

    private func daySummary(index: Int, day: TrainingDay, done: Bool, schedule: WeekSchedule) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(WEEKDAYS[index]).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.gold)
                Text(day.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                Text(day.exercises.isEmpty ? day.focus : "\(day.exercises.count) lifts · \(day.minutes) min").font(.system(size: 14)).foregroundStyle(theme.muted).lineLimit(2)
            }
            Spacer()
            if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent) }
            if editing {
                VStack(spacing: 4) {
                    Button {
                        store.patchProfile { $0.weekSchedule = schedule.swapping(index, index - 1) }
                    } label: { Image(systemName: "chevron.up").frame(width: 32, height: 28) }
                    .disabled(index == 0)
                    .accessibilityLabel("Move \(WEEKDAYS[index]) earlier")
                    Button {
                        store.patchProfile { $0.weekSchedule = schedule.swapping(index, index + 1) }
                    } label: { Image(systemName: "chevron.down").frame(width: 32, height: 28) }
                    .disabled(index == 6)
                    .accessibilityLabel("Move \(WEEKDAYS[index]) later")
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.ink)
            } else {
                Image(systemName: "chevron.right").foregroundStyle(theme.faint)
            }
        }
        .card(padding: 14)
    }
}

struct DayView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var dayIndex: Int
    var body: some View {
        let state = store.state
        Screen {
            if let program = Logic.getProgram(state, state.activeProgramId) {
                let weekday = min(max(dayIndex, 0), 6)
                let slot = Logic.trainingSlot(program, weekday: weekday, state.profile) ?? weekday
                let day = program.days[min(slot, program.days.count - 1)]
                let lifts = Logic.orderedExercises(day, state.exerciseOrder[Logic.orderKey(program.id, slot)])
                let canLog = Logic.canLog(program, today: Logic.weekdayIndex(), week: state.week, slot: slot, logs: state.logs, state.profile, anchor: state.weekAnchor, on: BodyStats.todayStr())
                let todayIsTraining = Logic.canLogSession(program, today: Logic.weekdayIndex(), state.profile)
                Kicker(WEEKDAYS[weekday])
                Headline(day.name)
                Lede(day.focus)
                if !day.exercises.isEmpty {
                    ForEach(lifts) { exercise in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(exercise.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                            Text("\(exercise.sets) × \(exercise.reps) · rest \(Logic.formatRest(exercise.restSec))").font(.system(size: 14)).foregroundStyle(theme.muted)
                            Text(exercise.cue).font(.system(size: 14)).foregroundStyle(theme.faint)
                        }
                        .card(padding: 14)
                    }
                    if !todayIsTraining && weekday == Logic.weekdayIndex() {
                        Text(Logic.restDayTrainingNote).font(.system(size: 15)).foregroundStyle(theme.ink)
                        Button("Edit training week") {
                            router.weekStartsEditing = true
                            router.push(.week)
                        }
                        .buttonStyle(.ghostFull)
                    } else if !canLog {
                        Text(Logic.laterSessionNote).font(.system(size: 15)).foregroundStyle(theme.ink)
                    }
                    Button(canLog ? "Open session" : "Preview session") {
                        router.push(.workout(programId: program.id, week: state.week, day: slot))
                    }
                    .buttonStyle(.primaryFull)
                }
                if !day.meals.isEmpty {
                    SectionHead("Meals", trailing: "\(Logic.plannedProtein(program, state.profile, slot))g protein")
                    MealList(program: program, dayIndex: slot)
                }
            }
        }
        .navigationTitle(WEEKDAY_SHORT[min(max(dayIndex, 0), WEEKDAY_SHORT.count - 1)])
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NotificationsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationsDenied = false

    private var morningReminder: Binding<Date> {
        Binding(
            get: {
                var parts = DateComponents()
                parts.hour = store.state.notifs.morningHour
                parts.minute = store.state.notifs.morningMinute
                return Calendar.current.date(from: parts) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                var next = store.state.notifs
                next.morningHour = parts.hour ?? 7
                next.morningMinute = parts.minute ?? 0
                store.state.notifs = next
            }
        )
    }

    var body: some View {
        @Bindable var store = store
        let state = store.state
        let program = Logic.getProgram(state, state.activeProgramId)
        let today = program.flatMap { Logic.trainingDay($0, weekday: Logic.weekdayIndex(), state.profile) }
        var items: [(String, String, String)] = []
        if state.notifs.plan {
            items.append(("plan", "Today is ready", today.map { day in
                let work = day.exercises.isEmpty ? "Rest" : day.name
                return day.meals.isEmpty ? "\(work) is on the plan." : "\(work) and \(day.meals.count) meals are on the plan."
            } ?? "Pick a program to fill the day."))
        }
        if state.notifs.social {
            items.append(("kudos", "Casey Nguyen", "gave kudos on a session in the feed."))
            items.append(("comment", "Avery Cole", "commented: leave the grindy rep."))
        }
        if state.notifs.updates { items.append(("update", "Coach note", "A pinned note is at the top of the program feed.")) }
        if state.notifs.grocery { items.append(("shop", "Shop the week", "The grocery list is built from this week’s meals.")) }
        return Screen {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.1).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(item.2).font(.system(size: 15)).foregroundStyle(theme.muted)
                }
                .card(padding: 14)
            }
            if items.isEmpty { Fine("Everything is off. The bell stays quiet.") }
            SectionHead("Settings")
            VStack(spacing: 0) {
                ToggleRow(label: "Today’s plan", on: $store.state.notifs.plan)
                ToggleRow(label: "Kudos and comments", on: $store.state.notifs.social)
                ToggleRow(label: "Creator updates", on: $store.state.notifs.updates)
                ToggleRow(label: "Grocery day", on: $store.state.notifs.grocery)
            }
            .card(padding: 14)
            if state.notifs.plan {
                DatePicker("Morning reminder", selection: morningReminder, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.compact)
                    .font(.system(size: 17))
                    .padding(.horizontal, 4)
                if notificationsDenied {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("iOS notifications are off for Forgely, so the morning reminder will not arrive.")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.muted)
                        Button("Open Settings", action: openSystemSettings)
                            .buttonStyle(.ghostSmall)
                    }
                    .card(padding: 14)
                }
            }
            Fine("The morning reminder stays on this phone. Nothing is sent.")
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshPermission()
            DailyReminders.sync(store.state, prompt: store.state.notifs.plan)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshPermission() }
        }
        .onChange(of: store.state.notifs.plan) { _, _ in
            refreshPermission()
        }
    }

    private func refreshPermission() {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let denied = settings.authorizationStatus == .denied
            DispatchQueue.main.async { notificationsDenied = denied }
        }
        #endif
    }

    private func openSystemSettings() {
        #if canImport(UIKit)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
        #endif
    }
}
