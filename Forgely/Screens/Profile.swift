import SwiftUI
import PhotosUI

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
                    AvatarPhotoButton(name: p.name.isEmpty ? "You" : p.name, hue: 22, file: p.avatarFile, creator: false)
                    HStack(spacing: 8) {
                        Text(p.name.isEmpty ? "Your name" : p.name).font(Fonts.display(24)).foregroundStyle(theme.ink)
                        if p.isCreator { CreatorBadge(small: true) }
                    }
                    Text({
                        let shown = Username.display(p.handle.isEmpty ? state.creator.handle : p.handle)
                        return shown.isEmpty ? "Add a username" : shown
                    }())
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.accent2)
                        .accessibilityIdentifier("profileHandle")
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
                    StatTile(value: "\(state.cardioLogs.count)", label: "Cardio")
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
                AccountSection()
                StatsSections()
                CardioHistorySection()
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
                EmptyView().id("links")
                // Lifter view: no Creator studio or Sales and payouts links here.
                VStack(spacing: 0) {
                    LinkRow(title: "Appearance") { router.push(.appearance) }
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
        .numberPadDone()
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

struct AvatarPhotoButton: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var name: String
    var hue: Double
    var file: String?
    var creator: Bool
    @State private var item: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 8) {
            PhotosPicker(selection: $item, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    AvatarView(name: name, hue: hue, size: 76, photoFile: file)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.btnInk)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.accent))
                        .overlay(Circle().stroke(theme.bg, lineWidth: 2))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(file == nil ? "Add profile photo" : "Change profile photo")
            if file != nil {
                Button("Remove photo") { store.setAvatar(nil, creator: creator) }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.muted)
            } else {
                Text("Add a photo").font(.system(size: 13)).foregroundStyle(theme.faint)
            }
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self),
                      let name = LocalImages.saveJPEG(data, maxPixel: 512) else { return }
                await MainActor.run { store.setAvatar(name, creator: creator) }
            }
        }
    }
}

struct AppearanceSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        Screen {
            Kicker("Settings")
            Headline("Appearance")
            Lede("Pick a color and a mode. Forgely updates right away, and the choice stays on this phone. Creator view keeps its own background and uses the color on buttons and links.")
            SectionHead("Mode")
            ForEach(AppearanceMode.allCases) { mode in
                OptionRow(title: mode.label, copy: modeCopy(mode), on: store.state.appearance == mode) {
                    store.setAppearance(mode)
                }
            }
            SectionHead("Accent")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 14) {
                ForEach(AccentColor.allCases) { accent in
                    let on = store.state.accent == accent
                    Button { store.setAccent(accent) } label: {
                        VStack(spacing: 6) {
                            Circle().fill(Theme.swatch(accent))
                                .frame(width: 46, height: 46)
                                .overlay(Circle().stroke(on ? theme.ink : theme.line, lineWidth: on ? 3 : 1))
                                .padding(3)
                            Text(accent.label).font(.system(size: 12, weight: on ? .bold : .regular)).foregroundStyle(on ? theme.ink : theme.muted)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accent.label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Fine("Ember is the original orange. Dark is how the app looks until you change it. Buttons, rings, and links pick up the color immediately.")
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func modeCopy(_ mode: AppearanceMode) -> String {
        switch mode {
        case .system: "Match the iPhone’s Light or Dark setting."
        case .light: "Warm paper background."
        case .dark: "The original Forgely look."
        }
    }
}

struct EditNameSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var handle = ""
    @State private var bio = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit name and bio").font(Fonts.display(22)).foregroundStyle(theme.ink)
            LabeledField(label: "Name", placeholder: "Your name", text: $name)
            UsernameField(handle: $handle)
            LabeledField(label: "Bio", placeholder: "A line about your training", text: $bio, axis: .vertical)
            Button("Save") {
                store.patchProfile {
                    $0.name = name.trimmingCharacters(in: .whitespaces)
                    $0.handle = Username.normalize(handle)
                    $0.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                store.state.creator.handle = Username.display(handle)
                store.notify("Profile saved.")
                dismiss()
            }
            .buttonStyle(.primaryFull)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !account.usernameCanSave(handle))
            Spacer()
        }
        .padding(24)
        .background(theme.bg.ignoresSafeArea())
        .onAppear {
            name = store.state.profile.name
            handle = Username.normalize(store.state.profile.handle.isEmpty ? store.state.creator.handle : store.state.profile.handle)
            bio = store.state.profile.bio
        }
        .presentationDetents([.medium, .large])
    }
}

struct ForgeView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme

    var body: some View {
        let state = store.state
        let sections = Logic.forgeSections(isCreator: state.profile.isCreator)
        let mine = Logic.draftList(state).filter { item in
            if item.id == DRAFT_ID && !state.profile.isCreator && !item.draft.published { return false }
            return true
        }
        Screen {
            Kicker("Studio")
            Headline("The Forge")
            Lede(sections.contains(.dashboard)
                 ? "Build programs, run their communities, and see how they’re doing."
                 : "Build a program and publish it for free. Upgrade when you want to sell it.")
            if sections.contains(.becomeCreator) {
                BecomeCreatorCard()
            }
            SectionHead("My programs")
            Button {
                let id = Logic.uid("prog")
                var draft = blankDraft()
                draft.tags = Array(state.creator.goals.prefix(2))
                draft.goal = goalFromTags(draft.tags, fallback: state.profile.goal)
                store.addProgram(id, draft)
                router.push(.studio(id))
            } label: { Label("Build a program", systemImage: "plus") }
            .buttonStyle(.primaryFull)
            .accessibilityIdentifier("buildProgram")
            if mine.isEmpty {
                Fine("No programs yet.")
            }
            ForEach(mine, id: \.id) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.draft.title.isEmpty ? "Untitled program" : item.draft.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                        Text(item.draft.published ? (state.profile.isCreator ? "In Discover" : "On your profile") : "Draft").font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                    Spacer()
                    if item.draft.published {
                        Button("Community") { router.push(.community(item.id)) }.buttonStyle(.ghostSmall)
                    }
                    Button("Edit") { router.push(.studio(item.id)) }.buttonStyle(.ghostSmall)
                }
                .card(padding: 12)
            }
            Fine(state.profile.isCreator
                 ? "A published program is in Discover and can have a price. Open its community from the row, or from Feed."
                 : "A program you publish is free and shows on your profile. It is not listed in Discover.")
            if sections.contains(.dashboard) {
                SectionHead("Creator")
                VStack(spacing: 0) {
                    if sections.contains(.dashboard) { LinkRow(title: "Dashboard") { router.push(.dashboard) } }
                    if sections.contains(.earnings) { LinkRow(title: "Earnings") { router.push(.payouts) } }
                    if sections.contains(.creatorSettings) { LinkRow(title: "Creator settings") { router.push(.creatorSettings) } }
                    if sections.contains(.storefront) { LinkRow(title: "Public storefront preview") { router.push(.creator("me")) } }
                }
                .accessibilityIdentifier("creatorLinks")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct BecomeCreatorCard: View {
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Kicker("Creator")
            Text("Become a creator").font(.system(size: 18, weight: .bold)).foregroundStyle(theme.ink)
            Text("Price your programs, show them in Discover, and see earnings. Your training profile stays the same.")
                .font(.system(size: 14)).foregroundStyle(theme.muted)
            Button {
                router.setupFromSwitch = true
                router.flow = .creatorSetup
            } label: {
                Label("Become a creator", systemImage: "star.fill")
            }
            .buttonStyle(.primaryFull)
            .accessibilityIdentifier("becomeCreator")
        }
        .card(highlight: true)
    }
}
