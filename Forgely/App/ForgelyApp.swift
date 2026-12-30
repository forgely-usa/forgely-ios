import SwiftUI

@main
struct ForgelyApp: App {
    @State private var store: AppStore
    @State private var router: Router
    @State private var account: AccountSession

    init() {
        let demo = DemoScene.fromLaunchArguments()
        if let demo {
            let built = demo.build()
            let store = AppStore(state: built.state, persistence: nil)
            _store = State(initialValue: store)
            _router = State(initialValue: built.router)
            _account = State(initialValue: AccountSession.live(store: store, demoMode: true))
        } else {
            let store = AppStore()
            _store = State(initialValue: store)
            _router = State(initialValue: Router())
            _account = State(initialValue: AccountSession.live(store: store))
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .environment(account)
                .onOpenURL { account.handleOpenURL($0) }
        }
    }
}

enum Tab: Hashable { case today, discover, feed, forge, profile, dashboard, programs, earnings }

enum Route: Hashable {
    case program(String)
    case checkout(String)
    case creator(String)
    case post(String)
    case recipe(String)
    case workout(programId: String, week: Int, day: Int)
    case week
    case day(Int)
    case shopping
    case appearance
    case notifications
    case activity
    case settings
    case studio(String)
    case creatorSettings
    case payouts
    case dashboard
    case community(String)
    case findCommunities
    case findLifters
    case lifter(String)
    case blockedUsers
    case privacyPolicy
}

enum FlowStage: Hashable { case splash, lifter, creatorSetup }

@Observable
final class Router {
    var tab: Tab = .today
    var paths: [Tab: [Route]] = [:]
    /// Non-nil while a full-screen flow (splash, onboarding, creator setup) is showing.
    var flow: FlowStage?
    /// Where creator setup was opened from, so Back can return there.
    var setupFromSwitch = false
    /// Demo/screenshot hooks.
    var profileAnchor: String?
    var onboardingStartStep = 0
    var flowPath: [Route] = []
    /// This week opens in edit mode when the user came from a rest-day preview.
    var weekStartsEditing = false

    func push(_ route: Route) {
        if flow != nil { flowPath.append(route) } else { paths[tab, default: []].append(route) }
    }

    func pop() {
        if flow != nil { _ = flowPath.popLast() } else { _ = paths[tab]?.popLast() }
    }

    func go(_ tab: Tab) {
        paths[tab] = []
        self.tab = tab
    }

    func reset(to tab: Tab) {
        flow = nil
        flowPath = []
        paths = [:]
        self.tab = tab
    }

    func binding(for tab: Tab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase

    private var resolvedScheme: ColorScheme {
        switch store.state.appearance {
        case .light: .light
        case .dark: .dark
        case .system: systemScheme
        }
    }

    var body: some View {
        let inFlow = router.flow != nil || !store.state.onboarded
        let theme = Theme.make(creator: false, accent: store.state.accent, scheme: resolvedScheme)
        ZStack(alignment: .bottom) {
            if inFlow {
                OnboardingFlow()
            } else {
                AthleteTabs()
            }
            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.bottom, inFlow ? 24 : 70)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .environment(\.theme, theme)
        .tint(theme.accent)
        .preferredColorScheme(store.state.appearance == .system ? nil : resolvedScheme)
        .sheet(item: presentedRootSheet) { sheet in
            switch sheet {
            case .celebration(let celebration):
                CelebrationView(celebration: celebration).environment(\.theme, theme)
            case .auth:
                AuthSheet().environment(\.theme, theme)
            }
        }
        .sheet(item: reportSheet) { target in
            ReportSheet(target: target).environment(\.theme, theme)
        }
        .sheet(isPresented: guidelinesSheet) {
            CommunityGuidelinesSheet().environment(\.theme, theme)
        }
        .onAppear {
            DailyReminders.syncIfAuthorized(store.state)
            account.onForeground()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                DailyReminders.syncIfAuthorized(store.state)
                account.onForeground()
            }
        }
    }

    private var reportSheet: Binding<ReportTarget?> {
        Binding(
            get: { account.reportTarget },
            set: { account.reportTarget = $0 }
        )
    }

    private var guidelinesSheet: Binding<Bool> {
        Binding(
            get: { account.showCommunityGuidelines },
            set: { presented in
                if !presented { account.cancelCommunityGuidelines() }
            }
        )
    }

    private var presentedRootSheet: Binding<RootSheet?> {
        Binding(
            get: {
                if let celebration = store.celebration { return .celebration(celebration) }
                if account.showAuthSheet { return .auth }
                return nil
            },
            set: { sheet in
                switch sheet {
                case .celebration(let celebration):
                    store.celebration = celebration
                case .auth:
                    account.showAuthSheet = true
                case nil:
                    if store.celebration != nil {
                        store.celebration = nil
                    } else {
                        account.showAuthSheet = false
                    }
                }
            }
        )
    }
}

private enum RootSheet: Identifiable {
    case celebration(Celebration)
    case auth

    var id: String {
        switch self {
        case .celebration(let celebration): "celebration-\(celebration.id.uuidString)"
        case .auth: "auth"
        }
    }
}

struct RouteView: View {
    var route: Route
    var body: some View {
        switch route {
        case let .program(id): ProgramDetailView(programId: id)
        case let .checkout(id): CheckoutView(programId: id)
        case let .creator(id): CreatorPageView(creatorId: id)
        case let .post(id): PostDetailView(postId: id)
        case let .recipe(id): RecipeView(recipeId: id)
        case let .workout(programId, week, day): WorkoutView(programId: programId, week: week, dayIndex: day)
        case .week: WeekView()
        case let .day(index): DayView(dayIndex: index)
        case .shopping: GroceryView()
        case .appearance: AppearanceSettingsView()
        case .notifications: NotificationsView()
        case .activity: ActivityNotificationsView()
        case .settings: ProfileSettingsView()
        case let .studio(id): StudioView(programId: id)
        case .creatorSettings: CreatorSettingsView()
        case .payouts: EarningsView(pushed: true)
        case .dashboard: DashboardView()
        case let .community(id): CommunityView(focusId: id)
        case .findCommunities: FindCommunitiesView()
        case .findLifters: FindLiftersView()
        case let .lifter(id): PublicLifterView(userId: id)
        case .blockedUsers: BlockedUsersView()
        case .privacyPolicy: PrivacyPolicyView()
        }
    }
}

private struct TabStack<Content: View>: View {
    @Environment(Router.self) private var router
    var tab: Tab
    @ViewBuilder var content: Content
    var body: some View {
        NavigationStack(path: router.binding(for: tab)) {
            content.navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }
}

struct AthleteTabs: View {
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            TabStack(tab: .today) { TodayView() }.tabItem { Label("Today", systemImage: "flame") }.tag(Tab.today)
            TabStack(tab: .discover) { DiscoverView() }.tabItem { Label("Discover", systemImage: "safari") }.tag(Tab.discover)
            TabStack(tab: .feed) { FeedView() }.tabItem { Label("Feed", systemImage: "text.alignleft") }.tag(Tab.feed)
            TabStack(tab: .forge) { ForgeView() }.tabItem { Label("The Forge", systemImage: "hammer.fill") }.tag(Tab.forge)
            TabStack(tab: .profile) { ProfileView() }.tabItem { Label("You", systemImage: "person") }.tag(Tab.profile)
        }
        .toolbarBackground(theme.card.opacity(0.96), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(theme.colorScheme == .dark ? .dark : .light, for: .tabBar)
        .onAppear { if ![.today, .discover, .feed, .forge, .profile].contains(router.tab) { router.tab = .today } }
    }
}

