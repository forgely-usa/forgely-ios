import Foundation

/// Live Discover catalog helpers. Ranking is isolated so a later featuring
/// algorithm (starts, completions, saves) can replace `rank` without changing
/// stored program rows.
enum DiscoverCatalog {
    struct Feed: Equatable {
        var community: [Program]
        var catalog: [Program]
        var all: [Program] { community + catalog }
    }

    struct Attribution: Equatable {
        var name: String
        var handle: String
    }

    /// Published + public rows only. Private drafts never enter Discover.
    static func isLivePublic(_ row: ProgramRow) -> Bool {
        row.isPublic && row.draft.published
    }

    /// Map a cloud row to a Discover / profile program.
    /// Other users keep the namespaced cloud id so two `my-draft` programs cannot collide.
    static func program(
        from row: ProgramRow,
        viewerId: String?,
        ownerName: String,
        priced: Bool
    ) -> Program {
        let owner = SocialID.normalize(row.ownerId)
        let own = viewerId.map { SocialID.matches($0, owner) } ?? false
        let cloudId = row.cloudId.isEmpty
            ? CloudSync.cloudRecordId(userId: owner, localId: row.id)
            : row.cloudId
        let id = own ? row.id : cloudId
        var program = draftToProgram(id, row.draft, ownerName, priced: priced || own)
        program.creatorId = own ? "me" : owner
        if !own && !priced { program.price = 0 }
        return program
    }

    static func programs(
        from rows: [ProgramRow],
        viewerId: String?,
        authors: [String: PublicProfile],
        fallbackName: String = "Lifter"
    ) -> [Program] {
        rows.filter(isLivePublic).compactMap { row in
            let owner = SocialID.normalize(row.ownerId)
            let profile = authors[owner] ?? authors[row.ownerId]
            let own = viewerId.map { SocialID.matches($0, owner) } ?? false
            let name = own ? (profile?.shownName ?? fallbackName) : (profile?.shownName ?? fallbackName)
            let priced = own ? true : (profile?.isCreator ?? (row.priceCents > 0))
            return program(from: row, viewerId: viewerId, ownerName: name, priced: priced)
        }
    }

    /// Merge live community programs with the built-in catalog.
    /// Own published programs move into Community. Sample catalog stays separate.
    /// Duplicate ids keep the first (community / local) copy.
    static func merge(
        localCatalog: [Program],
        community: [Program],
        hidden: [String] = [],
        blocked: [String] = []
    ) -> Feed {
        let hiddenSet = Set(hidden)
        let blockedSet = Set(blocked.map(SocialID.normalize))
        var seen = Set<String>()
        var communityOut: [Program] = []

        func allowed(_ program: Program) -> Bool {
            if hiddenSet.contains(program.id) { return false }
            if program.creatorId != "me", blockedSet.contains(SocialID.normalize(program.creatorId)) { return false }
            return seen.insert(program.id).inserted
        }

        let ownPublished = localCatalog.filter { $0.creatorId == "me" }
        for program in ownPublished where allowed(program) {
            communityOut.append(program)
        }
        for program in community where program.creatorId != "me" && allowed(program) {
            communityOut.append(program)
        }

        var catalogOut: [Program] = []
        for program in localCatalog where program.creatorId != "me" && allowed(program) {
            catalogOut.append(program)
        }
        return Feed(community: communityOut, catalog: catalogOut)
    }

    static func filter(
        _ programs: [Program],
        goal: Goal?,
        query: String,
        authors: [String: PublicProfile] = [:]
    ) -> [Program] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return programs.filter { program in
            if let goal, program.goal != goal { return false }
            guard !needle.isEmpty else { return true }
            if program.title.lowercased().contains(needle) { return true }
            if program.tagline.lowercased().contains(needle) { return true }
            if program.description.lowercased().contains(needle) { return true }
            if program.goal.label.lowercased().contains(needle) { return true }
            let attribution = attribution(for: program, authors: authors)
            if attribution.name.lowercased().contains(needle) { return true }
            if attribution.handle.lowercased().contains(needle) { return true }
            return false
        }
    }

    /// Newest first. `updatedAt` is keyed by program id. Missing stamps keep relative order.
    /// A later featuring pass can score starts / completions / saves here.
    static func rank(_ programs: [Program], updatedAt: [String: Double] = [:]) -> [Program] {
        programs.enumerated().sorted { lhs, rhs in
            let left = updatedAt[lhs.element.id] ?? 0
            let right = updatedAt[rhs.element.id] ?? 0
            if left != right { return left > right }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    static func attribution(for program: Program, authors: [String: PublicProfile], fallback: Person? = nil) -> Attribution {
        if program.creatorId == "me" {
            return Attribution(name: fallback?.name ?? "You", handle: fallback?.handle ?? "@you")
        }
        let key = SocialID.normalize(program.creatorId)
        if let profile = authors[key] ?? authors[program.creatorId] {
            return Attribution(name: profile.shownName, handle: profile.shownHandle)
        }
        if let fallback {
            return Attribution(name: fallback.name, handle: fallback.handle)
        }
        return Attribution(name: "Lifter", handle: "@lifter")
    }

    static func feed(
        state: AppState,
        community: [Program],
        updatedAt: [String: Double] = [:],
        goal: Goal? = nil,
        query: String = "",
        authors: [String: PublicProfile] = [:]
    ) -> Feed {
        let merged = merge(
            localCatalog: Logic.catalog(state),
            community: rank(community, updatedAt: updatedAt),
            hidden: state.hiddenProgramIds,
            blocked: state.blockedAuthorIds
        )
        return Feed(
            community: filter(merged.community, goal: goal, query: query, authors: authors),
            catalog: filter(merged.catalog, goal: goal, query: query, authors: authors)
        )
    }
}

enum ProgramPublish {
    /// Local publish / unpublish. Non-creators stay free. Cloud sync is a separate step.
    static func apply(_ published: Bool, to draft: inout CreatorDraft, isCreator: Bool) {
        draft.published = published
        if published && !isCreator { draft.price = 0 }
    }

    static func isPublicRow(published: Bool) -> (isPublic: Bool, visibility: String) {
        published ? (true, "public") : (false, "private")
    }
}
