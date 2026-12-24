import SwiftUI

struct CardioTodaySection: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @State private var editing: CardioLog?
    @State private var adding = false

    var body: some View {
        let today = BodyStats.todayStr()
        let entries = store.state.cardioLogs.filter { $0.date == today }
        VStack(alignment: .leading, spacing: 10) {
            SectionHead("Cardio", trailing: entries.isEmpty ? nil : "\(entries.count)")
            if entries.isEmpty {
                Fine("Log a walk, ride, or other cardio. This does not change the lifting session.")
            }
            ForEach(entries) { entry in
                CardioRow(entry: entry) { editing = entry }
            }
            Button("Log cardio") {
                guard account.allow(.logCardio) else { return }
                adding = true
            }
                .buttonStyle(.ghostFull)
                .accessibilityIdentifier("logCardio")
        }
        .sheet(isPresented: $adding) {
            CardioEditor(existing: nil, sessionKey: nil)
        }
        .sheet(item: $editing) { entry in
            CardioEditor(existing: entry, sessionKey: entry.sessionKey)
        }
    }
}

struct CardioSessionSection: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    var sessionKey: String
    @State private var editing: CardioLog?
    @State private var adding = false

    var body: some View {
        let entries = store.state.cardioLogs.filter { $0.sessionKey == sessionKey }
        VStack(alignment: .leading, spacing: 10) {
            SectionHead("Cardio", trailing: "Optional")
            Fine("Add cardio for this session, such as a walk after the lifts.")
            ForEach(entries) { entry in
                CardioRow(entry: entry) { editing = entry }
            }
            Button("Log cardio") {
                guard account.allow(.logCardio) else { return }
                adding = true
            }
                .buttonStyle(.ghostFull)
        }
        .sheet(isPresented: $adding) {
            CardioEditor(existing: nil, sessionKey: sessionKey)
        }
        .sheet(item: $editing) { entry in
            CardioEditor(existing: entry, sessionKey: entry.sessionKey)
        }
    }
}

struct CardioHistorySection: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var editing: CardioLog?

    var body: some View {
        let entries = Array(store.state.cardioLogs.prefix(6))
        VStack(alignment: .leading, spacing: 10) {
            SectionHead("Cardio")
            if entries.isEmpty {
                Fine("Cardio you log on Today or in a session shows up here.")
            } else {
                ForEach(entries) { entry in
                    CardioRow(entry: entry) { editing = entry }
                }
            }
        }
        .sheet(item: $editing) { entry in
            CardioEditor(existing: entry, sessionKey: entry.sessionKey)
        }
    }
}

private struct CardioRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var entry: CardioLog
    var onEdit: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.activity).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(Logic.cardioSummary(entry)).font(.system(size: 14)).foregroundStyle(theme.muted)
                    Text(Logic.calorieLabel(Logic.cardioCalories(entry, profile: store.state.profile))).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink)
                    if !entry.notes.isEmpty {
                        Text(entry.notes).font(.system(size: 13)).foregroundStyle(theme.faint)
                    }
                    Text(entry.date).font(.system(size: 12)).foregroundStyle(theme.faint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button("Delete") { store.deleteCardio(entry.id) }
                .buttonStyle(.ghostSmall)
                .accessibilityLabel("Delete \(entry.activity)")
        }
        .card(padding: 12)
    }
}

struct CardioEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var existing: CardioLog?
    var sessionKey: String?

    @State private var preset = "Incline walk"
    @State private var custom = ""
    @State private var minutes = ""
    @State private var miles = ""
    @State private var incline = ""
    @State private var speed = ""
    @State private var notes = ""
    @State private var loaded = false

    private var activity: String {
        preset == "Other" ? custom.trimmingCharacters(in: .whitespacesAndNewlines) : preset
    }

    private var canSave: Bool {
        !activity.isEmpty && Logic.parseCardioNumber(minutes, max: 600) != nil && optionalOK(miles, max: 200) && optionalOK(incline, max: 40) && optionalOK(speed, max: 30)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Kicker("Activity")
                    FlowLayout {
                        ForEach(Logic.cardioPresets, id: \.self) { name in
                            Chip(label: name, on: preset == name) { preset = name }
                        }
                        Chip(label: "Other", on: preset == "Other") { preset = "Other" }
                    }
                    if preset == "Other" {
                        LabeledField(label: "Custom activity", placeholder: "Activity", text: $custom)
                    }
                    LabeledField(label: "Minutes", placeholder: "30", text: $minutes, keyboard: .decimalPad)
                    LabeledField(label: "Miles", placeholder: "Optional", text: $miles, keyboard: .decimalPad)
                    LabeledField(label: "Incline %", placeholder: "Optional", text: $incline, keyboard: .decimalPad)
                    LabeledField(label: "Speed mph", placeholder: "Optional", text: $speed, keyboard: .decimalPad)
                    LabeledField(label: "Notes", placeholder: "Optional", text: $notes, axis: .vertical)
                    if !minutes.isEmpty && Logic.parseCardioNumber(minutes, max: 600) == nil {
                        FieldError(text: "Enter minutes greater than 0.")
                    }
                    Button(existing == nil ? "Save cardio" : "Save changes") { save() }
                        .buttonStyle(.primaryFull)
                        .disabled(!canSave)
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle(existing == nil ? "Log cardio" : "Edit cardio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .numberPadDone()
        }
        .onAppear(perform: load)
    }

    private func optionalOK(_ text: String, max: Double) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || Logic.parseCardioNumber(text, max: max) != nil
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let existing else { return }
        if Logic.cardioPresets.contains(existing.activity) {
            preset = existing.activity
        } else {
            preset = "Other"
            custom = existing.activity
        }
        minutes = Logic.trimNumber(existing.minutes)
        miles = existing.miles.map(Logic.trimNumber) ?? ""
        incline = existing.incline.map(Logic.trimNumber) ?? ""
        speed = existing.speed.map(Logic.trimNumber) ?? ""
        notes = existing.notes
    }

    private func save() {
        guard account.allow(.logCardio) else { return }
        guard let duration = Logic.parseCardioNumber(minutes, max: 600), !activity.isEmpty else { return }
        let log = CardioLog(
            id: existing?.id ?? Logic.uid("cardio"),
            date: existing?.date ?? BodyStats.todayStr(),
            activity: activity,
            minutes: duration,
            miles: miles.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : Logic.parseCardioNumber(miles, max: 200),
            incline: incline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : Logic.parseCardioNumber(incline, max: 40),
            speed: speed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : Logic.parseCardioNumber(speed, max: 30),
            notes: notes,
            sessionKey: sessionKey
        )
        store.saveCardio(log)
        dismiss()
    }
}
