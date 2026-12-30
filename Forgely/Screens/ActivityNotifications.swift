import SwiftUI

/// In-app inbox for likes, comments, follows, and new posts.
struct ActivityNotificationsView: View {
    @Environment(AccountSession.self) private var account
    @Environment(Router.self) private var router

    var body: some View {
        Screen {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Kicker("Inbox")
                    Headline("Notifications")
                }
                Spacer()
                if account.unreadNotificationCount > 0 {
                    Button("Mark all read") {
                        Task { await account.markAllNotificationsRead() }
                    }
                    .buttonStyle(.ghostSmall)
                    .accessibilityIdentifier("markAllNotificationsRead")
                }
            }
            if !account.backendConfigured {
                EmptyStateView(
                    title: "You're all caught up",
                    message: "Cloud accounts are off on this build, so interaction alerts stay empty."
                )
                .card()
            } else if !account.isSignedIn {
                EmptyStateView(
                    title: "Sign in to see activity",
                    message: "Likes, comments, follows, and new posts from people you follow show up here.",
                    actionTitle: "Sign in"
                ) { account.showAuthSheet = true }
                .card()
            } else if account.visibleNotifications.isEmpty {
                EmptyStateView(
                    title: "You're all caught up",
                    message: "When someone likes, comments, follows, or posts, it shows up here."
                )
                .card()
            } else {
                ForEach(account.visibleNotifications) { item in
                    NotificationRow(item: item) {
                        Task { await open(item) }
                    }
                }
            }
            Button("Reminder settings") { router.push(.notifications) }
                .buttonStyle(.ghostFull)
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await account.refreshNotifications() }
        .task { await account.refreshNotifications() }
    }

    private func open(_ item: AppNotification) async {
        await account.markNotificationRead(item.id)
        if item.opensProfile {
            router.push(.lifter(item.actorId))
            return
        }
        guard let postId = item.postId, !postId.isEmpty else { return }
        await account.ensurePostLoaded(postId)
        router.push(.post(postId))
    }
}

private struct NotificationRow: View {
    @Environment(\.theme) private var theme
    var item: AppNotification
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                AvatarView(name: item.actorShownName, hue: 28, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.sentence)
                        .font(.system(size: 15, weight: item.isUnread ? .semibold : .regular))
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.leading)
                    Text(SocialFeed.relativeTime(item.createdAt))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
                if item.isUnread {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 8, height: 8)
                        .padding(.top, 6)
                }
            }
            .card(padding: 14, highlight: item.isUnread)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.sentence)
        .accessibilityHint(item.opensProfile ? "Opens this lifter's profile" : "Opens the post")
    }
}
