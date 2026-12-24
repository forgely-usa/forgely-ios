import SwiftUI
#if canImport(AuthenticationServices)
import AuthenticationServices
#endif
#if canImport(UIKit)
import UIKit
#endif

struct AuthSheet: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false

    enum Mode { case signIn, signUp }

    var body: some View {
        NavigationStack {
            Screen {
                Kicker("Account")
                Headline(mode == .signIn ? "Sign in" : "Create account")
                Lede(account.pendingAction.map(AccessGate.promptMessage(for:)) ?? "Sign in to sync training across devices. Discover stays open without an account.")
                if !account.backendConfigured {
                    Fine("This build is in local mode. Add SUPABASE_URL and SUPABASE_ANON_KEY to enable accounts.")
                }
                appleButton
                Button("Continue with Google") {
                    Task { await startGoogle() }
                }
                .buttonStyle(.ghostFull)
                .disabled(!account.backendConfigured || busy)
                SectionHead(mode == .signIn ? "Email" : "Email sign up")
                LabeledField(label: "Email", placeholder: "you@email.com", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                SecureField("Password", text: $password)
                    .textContentType(mode == .signUp ? .newPassword : .password)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 54)
                    .background(RoundedRectangle(cornerRadius: 16).fill(theme.bgDeep))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line, lineWidth: 1))
                if let error = account.lastError {
                    Text(error).font(.system(size: 14)).foregroundStyle(Color(hex: 0xff8a7a))
                }
                Button(mode == .signIn ? "Sign in with email" : "Create account") {
                    Task { await submitEmail() }
                }
                .buttonStyle(.primaryFull)
                .disabled(busy || email.isEmpty || password.isEmpty)
                Button(mode == .signIn ? "Need an account? Sign up" : "Have an account? Sign in") {
                    mode = mode == .signIn ? .signUp : .signIn
                    account.lastError = nil
                }
                .buttonStyle(.ghostFull)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onChange(of: account.isSignedIn) { _, signedIn in
            if signedIn { dismiss() }
        }
    }

    @ViewBuilder private var appleButton: some View {
        #if canImport(AuthenticationServices)
        SignInWithAppleButton(.signIn) { request in
            let nonce = PKCE.randomNonce()
            AppleNonce.current = nonce
            request.requestedScopes = [.fullName, .email]
            request.nonce = SHA256Portable.sha256Hex(nonce)
        } onCompletion: { result in
            Task { await handleApple(result) }
        }
        .signInWithAppleButtonStyle(.white)
        .frame(height: 52)
        .clipShape(Capsule())
        .disabled(!account.backendConfigured || busy)
        #else
        EmptyView()
        #endif
    }

    private func submitEmail() async {
        busy = true
        defer { busy = false }
        if mode == .signIn {
            await account.signIn(email: email, password: password)
        } else {
            await account.signUp(email: email, password: password)
        }
    }

    #if canImport(AuthenticationServices)
    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        busy = true
        defer { busy = false }
        switch result {
        case .failure(let error):
            if (error as NSError).code != ASAuthorizationError.canceled.rawValue {
                account.lastError = error.localizedDescription
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let token = String(data: tokenData, encoding: .utf8),
                  let nonce = AppleNonce.current else {
                account.lastError = "Apple did not return an identity token."
                return
            }
            AppleNonce.current = nil
            await account.signInWithApple(idToken: token, nonce: nonce)
            if account.isSignedIn {
                account.rememberProviderName(Self.appleDisplayName(credential.fullName))
            }
        }
    }

    private static func appleDisplayName(_ components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let formatted = PersonNameComponentsFormatter().string(from: components).trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }
    #endif

    private func startGoogle() async {
        #if canImport(AuthenticationServices)
        guard let url = account.beginGoogle() else { return }
        busy = true
        defer { busy = false }
        do {
            let callback = try await GoogleAuthSession.shared.start(url: url, callbackScheme: "forgely")
            await account.finishGoogle(callback: callback)
        } catch {
            if (error as NSError).code != ASWebAuthenticationSessionError.canceledLogin.rawValue {
                account.lastError = error.localizedDescription
            }
        }
        #endif
    }
}

private enum AppleNonce {
    static var current: String?
}

#if canImport(AuthenticationServices)
final class GoogleAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleAuthSession()
    private var session: ASWebAuthenticationSession?

    func start(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: AuthClientError.cancelled)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            session.start()
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
        #else
        return ASPresentationAnchor()
        #endif
    }
}
#endif

struct AccountSection: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @State private var confirmDelete = false
    @State private var confirmSignOut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead("Account")
            VStack(alignment: .leading, spacing: 8) {
                row("Status", account.isSignedIn ? (account.session?.email ?? "Signed in") : (account.backendConfigured ? "Signed out" : "Local mode"))
                row("Sync", account.status.label)
                if let last = account.lastSyncedAt {
                    row("Last synced", last.formatted(date: .abbreviated, time: .shortened))
                }
                if let error = account.lastError {
                    Text(error).font(.system(size: 13)).foregroundStyle(Color(hex: 0xff8a7a))
                }
            }
            .card(padding: 14)
            if account.backendConfigured && !account.isSignedIn {
                Button("Sign in or create account") { account.showAuthSheet = true }
                    .buttonStyle(.primaryFull)
            }
            if account.isSignedIn {
                Button("Sync now") { Task { await account.syncNow() } }
                    .buttonStyle(.ghostFull)
                Button("Sign out") { confirmSignOut = true }
                    .buttonStyle(.ghostFull)
                Button("Delete account") { confirmDelete = true }
                    .buttonStyle(.dangerFull)
            }
            Fine("Discover stays browsable without an account. Starting a program, logging, Feed, and publishing ask you to sign in once cloud accounts are configured.")
        }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await account.signOut() } }
        } message: {
            Text("Training stays on this phone. Cloud sync pauses until you sign in again.")
        }
        .confirmationDialog("Delete account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) { Task { await account.deleteAccount() } }
        } message: {
            Text("This deletes your Forgely account and cloud data. Workouts saved on this phone stay until you reset it.")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(theme.muted)
            Spacer()
            Text(value).foregroundStyle(theme.ink).multilineTextAlignment(.trailing)
        }
        .font(.system(size: 15))
    }
}

struct SignInPrompt: View {
    @Environment(AccountSession.self) private var account
    var action: GatedAction
    var body: some View {
        EmptyStateView(
            title: AccessGate.promptTitle(for: action),
            message: AccessGate.promptMessage(for: action),
            actionTitle: "Sign in"
        ) {
            account.pendingAction = action
            account.showAuthSheet = true
        }
        .card()
    }
}
