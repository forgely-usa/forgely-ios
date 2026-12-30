import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct FeedView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @State private var composing = false

    var body: some View {
        let state = store.state
        Screen {
            if account.requiresSignIn(.openFeed) {
                SignInPrompt(action: .openFeed)
            } else {
                feedContent(state)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $composing) {
            ComposeSheet(title: "Post to the feed", button: "Post", allowPin: false) { text, _, image in
                let programId = store.state.activeProgramId ?? ""
                composing = false
                Task {
                    guard await account.prepareToPublish(text) else { return }
                    if account.isSignedIn || !programId.isEmpty {
                        let post = FeedPost(id: Logic.uid("post"), programId: programId, authorId: "me", kind: "note", pinned: nil, time: "Just now", text: text, kudos: 0, stats: nil, image: image, comments: [])
                        store.addPost(post)
                        store.notify("Posted to the feed.")
                        await account.publishSocialPost(post)
                        if account.isSignedIn {
                            account.socialFeed = PostPhotos.mergedFeed(
                                social: account.socialFeed,
                                local: store.state.userPosts,
                                hidden: store.state.hiddenPostIds,
                                blocked: store.state.blockedAuthorIds
                            )
                        }
                    }
                }
            }
        }
        .task {
            if account.isSignedIn {
                await account.refreshSocialGraph()
                await account.refreshNotifications()
            }
        }
    }

    @ViewBuilder private func feedContent(_ state: AppState) -> some View {
        Group {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Kicker(account.isSignedIn && account.backendConfigured ? "Following" : "Program feed")
                    Headline("Feed")
                }
                Spacer()
                NotificationBellButton()
                if account.isSignedIn || state.activeProgramId != nil { Button("Post") { composing = true }.buttonStyle(.primarySmall) }
            }
            FindLiftersButton()
            CommunityStrip(communities: Logic.myCommunities(state))
            if account.backendConfigured && account.isSignedIn {
                socialFeed(state)
            } else if let program = Logic.getProgram(state, state.activeProgramId) {
                Text("Everyone on \(program.title), week by week.").foregroundStyle(theme.muted)
                let posts = Logic.feedFor(state, program.id)
                ForEach(posts) { post in PostCard(post: post) }
                if posts.isEmpty { EmptyStateView(title: "Quiet in here", message: "Finish a session and share it to start the feed.") }
            } else {
                EmptyStateView(title: "No feed yet", message: "Each program has its own feed. Start one to join it.", actionTitle: "Browse programs") { router.go(.discover) }
                    .card()
            }
        }
    }

    @ViewBuilder private func socialFeed(_ state: AppState) -> some View {
        if let error = account.socialError, account.socialFeed.isEmpty {
            EmptyStateView(title: "Feed is offline", message: error, actionTitle: "Find lifters") { router.push(.findLifters) }
                .card()
            ForEach(visibleSocialPosts(state)) { post in PostCard(post: post) }
        } else if state.followingIds.isEmpty && visibleSocialPosts(state).filter({ $0.authorId != "me" }).isEmpty {
            EmptyStateView(
                title: "Follow lifters to fill this feed",
                message: "Search by @username or name, then follow people. Their posts show up here.",
                actionTitle: "Find lifters"
            ) { router.push(.findLifters) }
            .card()
            ForEach(visibleSocialPosts(state)) { post in PostCard(post: post) }
        } else {
            ForEach(visibleSocialPosts(state)) { post in PostCard(post: post) }
            if visibleSocialPosts(state).isEmpty {
                EmptyStateView(title: "Quiet in here", message: "When people you follow post, it shows up here.", actionTitle: "Find lifters") { router.push(.findLifters) }
                    .card()
            }
        }
    }

    private func visibleSocialPosts(_ state: AppState) -> [FeedPost] {
        PostPhotos.mergedFeed(
            social: account.socialFeed,
            local: state.userPosts,
            hidden: state.hiddenPostIds,
            blocked: state.blockedAuthorIds
        )
    }
}

struct CommunityStrip: View {
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var communities: [Logic.CommunityListing]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(communities) { community in
                    Button { router.push(.community(community.id)) } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .bottomTrailing) {
                                AvatarView(name: community.title, hue: community.hue, size: 56)
                                    .padding(3)
                                    .overlay(Circle().stroke(community.owned ? theme.accent : theme.line, lineWidth: community.owned ? 2.5 : 1))
                                if community.owned {
                                    Image(systemName: "hammer.fill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(theme.btnInk)
                                        .padding(4)
                                        .background(Circle().fill(theme.accent))
                                }
                            }
                            Text(community.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(width: 72)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(community.owned ? "\(community.title), your community" : community.title)
                }
                Button { router.push(.findCommunities) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 56, height: 56)
                            .background(Circle().stroke(theme.line, lineWidth: 1))
                        Text("Find")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .frame(width: 72)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Find a community")
            }
            .padding(.vertical, 4)
        }
    }
}

struct FindCommunitiesView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme

    var body: some View {
        let list = Logic.communitiesToJoin(store.state)
        Screen {
            Kicker("Communities")
            Headline("Find")
            Lede("Join a program’s feed. You can read it here without switching the program on Today.")
            if list.isEmpty {
                Fine("You’re already in every community on this phone.")
            }
            ForEach(list) { community in
                HStack(spacing: 12) {
                    AvatarView(name: community.title, hue: community.hue, size: 44)
                    Text(community.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                    Spacer()
                    Button("Join") {
                        store.joinCommunity(community.id)
                        store.notify("Joined \(community.title).")
                        router.pop()
                    }
                    .buttonStyle(.primarySmall)
                }
                .card(padding: 12)
            }
        }
        .navigationTitle("Find")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PostCard: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var post: FeedPost
    var compact = false

    var body: some View {
        let state = store.state
        let author = account.person(for: post.authorId)
        let liked = state.kudos[post.id] == true
        let comments = Logic.allComments(post, state)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(name: author.name, hue: author.hue, size: 38, photoFile: Logic.avatarFile(for: post.authorId, state))
                VStack(alignment: .leading, spacing: 1) {
                    Button {
                        if author.id == "me" || Catalog.people.contains(where: { $0.id == author.id }) {
                            router.push(.creator(author.id))
                        } else {
                            router.push(.lifter(author.id))
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(author.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                            if author.kind == "creator" { CreatorBadge(small: true) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("View \(author.name)’s profile")
                    Text("\(author.handle) · \(post.time) · \(kindLabel(post.kind))").font(.system(size: 12)).foregroundStyle(theme.muted)
                }
                Spacer()
                if post.pinned == true { RowTag(text: "Pinned") }
                if post.authorId != "me" {
                    Menu {
                        Button("Hide this post") {
                            Task { await account.hideSocialPost(post.id) }
                            store.notify("Post hidden.")
                        }
                        Button("Report post") {
                            account.presentReport(.post(post, authorName: author.name))
                        }
                        Button("Block \(author.name)", role: .destructive) {
                            Task { await account.blockSocialUser(post.authorId) }
                            store.notify("\(author.name) is blocked.")
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(theme.muted).frame(width: 30, height: 30) }
                } else if state.userPosts.contains(where: { $0.id == post.id }) {
                    Menu {
                        Button("Delete post", role: .destructive) {
                            Task { await account.deleteSocialPost(post.id) }
                            store.notify("Post deleted.")
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(theme.muted).frame(width: 30, height: 30) }
                }
            }
            Text(post.text).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
            if let name = post.image {
                PostPhoto(name: name, postId: post.id, imagePath: post.imagePath)
            }
            if let stats = post.stats, !stats.isEmpty {
                HStack(spacing: 0) {
                    ForEach(stats, id: \.label) { stat in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stat.label.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.8).foregroundStyle(theme.faint)
                            Text(stat.value).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(theme.bgDeep))
            }
            if post.kind == "form" {
                RoundedRectangle(cornerRadius: 14).fill(LinearGradient(colors: [theme.card2, theme.bgDeep], startPoint: .top, endPoint: .bottom))
                    .frame(height: 120)
                    .overlay(Label("Form check", systemImage: "play.circle").foregroundStyle(theme.muted))
            }
            HStack(spacing: 18) {
                Button {
                    if account.isSignedIn && account.backendConfigured {
                        Task { await account.toggleSocialLike(post.id) }
                    } else {
                        store.toggleKudos(post.id)
                    }
                } label: {
                    Label("\(post.kudos + (liked ? 1 : 0))", systemImage: liked ? "flame.fill" : "flame")
                        .foregroundStyle(liked ? theme.accent : theme.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(liked ? "Remove kudos" : "Give kudos")
                Button { router.push(.post(post.id)) } label: {
                    Label("\(comments.count)", systemImage: "bubble.left").foregroundStyle(theme.muted)
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .font(.system(size: 15, weight: .semibold))
        }
        .card(padding: 14)
    }
}

func kindLabel(_ kind: String) -> String {
    switch kind {
    case "workout": "Session"
    case "pr": "PR"
    case "meal": "Meal prep"
    case "form": "Form check"
    case "progress": "Progress"
    default: "Note"
    }
}

struct PostDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var postId: String
    @State private var text = ""
    @State private var replyTo: Comment?
    @State private var loadingRemote = false
    @State private var sending = false

    var body: some View {
        let state = store.state
        Screen {
            if let post = resolvedPost(state) {
                PostCard(post: post)
                SectionHead("Comments")
                let comments = SafetyFilter.visibleComments(Logic.allComments(post, state), blocked: state.blockedAuthorIds)
                ForEach(comments) { comment in
                    CommentRow(comment: comment) { replyTo = comment }
                }
                if comments.isEmpty { Fine("No comments yet.") }
                if let replyTo {
                    HStack {
                        Text("Replying to \(account.person(for: replyTo.authorId).name)").font(.system(size: 13)).foregroundStyle(theme.muted)
                        Spacer()
                        Button("Cancel") { self.replyTo = nil }.font(.system(size: 13))
                    }
                }
                HStack(spacing: 10) {
                    LabeledField(label: "", placeholder: "Add a comment", text: $text)
                    Button(sending ? "Sending" : "Send") {
                        guard !sending else { return }
                        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !body.isEmpty else { return }
                        let reply = replyTo?.id
                        text = ""
                        replyTo = nil
                        sending = true
                        Task {
                            guard await account.prepareToPublish(body) else {
                                sending = false
                                text = body
                                return
                            }
                            if account.isSignedIn && account.backendConfigured {
                                await account.addSocialComment(postId: post.id, text: body, replyTo: reply)
                            } else {
                                store.addComment(post.id, body, replyTo: reply)
                            }
                            sending = false
                        }
                    }
                    .buttonStyle(.primarySmall)
                    .disabled(sending || text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else if loadingRemote {
                Fine("Loading post…")
            } else {
                EmptyStateView(title: "Post not found", message: "It may have been hidden.")
            }
        }
        .navigationTitle("Post")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if resolvedPost(store.state) == nil {
                loadingRemote = true
                await account.ensurePostLoaded(postId)
                loadingRemote = false
            }
        }
    }

    private func resolvedPost(_ state: AppState) -> FeedPost? {
        account.socialFeed.first(where: { $0.id == postId }) ?? Logic.findPost(state, postId).map({ PostPhotos.resolved($0, local: $0) })
    }
}

struct CommentRow: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var comment: Comment
    var onReply: (() -> Void)?
    var body: some View {
        let author = account.person(for: comment.authorId)
        HStack(alignment: .top, spacing: 10) {
            AvatarView(name: author.name, hue: author.hue, size: 30, photoFile: Logic.avatarFile(for: comment.authorId, store.state))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(author.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                    if comment.authorId == "me" && store.state.profile.isCreator { CreatorBadge(small: true) }
                    Text(comment.time).font(.system(size: 12)).foregroundStyle(theme.faint)
                }
                Text(comment.text).font(.system(size: 15)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                if let onReply, comment.authorId != "me" { TextLink("Reply", action: onReply) }
            }
            Spacer(minLength: 0)
            if comment.authorId != "me" {
                Menu {
                    Button("Report comment") {
                        account.presentReport(.comment(comment, authorName: author.name))
                    }
                    Button("Block \(author.name)", role: .destructive) {
                        Task { await account.blockSocialUser(comment.authorId) }
                        store.notify("\(author.name) is blocked.")
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(theme.muted).frame(width: 28, height: 28)
                }
                .accessibilityLabel("Comment actions")
            }
        }
        .padding(.leading, comment.replyTo != nil ? 28 : 0)
    }
}

struct PostPhoto: View {
    @Environment(AccountSession.self) private var account
    var name: String
    var postId: String? = nil
    var imagePath: String? = nil
    var height: CGFloat = 220
    @State private var remoteName: String?

    var body: some View {
        let file = resolvedFile
        Group {
            if let file, let image = LocalImages.uiImage(file) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Photo")
            } else if imagePath != nil || PostPhotos.isRemotePath(name) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.gray.opacity(0.12))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .overlay(ProgressView())
                    .accessibilityLabel("Photo")
            }
        }
        .task { await loadRemoteIfNeeded() }
    }

    private var resolvedFile: String? {
        if let remoteName { return remoteName }
        if PostPhotos.isLocalFileName(name), LocalImages.uiImage(name) != nil { return name }
        if let postId {
            let cache = PostPhotos.cacheFileName(postId: postId)
            if LocalImages.uiImage(cache) != nil { return cache }
        }
        return nil
    }

    private func loadRemoteIfNeeded() async {
        if resolvedFile != nil { return }
        let path = imagePath ?? (PostPhotos.isRemotePath(name) ? name : nil)
        guard let path, let postId else { return }
        remoteName = await account.loadRemotePhoto(postId: postId, path: path)
    }
}

struct ComposeSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var title: String
    var button: String
    var allowPin: Bool
    var onPost: (String, Bool, String?) -> Void
    @State private var text = ""
    @State private var pinned = true
    @State private var photoItem: PhotosPickerItem?
    @State private var photoName: String?
    @State private var loadingPhoto = false
    @State private var posted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(Fonts.display(22)).foregroundStyle(theme.ink)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(theme.muted) }
            }
            TextField("Write something", text: $text, axis: .vertical)
                .lineLimit(4...8)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(theme.bgDeep))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
                .foregroundStyle(theme.ink)
                .accessibilityIdentifier("composeText")
            if let photoName {
                PostPhoto(name: photoName, height: 160)
                Button("Remove photo") {
                    MediaFiles.delete(photoName)
                    self.photoName = nil
                    photoItem = nil
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.muted)
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(loadingPhoto ? "Loading photo…" : "Add a photo", systemImage: "photo")
                }
                .buttonStyle(.ghost)
                .disabled(loadingPhoto)
            }
            if allowPin { ToggleRow(label: "Pin to the top of the feed", on: $pinned) }
            Button(button) {
                posted = true
                onPost(text.trimmingCharacters(in: .whitespacesAndNewlines), pinned, photoName)
            }
                .buttonStyle(.primaryFull)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || loadingPhoto)
            Spacer()
        }
        .padding(24)
        .background(theme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .onChange(of: photoItem) { _, picked in
            guard let picked else { return }
            loadingPhoto = true
            Task {
                let data = await PhotoImport.data(from: picked)
                let name = data.flatMap { LocalImages.saveJPEG($0, maxPixel: 1600) }
                await MainActor.run {
                    loadingPhoto = false
                    guard let name else { return }
                    if let old = photoName { MediaFiles.delete(old) }
                    photoName = name
                }
            }
        }
        .onDisappear {
            if !posted, let photoName { MediaFiles.delete(photoName) }
        }
    }
}

enum PhotoImport {
    static func data(from item: PhotosPickerItem) async -> Data? {
        if let picked = try? await item.loadTransferable(type: PickedImageData.self), !picked.data.isEmpty {
            return picked.data
        }
        if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
            return data
        }
        return nil
    }
}

struct PickedImageData: Transferable {
    var data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { PickedImageData(data: $0) }
        DataRepresentation(importedContentType: .jpeg) { PickedImageData(data: $0) }
        DataRepresentation(importedContentType: .png) { PickedImageData(data: $0) }
        DataRepresentation(importedContentType: .heic) { PickedImageData(data: $0) }
        DataRepresentation(importedContentType: .heif) { PickedImageData(data: $0) }
    }
}
