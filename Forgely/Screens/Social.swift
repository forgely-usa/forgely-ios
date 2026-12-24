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

    var body: some View {
        let live = account.socialAuthors[userId] ?? profile
        Screen {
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
                    HStack {
                        StatTile(value: "\(live.followerCount)", label: "Followers")
                        StatTile(value: "\(live.followingCount)", label: "Following")
                    }
                    .card(padding: 14)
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
                SectionHead("Posts")
                if posts.isEmpty { Fine("No public posts yet.") }
                ForEach(posts) { post in PostCard(post: post) }
                let programs = Logic.programsForPerson(userId, store.state)
                if !programs.isEmpty {
                    SectionHead("Programs")
                    ForEach(programs) { program in ProgramCard(program: program) }
                }
            } else {
                Fine("Loading profile…")
            }
        }
        .navigationTitle(live?.shownName ?? "Lifter")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        profile = await account.loadPublicProfile(userId)
        guard let social = account.social else { return }
        let rows = (try? await social.fetchPosts(authorId: userId)) ?? []
        posts = rows.map { row in
            var post = row.asFeedPost(liked: store.state.kudos[row.id] == true, likeCount: 0, comments: [])
            if row.authorId == account.session?.userId { post.authorId = "me" }
            return post
        }
    }
}
