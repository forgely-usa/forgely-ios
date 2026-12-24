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
    @ObservationIgnored var demoMode = false

    var backendConfigured: Bool { config != nil }
    var isSignedIn: Bool { session != nil }

    init(store: AppStore, config: SupabaseConfig?, transport: HTTPTransport, storage: SessionStorage, queueURL: URL, demoMode: Bool = false) {
        self.store = store
        self.config = config
        self.demoMode = demoMode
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
        await runSync(pushFirst: true)
    }

    func onForeground() {
        Task { await runSync(pushFirst: true) }
    }

    private func finishSignIn(_ session: AuthSession) async {
        self.session = session
        lastError = nil
        showAuthSheet = false
        pendingAction = nil
        await runSync(pushFirst: true)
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
        status = .syncing
        do {
            try await engine.flushQueue()
            let cloud = try await engine.pull(userId: session.userId)
            var merged = CloudSync.merge(local: store.state, cloud: cloud)
            if let profile = cloud.profile, (store.state.syncStamps["profile"] ?? 0) <= profile.updatedAt {
                CloudSyncEngine.applyExtra(cloud.profileExtra, to: &merged.state)
            }
            if merged.state != store.state {
                store.applyRemote(merged.state)
            }
            if pushFirst || merged.upload {
                try await engine.push(state: store.state, userId: session.userId)
            }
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
    }
}
