import SwiftUI

struct ReportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var target: ReportTarget
    @State private var reason: ReportReason?
    @State private var details = ""
    @State private var sending = false
    @State private var error: String?
    @State private var submitted = false
    @State private var hidPost = false
    @State private var blockedUser = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if submitted {
                        confirmation
                    } else {
                        form
                    }
                }
                .padding(24)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle(submitted ? "Report sent" : "Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(submitted ? "Done" : "Cancel") {
                        account.reportTarget = nil
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private var form: some View {
        Kicker("Safety")
        Headline("Report \(target.type == .user ? "this account" : "this \(target.type.rawValue)")", size: 26)
        Lede("Tell us what is wrong. Reports go to Forgely moderation and stay private.")
        VStack(spacing: 0) {
            ForEach(ReportReason.allCases) { item in
                Button {
                    reason = item
                } label: {
                    HStack {
                        Text(item.rawValue).foregroundStyle(theme.ink)
                        Spacer()
                        if reason == item {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
                        }
                    }
                    .padding(.vertical, 14)
                    .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        LabeledField(label: "Details (optional)", placeholder: "Anything else we should know", text: $details)
        if let error {
            Text(error)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(hex: 0xff8a7a))
        }
        Button(sending ? "Sending" : "Submit report") {
            Task { await submit() }
        }
        .buttonStyle(.primaryFull)
        .disabled(sending || reason == nil)
        Fine("You can also hide a post or block the person after you send the report.")
    }

    @ViewBuilder private var confirmation: some View {
        Kicker("Thanks")
        Headline("We got your report", size: 26)
        Lede("Forgely will review it. You can take another step now if you want this out of your feed.")
        if target.type != .user, !hidPost, target.type == .post {
            Button("Hide post") {
                Task {
                    await account.hideSocialPost(target.id)
                    hidPost = true
                    store.notify("Post hidden.")
                }
            }
            .buttonStyle(.ghostFull)
        }
        if target.authorId != "me", !SafetyFilter.isBlocked(target.authorId, blocked: store.state.blockedAuthorIds), !blockedUser {
            Button("Block \(target.title)") {
                Task {
                    await account.blockSocialUser(target.authorId)
                    blockedUser = true
                    store.notify("\(target.title) is blocked.")
                }
            }
            .buttonStyle(.primaryFull)
        }
        Button("Done") {
            account.reportTarget = nil
            dismiss()
        }
        .buttonStyle(.ghostFull)
    }

    private func submit() async {
        guard let reason else { return }
        sending = true
        error = nil
        let failure = await account.submitReport(reason: reason, details: details)
        sending = false
        if let failure {
            error = failure
            if failure.lowercased().contains("sign in") {
                account.showAuthSheet = true
            }
            return
        }
        submitted = true
    }
}

struct CommunityGuidelinesSheet: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Kicker("Before you post")
            Headline(CommunityGuidelines.title, size: 26)
            Text(CommunityGuidelines.body)
                .font(.system(size: 16))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(CommunityGuidelines.agreeTitle) {
                Task { await account.acceptCommunityGuidelines() }
            }
            .buttonStyle(.primaryFull)
            .accessibilityIdentifier("agreeCommunityGuidelines")
            Button("Not now") {
                account.cancelCommunityGuidelines()
            }
            .buttonStyle(.ghostFull)
        }
        .padding(24)
        .background(theme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
    }
}

struct BlockedUsersView: View {
    @Environment(AppStore.self) private var store
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme

    var body: some View {
        let ids = SafetyFilter.normalizeIds(store.state.blockedAuthorIds)
        Screen {
            Kicker("Safety")
            Headline("Blocked users")
            Lede("Blocked people cannot appear in your feed, comments, notifications, or search.")
            if ids.isEmpty {
                EmptyStateView(title: "Nobody is blocked", message: "When you block someone, they show up here so you can unblock them.")
                    .card()
            } else {
                ForEach(ids, id: \.self) { id in
                    blockedRow(id)
                }
            }
        }
        .navigationTitle("Blocked users")
        .navigationBarTitleDisplayMode(.inline)
        .task { await account.refreshSafetyLists() }
    }

    private func blockedRow(_ id: String) -> some View {
        let profile = account.blockedProfiles[id] ?? account.socialAuthors[id]
        let name = profile?.shownName ?? "Lifter"
        let handle = profile?.shownHandle ?? ""
        return HStack(spacing: 12) {
            AvatarView(name: name, hue: 28, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                if !handle.isEmpty {
                    Text(handle).font(.system(size: 13)).foregroundStyle(theme.muted)
                }
            }
            Spacer()
            Button("Unblock") {
                Task { await account.unblockSocialUser(id) }
            }
            .buttonStyle(.ghostSmall)
        }
        .card(padding: 12)
    }
}

struct PrivacyPolicyView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Screen {
            Kicker("Legal")
            Headline("Privacy Policy")
            Lede("Forgely stores your training, meals, and account details so the app can work across sessions. Cloud sync uses your signed-in account when you choose it.")
            Text("We use your email or Sign in with Apple / Google only to create and restore your account. Posts, comments, follows, reports, blocks, and hidden posts are stored so the community feed and safety tools work. We do not sell your personal information.")
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("You can delete your account from Settings. For privacy or moderation questions, email \(SupportContact.email).")
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Link("Email support", destination: SupportContact.mailtoURL)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accent)
        }
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
