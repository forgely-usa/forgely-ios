import SwiftUI

@main
struct ForgelyApp: App {
    @State private var store: AppStore
    @State private var router: Router

    init() {
        let demo = DemoScene.fromLaunchArguments()
        if let demo {
            let built = demo.build()
            _store = State(initialValue: AppStore(state: built.state, persistence: nil))
            _router = State(initialValue: built.router)
        } else {
            _store = State(initialValue: AppStore())
            _router = State(initialValue: Router())
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
        }
    }
}

enum Tab: Hashable { case today, discover, feed, profile, dashboard, programs, earnings }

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
    case trainingWeek
    case appearance
    case notifications
    case studio(String)
    case creatorSettings
    case payouts
}

enum FlowStage: Hashable { case splash, role, lifter, creatorSetup }

@Observable
final class Router {
    var tab: Tab = .today
    var paths: [Tab: [Route]] = [:]
    /// Non-nil while a full-screen flow (splash, role choice, onboarding, creator setup) is showing.
    var flow: FlowStage?
    /// Where creator setup was opened from, so Back can return there.
    var setupFromSwitch = false
    /// Demo/screenshot hooks.
    var profileAnchor: String?
    var onboardingStartStep = 0
    var flowPath: [Route] = []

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
    @Environment(\.colorScheme) private var systemScheme

    private var resolvedScheme: ColorScheme {
        switch store.state.appearance {
        case .light: .light
        case .dark: .dark
        case .system: systemScheme
        }
    }

    var body: some View {
        let inFlow = router.flow != nil || !store.state.onboarded
        let creatorTheme = (router.flow == nil && store.state.onboarded && store.state.profile.role == .creator) || router.flow == .creatorSetup
        let theme = Theme.make(creator: creatorTheme, accent: store.state.accent, scheme: resolvedScheme)
        ZStack(alignment: .bottom) {
            if inFlow {
                OnboardingFlow()
            } else if store.state.profile.role == .creator {
                CreatorTabs()
            } else {
                AthleteTabs()
            }
            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.bottom, inFlow ? 24 : 70)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if creatorTheme {
                LinearGradient(colors: [theme.accent, theme.gold], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 3)
                    .ignoresSafeArea(edges: .top)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .environment(\.theme, theme)
        .tint(theme.accent)
        .preferredColorScheme(store.state.appearance == .system ? nil : resolvedScheme)
        .sheet(item: Binding(get: { store.celebration }, set: { store.celebration = $0 })) { celebration in
            CelebrationView(celebration: celebration).environment(\.theme, theme)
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
        case .trainingWeek: TrainingWeekView()
        case .appearance: AppearanceSettingsView()
        case .notifications: NotificationsView()
        case let .studio(id): StudioView(programId: id)
        case .creatorSettings: CreatorSettingsView()
        case .payouts: EarningsView(pushed: true)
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
            TabStack(tab: .profile) { ProfileView() }.tabItem { Label("You", systemImage: "person") }.tag(Tab.profile)
        }
        .toolbarBackground(theme.card.opacity(0.96), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(theme.colorScheme == .dark ? .dark : .light, for: .tabBar)
        .onAppear { if ![.today, .discover, .feed, .profile].contains(router.tab) { router.tab = .today } }
    }
}

struct CreatorTabs: View {
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            TabStack(tab: .dashboard) { DashboardView() }.tabItem { Label("Dashboard", systemImage: "chart.bar") }.tag(Tab.dashboard)
            TabStack(tab: .programs) { ProgramsView() }.tabItem { Label("Programs", systemImage: "square.stack") }.tag(Tab.programs)
            TabStack(tab: .feed) { CommunityView() }.tabItem { Label("Community", systemImage: "bubble.left.and.bubble.right") }.tag(Tab.feed)
            TabStack(tab: .earnings) { EarningsView(pushed: false) }.tabItem { Label("Earnings", systemImage: "dollarsign.circle") }.tag(Tab.earnings)
            TabStack(tab: .profile) { CreatorProfileView() }.tabItem { Label("Profile", systemImage: "person") }.tag(Tab.profile)
        }
        .toolbarBackground(theme.card.opacity(0.96), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(theme.colorScheme == .dark ? .dark : .light, for: .tabBar)
        .onAppear { if ![.dashboard, .programs, .feed, .earnings, .profile].contains(router.tab) { router.tab = .dashboard } }
    }
}
