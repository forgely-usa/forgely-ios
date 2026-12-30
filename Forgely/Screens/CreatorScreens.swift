import SwiftUI
import Charts

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        let state = store.state
        let list = Logic.draftList(state)
        let stats = creatorStats(list)
        let live = stats.programs.filter(\.published)
        let first = (state.creator.displayName.isEmpty ? state.profile.name : state.creator.displayName).split(separator: " ").first.map(String.init) ?? "coach"
        Screen {
            CreatorHead(kicker: "Creator dashboard", title: "Hi, \(first)")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                statCard("Subscribers", Logic.number(Double(stats.followers)), "across \(live.count) live program\(live.count == 1 ? "" : "s")")
                statCard("Revenue", Logic.usd(stats.net), "after 20% fee (\(Logic.usd(stats.fee)))")
                statCard("Completions", Logic.number(Double(stats.completions)), "finished a program")
                statCard("Kudos", Logic.number(Double(stats.kudos)), "on member posts")
            }
            VStack(alignment: .leading, spacing: 10) {
                Kicker("Weekly revenue · last 6 weeks")
                Chart {
                    ForEach(Array(stats.weekly.enumerated()), id: \.offset) { index, value in
                        BarMark(x: .value("Week", "W\(index + 1)"), y: .value("Revenue", value))
                            .foregroundStyle(LinearGradient(colors: [theme.accent2, theme.accent.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                            .cornerRadius(6)
                    }
                }
                .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(theme.line); AxisValueLabel().foregroundStyle(theme.muted) } }
                .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(theme.muted) } }
                .frame(height: 150)
                .accessibilityLabel("Weekly revenue after fee, last six weeks")
                Fine("Sample numbers that follow which programs are published.")
            }
            .card()
            HStack(spacing: 8) {
                Button("New program") {
                    let id = Logic.uid("prog")
                    var draft = blankDraft()
                    draft.goal = goalFromTags(Array(state.creator.goals.prefix(2)), fallback: state.profile.goal)
                    store.addProgram(id, draft)
                    router.push(.studio(id))
                }.buttonStyle(.primarySmall)
                Button("Community") {
                    if let id = Logic.draftList(state).first(where: { $0.draft.published })?.id {
                        router.push(.community(id))
                    } else {
                        router.go(.feed)
                    }
                }.buttonStyle(.ghostSmall)
                Button("Earnings") { router.push(.payouts) }.buttonStyle(.ghostSmall)
            }
            SectionHead("Your programs")
            ForEach(stats.programs) { stat in
                Button { router.push(.studio(stat.id)) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(stat.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                            Text(stat.published ? "\(stat.followers) subscribers · \(Logic.usd(stat.net)) net" : "Draft · not in Discover").font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        RowTag(text: stat.published ? "Live" : "Draft", dashed: !stat.published)
                    }
                    .card(padding: 14)
                }
                .buttonStyle(.plain)
            }
            SectionHead("Recent kudos")
            let posts = list.filter { $0.draft.published }.flatMap { creatorSamplePosts($0.id, $0.draft.title, $0.draft).prefix(2) }
            ForEach(Array(posts.prefix(4))) { post in
                let author = Logic.getPerson(state.profile, post.authorId)
                HStack(spacing: 10) {
                    AvatarView(name: author.name, hue: author.hue, size: 30)
                    Text("**\(author.name)** · \(post.kudos) kudos on a \(kindLabel(post.kind).lowercased())").font(.system(size: 14)).foregroundStyle(theme.ink)
                    Spacer()
                }
            }
            if posts.isEmpty { Fine("Publish a program to see member activity.") }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func statCard(_ label: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted)
            Text(value).font(Fonts.display(26)).foregroundStyle(theme.ink).minimumScaleFactor(0.6).lineLimit(1)
            Text(sub).font(.system(size: 12)).foregroundStyle(theme.faint).lineLimit(2)
        }
        .card(padding: 14)
    }
}

struct ProgramsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var body: some View {
        let state = store.state
        Screen {
            HStack(alignment: .bottom) {
                CreatorHead(kicker: "Studio", title: "Programs")
                Spacer()
                Button("New") { create() }.buttonStyle(.primarySmall).accessibilityIdentifier("newProgram")
            }
            Text("Build, price, and publish. Published programs show in Discover.").foregroundStyle(theme.muted)
            ForEach(Logic.draftList(state), id: \.id) { item in
                let program = draftToProgram(item.id, item.draft, state.profile.name)
                VStack(alignment: .leading, spacing: 10) {
                    Button { router.push(.studio(item.id)) } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 14).fill(LinearGradient(colors: [Color(hexString: program.cover.from), Color(hexString: program.cover.to)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 64, height: 64)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(program.title).font(Fonts.display(17)).foregroundStyle(theme.ink)
                                Text("\(item.draft.level.label) · \(item.draft.weeks) wk · \(item.draft.sessions.count) session\(item.draft.sessions.count == 1 ? "" : "s") · \(item.draft.price == 0 ? "Free" : Logic.usd(item.draft.price))")
                                    .font(.system(size: 13)).foregroundStyle(theme.muted)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    HStack {
                        Toggle(isOn: Binding(get: { item.draft.published }, set: { on in
                            if on && !account.allow(.publishProgram) { return }
                            Task {
                                await account.setProgramPublished(on, id: item.id)
                                store.notify(on ? "\(program.title) is live in Discover." : "\(program.title) is unpublished.")
                            }
                        })) {
                            Text(item.draft.published ? "Public" : "Private").font(.system(size: 15, weight: .semibold)).foregroundStyle(item.draft.published ? theme.accent2 : theme.muted)
                        }
                        .tint(theme.accent)
                        .accessibilityLabel("Publish \(program.title)")
                    }
                    HStack(spacing: 8) {
                        Button("Edit") { router.push(.studio(item.id)) }.buttonStyle(.ghostSmall)
                        Button("Duplicate") { duplicate(item.draft) }.buttonStyle(.ghostSmall)
                        Button("Preview") { router.push(.program(item.id)) }.buttonStyle(.ghostSmall)
                    }
                }
                .card(padding: 14)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func create() {
        let id = Logic.uid("prog")
        var draft = blankDraft()
        draft.tags = Array(store.state.creator.goals.prefix(2))
        draft.goal = goalFromTags(draft.tags)
        store.addProgram(id, draft)
        router.push(.studio(id))
    }

    private func duplicate(_ draft: CreatorDraft) {
        let id = Logic.uid("prog")
        var copy = draft
        copy.title = draft.title.isEmpty ? "Untitled copy" : "\(draft.title) (copy)"
        copy.published = false
        store.addProgram(id, copy)
        store.notify("Duplicated as a draft.")
        router.push(.studio(id))
    }
}

struct CommunityView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var focusId: String
    @State private var programId: String?
    @State private var composer = false
    @State private var replyingTo: String?
    @State private var reply = ""

    var body: some View {
        let state = store.state
        let mine = Logic.draftList(state).filter { $0.draft.published }
        let current = programId ?? focusId
        let owns = mine.contains { $0.id == current }
        Screen {
            HStack(alignment: .bottom) {
                CreatorHead(kicker: "Community", title: Logic.getProgram(state, current)?.title ?? "Community")
                Spacer()
                if owns { Button("Announce") { composer = true }.buttonStyle(.primarySmall) }
            }
            if owns && mine.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mine, id: \.id) { item in
                            Chip(label: item.draft.title.isEmpty ? "Untitled program" : item.draft.title, on: item.id == current) { programId = item.id }
                        }
                    }
                }
            }
            if Logic.getProgram(state, current) != nil {
                let posts = Logic.feedFor(state, current)
                if owns {
                    let pending: [(FeedPost, Comment)] = posts.flatMap { post in
                        Logic.allComments(post, state).filter { comment in
                            comment.authorId != "me" && !Logic.allComments(post, state).contains { $0.replyTo == comment.id && $0.authorId == "me" }
                        }.map { (post, $0) }
                    }
                    SectionHead("Needs your reply", trailing: "\(pending.count)")
                    ForEach(pending, id: \.1.id) { post, comment in
                        VStack(alignment: .leading, spacing: 8) {
                            CommentRow(comment: comment)
                            Text("On: \(post.text)").font(.system(size: 12)).foregroundStyle(theme.faint).lineLimit(1)
                            if replyingTo == comment.id {
                                HStack(spacing: 8) {
                                    TextField("Write a reply", text: $reply)
                                        .padding(.horizontal, 12).frame(height: 40)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.bgDeep))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
                                        .accessibilityIdentifier("replyField")
                                    Button("Send") {
                                        let text = reply
                                        Task {
                                            guard await account.prepareToPublish(text) else { return }
                                            store.addComment(post.id, text, replyTo: comment.id)
                                            reply = ""
                                            replyingTo = nil
                                            store.notify("Reply posted.")
                                        }
                                    }
                                    .buttonStyle(.primarySmall)
                                    .disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            } else {
                                Button("Reply") { replyingTo = comment.id; reply = "" }.buttonStyle(.ghostSmall)
                            }
                        }
                        .card(padding: 14)
                    }
                    if pending.isEmpty { Fine("All caught up.") }
                }
                SectionHead(owns ? "Program feed" : "Posts")
                ForEach(posts) { post in PostCard(post: post) }
                if posts.isEmpty { EmptyStateView(title: "Quiet in here", message: owns ? "Post an announcement to start the conversation." : "No posts in this community yet.") }
            } else {
                EmptyStateView(title: "Community not found", message: "It may have been hidden.", actionTitle: "Back to The Forge") { router.go(.forge) }.card()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $composer) {
            ComposeSheet(title: "Post to your program", button: "Post as creator", allowPin: true) { text, pinned, image in
                composer = false
                Task {
                    guard await account.prepareToPublish(text) else { return }
                    let post = FeedPost(id: Logic.uid("post"), programId: current, authorId: "me", kind: "note", pinned: pinned ? true : nil, time: "Just now", text: text, kudos: 0, stats: nil, image: image, comments: [])
                    store.addPost(post)
                    store.notify("Announcement posted.")
                    await account.publishSocialPost(post)
                }
            }
        }
    }
}

struct EarningsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var pushed: Bool
    var body: some View {
        let state = store.state
        let stats = creatorStats(Logic.draftList(state))
        let sales = sampleSales(stats)
        let payouts = samplePayouts(stats)
        Screen {
            if !pushed { CreatorHead(kicker: "Sales and payouts", title: "Earnings") }
            VStack(alignment: .leading, spacing: 6) {
                Kicker("Net earnings")
                Text(Logic.usd(stats.net)).font(Fonts.display(40)).foregroundStyle(theme.ink)
                Text("\(Logic.usd(stats.gross)) gross · \(Logic.usd(stats.fee)) Forgely fee · \(stats.sales) sales").font(.system(size: 14)).foregroundStyle(theme.muted)
                Text("\(Logic.usd(stats.paidOut)) paid out · \(Logic.usd(stats.pending)) pending").font(.system(size: 14)).foregroundStyle(theme.muted)
            }
            .card()
            SectionHead("By program")
            ForEach(stats.programs.filter(\.published)) { stat in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stat.title).foregroundStyle(theme.ink).font(.system(size: 16, weight: .semibold))
                        Text(stat.price == 0 ? "Free · \(stat.followers) subscribers" : "\(stat.sales) sales at \(Logic.usd(stat.price))").font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Text(Logic.usd(stat.net)).font(.system(size: 16, weight: .bold)).foregroundStyle(theme.accent2)
                }
                .card(padding: 14)
            }
            if sales.isEmpty {
                EmptyStateView(title: "No paid sales yet", message: "Set a price on a published program to see sales here.", actionTitle: "Go to The Forge") { router.go(.forge) }
            } else {
                SectionHead("Recent sales")
                VStack(spacing: 0) {
                    ForEach(sales) { sale in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sale.buyer).foregroundStyle(theme.ink)
                                Text("\(sale.program) · \(sale.when)").font(.system(size: 12)).foregroundStyle(theme.muted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Logic.usd(sale.net)).foregroundStyle(theme.ink).fontWeight(.semibold)
                                Text("of \(Logic.usd(sale.gross))").font(.system(size: 12)).foregroundStyle(theme.faint)
                            }
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                    }
                }
                .card(padding: 14)
                SectionHead("Payouts")
                VStack(spacing: 0) {
                    ForEach(payouts) { row in
                        HStack {
                            Text(row.date).foregroundStyle(theme.ink)
                            Spacer()
                            RowTag(text: row.status, dashed: row.status == "Pending")
                            Text(Logic.usd(row.amount)).foregroundStyle(theme.ink).frame(width: 90, alignment: .trailing)
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                    }
                }
                .card(padding: 14)
            }
            VStack(alignment: .leading, spacing: 8) {
                Kicker("How a sale splits")
                let split = Logic.payoutSplit(39)
                Text("A $39 program: you keep \(Logic.usd(split.creator)), Forgely keeps \(Logic.usd(split.fee)) (20%).").foregroundStyle(theme.ink)
            }
            .card()
            VStack(alignment: .leading, spacing: 8) {
                Kicker("Payout account")
                Text(state.payoutConnected ? "Connected (placeholder)\(state.creator.payoutName.isEmpty ? "" : " · \(state.creator.payoutName)")" : "Not connected").foregroundStyle(theme.ink)
                Button(state.payoutConnected ? "Disconnect" : "Connect a payout account") { store.state.payoutConnected.toggle() }.buttonStyle(.ghostFull)
                Fine("Placeholder: no bank, card, or tax details are collected. All numbers here are sample data.")
            }
            .card()
        }
        .navigationTitle(pushed ? "Earnings" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(pushed ? .visible : .hidden, for: .navigationBar)
    }
}
