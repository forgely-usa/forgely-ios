import Foundation
import Observation

/// Auth + sync façade used by the UI and by unit tests.
@Observable
final class AccountSession {
    var session: AuthSession?
    var status: SyncStatus
    var lastSyncedAt: Date?
    var lastError: String?
    var pendingGoogleVerifier: String?
    var showAuthSheet = false
    var pendingAction: GatedAction?
    var usernameStatus: UsernameStatus = .idle
    var usernameEditStatus: UsernameStatus = .idle
    var usernameEditError: String?
    var socialFeed: [FeedPost] = []
    var socialAuthors: [String: PublicProfile] = [:]
    var socialReady = false
    var socialError: String?
    /// Live counts for the signed-in user, refreshed from `public.follows`.
    var ownFollowerCount = 0
    var ownFollowingCount = 0
    var notifications: [AppNotification] = []
    var notificationsReady = false
    var unreadNotificationCount: Int {
        NotificationInbox.unreadCount(SafetyFilter.visibleNotifications(notifications, blocked: store.state.blockedAuthorIds))
    }
    var visibleNotifications: [AppNotification] {
        SafetyFilter.visibleNotifications(notifications, blocked: store.state.blockedAuthorIds)
    }
    /// Report sheet hosted at the app root so ScrollView never drops it.
    var reportTarget: ReportTarget?
    var showCommunityGuidelines = false
    @ObservationIgnored var guidelinesContinuation: CheckedContinuation<Bool, Never>?
    /// Cached public profiles for the Blocked users list.
    var blockedProfiles: [String: PublicProfile] = [:]
    var cachedPrograms: [String: Program] = [:]
    /// Live published public programs from other people, newest first.
    var communityPrograms: [Program] = []
    var communityUpdatedAt: [String: Double] = [:]
    var discoverReady = false
    @ObservationIgnored private var publishedPostIds: Set<String> = []
    @ObservationIgnored private var commentSubmitInFlight = false
    @ObservationIgnored private let commentSubmitLock = NSLock()

    @ObservationIgnored let store: AppStore
    @ObservationIgnored let config: SupabaseConfig?
    @ObservationIgnored let auth: SupabaseAuthClient?
    @ObservationIgnored let engine: CloudSyncEngine?
    @ObservationIgnored let social: SocialClient?
    @ObservationIgnored let storage: SupabaseStorageClient?
    @ObservationIgnored private var usernameCheckTask: Task<Void, Never>?
    @ObservationIgnored private var usernameEditCheckTask: Task<Void, Never>?
    @ObservationIgnored private var followWrites = 0
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var syncInFlight = false
    @ObservationIgnored private var syncQueued = false
    @ObservationIgnored private var foregroundSyncInFlight = false
    @ObservationIgnored private var lastForegroundKickoff: Date?
    @ObservationIgnored private let lastUserURL: URL
    @ObservationIgnored var demoMode = false

    var backendConfigured: Bool { config != nil }
    var isSignedIn: Bool { session != nil }

    init(store: AppStore, config: SupabaseConfig?, transport: HTTPTransport, storage: SessionStorage, queueURL: URL, demoMode: Bool = false) {
        self.store = store
        self.config = config
        self.demoMode = demoMode
        self.lastUserURL = queueURL.deletingPathExtension().appendingPathExtension("user-id")
        if let config {
            let auth = SupabaseAuthClient(config: config, transport: transport, storage: storage)
            let rest = SupabaseRESTClient(config: config, transport: transport, auth: auth)
            self.auth = auth
            self.engine = CloudSyncEngine(rest: rest, queueURL: queueURL)
            self.social = SocialClient(rest: rest)
            self.storage = SupabaseStorageClient(config: config, transport: transport, auth: auth)
            self.session = auth.session
            self.status = auth.session == nil ? .signedOut : .idle
        } else {
            self.auth = nil
            self.engine = nil
            self.social = nil
            self.storage = nil
            self.session = nil
            self.status = .localOnly
        }
        store.onLocalChange = { [weak self] old, new in
            self?.localDidChange(from: old, to: new)
        }
    }

    static func live(store: AppStore, demoMode: Bool = false) -> AccountSession {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let queue = support.appendingPathComponent("Forgely", isDirectory: true).appendingPathComponent("sync-queue.json")
        return AccountSession(
            store: store,
            config: SupabaseConfig.load(),
            transport: URLSessionTransport(),
            storage: SessionStorageFactory.live(),
            queueURL: queue,
            demoMode: demoMode
        )
    }

    func requiresSignIn(_ action: GatedAction) -> Bool {
        if demoMode { return false }
        return AccessGate.requiresSignIn(action, backendConfigured: backendConfigured, isSignedIn: isSignedIn)
    }

    /// Returns true when the caller should continue. Otherwise presents the sign-in sheet.
    @discardableResult
    func allow(_ action: GatedAction) -> Bool {
        if requiresSignIn(action) {
            pendingAction = action
            showAuthSheet = true
            return false
        }
        return true
    }

    func signUp(email: String, password: String) async {
        guard let auth else { lastError = AuthClientError.notConfigured.localizedDescription; return }
        do {
            switch try await auth.signUp(email: email, password: password) {
            case .signedIn(let session):
                await finishSignIn(session)
            case .confirmEmail:
                lastError = nil
                status = .signedOut
                store.notify("Check your email to confirm the account, then sign in.")
            }
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func signIn(email: String, password: String) async {
        guard let auth else { lastError = AuthClientError.notConfigured.localizedDescription; return }
        do {
            let session = try await auth.signIn(email: email, password: password)
            await finishSignIn(session)
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func signInWithApple(idToken: String, nonce: String) async {
        guard let auth else { lastError = AuthClientError.notConfigured.localizedDescription; return }
        do {
            let session = try await auth.signInWithApple(idToken: idToken, nonce: nonce)
            await finishSignIn(session)
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func beginGoogle() -> URL? {
        guard let auth else { lastError = AuthClientError.notConfigured.localizedDescription; return nil }
        let pair = PKCE.makePair()
        pendingGoogleVerifier = pair.verifier
        return auth.googleAuthorizeURL(pkce: pair)
    }

    func finishGoogle(callback: URL) async {
        guard let auth, let verifier = pendingGoogleVerifier else {
            lastError = "Google sign-in expired. Try again."
            return
        }
        pendingGoogleVerifier = nil
        switch AuthCallback.parse(callback) {
        case .failure(let error):
            lastError = error.localizedDescription
        case .success(let code):
            do {
                let session = try await auth.exchangePKCE(code: code, verifier: verifier)
                await finishSignIn(session)
            } catch {
                lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func handleOpenURL(_ url: URL) {
        guard url.scheme == "forgely" else { return }
        Task { await finishGoogle(callback: url) }
    }

    func signOut() async {
        debounceTask?.cancel()
        await auth?.signOut()
        session = nil
        status = backendConfigured ? .signedOut : .localOnly
        lastError = nil
        socialFeed = []
        socialAuthors = [:]
        socialReady = false
        ownFollowerCount = 0
        ownFollowingCount = 0
        notifications = []
        notificationsReady = false
        usernameStatus = .idle
        usernameEditStatus = .idle
        usernameEditError = nil
    }

    func deleteAccount() async {
        guard let auth else { return }
        do {
            try await auth.deleteAccount()
            session = nil
            status = backendConfigured ? .signedOut : .localOnly
            notifications = []
            notificationsReady = false
            store.notify("Account deleted.")
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func syncNow() async {
        await waitUntilSyncIdle()
        await runSync(pushFirst: true)
        await waitUntilSyncIdle()
    }

    /// `finishSignIn` already starts a sync. Callers that route after sign-in must wait for it.
    func waitUntilSyncIdle() async {
        while syncInFlight {
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
    }

    func onForeground() {
        Task {
            await refreshDiscoverPrograms()
            await syncOnForeground()
        }
    }

    /// Non-blocking open/foreground sync. Rapid `scenePhase` toggles share one
    /// in-flight run so we do not stampede or cancel the request already going.
    func syncOnForeground() async {
        guard backendConfigured, session != nil else { return }
        if foregroundSyncInFlight { return }
        if let last = lastForegroundKickoff, Date().timeIntervalSince(last) < 1.5 { return }
        foregroundSyncInFlight = true
        lastForegroundKickoff = Date()
        defer { foregroundSyncInFlight = false }
        if let userId = session?.userId {
            try? await social?.ensureOwnProfile(userId: userId)
        }
        await runSync(pushFirst: true)
        await refreshSafetyLists()
        await refreshSocialGraph()
        await refreshNotifications()
        await refreshDiscoverPrograms()
    }

    func finishSignIn(_ session: AuthSession) async {
        prepareLocalState(for: session.userId)
        self.session = session
        lastError = nil
        showAuthSheet = false
        pendingAction = nil
        applyProviderNameIfNeeded()
        await runSync(pushFirst: true)
        await refreshSafetyLists()
        await refreshSocialGraph()
    }

    /// Keep a name Apple just returned; GoTrue often omits it after the first authorization.
    func rememberProviderName(_ name: String?) {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if var session {
            session.displayName = trimmed
            self.session = session
            auth?.storage.save(session)
        }
        applyProviderNameIfNeeded()
    }

    func applyProviderNameIfNeeded() {
        let preferred = OnboardingGate.preferredName(profileName: store.state.profile.name, providerName: session?.displayName)
        guard !preferred.isEmpty, store.state.profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var next = store.state
        next.profile.name = preferred
        store.state = next
    }

    /// After splash sign-in: wait for the first cloud sync, then skip onboarding for a returning account.
    func completeReturningSignIn() async -> OnboardingGate.ReturningDestination {
        applyProviderNameIfNeeded()
        await waitUntilSyncIdle()
        await syncNow()
        applyProviderNameIfNeeded()
        if OnboardingGate.shouldSkipOnboarding(store.state), !store.state.onboarded {
            var next = store.state
            next.onboarded = true
            store.state = next
        }
        return OnboardingGate.destinationAfterSignIn(store.state)
    }

    /// A second account on the same phone still has the previous account's local
    /// handle, program ids, and sync stamps. Clear the handle (UNIQUE) and stamps
    /// so the new user can upload without colliding or losing in-progress edits.
    private func prepareLocalState(for userId: String) {
        let previous = (try? String(contentsOf: lastUserURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        try? FileManager.default.createDirectory(at: lastUserURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? userId.write(to: lastUserURL, atomically: true, encoding: .utf8)
        guard let previous, !previous.isEmpty, previous != userId else { return }
        engine?.dropQueue(notMatching: userId)
        var next = store.state
        next.creator.handle = ""
        next.syncStamps = [:]
        next.syncTombstones = []
        store.applyRemote(next)
    }

    private func localDidChange(from old: AppState, to new: AppState) {
        guard backendConfigured, isSignedIn, old != new else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            // Run sync in an unstructured task so a later local edit cannot
            // cancel in-flight HTTP and get classified as Offline.
            Task { await self?.runSync(pushFirst: true) }
        }
    }

    func runSync(pushFirst: Bool) async {
        guard let engine, let session else {
            status = backendConfigured ? .signedOut : .localOnly
            return
        }
        if syncInFlight {
            syncQueued = true
            return
        }
        syncInFlight = true
        let previousStatus = status
        status = .syncing
        do {
            try await engine.flushQueue(userId: session.userId)
            // Upload first so a pull cannot apply an older cloud week schedule
            // over edits that have not reached the server yet.
            if pushFirst {
                try await engine.push(state: store.state, userId: session.userId)
            }
            try await pullAndMerge(engine: engine, userId: session.userId)
            // Catch edits that landed while the pull was in flight.
            try await engine.push(state: store.state, userId: session.userId)
            engine.clearQueue()
            lastSyncedAt = Date()
            status = .synced(lastSyncedAt!)
            lastError = nil
        } catch {
            if NetworkFailure.isCancellation(error) {
                status = previousStatus == .syncing ? (lastSyncedAt.map { .synced($0) } ?? .idle) : previousStatus
            } else {
                engine.enqueueFailure(state: store.state, userId: session.userId)
                if let rest = error as? RESTError, rest.isNetwork {
                    lastError = rest.errorDescription
                    status = .offline
                } else if let auth = error as? AuthClientError, auth.isNetwork {
                    lastError = auth.errorDescription
                    status = .offline
                } else {
                    lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    status = .error("Could not sync. Saved locally.")
                }
            }
        }
        syncInFlight = false
        if syncQueued {
            syncQueued = false
            await runSync(pushFirst: true)
        }
    }

    /// Pull cloud rows and merge into the latest local state. Re-merge if the
    /// user edited while the request was in flight so those edits cannot snap back.
    private func pullAndMerge(engine: CloudSyncEngine, userId: String) async throws {
        let cloud = try await engine.pull(userId: userId)
        var local = store.state
        var merged = CloudSync.merge(local: local, cloud: cloud)
        if merged.appliedCloudProfile {
            CloudSyncEngine.applyExtra(cloud.profileExtra, to: &merged.state)
        }
        if store.state != local {
            local = store.state
            merged = CloudSync.merge(local: local, cloud: cloud)
            if merged.appliedCloudProfile {
                CloudSyncEngine.applyExtra(cloud.profileExtra, to: &merged.state)
            }
        }
        if merged.state != store.state {
            store.applyRemote(merged.state)
        }
        await refreshSocialGraph()
        await refreshDiscoverPrograms()
    }

    func currentUsername() -> String {
        UsernameEdit.currentHandle(
            profileHandle: store.state.profile.handle,
            creatorHandle: store.state.creator.handle
        )
    }

    func scheduleUsernameCheck(_ raw: String) {
        usernameCheckTask?.cancel()
        let normalized = Username.normalize(raw)
        if normalized.isEmpty {
            usernameStatus = .idle
            return
        }
        if Username.matches(normalized, current: currentUsername()) {
            usernameStatus = .available
            return
        }
        if !Username.isValid(normalized) {
            usernameStatus = .invalid
            return
        }
        if demoMode || !backendConfigured {
            usernameStatus = .available
            return
        }
        usernameStatus = .checking
        usernameCheckTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await self?.runUsernameCheck(normalized)
        }
    }

    func runUsernameCheck(_ raw: String) async {
        let normalized = Username.normalize(raw)
        if Username.matches(normalized, current: currentUsername()) {
            usernameStatus = .available
            return
        }
        guard Username.isValid(normalized) else {
            usernameStatus = .invalid
            return
        }
        guard let social else {
            usernameStatus = .available
            return
        }
        usernameStatus = .checking
        do {
            let available = try await social.isUsernameAvailable(normalized)
            usernameStatus = available ? .available : .taken
        } catch {
            usernameStatus = .offline
        }
    }

    func usernameCanSave(_ raw: String) -> Bool {
        guard Username.isValid(raw) else { return false }
        if Username.matches(raw, current: currentUsername()) { return true }
        if demoMode || !backendConfigured { return true }
        return usernameStatus == .available || usernameStatus == .offline
    }

    func scheduleUsernameEditCheck(_ raw: String) {
        usernameEditCheckTask?.cancel()
        usernameEditError = nil
        let current = currentUsername()
        let normalized = Username.normalize(raw)
        if normalized.isEmpty {
            usernameEditStatus = .idle
            return
        }
        if Username.matches(normalized, current: current) {
            usernameEditStatus = .current
            return
        }
        if !Username.isValid(normalized) {
            usernameEditStatus = .invalid
            return
        }
        if demoMode || !backendConfigured {
            usernameEditStatus = .available
            return
        }
        usernameEditStatus = .checking
        usernameEditCheckTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await self?.runUsernameEditCheck(normalized)
        }
    }

    func runUsernameEditCheck(_ raw: String) async {
        let current = currentUsername()
        let normalized = Username.normalize(raw)
        if Username.matches(normalized, current: current) {
            usernameEditStatus = .current
            return
        }
        guard Username.isValid(normalized) else {
            usernameEditStatus = .invalid
            return
        }
        guard let social else {
            usernameEditStatus = .available
            return
        }
        usernameEditStatus = .checking
        do {
            let available = try await social.isUsernameAvailable(normalized)
            if Username.matches(normalized, current: currentUsername()) {
                usernameEditStatus = .current
            } else {
                usernameEditStatus = available ? .available : .taken
            }
        } catch {
            usernameEditStatus = .offline
        }
    }

    func usernameEditCanSave(_ raw: String) -> Bool {
        UsernameEdit.canSave(
            raw: raw,
            current: currentUsername(),
            status: usernameEditStatus,
            backendConfigured: backendConfigured,
            demoMode: demoMode
        )
    }

    /// Persist a new username locally and on `public.profiles`. Returns an error
    /// message when the server rejects the change; local state is left unchanged.
    func saveUsername(_ raw: String) async -> String? {
        let normalized = Username.normalize(raw)
        let previous = currentUsername()
        usernameEditError = nil
        guard Username.isValid(normalized) else {
            let message = Username.formatMessage(raw) ?? UsernameStatus.invalid.label
            usernameEditError = message
            return message
        }
        if Username.matches(normalized, current: previous) {
            usernameEditStatus = .current
            let message = UsernameStatus.current.label
            usernameEditError = message
            return message
        }
        if backendConfigured && !demoMode {
            await runUsernameEditCheck(normalized)
            if usernameEditStatus == .taken {
                let message = UsernameStatus.taken.label
                usernameEditError = message
                return message
            }
            if usernameEditStatus == .invalid {
                let message = Username.formatMessage(raw) ?? UsernameStatus.invalid.label
                usernameEditError = message
                return message
            }
            if usernameEditStatus == .checking {
                let message = UsernameStatus.checking.label
                usernameEditError = message
                return message
            }
        }
        if let social, let userId = session?.userId, backendConfigured, !demoMode {
            do {
                try await social.updateOwnHandle(normalized, userId: userId)
            } catch {
                let message = Self.usernameSaveError(error)
                usernameEditError = message
                if CloudSyncEngine.isHandleConflict(message) || CloudSyncEngine.isHandleConflict((error as? LocalizedError)?.errorDescription ?? error.localizedDescription) {
                    usernameEditStatus = .taken
                }
                return message
            }
        }
        store.patchProfile { $0.handle = normalized }
        store.state.creator.handle = Username.display(normalized)
        usernameEditStatus = .idle
        return nil
    }

    static func usernameSaveError(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        if CloudSyncEngine.isHandleConflict(text) {
            return UsernameStatus.taken.label
        }
        if let rest = error as? RESTError, rest.isNetwork {
            return rest.errorDescription ?? "Could not reach the server. Your data is still saved on this phone."
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Could not update username."
        }
        return text
    }

    func searchUsers(_ query: String) async -> [PublicProfile] {
        guard let social else { return [] }
        do {
            var results = try await social.searchUsers(query: query)
            let mine = session?.userId
            let following = Set(store.state.followingIds.map(SocialID.normalize))
            for index in results.indices {
                results[index].isFollowing = following.contains(SocialID.normalize(results[index].id))
                socialAuthors[results[index].id] = results[index]
            }
            return SafetyFilter.visibleProfiles(results, blocked: store.state.blockedAuthorIds, excluding: mine)
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return []
        }
    }

    func loadPublicProfile(_ id: String) async -> PublicProfile? {
        guard let social else { return socialAuthors[id] }
        do {
            guard var profile = try await social.publicProfile(id: id) else { return socialAuthors[id] }
            if isSignedIn {
                if let counts = try? await social.followCounts(userId: id) {
                    profile.followerCount = counts.followers
                    profile.followingCount = counts.following
                }
                profile.isFollowing = store.state.followingIds.contains(where: { SocialID.matches($0, id) })
            }
            socialAuthors[id] = profile
            return profile
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return socialAuthors[id]
        }
    }

    func toggleFollow(_ userId: String) async {
        let target = SocialID.normalize(userId)
        guard let social, let me = session?.userId, !SocialID.matches(target, me) else {
            showAuthSheet = backendConfigured
            return
        }
        socialError = nil
        let wasFollowing = store.state.followingIds.contains(where: { SocialID.matches($0, target) })
        var next = store.state
        if wasFollowing {
            next.followingIds.removeAll { SocialID.matches($0, target) }
        } else if !next.followingIds.contains(where: { SocialID.matches($0, target) }) {
            next.followingIds.append(target)
        }
        store.state = next
        ownFollowingCount = max(0, ownFollowingCount + (wasFollowing ? -1 : 1))
        updateAuthorFollowState(userId: userId, target: target, following: !wasFollowing, followerDelta: wasFollowing ? -1 : 1)
        followWrites += 1
        defer { followWrites = max(0, followWrites - 1) }
        do {
            try? await social.ensureOwnProfile(userId: me)
            if wasFollowing {
                try await social.unfollow(followerId: me, followingId: target)
            } else {
                try await social.follow(followerId: me, followingId: target)
            }
            await refreshSocialFeed()
        } catch {
            var reverted = store.state
            if wasFollowing {
                if !reverted.followingIds.contains(where: { SocialID.matches($0, target) }) { reverted.followingIds.append(target) }
            } else {
                reverted.followingIds.removeAll { SocialID.matches($0, target) }
            }
            store.state = reverted
            ownFollowingCount = max(0, ownFollowingCount + (wasFollowing ? 1 : -1))
            updateAuthorFollowState(userId: userId, target: target, following: wasFollowing, followerDelta: wasFollowing ? 1 : -1)
            socialError = Self.followFailureMessage(error, unfollowing: wasFollowing)
        }
    }

    private func updateAuthorFollowState(userId: String, target: String, following: Bool, followerDelta: Int) {
        let keys = Set([userId, target, SocialID.normalize(userId)])
        for key in keys {
            guard var author = socialAuthors[key] else { continue }
            author.isFollowing = following
            author.followerCount = max(0, author.followerCount + followerDelta)
            socialAuthors[key] = author
        }
    }

    private func beginCommentSubmit() -> Bool {
        commentSubmitLock.lock()
        defer { commentSubmitLock.unlock() }
        if commentSubmitInFlight { return false }
        commentSubmitInFlight = true
        return true
    }

    private func endCommentSubmit() {
        commentSubmitLock.lock()
        commentSubmitInFlight = false
        commentSubmitLock.unlock()
    }

    static func followFailureMessage(_ error: Error, unfollowing: Bool) -> String {
        let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        if detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Could not \(unfollowing ? "unfollow" : "follow") this lifter."
        }
        return "Could not \(unfollowing ? "unfollow" : "follow") this lifter. \(detail)"
    }

    /// Pull live follower / following totals for the signed-in account.
    func refreshOwnFollowCounts() async {
        guard let social, let userId = session?.userId else {
            ownFollowerCount = 0
            ownFollowingCount = store.state.followingIds.count
            return
        }
        do {
            let counts = try await social.followCounts(userId: userId)
            ownFollowerCount = counts.followers
            ownFollowingCount = counts.following
        } catch {
            ownFollowingCount = store.state.followingIds.count
        }
    }

    func refreshSocialGraph() async {
        guard let social, let userId = session?.userId else {
            socialReady = false
            notifications = []
            notificationsReady = false
            return
        }
        do {
            await refreshSafetyLists()
            let remote = try await social.followingIds(userId: userId).map(SocialID.normalize)
            var next = store.state
            // Cloud is source of truth unless a follow/unfollow write is still in flight.
            if followWrites == 0, Set(next.followingIds.map(SocialID.normalize)) != Set(remote) {
                next.followingIds = remote.sorted()
                store.applyRemote(next)
            }
            await refreshSocialFeed()
            await refreshOwnFollowCounts()
            await refreshNotifications()
            socialReady = true
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            socialReady = true
            await refreshNotifications()
        }
    }

    /// Load the signed-in user's inbox. Missing schema or offline stays quiet.
    func refreshNotifications() async {
        guard let social, let userId = session?.userId else {
            notifications = []
            notificationsReady = backendConfigured ? false : true
            return
        }
        do {
            let rows = try await social.fetchNotifications(recipientId: userId)
            notifications = SafetyFilter.visibleNotifications(rows, blocked: store.state.blockedAuthorIds)
            for item in rows where socialAuthors[item.actorId] == nil && !item.actorHandle.isEmpty {
                socialAuthors[item.actorId] = PublicProfile(
                    id: item.actorId,
                    handle: item.actorHandle,
                    displayName: item.actorDisplayName,
                    bio: "",
                    isCreator: false
                )
            }
            notificationsReady = true
        } catch {
            // Keep the last inbox. Empty + ready still shows the empty state.
            notificationsReady = true
        }
    }

    func markNotificationRead(_ id: String) async {
        notifications = NotificationInbox.markingRead(notifications, id: id)
        guard let social, let userId = session?.userId else { return }
        try? await social.markNotificationRead(id: id, recipientId: userId)
    }

    func markAllNotificationsRead() async {
        notifications = NotificationInbox.markingAllRead(notifications)
        guard let social, let userId = session?.userId else { return }
        try? await social.markAllNotificationsRead(recipientId: userId)
    }

    /// Fetch a post that is not already on Feed so a notification tap can open it.
    func ensurePostLoaded(_ postId: String) async {
        if socialFeed.contains(where: { $0.id == postId }) { return }
        if store.state.userPosts.contains(where: { $0.id == postId }) { return }
        guard let social else { return }
        do {
            guard let row = try await social.fetchPost(id: postId) else { return }
            let likeRows = (try? await social.likes(postIds: [postId])) ?? []
            let commentRows = (try? await social.comments(postIds: [postId])) ?? []
            var likeCount = 0
            var liked = false
            let me = session?.userId
            for like in likeRows {
                guard JSONValue.string(like["post_id"]) == postId else { continue }
                likeCount += 1
                if let me, SocialID.matches(JSONValue.string(like["user_id"]) ?? "", me) { liked = true }
            }
            var comments: [Comment] = []
            var authorIds: Set<String> = [row.authorId]
            for commentRow in commentRows {
                guard let id = JSONValue.string(commentRow["id"]),
                      let author = JSONValue.string(commentRow["author_id"]) else { continue }
                authorIds.insert(author)
                comments.append(Comment(
                    id: id,
                    authorId: (me.map { SocialID.matches(author, $0) } ?? false) ? "me" : SocialID.normalize(author),
                    text: JSONValue.string(commentRow["body"]) ?? "",
                    time: SocialFeed.relativeTime(ISO8601Stamp.ms(from: commentRow["created_at"])),
                    replyTo: JSONValue.string(commentRow["reply_to"])
                ))
            }
            let profiles = (try? await social.publicProfiles(ids: Array(authorIds))) ?? []
            for profile in profiles { socialAuthors[profile.id] = profile }
            var post = row.asFeedPost(liked: liked, likeCount: likeCount, comments: comments)
            if let me, SocialID.matches(row.authorId, me) { post.authorId = "me" }
            post = PostPhotos.resolved(post, local: store.state.userPosts.first { $0.id == post.id })
            if !socialFeed.contains(where: { $0.id == post.id }) {
                socialFeed.insert(post, at: 0)
            }
            await hydratePostPhotos([post])
        } catch {
            // Post detail shows its empty state if the row cannot be loaded.
        }
    }

    func refreshSocialFeed() async {
        guard let social, let userId = session?.userId else {
            socialFeed = []
            return
        }
        let authors = Array(Set(store.state.followingIds.map(SocialID.normalize) + [SocialID.normalize(userId)]))
        do {
            await flushPendingPosts()
            let rows = try await social.fetchFeed(authorIds: authors)
            publishedPostIds.formUnion(rows.map(\.id))
            let visible = SocialFeed.visiblePosts(
                rows,
                followingIds: Set(store.state.followingIds),
                myId: userId,
                hidden: store.state.hiddenPostIds,
                blocked: store.state.blockedAuthorIds
            )
            let ids = visible.map(\.id)
            let likeRows = (try? await social.likes(postIds: ids)) ?? []
            let commentRows = (try? await social.comments(postIds: ids)) ?? []
            var likeCount: [String: Int] = [:]
            var liked: Set<String> = []
            for row in likeRows {
                guard let postId = JSONValue.string(row["post_id"]) else { continue }
                likeCount[postId, default: 0] += 1
                if SocialID.matches(JSONValue.string(row["user_id"]) ?? "", userId) { liked.insert(postId) }
            }
            var commentsByPost: [String: [Comment]] = [:]
            var authorIds = Set(visible.map(\.authorId))
            for row in commentRows {
                guard let postId = JSONValue.string(row["post_id"]),
                      let id = JSONValue.string(row["id"]),
                      let author = JSONValue.string(row["author_id"]) else { continue }
                authorIds.insert(author)
                let comment = Comment(
                    id: id,
                    authorId: SocialID.matches(author, userId) ? "me" : SocialID.normalize(author),
                    text: JSONValue.string(row["body"]) ?? "",
                    time: SocialFeed.relativeTime(ISO8601Stamp.ms(from: row["created_at"])),
                    replyTo: JSONValue.string(row["reply_to"])
                )
                commentsByPost[postId, default: []].append(comment)
            }
            let profiles = (try? await social.publicProfiles(ids: Array(authorIds))) ?? []
            for profile in profiles { socialAuthors[profile.id] = profile }
            let mapped = visible.map { row -> FeedPost in
                var post = row.asFeedPost(liked: liked.contains(row.id), likeCount: likeCount[row.id] ?? 0, comments: commentsByPost[row.id] ?? [])
                if SocialID.matches(row.authorId, userId) { post.authorId = "me" }
                return post
            }
            socialFeed = PostPhotos.mergedFeed(
                social: mapped,
                local: store.state.userPosts,
                hidden: store.state.hiddenPostIds,
                blocked: store.state.blockedAuthorIds
            )
            var next = store.state
            for id in liked { next.kudos[id] = true }
            pruneUploadedExtraComments(from: &next)
            if next != store.state { store.applyRemote(next) }
            await hydratePostPhotos(socialFeed)
            socialError = nil
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Re-upload any local posts that never landed in `public.posts`.
    func flushPendingPosts() async {
        guard session?.userId != nil else { return }
        for post in store.state.userPosts where post.authorId == "me" && !publishedPostIds.contains(post.id) {
            await publishSocialPost(post, refresh: false)
        }
    }

    func publishSocialPost(_ post: FeedPost) async {
        if let message = ContentFilter.violation(in: post.text) {
            store.notify(message)
            return
        }
        await publishSocialPost(post, refresh: true)
    }

    private func publishSocialPost(_ post: FeedPost, refresh: Bool) async {
        guard let social, let userId = session?.userId else { return }
        var imagePath = post.imagePath
        if imagePath == nil, let data = PostPhotos.localJPEGData(named: post.image), PostPhotos.looksLikeJPEG(data) {
            let path = PostPhotos.storagePath(userId: userId, postId: post.id)
            do {
                try await storage?.uploadJPEG(path: path, data: data)
                imagePath = path
                if let index = store.state.userPosts.firstIndex(where: { $0.id == post.id }) {
                    var next = store.state
                    next.userPosts[index].imagePath = path
                    store.applyRemote(next)
                }
            } catch {
                // Keep the local photo. Followers see it after Storage is available.
                socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
        do {
            try await social.publishPost(
                id: post.id,
                authorId: userId,
                body: post.text,
                tag: post.kind,
                programId: post.programId,
                imagePath: imagePath,
                stats: post.stats
            )
            publishedPostIds.insert(post.id)
            if refresh { await refreshSocialFeed() }
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func deleteSocialPost(_ postId: String) async {
        store.deletePost(postId)
        socialFeed.removeAll { $0.id == postId }
        guard let social, let userId = session?.userId else { return }
        do {
            try await social.deletePost(id: postId, authorId: userId)
            try? await storage?.delete(path: PostPhotos.storagePath(userId: userId, postId: postId))
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func hydratePostPhotos(_ posts: [FeedPost]) async {
        guard let storage else { return }
        var updated = socialFeed
        var changed = false
        for post in posts {
            guard let path = post.imagePath, !path.isEmpty else { continue }
            if let image = post.image, PostPhotos.isLocalFileName(image), PostPhotos.fileExists(image) { continue }
            let cache = PostPhotos.cacheFileName(postId: post.id)
            if PostPhotos.fileExists(cache) {
                if let index = updated.firstIndex(where: { $0.id == post.id }), updated[index].image != cache {
                    updated[index].image = cache
                    changed = true
                }
                continue
            }
            guard let data = try? await storage.download(path: path),
                  let name = PostPhotos.cacheRemoteJPEG(data, postId: post.id) else { continue }
            if let index = updated.firstIndex(where: { $0.id == post.id }) {
                updated[index].image = name
                changed = true
            }
        }
        if changed { socialFeed = updated }
    }

    func loadRemotePhoto(postId: String, path: String) async -> String? {
        if PostPhotos.fileExists(PostPhotos.cacheFileName(postId: postId)) {
            return PostPhotos.cacheFileName(postId: postId)
        }
        guard let storage, let data = try? await storage.download(path: path) else { return nil }
        return PostPhotos.cacheRemoteJPEG(data, postId: postId)
    }

    func loadPublicPosts(authorId: String) async -> [FeedPost] {
        guard let social else { return [] }
        let rows: [SocialPostRow]
        do {
            rows = try await social.fetchPosts(authorId: authorId)
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return []
        }
        let ids = rows.map(\.id)
        let likeRows = (try? await social.likes(postIds: ids)) ?? []
        let commentRows = (try? await social.comments(postIds: ids)) ?? []
        var likeCount: [String: Int] = [:]
        var liked: Set<String> = []
        let me = session?.userId
        for row in likeRows {
            guard let postId = JSONValue.string(row["post_id"]) else { continue }
            likeCount[postId, default: 0] += 1
            if let me, SocialID.matches(JSONValue.string(row["user_id"]) ?? "", me) { liked.insert(postId) }
        }
        var commentsByPost: [String: [Comment]] = [:]
        for row in commentRows {
            guard let postId = JSONValue.string(row["post_id"]),
                  let id = JSONValue.string(row["id"]),
                  let author = JSONValue.string(row["author_id"]) else { continue }
            commentsByPost[postId, default: []].append(Comment(
                id: id,
                authorId: (me.map { SocialID.matches(author, $0) } ?? false) ? "me" : SocialID.normalize(author),
                text: JSONValue.string(row["body"]) ?? "",
                time: SocialFeed.relativeTime(ISO8601Stamp.ms(from: row["created_at"])),
                replyTo: JSONValue.string(row["reply_to"])
            ))
        }
        var posts = rows.map { row -> FeedPost in
            var post = row.asFeedPost(liked: liked.contains(row.id), likeCount: likeCount[row.id] ?? 0, comments: commentsByPost[row.id] ?? [])
            if let me, SocialID.matches(row.authorId, me) { post.authorId = "me" }
            return PostPhotos.resolved(post, local: store.state.userPosts.first { $0.id == post.id })
        }
        let viewingSelf = me.map { SocialID.matches(authorId, $0) } ?? false
        posts = ProfileContent.publicPosts(
            social: posts,
            authorId: viewingSelf ? "me" : SocialID.normalize(authorId),
            hidden: store.state.hiddenPostIds,
            blocked: store.state.blockedAuthorIds
        )
        await hydratePostPhotos(posts)
        return posts.map { post in
            socialFeed.first(where: { $0.id == post.id }) ?? post
        }
    }

    func loadPublicPrograms(ownerId: String, ownerName: String, isCreator: Bool) async -> [Program] {
        let normalized = SocialID.normalize(ownerId)
        guard let social else { return Logic.programsForPerson(ownerId, store.state) }
        let rows = (try? await social.fetchPublicPrograms(ownerId: normalized)) ?? []
        let programs = ProfileContent.programs(
            from: rows,
            ownerId: normalized,
            ownerName: ownerName,
            priced: isCreator,
            viewerId: session?.userId
        )
        for program in programs { cachedPrograms[program.id] = program }
        let sample = Logic.programsForPerson(ownerId, store.state)
        var seen = Set(programs.map(\.id))
        return programs + sample.filter { seen.insert($0.id).inserted }
    }

    /// Pull published public programs for Discover. Works signed-in and signed-out.
    func refreshDiscoverPrograms() async {
        guard let social else {
            communityPrograms = []
            communityUpdatedAt = [:]
            discoverReady = true
            return
        }
        do {
            let rows = try await social.fetchDiscoverPrograms()
            let ownerIds = rows.map { SocialID.normalize($0.ownerId) }
            if let profiles = try? await social.publicProfiles(ids: ownerIds) {
                for profile in profiles { socialAuthors[profile.id] = profile }
            }
            let viewer = session?.userId
            var stamps: [String: Double] = [:]
            var programs: [Program] = []
            for row in rows {
                let owner = SocialID.normalize(row.ownerId)
                if let viewer, SocialID.matches(owner, viewer) { continue }
                let profile = socialAuthors[owner]
                let mapped = DiscoverCatalog.program(
                    from: row,
                    viewerId: viewer,
                    ownerName: profile?.shownName ?? "Lifter",
                    priced: profile?.isCreator ?? (row.priceCents > 0)
                )
                programs.append(mapped)
                stamps[mapped.id] = row.updatedAt
                cachedPrograms[mapped.id] = mapped
            }
            store.refreshImportedPrograms(programs)
            communityPrograms = DiscoverCatalog.rank(programs, updatedAt: stamps)
            communityUpdatedAt = stamps
            discoverReady = true
        } catch {
            discoverReady = true
        }
    }

    func setProgramPublished(_ published: Bool, id: String) async {
        store.setPublished(published, id: id)
        await syncPublishedProgram(id: id)
        await refreshDiscoverPrograms()
    }

    /// Immediate publish / unpublish write. Offline failures stay queued for the next sync.
    func syncPublishedProgram(id: String) async {
        guard let social, let engine, let userId = session?.userId else { return }
        guard let draft = Logic.draftById(store.state, id) else { return }
        let stamp = store.state.syncStamps["program:\(id)"] ?? Logic.nowMs()
        let row = ProgramRow.from(id: id, draft: draft, ownerId: userId, updatedAt: stamp)
        do {
            try await social.publishProgram(row, userId: userId)
        } catch {
            engine.enqueueProgram(row)
            engine.enqueueFailure(state: store.state, userId: userId)
        }
    }

    /// Copy a community program locally before starting so Today can resolve it.
    func keepLocalCopy(_ program: Program) {
        cachedPrograms[program.id] = program
        store.importProgram(program)
    }

    func loadPublicStats(userId: String) async -> PublicProfileStats {
        guard let social else { return .hidden }
        return (try? await social.fetchPublicStats(userId: userId)) ?? .hidden
    }

    func program(for id: String) -> Program? {
        Logic.getProgram(store.state, id) ?? cachedPrograms[id] ?? communityPrograms.first { $0.id == id }
    }

    func toggleSocialLike(_ postId: String) async {
        guard let social, let userId = session?.userId else { return }
        let liked = store.state.kudos[postId] == true
        store.toggleKudos(postId)
        do {
            if liked {
                try await social.unlike(postId: postId, userId: userId)
            } else {
                try await social.like(postId: postId, userId: userId)
            }
        } catch {
            store.toggleKudos(postId)
        }
    }

    func addSocialComment(postId: String, text: String, replyTo: String?) async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        if let message = ContentFilter.violation(in: body) {
            store.notify(message)
            socialError = message
            return
        }
        guard beginCommentSubmit() else { return }
        defer { endCommentSubmit() }
        guard let comment = store.addComment(postId, body, replyTo: replyTo) else { return }
        guard let social, let userId = session?.userId else { return }
        do {
            try await social.addComment(id: comment.id, postId: postId, authorId: userId, body: comment.text, replyTo: replyTo)
            await refreshSocialFeed()
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Drop optimistic extras that the social feed now holds, including older
    /// copies whose local id never matched the inserted row.
    private func pruneUploadedExtraComments(from state: inout AppState) {
        for post in socialFeed {
            guard let extras = state.extraComments[post.id], !extras.isEmpty else { continue }
            let leftover = Logic.leftoverExtraComments(posted: post.comments, extras: extras)
            if leftover.isEmpty {
                state.extraComments[post.id] = nil
            } else if leftover.count != extras.count {
                state.extraComments[post.id] = leftover
            }
        }
    }

    func person(for authorId: String) -> Person {
        if authorId == "me" { return Logic.getPerson(store.state.profile, "me") }
        if let profile = socialAuthors[authorId] ?? socialAuthors[SocialID.normalize(authorId)] {
            return Person(
                id: profile.id,
                name: profile.shownName,
                handle: profile.shownHandle,
                hue: 28,
                kind: profile.isCreator ? "creator" : "lifter",
                focus: profile.isCreator ? "Creator" : "Lifter",
                bio: profile.bio
            )
        }
        return Logic.getPerson(store.state.profile, authorId)
    }

    func presentReport(_ target: ReportTarget) {
        if backendConfigured && !isSignedIn {
            pendingAction = .openFeed
            showAuthSheet = true
            return
        }
        reportTarget = target
    }

    func hideSocialPost(_ postId: String) async {
        store.hidePost(postId)
        socialFeed.removeAll { $0.id == postId }
        guard let social, let userId = session?.userId else { return }
        do {
            try await social.hidePost(userId: userId, postId: postId)
        } catch let error as RESTError {
            if case .server(let message) = error, SafetyFilter.missingSchema(message, table: "hidden_posts") {
                return
            }
            if error.isNetwork { return }
            socialError = error.errorDescription
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func blockSocialUser(_ userId: String) async {
        let target = SocialID.normalize(userId)
        guard target != "me", let me = session?.userId, !SocialID.matches(target, me) else {
            store.blockAuthor(userId)
            return
        }
        store.blockAuthor(target)
        socialFeed.removeAll { SafetyFilter.isBlocked($0.authorId, blocked: [target]) }
        notifications.removeAll { SocialID.matches($0.actorId, target) }
        if var profile = socialAuthors[target] {
            profile.isFollowing = false
            socialAuthors[target] = profile
        }
        guard let social else { return }
        do {
            try await social.blockUser(blockerId: me, blockedId: target)
            await refreshSocialGraph()
        } catch let error as RESTError {
            if case .server(let message) = error, SafetyFilter.missingSchema(message, table: "blocks") {
                try? await social.unfollow(followerId: me, followingId: target)
                return
            }
            socialError = error.errorDescription
        } catch {
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func unblockSocialUser(_ userId: String) async {
        let target = SocialID.normalize(userId)
        store.unblockAuthor(target)
        blockedProfiles[target] = nil
        guard let social, let me = session?.userId else { return }
        do {
            try await social.unblockUser(blockerId: me, blockedId: target)
            await refreshSocialFeed()
        } catch let error as RESTError {
            if case .server(let message) = error, SafetyFilter.missingSchema(message, table: "blocks") {
                return
            }
            store.blockAuthor(target)
            socialError = error.errorDescription
        } catch {
            store.blockAuthor(target)
            socialError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func submitReport(reason: ReportReason, details: String) async -> String? {
        guard let target = reportTarget else { return "Nothing to report." }
        if backendConfigured && !isSignedIn {
            showAuthSheet = true
            return "Sign in to send a report."
        }
        guard let reporter = session?.userId else {
            return backendConfigured ? "Sign in to send a report." : "Cloud accounts are not configured on this build."
        }
        guard let payload = ReportPayload.make(
            reporterId: reporter,
            targetType: target.type,
            targetId: target.id,
            reason: reason.rawValue,
            details: details
        ) else {
            return "Choose a reason to send this report."
        }
        guard let social else { return "Cloud accounts are not configured on this build." }
        do {
            try await social.submitReport(payload)
            return nil
        } catch let error as RESTError {
            if error.isNetwork {
                return error.errorDescription ?? "Could not reach the server. Your data is still saved on this phone."
            }
            if case .server(let message) = error, SafetyFilter.missingSchema(message, table: "reports") {
                return "Reporting is not available until the latest Forgely database update is applied."
            }
            return error.errorDescription
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func prepareToPublish(_ text: String) async -> Bool {
        if let message = ContentFilter.violation(in: text) {
            store.notify(message)
            return false
        }
        return await ensureCommunityGuidelinesAccepted()
    }

    func refreshSafetyLists() async {
        guard let social, let userId = session?.userId else { return }
        do {
            let remoteBlocked = try await social.fetchBlockedIds(blockerId: userId)
            let remoteHidden = try await social.fetchHiddenPostIds(userId: userId)
            let localBlocked = SafetyFilter.normalizeIds(store.state.blockedAuthorIds)
            let localHidden = store.state.hiddenPostIds
            for id in localBlocked where !remoteBlocked.contains(where: { SocialID.matches($0, id) }) {
                try? await social.blockUser(blockerId: userId, blockedId: id)
            }
            for postId in localHidden where !remoteHidden.contains(postId) {
                try? await social.hidePost(userId: userId, postId: postId)
            }
            let blocked = SafetyFilter.normalizeIds(remoteBlocked + localBlocked)
            var hidden = remoteHidden
            for postId in localHidden where !hidden.contains(postId) { hidden.append(postId) }
            var next = store.state
            next.blockedAuthorIds = blocked
            next.hiddenPostIds = hidden
            next.followingIds.removeAll { SafetyFilter.isBlocked($0, blocked: blocked) }
            if next != store.state { store.applyRemote(next) }
            if !blocked.isEmpty, let profiles = try? await social.publicProfiles(ids: blocked) {
                for profile in profiles {
                    blockedProfiles[profile.id] = profile
                    socialAuthors[profile.id] = profile
                }
            }
        } catch {
            // Missing tables or offline: keep the local hide/block lists.
        }
        await refreshCommunityGuidelines()
    }

    func refreshCommunityGuidelines() async {
        guard let social, let userId = session?.userId else { return }
        if store.state.communityGuidelinesAcceptedAt != nil { return }
        do {
            let rows = try await social.rest.select(
                table: "profiles",
                query: ["id": "eq.\(SocialID.normalize(userId))", "select": "community_guidelines_accepted_at"]
            )
            let ms = ISO8601Stamp.ms(from: rows.first?["community_guidelines_accepted_at"])
            if ms > 0 {
                store.acceptCommunityGuidelines(at: Date(timeIntervalSince1970: ms / 1000))
            }
        } catch {
            // Column may not exist until the Phase 5 migration is applied.
        }
    }

    /// Returns true when posting can continue. Otherwise presents the guidelines sheet.
    func ensureCommunityGuidelinesAccepted() async -> Bool {
        if !CommunityGuidelines.needsAcceptance(store.state.communityGuidelinesAcceptedAt) {
            return true
        }
        if guidelinesContinuation != nil {
            return false
        }
        return await withCheckedContinuation { continuation in
            guidelinesContinuation = continuation
            showCommunityGuidelines = true
        }
    }

    func acceptCommunityGuidelines() async {
        let now = Date()
        store.acceptCommunityGuidelines(at: now)
        showCommunityGuidelines = false
        if let social, let userId = session?.userId {
            try? await social.ensureOwnProfile(userId: userId)
            try? await social.saveCommunityGuidelinesAccepted(userId: userId, at: now)
        }
        let waiter = guidelinesContinuation
        guidelinesContinuation = nil
        waiter?.resume(returning: true)
    }

    func cancelCommunityGuidelines() {
        showCommunityGuidelines = false
        let waiter = guidelinesContinuation
        guidelinesContinuation = nil
        waiter?.resume(returning: false)
    }
}

/// What the Report sheet is filing against.
struct ReportTarget: Equatable, Identifiable {
    var type: ReportTargetType
    var id: String
    var authorId: String
    var title: String

    static func post(_ post: FeedPost, authorName: String) -> ReportTarget {
        ReportTarget(type: .post, id: post.id, authorId: post.authorId, title: authorName)
    }

    static func comment(_ comment: Comment, authorName: String) -> ReportTarget {
        ReportTarget(type: .comment, id: comment.id, authorId: comment.authorId, title: authorName)
    }

    static func user(id: String, name: String) -> ReportTarget {
        ReportTarget(type: .user, id: SocialID.normalize(id), authorId: SocialID.normalize(id), title: name)
    }
}
