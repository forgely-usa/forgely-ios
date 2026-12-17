import SwiftUI

struct MultiChips: View {
    var items: [Specialty]
    @Binding var value: [String]
    var body: some View {
        FlowLayout {
            ForEach(items) { item in
                let on = value.contains(item.id)
                Chip(label: item.label, on: on) {
                    if on { value.removeAll { $0 == item.id } } else { value.append(item.id) }
                }
            }
        }
    }
}

private let LEVEL_ITEMS: [Specialty] = Level.allCases.map { Specialty(id: $0.rawValue, label: $0.label, blurb: "") }

struct CreatorSetupView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @State private var step = 0
    @State private var name = ""
    @State private var handle = ""
    @State private var bio = ""
    @State private var goals: [String] = []
    @State private var styles: [String] = []
    @State private var equipment: [String] = []
    @State private var levels: [String] = []
    @State private var payoutName = ""
    @State private var cadence: PayoutCadence = .monthly
    @State private var loaded = false

    private var shownHandle: String { handle.isEmpty ? handleFrom(name) : handle }
    private var ready: Bool {
        switch step {
        case 0: return !name.trimmingCharacters(in: .whitespaces).isEmpty
        case 1: return !goals.isEmpty
        case 2: return !levels.isEmpty
        default: return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CreatorBadge()
                Spacer()
                Text("Creator setup · step \(step + 1) of 5").font(.system(size: 13)).foregroundStyle(theme.faint)
            }
            .padding(.horizontal, 24).padding(.top, 14)
            StepPips(count: 5, current: step).padding(.horizontal, 24).padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }.padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            HStack {
                Button("Back") { back() }.buttonStyle(.ghost)
                Spacer()
                Button(step == 4 ? "Create my studio" : "Continue") { next() }.buttonStyle(.primary).disabled(!ready).accessibilityIdentifier("setupContinue")
            }
            .padding(.horizontal, 24).padding(.bottom, 12)
        }
        .screenBackground()
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let c = store.state.creator
            name = c.displayName.isEmpty ? store.state.profile.name : c.displayName
            handle = c.handle
            bio = c.bio
            goals = c.goals
            styles = c.styles
            equipment = c.equipment
            levels = c.levels.map(\.rawValue)
            payoutName = c.payoutName
            cadence = c.payoutCadence
        }
    }

    private func back() {
        if step > 0 { step -= 1 } else if router.setupFromSwitch { router.reset(to: .profile) } else { router.flow = .role }
    }

    private func next() {
        guard ready else { return }
        if step < 4 { step += 1; return }
        var creator = CreatorProfile()
        creator.displayName = name.trimmingCharacters(in: .whitespaces)
        creator.handle = shownHandle
        creator.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        creator.goals = goals
        creator.styles = styles
        creator.equipment = equipment
        creator.levels = Level.allCases.filter { levels.contains($0.rawValue) }
        creator.payoutName = payoutName.trimmingCharacters(in: .whitespaces)
        creator.payoutCadence = cadence
        store.completeCreatorSetup(creator)
        router.reset(to: .dashboard)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case 0:
            Kicker("Your creator profile")
            Headline("Who are lifters following?")
            LabeledField(label: "Display name", placeholder: "Name on your programs", text: $name).accessibilityIdentifier("displayName")
            LabeledField(label: "Handle", placeholder: handleFrom(name), text: Binding(get: { handle }, set: { handle = normalizeHandle($0) }))
            LabeledField(label: "Bio", placeholder: "What you coach and who it’s for", text: Binding(get: { bio }, set: { bio = String($0.prefix(160)) }), axis: .vertical)
        case 1:
            Kicker("Goals and specialties")
            Headline("What do your programs help people do?")
            Lede("Pick every goal your programs target. Tag each program with these later.")
            ForEach(SampleData.shared.specialties) { item in
                OptionRow(title: item.label, copy: item.blurb, on: goals.contains(item.id)) {
                    if goals.contains(item.id) { goals.removeAll { $0 == item.id } } else { goals.append(item.id) }
                }
            }
        case 2:
            Kicker("Style and audience")
            Headline("How do you train people?")
            Fine("Training styles")
            MultiChips(items: SampleData.shared.styles, value: $styles)
            Fine("Equipment you program for")
            MultiChips(items: SampleData.shared.creatorEquipment, value: $equipment)
            Fine("Target experience level")
            MultiChips(items: LEVEL_ITEMS, value: $levels)
        case 3:
            Kicker("Payouts")
            Headline("Where should earnings go?")
            Lede("Forgely keeps 20% of each sale and pays out the rest. This is a placeholder: no bank, card, or tax details are collected here.")
            LabeledField(label: "Payout account nickname (optional)", placeholder: "e.g. Main checking", text: $payoutName)
            Fine("Payout schedule")
            SegmentedPills(options: [(PayoutCadence.weekly, "Weekly"), (PayoutCadence.monthly, "Monthly")], selection: $cadence)
        default:
            Kicker("Review")
            Headline("Your studio is ready.")
            VStack(alignment: .leading, spacing: 8) {
                Text(name.trimmingCharacters(in: .whitespaces)).font(Fonts.display(20)).foregroundStyle(theme.ink)
                Text(shownHandle).foregroundStyle(theme.muted)
                Text(bio.isEmpty ? "No bio yet." : bio).foregroundStyle(theme.ink)
                FlowLayout { ForEach(goals, id: \.self) { TagChip(label: specialtyLabel($0), on: true) } }
                Fine(Level.allCases.filter { levels.contains($0.rawValue) }.map(\.label).joined(separator: ", ")
                     + (styles.isEmpty ? "" : " · \(styles.count) style\(styles.count == 1 ? "" : "s")")
                     + (equipment.isEmpty ? "" : " · \(equipment.count) equipment type\(equipment.count == 1 ? "" : "s")"))
                Fine("Payouts \(cadence.rawValue)\(payoutName.isEmpty ? "" : " to \(payoutName)") (placeholder).")
            }
            .card()
            Fine("A sample program, Iron Basics, comes with your studio so the dashboard has numbers to show. Edit or unpublish it any time.")
        }
    }
}

struct CreatorSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var body: some View {
        @Bindable var store = store
        Screen {
            LabeledField(label: "Display name", placeholder: "Name on your programs", text: $store.state.creator.displayName)
            LabeledField(label: "Handle", placeholder: handleFrom(store.state.creator.displayName),
                         text: Binding(get: { store.state.creator.handle }, set: { store.state.creator.handle = normalizeHandle($0) }))
            LabeledField(label: "Bio", placeholder: "What you coach and who it’s for", text: $store.state.creator.bio, axis: .vertical)
            SectionHead("Goals and specialties")
            MultiChips(items: SampleData.shared.specialties, value: $store.state.creator.goals)
            SectionHead("Training styles")
            MultiChips(items: SampleData.shared.styles, value: $store.state.creator.styles)
            SectionHead("Equipment")
            MultiChips(items: SampleData.shared.creatorEquipment, value: $store.state.creator.equipment)
            SectionHead("Target experience")
            MultiChips(items: LEVEL_ITEMS, value: Binding(get: { store.state.creator.levels.map(\.rawValue) },
                                                       set: { next in store.state.creator.levels = Level.allCases.filter { next.contains($0.rawValue) } }))
            SectionHead("Payouts")
            LabeledField(label: "Payout account nickname", placeholder: "e.g. Main checking", text: $store.state.creator.payoutName)
            SegmentedPills(options: [(PayoutCadence.weekly, "Weekly"), (PayoutCadence.monthly, "Monthly")], selection: $store.state.creator.payoutCadence)
            Fine("Placeholder only. No bank, card, or tax details are collected.")
        }
        .navigationTitle("Creator settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CreatorHead: View {
    var kicker: String
    var title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Kicker(kicker); CreatorBadge(small: true) }
            Headline(title)
        }
    }
}

struct CreatorProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        let state = store.state
        let c = state.creator
        let stats = creatorStats(Logic.draftList(state))
        let name = c.displayName.isEmpty ? (state.profile.name.isEmpty ? "Your name" : state.profile.name) : c.displayName
        Screen {
            CreatorHead(kicker: "Creator", title: "Profile")
            VStack(spacing: 8) {
                AvatarPhotoButton(name: name, hue: 170, file: c.avatarFile, creator: true)
                Text(name).font(Fonts.display(24)).foregroundStyle(theme.ink)
                Text(c.handle.isEmpty ? handleFrom(c.displayName) : c.handle).foregroundStyle(theme.muted)
                Text(c.bio.isEmpty ? state.profile.bio : c.bio).foregroundStyle(theme.ink).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            FlowLayout {
                ForEach(c.goals, id: \.self) { TagChip(label: specialtyLabel($0), on: true) }
                ForEach(c.levels, id: \.self) { TagChip(label: $0.label) }
            }
            HStack {
                StatTile(value: "\(stats.programs.filter(\.published).count)", label: "Live programs")
                StatTile(value: "\(stats.followers)", label: "Subscribers")
                StatTile(value: "\(stats.completions)", label: "Completions")
            }
            .card(padding: 14)
            SwitchRoleCard()
            VStack(spacing: 0) {
                LinkRow(title: "Training week") { router.push(.trainingWeek) }
                LinkRow(title: "Appearance") { router.push(.appearance) }
                LinkRow(title: "Creator settings") { router.push(.creatorSettings) }
                LinkRow(title: "Public storefront preview") { router.push(.creator("me")) }
                LinkRow(title: "Notifications") { router.push(.notifications) }
            }
            Fine("Fictional sample data. Nothing here is charged, and nobody is a real person.")
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}
