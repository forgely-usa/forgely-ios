import SwiftUI
import PhotosUI
import UIKit

private struct ActiveRest: Equatable {
    var ends: Date
    var exerciseIndex: Int
    var setIndex: Int
}

private struct RestFrameKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue() { value = next }
    }
}

private struct ViewportHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct WorkoutView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var programId: String
    var week: Int
    var dayIndex: Int

    @State private var seed: SessionLog?
    @State private var activeRest: ActiveRest?
    @State private var askFinish = false
    @State private var restFrame: CGRect?
    @State private var viewportHeight: CGFloat = 0
    @State private var reordering = false

    private var key: String { Logic.sessionKey(programId, week, dayIndex) }
    private let restTimerID = "rest-timer"

    private var restIsOnScreen: Bool {
        guard let restFrame, viewportHeight > 0 else { return true }
        return restFrame.maxY > 12 && restFrame.minY < viewportHeight - 12
    }

    private var restIsAbove: Bool {
        guard let restFrame else { return false }
        return restFrame.maxY <= 12
    }

    var body: some View {
        let state = store.state
        Group {
            if let program = Logic.getProgram(state, programId), dayIndex < program.days.count, !program.days[dayIndex].exercises.isEmpty {
                let day = shownDay(program.days[dayIndex], state)
                if account.requiresSignIn(.logWorkout) {
                    Screen { SignInPrompt(action: .logWorkout) }
                } else if Logic.canLog(program, today: Logic.weekdayIndex(), week: week, slot: dayIndex, logs: state.logs, state.profile, anchor: state.weekAnchor, on: BodyStats.todayStr()) {
                    let log = state.logs[key] ?? seed ?? makeSeed(program, day, state)
                    let stats = Logic.sessionStats(log)
                    let slots = Logic.sessionSlots(day.exercises)
                    let done = day.exercises.map { exercise in (log.sets[exercise.id] ?? []).map(\.done) }
                    let anchor = activeRest.flatMap { Logic.restAnchor(done: done, completedExercise: $0.exerciseIndex, completedSet: $0.setIndex) }
                    let timerRow = anchor.map(Logic.restTimerRow(for:))
                    session(program, day, log, stats, timerRow, slots)
                } else {
                    lockedPreview(day, note: previewNote(program, state))
                }
            } else {
                Screen { EmptyStateView(title: "Rest day", message: "Nothing to log today. Meals stay on plan.") }
            }
        }
        .navigationTitle("Session")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: activeRest?.ends) {
            guard let ends = activeRest?.ends else { return }
            let remaining = ends.timeIntervalSinceNow
            if remaining > 0 {
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }
            guard !Task.isCancelled, activeRest?.ends == ends else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            activeRest = nil
        }
    }

    private func shownDay(_ day: TrainingDay, _ state: AppState) -> TrainingDay {
        var next = day
        next.exercises = Logic.orderedExercises(day, state.exerciseOrder[Logic.orderKey(programId, dayIndex)])
        return next
    }

    private func previewNote(_ program: Program, _ state: AppState) -> String {
        let today = Logic.weekdayIndex()
        let sessionWeekday = state.profile.weekSchedule.normalized().weekday(forProgramDay: dayIndex)
        if sessionWeekday == today && !Logic.canLogSession(program, today: today, state.profile) {
            return Logic.restDayTrainingNote
        }
        return Logic.laterSessionNote
    }

    @ViewBuilder private func lockedPreview(_ day: TrainingDay, note: String) -> some View {
        let rest = note == Logic.restDayTrainingNote
        Screen {
            Kicker("Preview")
            Headline(day.name)
            Lede(day.focus)
            Text(note).font(.system(size: 15)).foregroundStyle(theme.ink)
            if rest {
                Button("Edit training week") {
                    router.weekStartsEditing = true
                    router.push(.week)
                }
                .buttonStyle(.primaryFull)
                .accessibilityIdentifier("editTrainingWeek")
            }
            ForEach(Logic.sessionSlots(day.exercises)) { slot in
                SessionSlotPreview(slot: slot, showCue: true)
                    .card(padding: 14)
            }
        }
    }

    @ViewBuilder private func session(_ program: Program, _ day: TrainingDay, _ log: SessionLog, _ stats: (done: Int, total: Int, volume: Double), _ timerRow: Logic.RestTimerRow?, _ slots: [Logic.SessionSlot]) -> some View {
        let state = store.state
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Kicker("Week \(week) · \(WEEKDAY_SHORT[state.profile.weekSchedule.normalized().weekday(forProgramDay: dayIndex)])")
                    Headline(day.name)
                    Lede(day.focus)
                    Text("\(stats.done) of \(stats.total) sets done").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.accent2)
                    let burn = Logic.liftingCalories(day, log: log, profile: state.profile)
                    if burn.kcal > 0 {
                        Text(Logic.calorieLabel(burn)).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                        if burn.usedDefaults {
                            Fine("Add height and weight in You for a closer estimate.")
                        }
                    }
                    Button(reordering ? "Done reordering" : "Reorder lifts") { reordering.toggle() }.buttonStyle(.ghostSmall)
                    if reordering {
                        ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(slot.lifts) { lift in
                                        Text("\(lift.label)  \(lift.exercise.name)").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                                    }
                                }
                                Spacer()
                                Button { moveSlot(index, -1, day.exercises) } label: { Image(systemName: "chevron.up").frame(width: 32, height: 28) }
                                    .disabled(index == 0)
                                    .accessibilityLabel("Move slot \(slot.number) earlier")
                                Button { moveSlot(index, 1, day.exercises) } label: { Image(systemName: "chevron.down").frame(width: 32, height: 28) }
                                    .disabled(index == slots.count - 1)
                                    .accessibilityLabel("Move slot \(slot.number) later")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(theme.ink)
                            .card(padding: 12)
                        }
                    } else {
                    ForEach(slots) { slot in
                        if slot.isSuperset {
                            supersetCard(slot, log: log, state: state, timerRow: timerRow)
                        } else if let lift = slot.lifts.first {
                            exerciseCard(lift, log: log, state: state, timerRow: timerRow, embedded: false)
                        }
                    }
                    }
                    if askFinish && stats.done < stats.total {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(stats.total - stats.done) sets are still open.").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                            Text("Finish anyway? Open sets are not counted.").foregroundStyle(theme.muted)
                            HStack {
                                Button("Keep going") { askFinish = false }.buttonStyle(.ghost)
                                Button(log.completed ? "Save" : "Finish") { finish(program, day, log) }.buttonStyle(.primary)
                            }
                        }
                        .card()
                    } else {
                        Button(log.completed ? "Save changes" : "Finish session") {
                            if stats.done < stats.total && !log.completed { askFinish = true } else { finish(program, day, log) }
                        }
                        .buttonStyle(.primaryFull)
                        .accessibilityIdentifier("finishSession")
                    }
                    CardioSessionSection(sessionKey: key)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
                .animation(.easeInOut(duration: 0.28), value: timerRow)
            }
            .coordinateSpace(name: "workoutScroll")
            .scrollDismissesKeyboard(.interactively)
            .numberPadDone()
            .screenBackground()
            .background(GeometryReader { geo in
                Color.clear.preference(key: ViewportHeightKey.self, value: geo.size.height)
            })
            .onPreferenceChange(RestFrameKey.self) { restFrame = $0 }
            .onPreferenceChange(ViewportHeightKey.self) { viewportHeight = $0 }
            .onChange(of: timerRow) { _, row in
                guard row != nil else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(restTimerID, anchor: .center)
                    }
                }
            }
            .overlay(alignment: restIsAbove ? .top : .bottom) {
                if let ends = activeRest?.ends, !restIsOnScreen {
                    RestBanner(ends: ends, compact: true, onClose: { activeRest = nil }, onReveal: {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(restTimerID, anchor: .center)
                        }
                    })
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: restIsOnScreen)
        }
    }

    private func moveSlot(_ index: Int, _ delta: Int, _ exercises: [Exercise]) {
        let moved = Logic.moveSessionSlot(exercises, slotIndex: index, delta: delta)
        store.setExerciseOrder(programId: programId, slot: dayIndex, ids: moved.map(\.id))
        activeRest = nil
    }

    @ViewBuilder private func supersetCard(_ slot: Logic.SessionSlot, log: SessionLog, state: AppState, timerRow: Logic.RestTimerRow?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Kicker("Superset \(slot.number)")
            if let lead = slot.lifts.first {
                Text("\(lead.exercise.sets) × \(lead.exercise.reps)").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.muted)
            }
            ForEach(slot.lifts) { lift in
                exerciseCard(lift, log: log, state: state, timerRow: timerRow, embedded: true)
            }
        }
        .card()
    }

    private func exerciseCard(_ lift: Logic.SessionLift, log: SessionLog, state: AppState, timerRow: Logic.RestTimerRow?, embedded: Bool) -> some View {
        let startsRest = (lift.exercise.supersetRole ?? "").uppercased() != "A"
        return ExerciseCard(exercise: lift.exercise, label: lift.label, sets: log.sets[lift.exercise.id] ?? [], last: Logic.previousBest(state.logs, programId, week, dayIndex, lift.exercise, state.profile.experience),
                     timerBeforeSet: beforeSet(timerRow, lift.exerciseIndex),
                     timerAfterSet: afterSet(timerRow, lift.exerciseIndex),
                     restEnds: activeRest?.ends,
                     embedded: embedded,
                     onChange: { index, update in store.patchSet(key: key, exerciseId: lift.exercise.id, index: index, seed: log, update: update) },
                     onDone: { index, done in markSet(lift.exerciseIndex, index, done, restSec: startsRest ? lift.exercise.restSec : 0) },
                     onSkipRest: { activeRest = nil },
                     onAddSet: { store.addSet(key: key, exerciseId: lift.exercise.id, seed: log) })
    }

    private func beforeSet(_ row: Logic.RestTimerRow?, _ exerciseIndex: Int) -> Int? {
        guard case let .beforeSet(exercise, set) = row, exercise == exerciseIndex else { return nil }
        return set
    }

    private func afterSet(_ row: Logic.RestTimerRow?, _ exerciseIndex: Int) -> Int? {
        guard case let .afterSet(exercise, set) = row, exercise == exerciseIndex else { return nil }
        return set
    }

    private func markSet(_ exerciseIndex: Int, _ setIndex: Int, _ done: Bool, restSec: Int) {
        if done, restSec > 0 {
            activeRest = ActiveRest(ends: Date().addingTimeInterval(TimeInterval(restSec)), exerciseIndex: exerciseIndex, setIndex: setIndex)
        } else if activeRest?.exerciseIndex == exerciseIndex, activeRest?.setIndex == setIndex {
            activeRest = nil
        }
    }

    private func makeSeed(_ program: Program, _ day: TrainingDay, _ state: AppState) -> SessionLog {
        let made = Logic.makeSession(day) { exercise in
            Logic.previousBest(state.logs, programId, week, dayIndex, exercise, state.profile.experience).map { ($0.weight, $0.reps) }
        }
        DispatchQueue.main.async { if seed == nil { seed = made } }
        return made
    }

    private func finish(_ program: Program, _ day: TrainingDay, _ log: SessionLog) {
        let state = store.state
        if log.completed {
            store.finishSession(key: key, seed: log, prs: [])
            store.notify("Session saved.")
            router.pop()
            return
        }
        let prs = Logic.detectPRs(day, log, state.logs, programId, week, dayIndex, state.profile.experience)
        store.finishSession(key: key, seed: log, prs: prs.map(\.pr))
        store.celebration = buildCelebration(day, log, prs)
        router.pop()
    }

    private func buildCelebration(_ day: TrainingDay, _ log: SessionLog, _ prs: [Logic.DetectedPR]) -> Celebration {
        let stats = Logic.sessionStats(log)
        let id = Logic.uid("post")
        let volume = stats.volume > 0 ? "\(Logic.number(stats.volume.rounded())) lb" : "Bodyweight"
        guard !prs.isEmpty else {
            let post = FeedPost(id: id, programId: programId, authorId: "me", kind: "workout", pinned: nil, time: "Just now",
                                text: "\(day.name) is in. \(stats.done) sets logged.", kudos: 0,
                                stats: [StatPair(label: "Session", value: day.name), StatPair(label: "Sets", value: "\(stats.done)"), StatPair(label: "Volume", value: volume)], image: nil, comments: [])
            return Celebration(tone: .done, kicker: "Session forged", title: day.name, exercise: "Logged on this phone", big: "\(stats.done) sets",
                               sub: celebrationSub(day, log, volumeLine: stats.volume > 0 ? "\(Logic.number(stats.volume.rounded())) lb moved" : "Bodyweight work counts."), post: post,
                               sessionKey: key)
        }
        let top = prs.sorted { a, b in
            let da = a.pr.weight - a.previousWeight, db = b.pr.weight - b.previousWeight
            return da != db ? da > db : a.pr.reps > b.pr.reps
        }[0]
        let summary = prs.map { "\($0.pr.exercise) \(Logic.loadLine($0.pr.weight, $0.pr.reps))" }.joined(separator: ", ")
        let post = FeedPost(id: id, programId: programId, authorId: "me", kind: "pr", pinned: nil, time: "Just now",
                            text: "New PR\(prs.count > 1 ? "s" : ""): \(summary).", kudos: 0,
                            stats: [StatPair(label: "Lift", value: top.pr.exercise), StatPair(label: "Load", value: Logic.loadLine(top.pr.weight, top.pr.reps)), StatPair(label: "Session", value: day.name)], image: nil, comments: [])
        let delta = top.pr.weight - top.previousWeight
        let sub = delta > 0 ? "\(Logic.trimNumber(delta)) lb over last time" : "\(top.pr.reps - top.previousReps) more rep\(top.pr.reps - top.previousReps == 1 ? "" : "s") than last time"
        return Celebration(tone: .pr, kicker: "New personal record", title: top.pr.exercise, exercise: day.name, big: Logic.loadLine(top.pr.weight, top.pr.reps), sub: celebrationSub(day, log, volumeLine: sub), post: post,
                           sessionKey: key, prId: top.pr.id, prDeltaLb: max(0, delta))
    }

    private func celebrationSub(_ day: TrainingDay, _ log: SessionLog, volumeLine: String) -> String {
        let burn = Logic.liftingCalories(day, log: log, profile: store.state.profile)
        guard burn.kcal > 0 else { return volumeLine }
        return "\(volumeLine) · \(Logic.calorieLabel(burn))"
    }
}

private struct ExerciseCard: View {
    @Environment(\.theme) private var theme
    var exercise: Exercise
    var label: String
    var sets: [SetEntry]
    var last: (weight: Double, reps: Int, fromHistory: Bool)?
    var timerBeforeSet: Int?
    var timerAfterSet: Int?
    var restEnds: Date?
    var embedded = false
    var onChange: (Int, (inout SetEntry) -> Void) -> Void
    var onDone: (Int, Bool) -> Void
    var onSkipRest: () -> Void
    var onAddSet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(label)  \(exercise.name)").font(Fonts.display(20)).foregroundStyle(theme.ink)
            Text("\(exercise.sets) × \(exercise.reps) · rest \(Logic.formatRest(exercise.restSec))").font(.system(size: 14)).foregroundStyle(theme.muted)
            Text(exercise.cue).font(.system(size: 14)).foregroundStyle(theme.faint)
            if let last { Text("\(last.fromHistory ? "Last time" : "Suggested start"): \(Logic.loadLine(last.weight, last.reps))").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.gold) }
            ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                if timerBeforeSet == index, let restEnds {
                    RestBanner(ends: restEnds, onClose: onSkipRest)
                        .id("rest-timer")
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                HStack(spacing: 4) {
                    Text("\(index + 1)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.muted).frame(width: 16)
                    Stepperish(value: set.weight, step: 5, unit: "lb", kind: .weight) { value in onChange(index) { $0.weight = value } }
                    Stepperish(value: Double(set.reps), step: 1, unit: "reps", kind: .reps) { value in onChange(index) { $0.reps = Int(value) } }
                    Spacer(minLength: 0)
                    Button {
                        let next = !set.done
                        onChange(index) { $0.done = next }
                        onDone(index, next)
                    } label: {
                        Image(systemName: set.done ? "checkmark.circle.fill" : "circle").font(.system(size: 28)).foregroundStyle(set.done ? theme.accent : theme.faint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set \(index + 1) done")
                }
                if timerAfterSet == index, let restEnds {
                    RestBanner(ends: restEnds, onClose: onSkipRest)
                        .id("rest-timer")
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            Button("Add set", action: onAddSet).buttonStyle(.ghostSmall)
        }
        .modifier(ExerciseCardChrome(embedded: embedded))
    }
}

private struct ExerciseCardChrome: ViewModifier {
    var embedded: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if embedded {
            content
        } else {
            content.card()
        }
    }
}

private enum StepperKind {
    case weight
    case reps

    var allowsDecimal: Bool {
        switch self {
        case .weight: return true
        case .reps: return false
        }
    }

    var fieldLabel: String {
        switch self {
        case .weight: return "Weight in pounds"
        case .reps: return "Rep count"
        }
    }
}

private struct Stepperish: View {
    @Environment(\.theme) private var theme
    var value: Double
    var step: Double
    var unit: String
    var kind: StepperKind
    var onChange: (Double) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            stepperButton(systemName: "minus", label: "Decrease \(unit)") { nudge(-step) }
            VStack(spacing: 0) {
                typedField
                Text(unit).font(.system(size: 10)).foregroundStyle(theme.faint)
            }
            .frame(minWidth: kind.allowsDecimal ? 36 : 28)
            stepperButton(systemName: "plus", label: "Increase \(unit)") { nudge(step) }
        }
        .foregroundStyle(theme.accent2)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.bgDeep))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
    }

    @ViewBuilder private var typedField: some View {
        let field = TextField(Logic.trimNumber(value), text: $draft)
            .multilineTextAlignment(.center)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(theme.ink)
            .focused($focused)
            .frame(minWidth: kind.allowsDecimal ? 36 : 28)
            .accessibilityLabel(kind.fieldLabel)
            .onAppear { draft = display(value) }
            .onChange(of: value) { _, newValue in
                if !focused { draft = display(newValue) }
            }
            .onChange(of: focused) { _, isFocused in
                if isFocused {
                    draft = Logic.draftOnFocus(display(value))
                } else {
                    commit()
                }
            }
            .onChange(of: draft) { _, newDraft in
                guard focused else { return }
                let sanitized = sanitize(newDraft)
                if sanitized != newDraft { draft = sanitized }
            }
        if kind.allowsDecimal {
            field.keyboardType(.decimalPad)
        } else {
            field.keyboardType(.numberPad)
        }
    }

    private func stepperButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func sanitize(_ text: String) -> String {
        if kind.allowsDecimal {
            return Logic.sanitizeWeightDraft(text)
        }
        return Logic.sanitizeRepsDraft(text)
    }

    private func display(_ value: Double) -> String {
        if kind.allowsDecimal {
            return Logic.trimNumber(value)
        }
        return String(Int(value.rounded()))
    }

    private func committedValue() -> Double {
        if kind.allowsDecimal {
            return Logic.committedWeight(draft: draft, fallback: value)
        }
        return Double(Logic.committedReps(draft: draft, fallback: Int(value.rounded())))
    }

    private func commit() {
        let parsed = committedValue()
        onChange(parsed)
        draft = display(parsed)
    }

    private func nudge(_ delta: Double) {
        let base = focused ? committedValue() : value
        let next = max(0, base + delta)
        draft = display(next)
        onChange(next)
        focused = false
    }
}

private struct RestBanner: View {
    @Environment(\.theme) private var theme
    var ends: Date
    var compact = false
    var onClose: () -> Void
    var onReveal: (() -> Void)? = nil
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, ends.timeIntervalSince(context.date))
            let label = remaining > 0 ? "Rest \(Logic.formatRest(Int(remaining.rounded(.up))))" : "Rest done"
            HStack(spacing: 8) {
                if let onReveal {
                    Button(action: onReveal) {
                        HStack(spacing: 8) {
                            Image(systemName: "timer")
                            Text(label).font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label). Show the timer by the next set")
                } else {
                    Image(systemName: "timer")
                    Text(label).font(.system(size: 16, weight: .semibold))
                        .accessibilityLabel(label)
                }
                Spacer(minLength: 8)
                Button("Skip", action: onClose).buttonStyle(.ghostSmall)
            }
            .foregroundStyle(theme.ink)
            .card(padding: compact ? 10 : 12, highlight: true)
            .accessibilityIdentifier(compact ? "restTimerCompact" : "restTimer")
            .background {
                if !compact {
                    GeometryReader { geo in
                        Color.clear.preference(key: RestFrameKey.self, value: geo.frame(in: .named("workoutScroll")))
                    }
                }
            }
        }
    }
}

struct CelebrationView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var celebration: Celebration
    @State private var photoItem: PhotosPickerItem?
    @State private var photoName: String?
    @State private var shared = false
    @State private var shareLaunch: ShareCardLaunch?
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: celebration.tone == .pr ? "trophy.fill" : "flame.fill").font(.system(size: 54)).foregroundStyle(theme.accent)
            Kicker(celebration.kicker)
            Text(celebration.title).font(Fonts.display(30)).foregroundStyle(theme.ink)
            if !celebration.exercise.isEmpty { Text(celebration.exercise).foregroundStyle(theme.muted) }
            Text(celebration.big).font(Fonts.display(40)).foregroundStyle(theme.accent2)
            Text(celebration.sub).foregroundStyle(theme.muted)
            if let photoName {
                PostPhoto(name: photoName, height: 140)
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(photoName == nil ? "Add a photo" : "Replace photo", systemImage: "photo")
            }
            .buttonStyle(.ghost)
            Spacer()
            Button("Share to the program feed") {
                shared = true
                var post = celebration.post
                post.image = photoName
                Task {
                    store.celebration = nil
                    guard await account.prepareToPublish(post.text) else {
                        shared = false
                        return
                    }
                    store.addPost(post)
                    store.notify("Shared to the program feed.")
                    await account.publishSocialPost(post)
                    router.go(.feed)
                }
            }
            .buttonStyle(.primaryFull)
            Button("Share Workout") {
                shareLaunch = ShareCardLaunch(
                    kind: .workout,
                    prId: celebration.tone == .pr ? celebration.prId : nil,
                    sessionKey: celebration.sessionKey.isEmpty ? nil : celebration.sessionKey,
                    prDeltaLb: celebration.tone == .pr ? celebration.prDeltaLb : nil,
                    source: .finishedWorkout
                )
            }
            .buttonStyle(.ghostFull)
            .accessibilityIdentifier("shareWorkout")
            if celebration.tone == .pr {
                Button("Share PR") {
                    shareLaunch = ShareCardLaunch(
                        kind: .pr,
                        prId: celebration.prId,
                        sessionKey: celebration.sessionKey.isEmpty ? nil : celebration.sessionKey,
                        prDeltaLb: celebration.prDeltaLb,
                        source: .finishedWorkout
                    )
                }
                .buttonStyle(.ghostFull)
                .accessibilityIdentifier("sharePR")
            }
            Button("Done") { store.celebration = nil }.buttonStyle(.ghostFull)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .shareCardSheet($shareLaunch)
        .onChange(of: photoItem) { _, picked in
            guard let picked else { return }
            Task {
                guard let data = await PhotoImport.data(from: picked),
                      let name = LocalImages.saveJPEG(data, maxPixel: 1600) else { return }
                await MainActor.run {
                    if let old = photoName { MediaFiles.delete(old) }
                    photoName = name
                }
            }
        }
        .onDisappear {
            if !shared, let photoName { MediaFiles.delete(photoName) }
        }
    }
}
