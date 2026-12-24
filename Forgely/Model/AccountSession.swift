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

    @ObservationIgnored let store: AppStore
    @ObservationIgnored let config: SupabaseConfig?
    @ObservationIgnored let auth: SupabaseAuthClient?
    @ObservationIgnored let engine: CloudSyncEngine?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var syncInFlight = false
    @ObservationIgnored private var syncQueued = false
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
            self.auth = auth
            self.engine = CloudSyncEngine(rest: SupabaseRESTClient(config: config, transport: transport, auth: auth), queueURL: queueURL)
            self.session = auth.session
            self.status = auth.session == nil ? .signedOut : .idle
        } else {
            self.auth = nil
            self.engine = nil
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
    }

    func deleteAccount() async {
        guard let auth else { return }
        do {
            try await auth.deleteAccount()
            session = nil
            status = backendConfigured ? .signedOut : .localOnly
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
        Task { await runSync(pushFirst: true) }
    }

    func finishSignIn(_ session: AuthSession) async {
        prepareLocalState(for: session.userId)
        self.session = session
        lastError = nil
        showAuthSheet = false
        pendingAction = nil
        applyProviderNameIfNeeded()
        await runSync(pushFirst: true)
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
            await self?.runSync(pushFirst: true)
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
        status = .syncing
        do {
            try await engine.flushQueue()
            // Upload first so a pull cannot apply an older cloud week schedule
            // over edits that have not reached the server yet.
            if pushFirst {
                try await engine.push(state: store.state, userId: session.userId)
            }
            try await pullAndMerge(engine: engine, userId: session.userId)
            // Catch edits that landed while the pull was in flight.
            try await engine.push(state: store.state, userId: session.userId)
            lastSyncedAt = Date()
            status = .synced(lastSyncedAt!)
            lastError = nil
        } catch {
            engine.enqueueFailure(state: store.state, userId: session.userId)
            if case RESTError.network = error {
                status = .offline
            } else if case AuthClientError.network = error {
                status = .offline
            } else {
                lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                status = .error("Could not sync. Saved locally.")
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
    }
}
