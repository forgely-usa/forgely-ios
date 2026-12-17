import SwiftUI
import PhotosUI

struct WorkoutView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var programId: String
    var week: Int
    var dayIndex: Int

    @State private var seed: SessionLog?
    @State private var restEnds: Date?
    @State private var askFinish = false

    private var key: String { Logic.sessionKey(programId, week, dayIndex) }

    var body: some View {
        let state = store.state
        Group {
            if let program = Logic.getProgram(state, programId), dayIndex < program.days.count, !program.days[dayIndex].exercises.isEmpty {
                let day = program.days[dayIndex]
                let log = state.logs[key] ?? seed ?? makeSeed(program, day, state)
                let stats = Logic.sessionStats(log)
                Screen {
                    Kicker("Week \(week) · \(WEEKDAY_SHORT[state.profile.weekSchedule.normalized().weekday(forProgramDay: dayIndex)])")
                    Headline(day.name)
                    Lede(day.focus)
                    Text("\(stats.done) of \(stats.total) sets done").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.accent2)
                    if let restEnds { RestBanner(ends: restEnds) { self.restEnds = nil } }
                    ForEach(day.exercises) { exercise in
                        ExerciseCard(exercise: exercise, sets: log.sets[exercise.id] ?? [], last: Logic.previousBest(state.logs, programId, week, dayIndex, exercise, state.profile.experience),
                                     onChange: { index, update in store.patchSet(key: key, exerciseId: exercise.id, index: index, seed: log, update: update) },
                                     onDone: { done in if done { restEnds = Date().addingTimeInterval(TimeInterval(exercise.restSec)) } },
                                     onAddSet: { store.addSet(key: key, exerciseId: exercise.id, seed: log) })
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
                }
            } else {
                Screen { EmptyStateView(title: "Rest day", message: "Nothing to log today. Meals stay on plan.") }
            }
        }
        .navigationTitle("Session")
        .navigationBarTitleDisplayMode(.inline)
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
                               sub: stats.volume > 0 ? "\(Logic.number(stats.volume.rounded())) lb moved" : "Bodyweight work counts.", post: post)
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
        return Celebration(tone: .pr, kicker: "New personal record", title: top.pr.exercise, exercise: day.name, big: Logic.loadLine(top.pr.weight, top.pr.reps), sub: sub, post: post)
    }
}

private struct ExerciseCard: View {
    @Environment(\.theme) private var theme
    var exercise: Exercise
    var sets: [SetEntry]
    var last: (weight: Double, reps: Int, fromHistory: Bool)?
    var onChange: (Int, (inout SetEntry) -> Void) -> Void
    var onDone: (Bool) -> Void
    var onAddSet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(exercise.name).font(Fonts.display(20)).foregroundStyle(theme.ink)
            Text("\(exercise.sets) × \(exercise.reps) · rest \(Logic.formatRest(exercise.restSec))").font(.system(size: 14)).foregroundStyle(theme.muted)
            Text(exercise.cue).font(.system(size: 14)).foregroundStyle(theme.faint)
            if let last { Text("\(last.fromHistory ? "Last time" : "Suggested start"): \(Logic.loadLine(last.weight, last.reps))").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.gold) }
            ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                HStack(spacing: 10) {
                    Text("\(index + 1)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.muted).frame(width: 18)
                    Stepperish(value: set.weight, step: 5, unit: "lb") { value in onChange(index) { $0.weight = value } }
                    Stepperish(value: Double(set.reps), step: 1, unit: "reps") { value in onChange(index) { $0.reps = Int(value) } }
                    Spacer(minLength: 0)
                    Button {
                        let next = !set.done
                        onChange(index) { $0.done = next }
                        onDone(next)
                    } label: {
                        Image(systemName: set.done ? "checkmark.circle.fill" : "circle").font(.system(size: 28)).foregroundStyle(set.done ? theme.accent : theme.faint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set \(index + 1) done")
                }
            }
            Button("Add set", action: onAddSet).buttonStyle(.ghostSmall)
        }
        .card()
    }
}

private struct Stepperish: View {
    @Environment(\.theme) private var theme
    var value: Double
    var step: Double
    var unit: String
    var onChange: (Double) -> Void
    var body: some View {
        HStack(spacing: 4) {
            Button { onChange(max(0, value - step)) } label: { Image(systemName: "minus").frame(width: 26, height: 30) }.buttonStyle(.plain)
            VStack(spacing: 0) {
                Text(Logic.trimNumber(value)).font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                Text(unit).font(.system(size: 10)).foregroundStyle(theme.faint)
            }
            .frame(minWidth: 40)
            Button { onChange(value + step) } label: { Image(systemName: "plus").frame(width: 26, height: 30) }.buttonStyle(.plain)
        }
        .foregroundStyle(theme.accent2)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.bgDeep))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
    }
}

private struct RestBanner: View {
    @Environment(\.theme) private var theme
    var ends: Date
    var onClose: () -> Void
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, ends.timeIntervalSince(context.date))
            HStack {
                Image(systemName: "timer")
                Text(remaining > 0 ? "Rest \(Logic.formatRest(Int(remaining.rounded(.up))))" : "Rest done. Next set.")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("Skip", action: onClose).buttonStyle(.ghostSmall)
            }
            .foregroundStyle(theme.ink)
            .card(padding: 12, highlight: true)
        }
    }
}

struct CelebrationView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var celebration: Celebration
    @State private var photoItem: PhotosPickerItem?
    @State private var photoName: String?
    @State private var shared = false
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
                store.addPost(post)
                store.notify("Shared to the program feed.")
                store.celebration = nil
                router.go(.feed)
            }
            .buttonStyle(.primaryFull)
            Button("Done") { store.celebration = nil }.buttonStyle(.ghostFull)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .onChange(of: photoItem) { _, picked in
            guard let picked else { return }
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self),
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
