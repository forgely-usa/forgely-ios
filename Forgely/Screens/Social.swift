import SwiftUI

struct UsernameField: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var label: String = "Username"
    @Binding var handle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledField(label: label, placeholder: "yourname", text: $handle)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("usernameField")
                .onChange(of: handle) { _, value in
                    let normalized = Username.normalize(value)
                    if value != normalized && !value.hasPrefix("@") {
                        handle = normalized
                    }
                    account.scheduleUsernameCheck(handle)
                }
            Fine("3–24 characters: lowercase letters, numbers, and underscores.")
            if !account.usernameStatus.label.isEmpty {
                Text(account.usernameStatus.label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .accessibilityIdentifier("usernameStatus")
            }
        }
        .onAppear { account.scheduleUsernameCheck(handle) }
    }

    private var statusColor: Color {
        switch account.usernameStatus {
        case .available: return theme.accent
        case .taken, .invalid: return Color(hex: 0xff8a7a)
        case .current: return theme.muted
        default: return theme.muted
        }
    }
}

struct FindLiftersButton: View {
    @Environment(Router.self) private var router
    var title: String = "Find lifters"
    var body: some View {
        Button(title) { router.push(.findLifters) }
            .buttonStyle(.ghostFull)
            .accessibilityIdentifier("findLifters")
    }
}

struct FindLiftersView: View {
    @Environment(AccountSession.self) private var account
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var results: [PublicProfile] = []
    @State private var searching = false

    var body: some View {
        Screen {
            Kicker("People")
            Headline("Find lifters")
            Lede("Search by @username or display name. Follow someone to see their posts on Feed.")
            if !account.backendConfigured {
                Fine("This build is in local mode. Add cloud accounts to search real lifters.")
            } else if !account.isSignedIn {
                Fine("Sign in to follow people. You can still search public profiles.")
            }
            LabeledField(label: "Search", placeholder: "@username or name", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("lifterSearch")
            if searching { Fine("Searching…") }
            ForEach(results) { person in
                LifterResultRow(person: person)
            }
            if !searching, !query.trimmingCharacters(in: .whitespaces).isEmpty, results.isEmpty {
                EmptyStateView(title: "No lifters found", message: "Try another username or name.")
            }
        }
        .navigationTitle("Find lifters")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: query) { _, value in
            Task { await runSearch(value) }
        }
    }

    private func runSearch(_ value: String) async {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            return
        }
        searching = true
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard query == value else { return }
        results = await account.searchUsers(trimmed)
        searching = false
    }
}

struct LifterResultRow: View {
    @Environment(AccountSession.self) private var account
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var person: PublicProfile

    var body: some View {
        let live = account.socialAuthors[person.id] ?? person
        HStack(spacing: 12) {
            Button { router.push(.lifter(person.id)) } label: {
                HStack(spacing: 12) {
                    AvatarView(name: live.shownName, hue: 28, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(live.shownName).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                            if live.isCreator { CreatorBadge(small: true) }
                        }
                        Text(live.shownHandle).font(.system(size: 13)).foregroundStyle(theme.muted)
                        if !live.bio.isEmpty {
                            Text(live.bio).font(.system(size: 13)).foregroundStyle(theme.faint).lineLimit(2)
                        }
                        Text(live.isFollowing ? "Following" : "Not following")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            if live.isFollowing {
                Button("Following") {
                    Task { await account.toggleFollow(person.id) }
                }
                .buttonStyle(.ghostSmall)
            } else {
                Button("Follow") {
                    Task { await account.toggleFollow(person.id) }
                }
                .buttonStyle(.primarySmall)
            }
        }
        .card(padding: 12)
    }
}

struct PublicLifterView: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var userId: String
    @State private var profile: PublicProfile?
    @State private var posts: [FeedPost] = []
    @State private var programs: [Program] = []
    @State private var stats = PublicProfileStats.hidden
    @State private var tab: ProfileTab = .posts

    var body: some View {
        let live = account.socialAuthors[userId] ?? account.socialAuthors[SocialID.normalize(userId)] ?? profile
        Screen {
            if let error = account.socialError {
                Text(error)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(hex: 0xff8a7a))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let live {
                VStack(spacing: 8) {
                    AvatarView(name: live.shownName, hue: 28, size: 80)
                    HStack(spacing: 8) {
                        Text(live.shownName).font(Fonts.display(26)).foregroundStyle(theme.ink)
                        if live.isCreator { CreatorBadge(small: true) }
                    }
                    Text(live.shownHandle).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.accent2)
                    if !live.bio.isEmpty {
                        Text(live.bio).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    }
                    FollowCountsRow(followers: live.followerCount, following: live.followingCount)
                    if live.isFollowing {
                        Button("Following") {
                            Task { await account.toggleFollow(userId) }
                        }
                        .buttonStyle(.ghostFull)
                    } else {
                        Button("Follow") {
                            Task { await account.toggleFollow(userId) }
                        }
                        .buttonStyle(.primaryFull)
                    }
                }
                .frame(maxWidth: .infinity)
                ProfileTabBar(selection: $tab)
                switch tab {
                case .posts:
                    ProfilePostsTab(posts: posts, emptyMessage: "No public posts yet.")
                case .stats:
                    PublicStatsTab(stats: stats)
                case .programs:
                    ProfileProgramsTab(programs: programs, emptyMessage: "No public programs yet.")
                }
            } else {
                Fine("Loading profile…")
            }
        }
        .navigationTitle(live?.shownName ?? "Lifter")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Report") {
                        account.presentReport(.user(id: userId, name: live?.shownName ?? "this lifter"))
                    }
                    if SafetyFilter.isBlocked(userId, blocked: store.state.blockedAuthorIds) {
                        Button("Unblock") {
                            Task { await account.unblockSocialUser(userId) }
                        }
                    } else {
                        Button("Block", role: .destructive) {
                            Task { await account.blockSocialUser(userId) }
                            store.notify("\((live?.shownName ?? "This lifter")) is blocked.")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Profile actions")
            }
        }
        .task { await load() }
        .onChange(of: account.socialAuthors[userId]?.followerCount) { _, _ in
            if let live = account.socialAuthors[userId] { profile = live }
        }
    }

    private func load() async {
        profile = await account.loadPublicProfile(userId)
        posts = await account.loadPublicPosts(authorId: userId)
        let live = account.socialAuthors[userId] ?? profile
        programs = await account.loadPublicPrograms(ownerId: SocialID.normalize(userId), ownerName: live?.shownName ?? "Lifter", isCreator: live?.isCreator ?? false)
        stats = await account.loadPublicStats(userId: userId)
    }
}

struct PublicStatsTab: View {
    @Environment(\.theme) private var theme
    var stats: PublicProfileStats

    var body: some View {
        if !stats.shared {
            EmptyStateView(title: "Stats are private", message: "This lifter is not sharing PRs or recent activity.")
                .card()
        } else {
            HStack {
                StatTile(value: "\(stats.sessions)", label: "Sessions")
                StatTile(value: "\(stats.cardio)", label: "Cardio")
                StatTile(value: "\(stats.prs.count)", label: "PRs")
            }
            .card(padding: 14)
            SectionHead("Personal records")
            if stats.prs.isEmpty {
                Fine("No shared records yet.")
            } else {
                VStack(spacing: 0) {
                    ForEach(stats.prs) { pr in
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
            SectionHead("Recent activity")
            if stats.activity.isEmpty {
                Fine("No shared activity yet.")
            }
            ForEach(stats.activity) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                        if !item.detail.isEmpty {
                            Text(item.detail).font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                    }
                    Spacer()
                    Text(item.kind == "cardio" ? "Cardio" : "Session")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accent2)
                }
                .card(padding: 12)
            }
        }
    }
}
