import SwiftUI

struct DiscoverView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @State private var goal: Goal?
    @State private var query = ""
    @State private var section: DiscoverSection = .all

    var body: some View {
        let feed = DiscoverCatalog.feed(
            state: store.state,
            community: account.communityPrograms,
            updatedAt: account.communityUpdatedAt,
            goal: goal,
            query: query,
            authors: account.socialAuthors
        )
        let showCommunity = section != .catalog
        let showCatalog = section != .community
        Screen(onRefresh: { await account.refreshDiscoverPrograms() }) {
            Kicker("Discover")
            Headline("Programs")
            FindLiftersButton()
            LabeledField(label: "Search", placeholder: "Program, goal, or creator", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("discoverSearch")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(label: "All", on: section == .all) { section = .all }
                    Chip(label: "Community", on: section == .community) { section = .community }
                    Chip(label: "Catalog", on: section == .catalog) { section = .catalog }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(label: "All goals", on: goal == nil) { goal = nil }
                    ForEach(Goal.allCases) { item in Chip(label: item.label, on: goal == item) { goal = item } }
                }
            }
            if showCommunity {
                SectionHead("From the community")
                if feed.community.isEmpty {
                    Fine(account.backendConfigured
                         ? "No public programs match yet. Publish one in The Forge to list it here."
                         : "Community programs appear here when cloud accounts are configured.")
                }
                ForEach(feed.community) { program in
                    ProgramCard(program: program)
                }
            }
            if showCatalog {
                SectionHead("Catalog")
                ForEach(feed.catalog) { program in
                    ProgramCard(program: program)
                }
                if feed.catalog.isEmpty { EmptyStateView(title: "Nothing here", message: "Try another goal or search.") }
            }
            if showCommunity && !showCatalog && feed.community.isEmpty {
                EmptyStateView(title: "Nothing here", message: "Try another goal or search.")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await account.refreshDiscoverPrograms() }
    }
}

private enum DiscoverSection: String {
    case all, community, catalog
}

struct ProgramCard: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var program: Program
    var body: some View {
        let state = store.state
        let creator = account.person(for: program.creatorId)
        let attribution = DiscoverCatalog.attribution(for: program, authors: account.socialAuthors, fallback: creator)
        let active = state.activeProgramId == program.id
        VStack(alignment: .leading, spacing: 8) {
            Button { router.push(.program(program.id)) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    CoverView(program: program, height: 120)
                    Text(program.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                    Text(program.tagline).font(.system(size: 15)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                    Text("\(program.goal.label) · \(program.level.label) · \(program.weeks) wk · \(program.daysPerWeek) days · \(program.price == 0 ? "Free" : Logic.usd(program.price))")
                        .font(.system(size: 13)).foregroundStyle(theme.faint)
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                Button {
                    openCreator(program.creatorId)
                } label: {
                    HStack(spacing: 8) {
                        AvatarView(name: attribution.name, hue: creator.hue, size: 24, photoFile: Logic.avatarFile(for: program.creatorId, state))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(attribution.name).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.muted)
                            if program.creatorId != "me" {
                                Text(attribution.handle).font(.system(size: 12)).foregroundStyle(theme.faint)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(attribution.name)")
                if program.creatorId == "me" { CreatorBadge(small: true) }
                Spacer()
                if active { RowTag(text: "Active") }
            }
        }
        .card(padding: 12)
    }

    private func openCreator(_ creatorId: String) {
        if creatorId == "me" || Catalog.people.contains(where: { $0.id == creatorId }) {
            router.push(.creator(creatorId))
        } else {
            router.push(.lifter(creatorId))
        }
    }
}

struct ProgramDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var programId: String
    @State private var shareLaunch: ShareCardLaunch?

    var body: some View {
        let state = store.state
        Screen {
            if let program = account.program(for: programId) {
                let creator = account.person(for: program.creatorId)
                let attribution = DiscoverCatalog.attribution(for: program, authors: account.socialAuthors, fallback: creator)
                let owned = state.ownedIds.contains(program.id) || Logic.isMine(state, program.id) || program.price == 0
                let active = state.activeProgramId == program.id
                let loggedHere = Logic.loggedSessions(state.logs, programId: program.id) > 0
                CoverView(program: program, height: 180)
                Text(program.tagline).font(Fonts.display(22)).foregroundStyle(theme.ink)
                Button {
                    if program.creatorId == "me" || Catalog.people.contains(where: { $0.id == program.creatorId }) {
                        router.push(.creator(program.creatorId))
                    } else {
                        router.push(.lifter(program.creatorId))
                    }
                } label: {
                    HStack(spacing: 10) {
                        AvatarView(name: attribution.name, hue: creator.hue, size: 36, photoFile: Logic.avatarFile(for: program.creatorId, state))
                        VStack(alignment: .leading) {
                            Text(attribution.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                            Text(attribution.handle).font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(theme.faint)
                    }
                }
                .buttonStyle(.plain)
                HStack {
                    StatTile(value: "\(program.weeks)", label: "Weeks")
                    StatTile(value: "\(program.daysPerWeek)", label: "Days / wk")
                    StatTile(value: program.price == 0 ? "Free" : Logic.usd(program.price), label: program.level.label)
                }
                .card(padding: 14)
                if active {
                    Button("Open today") { router.reset(to: .today) }.buttonStyle(.primaryFull)
                    Button("Share Recap") { shareLaunch = ShareCardLaunch(kind: .recap, source: .programRecap) }
                        .buttonStyle(.ghostFull)
                        .accessibilityIdentifier("shareProgramRecapDetail")
                } else if owned {
                    Button(state.activeProgramId != nil ? "Switch to this program" : "Start program") {
                        guard account.allow(.startProgram) else { return }
                        account.keepLocalCopy(program)
                        store.startProgram(program.id, price: program.price, weeks: program.weeks)
                        store.notify("\(program.title) is on Today.")
                        router.reset(to: .today)
                    }
                    .buttonStyle(.primaryFull)
                    .accessibilityIdentifier("startProgram")
                    if loggedHere {
                        Button("Share Recap") { shareLaunch = ShareCardLaunch(kind: .recap, source: .programRecap) }
                            .buttonStyle(.ghostFull)
                            .accessibilityIdentifier("shareCompletedProgramRecap")
                    }
                } else {
                    Button("Buy · \(Logic.usd(program.price))") { router.push(.checkout(program.id)) }.buttonStyle(.primaryFull)
                    if program.freePreview == true { Fine("Week 1 is a free preview.") }
                }
                Text(program.description).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                SectionHead("What’s inside")
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(program.includes, id: \.self) { line in
                        Label(line, systemImage: "checkmark").foregroundStyle(theme.ink).font(.system(size: 15))
                    }
                }
                .card(padding: 14)
                Fine(program.price > 0 ? "One-time purchase." : "Free to follow.")
                SectionHead("A week")
                ForEach(0..<7, id: \.self) { index in
                    let slot = Logic.trainingSlot(program, weekday: index, state.profile) ?? index
                    let day = program.days[min(slot, program.days.count - 1)]
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(WEEKDAY_SHORT[index]).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.gold).frame(width: 40, alignment: .leading)
                            VStack(alignment: .leading) {
                                Text(day.name).foregroundStyle(theme.ink)
                                Text(day.exercises.isEmpty ? day.focus : Logic.sessionNameSummary(day.exercises, limit: 6)).font(.system(size: 13)).foregroundStyle(theme.muted).lineLimit(2)
                            }
                            Spacer()
                        }
                        if !day.exercises.isEmpty {
                            ForEach(Logic.sessionSlots(day.exercises)) { slot in
                                SessionSlotPreview(slot: slot, compact: true)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let prep = program.mealPrep, !prep.isEmpty {
                    SectionHead("Meal prep")
                    Text(prep).foregroundStyle(theme.muted)
                }
            } else {
                EmptyStateView(title: "Program not found", message: "It may have been unpublished.")
            }
        }
        .navigationTitle("Program")
        .navigationBarTitleDisplayMode(.inline)
        .shareCardSheet($shareLaunch)
        .task {
            if account.program(for: programId) == nil {
                await account.refreshDiscoverPrograms()
            }
        }
        .toolbar {
            if let program = account.program(for: programId), !Logic.isMine(store.state, program.id) {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Hide this program") {
                            store.hideProgram(program.id)
                            store.notify("Program hidden.")
                            router.pop()
                        }
                        Button("Report") {
                            store.reportProgram(program.id)
                            store.notify("Reported. Nothing is sent off this phone.")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Program actions")
                }
            }
        }
    }
}

struct CheckoutView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var programId: String
    var body: some View {
        Screen {
            if let program = account.program(for: programId) {
                Kicker("Checkout")
                Headline(program.title, size: 28)
                VStack(spacing: 10) {
                    row("Program", Logic.usd(program.price))
                    row("Total", Logic.usd(program.price))
                }
                .card()
                Button("Confirm · \(Logic.usd(program.price))") {
                    guard account.allow(.startProgram) else { return }
                    account.keepLocalCopy(program)
                    store.startProgram(program.id, price: program.price, weeks: program.weeks, purchase: true)
                    store.notify("Unlocked. \(program.title) is on Today.")
                    router.reset(to: .today)
                }
                .buttonStyle(.primaryFull)
                Fine("Prototype checkout: nothing is charged and no card is stored. The unlock is recorded on this phone.")
            }
        }
        .navigationTitle("Checkout")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(theme.muted); Spacer(); Text(value).foregroundStyle(theme.ink).fontWeight(.semibold) }
    }
}

struct CreatorPageView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var creatorId: String
    var body: some View {
        let state = store.state
        let isMe = creatorId == "me"
        let person: Person = isMe
            ? Person(id: "me",
                     name: state.creator.setup ? (state.creator.displayName.isEmpty ? (state.profile.name.isEmpty ? "You" : state.profile.name) : state.creator.displayName) : (state.profile.name.isEmpty ? "You" : state.profile.name),
                     handle: state.creator.setup ? (state.creator.handle.isEmpty ? handleFrom(state.creator.displayName) : state.creator.handle) : "@you",
                     hue: state.creator.setup ? 170 : 22,
                     kind: state.profile.isCreator ? "creator" : "lifter",
                     focus: state.profile.isCreator ? "Your studio" : "Lifter",
                     bio: state.creator.bio.isEmpty ? state.profile.bio : state.creator.bio)
            : Logic.getPerson(state.profile, creatorId)
        Screen {
            VStack(spacing: 8) {
                AvatarView(name: person.name, hue: person.hue, size: 80, photoFile: isMe ? (state.creator.avatarFile ?? state.profile.avatarFile) : nil)
                HStack { Text(person.name).font(Fonts.display(26)).foregroundStyle(theme.ink); if person.kind == "creator" { CreatorBadge(small: true) } }
                Text(person.handle).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.accent2)
                Text(person.bio).foregroundStyle(theme.ink).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            if isMe && state.profile.isCreator {
                Fine("Storefront preview: this is what lifters see. Only published programs are listed for them.")
            } else if isMe {
                Fine("Programs you publish show here and in Discover.")
            }
            let programs = Logic.programsForPerson(creatorId, state)
            SectionHead("Programs")
            if programs.isEmpty { Fine("No published programs yet.") }
            ForEach(programs) { program in ProgramCard(program: program) }
        }
        .navigationTitle(isMe ? "Storefront preview" : person.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
