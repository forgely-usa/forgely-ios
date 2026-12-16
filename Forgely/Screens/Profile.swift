import SwiftUI

struct ProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @State private var editing = false
    @State private var confirmReset = false

    var body: some View {
        let state = store.state
        let p = state.profile
        ScrollViewReader { proxy in
            Screen {
                Kicker("Lifter")
                Headline("You")
                VStack(spacing: 8) {
                    AvatarView(name: p.name.isEmpty ? "You" : p.name, hue: 22, size: 76)
                    Text(p.name.isEmpty ? "Your name" : p.name).font(Fonts.display(24)).foregroundStyle(theme.ink)
                    Text(p.bio).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    TextLink("Edit name and bio") { editing = true }
                }
                .frame(maxWidth: .infinity)
                FlowLayout {
                    TagChip(label: p.goal.label, on: true)
                    TagChip(label: p.experience.label)
                    TagChip(label: "\(p.daysPerWeek) days")
                    TagChip(label: p.equipment.label)
                    TagChip(label: p.diet.label)
                }
                HStack {
                    StatTile(value: "\(Logic.loggedSessions(state.logs))", label: "Sessions")
                    StatTile(value: "\(state.meals.values.filter(\.eaten).count)", label: "Meals")
                    StatTile(value: "\(state.prs.count)", label: "PRs")
                }
                .card(padding: 14)
                if let program = Logic.getProgram(state, state.activeProgramId) {
                    Kicker("Following")
                    Button { router.push(.program(program.id)) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(program.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                                Text("Week \(state.week) of \(program.weeks)").font(.system(size: 14)).foregroundStyle(theme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(theme.faint)
                        }
                        .card(padding: 14)
                    }
                    .buttonStyle(.plain)
                }
                StatsSections()
                SectionHead("Personal records")
                if state.prs.isEmpty {
                    Fine("Log a heavier set to put a record here.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(state.prs.prefix(6)) { pr in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(pr.exercise).foregroundStyle(theme.ink).font(.system(size: 16, weight: .semibold))
                                    Text(pr.detail).font(.system(size: 13)).foregroundStyle(theme.muted)
                                }
                                Spacer()
                                Text(Logic.loadLine(pr.weight, pr.reps)).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.accent2)
                            }
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                        }
                    }
                    .card(padding: 14)
                }
                SwitchRoleCard().id("links")
                // Lifter view: no Creator studio or Sales and payouts links here.
                VStack(spacing: 0) {
                    LinkRow(title: "Notifications") { router.push(.notifications) }
                    LinkRow(title: "Edit setup") {
                        router.onboardingStartStep = 0
                        router.flow = .lifter
                    }
                    LinkRow(title: "Reset this phone", chevron: false) { confirmReset = true }
                }
                .accessibilityIdentifier("profileLinks")
                Fine("Fictional sample data. Nobody here is a real person, and nothing is charged.")
            }
            .onAppear {
                if let anchor = router.profileAnchor {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { proxy.scrollTo(anchor, anchor: .top) }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editing) { EditNameSheet() }
        .confirmationDialog("Reset this phone?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset everything", role: .destructive) {
                store.reset()
                router.reset(to: .today)
                router.flow = .splash
            }
        } message: {
            Text("This clears your program, logs, stats, and creator studio on this phone.")
        }
    }
}

struct EditNameSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var bio = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit name and bio").font(Fonts.display(22)).foregroundStyle(theme.ink)
            LabeledField(label: "Name", placeholder: "Your name", text: $name)
            LabeledField(label: "Bio", placeholder: "A line about your training", text: $bio, axis: .vertical)
            Button("Save") {
                store.patchProfile {
                    $0.name = name.trimmingCharacters(in: .whitespaces)
                    $0.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                store.notify("Profile saved.")
                dismiss()
            }
            .buttonStyle(.primaryFull)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
        }
        .padding(24)
        .background(theme.bg.ignoresSafeArea())
        .onAppear { name = store.state.profile.name; bio = store.state.profile.bio }
        .presentationDetents([.medium])
    }
}

/// "Demo both sides": switch between athlete and creator views without losing data.
struct SwitchRoleCard: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        let state = store.state
        let creator = state.profile.role == .creator
        VStack(alignment: .leading, spacing: 8) {
            Kicker("Demo both sides")
            Text(creator ? "You’re in creator view" : "You’re in athlete view").font(.system(size: 18, weight: .bold)).foregroundStyle(theme.ink)
            Text(creator || state.creator.setup ? "Switching keeps all your data. Nothing is cleared." : "First time, you’ll set up your creator profile. Your athlete data stays put.")
                .font(.system(size: 14)).foregroundStyle(theme.muted)
            Button {
                if creator {
                    store.setRole(.lifter)
                    router.reset(to: .today)
                } else if !state.creator.setup {
                    router.setupFromSwitch = true
                    router.flow = .creatorSetup
                } else {
                    store.setRole(.creator)
                    router.reset(to: .dashboard)
                }
            } label: {
                Label(creator ? "Switch to athlete view" : "Switch to creator view", systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.ghostFull)
            .accessibilityIdentifier("switchRole")
        }
        .card(highlight: true)
    }
}
