import SwiftUI
import PhotosUI

struct ProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @State private var tab: ProfileTab = .posts
    @State private var presentedSheet: ProfileSheet?

    var body: some View {
        let state = store.state
        let p = state.profile
        ScrollViewReader { proxy in
            Screen {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Kicker("Lifter")
                        Headline("You")
                    }
                    Spacer()
                    Button { router.push(.settings) } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(theme.card))
                            .overlay(Circle().stroke(theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("profileSettings")
                }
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
                    if !p.bio.isEmpty {
                        Text(p.bio).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    }
                    FollowCountsRow(followers: account.ownFollowerCount, following: account.ownFollowingCount)
                    Button("Edit profile") { presentedSheet = .edit }
                        .buttonStyle(.ghostFull)
                }
                .frame(maxWidth: .infinity)
                ProfileTabBar(selection: $tab)
                switch tab {
                case .posts:
                    ProfilePostsTab(posts: ProfileContent.ownPosts(state, social: account.socialFeed))
                case .stats:
                    ProfileOwnStatsTab { launch in presentedSheet = .share(launch) }
                case .programs:
                    OwnProfileProgramsTab()
                }
                EmptyView().id("links")
            }
            .onAppear {
                if let anchor = router.profileAnchor {
                    if anchor == "links" { router.push(.settings) }
                    else { tab = .stats }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { proxy.scrollTo(anchor, anchor: .top) }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .numberPadDone()
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .edit:
                EditNameSheet()
            case .share(let launch):
                ShareCardSheet(launch: launch)
            }
        }
        .task {
            if account.isSignedIn {
                await account.refreshSocialGraph()
                await account.refreshOwnFollowCounts()
            } else {
                account.ownFollowingCount = store.state.followingIds.count
            }
        }
    }
}

struct FollowCountsRow: View {
    @Environment(\.theme) private var theme
    var followers: Int
    var following: Int

    var body: some View {
        HStack(spacing: 0) {
            countTile(followers, "Followers")
            Rectangle().fill(theme.line).frame(width: 1, height: 36)
            countTile(following, "Following")
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(followers) followers, \(following) following")
        .accessibilityIdentifier("followCounts")
    }

    private func countTile(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(Fonts.display(22)).foregroundStyle(theme.ink)
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ProfileTabBar: View {
    @Environment(\.theme) private var theme
    @Binding var selection: ProfileTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProfileTab.allCases) { tab in
                let on = tab == selection
                Button { selection = tab } label: {
                    VStack(spacing: 8) {
                        Text(tab.label)
                            .font(.system(size: 15, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? theme.ink : theme.muted)
                        Rectangle()
                            .fill(on ? theme.accent : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 4)
        .accessibilityIdentifier("profileTabs")
    }
}

struct ProfilePostsTab: View {
    var posts: [FeedPost]
    var emptyMessage: String = "Share a session or a photo from Feed to start your post history."

    var body: some View {
        if posts.isEmpty {
            EmptyStateView(title: "No posts yet", message: emptyMessage)
                .card()
        } else {
            ForEach(posts) { post in PostCard(post: post) }
        }
    }
}

struct ProfileProgramsTab: View {
    var programs: [Program]
    var emptyMessage: String

    var body: some View {
        if programs.isEmpty {
            EmptyStateView(title: "No public programs", message: emptyMessage)
                .card()
        } else {
            Fine("\(programs.count) public program\(programs.count == 1 ? "" : "s")")
            ForEach(programs) { program in ProgramCard(program: program) }
        }
    }
}

struct OwnProfileProgramsTab: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme

    var body: some View {
        let published = ProfileContent.ownPrograms(store.state)
        let drafts = ProfileContent.ownProgramRows(store.state).filter { !$0.draft.published }
        if published.isEmpty && drafts.isEmpty {
            EmptyStateView(title: "No public programs", message: "Publish a program in The Forge to show it here.")
                .card()
        }
        if !published.isEmpty {
            Fine("\(published.count) published")
            ForEach(published) { program in
                VStack(alignment: .leading, spacing: 8) {
                    ProgramCard(program: program)
                    HStack {
                        RowTag(text: "Published")
                        Spacer()
                        Button("Edit") { router.push(.studio(program.id)) }.buttonStyle(.ghostSmall)
                        Button("Unpublish") {
                            Task {
                                await account.setProgramPublished(false, id: program.id)
                                store.notify("\(program.title) is private again.")
                            }
                        }
                        .buttonStyle(.ghostSmall)
                    }
                }
            }
        }
        if !drafts.isEmpty {
            SectionHead("Private drafts")
            ForEach(drafts, id: \.id) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.draft.title.isEmpty ? "Untitled program" : item.draft.title)
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                        Text("Private").font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Button("Edit") { router.push(.studio(item.id)) }.buttonStyle(.ghostSmall)
                    Button("Publish") {
                        guard account.allow(.publishProgram) else { return }
                        Task {
                            await account.setProgramPublished(true, id: item.id)
                            store.notify("\((item.draft.title.isEmpty ? "Untitled program" : item.draft.title)) is live in Discover.")
                        }
                    }
                    .buttonStyle(.ghostSmall)
                }
                .card(padding: 12)
            }
        }
    }
}

private enum ProfileSheet: Identifiable {
    case edit
    case share(ShareCardLaunch)

    var id: String {
        switch self {
        case .edit: "edit-profile"
        case .share(let launch): "share-\(launch.id.uuidString)"
        }
    }
}

struct ProfileOwnStatsTab: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var onShare: (ShareCardLaunch) -> Void

    var body: some View {
        let state = store.state
        HStack {
            StatTile(value: "\(Logic.loggedSessions(state.logs))", label: "Sessions")
            StatTile(value: "\(state.cardioLogs.count)", label: "Cardio")
            StatTile(value: "\(state.prs.count)", label: "PRs")
            StatTile(value: "\(ProfileContent.streakDays(state))", label: "Streak")
        }
        .card(padding: 14)
        Button("Share Program Recap") {
            onShare(.profileRecap())
        }
        .buttonStyle(.primaryFull)
        .accessibilityIdentifier("shareProgramRecap")
        SectionHead("Personal records")
        if state.prs.isEmpty {
            Fine("Log a heavier set to put a record here.")
        } else {
            VStack(spacing: 0) {
                ForEach(state.prs.prefix(8)) { pr in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(pr.exercise).foregroundStyle(theme.ink).font(.system(size: 16, weight: .semibold))
                            Text(pr.detail).font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Text(Logic.loadLine(pr.weight, pr.reps)).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.accent2)
                        Button {
                            onShare(.profilePR(id: pr.id))
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.accent2)
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Share \(pr.exercise) PR")
                        .accessibilityIdentifier("shareProfilePR")
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                }
            }
            .card(padding: 14)
        }
        SectionHead("Recent activity")
        let workouts = ProfileContent.recentWorkouts(state)
        let cardio = ProfileContent.recentCardio(state)
        if workouts.isEmpty && cardio.isEmpty {
            Fine("Finish a session or log cardio to fill this list.")
        }
        ForEach(workouts, id: \.key) { item in
            let sessionName = ShareCards.workoutCard(from: state, sessionKey: item.key).sessionName
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sessionName).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(item.key).font(.system(size: 13)).foregroundStyle(theme.muted)
                }
                Spacer()
                Text("Done").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent2)
                Button {
                    onShare(.profileWorkout(sessionKey: item.key))
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accent2)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share \(sessionName)")
                .accessibilityIdentifier("shareProfileWorkout")
            }
            .card(padding: 12)
        }
        CardioHistorySection()
        StatsSections()
    }
}

struct ProfileSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @State private var confirmReset = false

    var body: some View {
        Screen {
            Kicker("Settings")
            Headline("Account")
            AccountSection()
            SectionHead("Preferences")
            BodyStatsCard()
            ToggleRow(label: "Share PRs and activity on your public profile", on: Binding(
                get: { store.state.profile.shareStats },
                set: { value in store.patchProfile { $0.shareStats = value } }
            ))
            VStack(spacing: 0) {
                LinkRow(title: "Appearance") { router.push(.appearance) }
                LinkRow(title: "Notifications") { router.push(.notifications) }
                LinkRow(title: "Blocked users") { router.push(.blockedUsers) }
                LinkRow(title: "Edit setup") {
                    router.onboardingStartStep = 0
                    router.flow = .lifter
                }
                LinkRow(title: "Privacy Policy") { router.push(.privacyPolicy) }
                Link(destination: SupportContact.mailtoURL) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Support").font(.system(size: 17)).foregroundStyle(theme.ink)
                            Text(SupportContact.email).font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Image(systemName: "envelope").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.muted)
                    }
                    .padding(.vertical, 16)
                    .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("supportEmail")
                LinkRow(title: "Reset this phone", chevron: false) { confirmReset = true }
            }
            .accessibilityIdentifier("profileLinks")
            Fine("Fictional sample data. Nobody here is a real person, and nothing is charged.")
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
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
                guard let data = await PhotoImport.data(from: picked),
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
    @State private var bio = ""
    @State private var editingUsername = false

    private var shownHandle: String {
        let shown = Username.display(account.currentUsername())
        return shown.isEmpty ? "Add a username" : shown
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit name and bio").font(Fonts.display(22)).foregroundStyle(theme.ink)
            LabeledField(label: "Name", placeholder: "Your name", text: $name)
            VStack(alignment: .leading, spacing: 8) {
                Kicker("Username")
                Text(shownHandle)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.accent2)
                    .accessibilityIdentifier("editProfileHandle")
                Button("Edit username") { editingUsername = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accent2)
                    .accessibilityIdentifier("editUsername")
            }
            LabeledField(label: "Bio", placeholder: "A line about your training", text: $bio, axis: .vertical)
                .accessibilityIdentifier("editProfileBio")
            Button("Save") {
                store.patchProfile {
                    $0.name = name.trimmingCharacters(in: .whitespaces)
                    $0.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                store.notify("Profile saved.")
                dismiss()
            }
            .buttonStyle(.primaryFull)
            .disabled(!UsernameEdit.nameBioCanSave(name: name))
            .accessibilityIdentifier("saveNameBio")
            Spacer()
        }
        .padding(24)
        .background(theme.bg.ignoresSafeArea())
        .onAppear {
            name = store.state.profile.name
            bio = store.state.profile.bio
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $editingUsername) {
            EditUsernameSheet()
        }
    }
}

struct EditUsernameSheet: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var handle = ""
    @State private var saving = false

    private var current: String { account.currentUsername() }
    private var status: UsernameStatus {
        UsernameEdit.status(for: handle, current: current, remote: account.usernameEditStatus)
    }
    private var statusLabel: String {
        if let error = account.usernameEditError, !error.isEmpty { return error }
        return UsernameEdit.label(for: handle, current: current, status: account.usernameEditStatus)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit username").font(Fonts.display(22)).foregroundStyle(theme.ink)
            LabeledField(label: "Username", placeholder: "yourname", text: $handle)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("usernameEditField")
                .onChange(of: handle) { _, value in
                    let normalized = Username.normalize(value)
                    if value != normalized && !value.hasPrefix("@") {
                        handle = normalized
                    }
                    account.scheduleUsernameEditCheck(handle)
                }
            Fine(Username.rules)
            if !statusLabel.isEmpty {
                Text(statusLabel)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .accessibilityIdentifier("usernameEditStatus")
            }
            Button(saving ? "Saving…" : "Save") {
                Task { await save() }
            }
            .buttonStyle(.primaryFull)
            .disabled(saving || !account.usernameEditCanSave(handle))
            .accessibilityIdentifier("saveUsername")
            Button("Cancel") { dismiss() }
                .buttonStyle(.ghostFull)
            Spacer()
        }
        .padding(24)
        .background(theme.bg.ignoresSafeArea())
        .onAppear {
            handle = current
            account.scheduleUsernameEditCheck(handle)
        }
        .presentationDetents([.medium, .large])
    }

    private var statusColor: Color {
        if account.usernameEditError != nil { return Color(hex: 0xff8a7a) }
        switch status {
        case .available: return theme.accent
        case .taken, .invalid: return Color(hex: 0xff8a7a)
        default: return theme.muted
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        if let error = await account.saveUsername(handle) {
            account.usernameEditError = error
            return
        }
        dismiss()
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
                        Text(item.draft.published ? "Public · In Discover" : "Private").font(.system(size: 13)).foregroundStyle(theme.muted)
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
                 : "A program you publish is free and shows on your profile and in Discover.")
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
