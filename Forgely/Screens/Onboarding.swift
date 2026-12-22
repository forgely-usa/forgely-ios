import SwiftUI

struct OnboardingFlow: View {
    @Environment(Router.self) private var router
    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.flowPath) {
            Group {
                switch router.flow ?? .splash {
                case .splash: SplashView()
                case .lifter: LifterOnboardingView(startStep: router.onboardingStartStep)
                case .creatorSetup: CreatorSetupView()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }
}

struct SplashView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            LogoMark(size: 72)
            Kicker("Forgely")
            Headline("Strength, shared.", size: 44)
            Lede("Follow one program: the lifting, the meals, the recipes, and the grocery list. The feed is everyone else running it.")
            Spacer()
            Button(store.state.onboarded ? "Continue" : "Get started") {
                if store.state.onboarded {
                    router.reset(to: .today)
                } else {
                    router.flow = .lifter
                }
            }
            .buttonStyle(.primaryFull)
            .accessibilityIdentifier("getStarted")
            Fine("Prototype with fictional creators and lifters. Your taps stay on this phone.")
        }
        .padding(24)
        .screenBackground()
    }
}

struct LifterOnboardingView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.theme) private var theme

    @State private var step: Int
    @State private var name = ""
    @State private var goal: Goal?
    @State private var experience: Experience?
    @State private var days = 4
    @State private var equipment: Equipment = .full
    @State private var diet: Diet = .any
    @State private var allergies: [String] = []
    @State private var body_ = BodyStats.Form()
    @State private var loaded = false

    init(startStep: Int = 0) { _step = State(initialValue: startStep) }

    private var parsed: BodyStats.Parse { BodyStats.parse(body_) }

    private var ready: Bool {
        switch step {
        case 0: return !name.trimmingCharacters(in: .whitespaces).isEmpty
        case 1: return goal != nil
        case 2: return experience != nil
        case 3:
            let blank = body_.gender == nil && body_.ft.isEmpty && body_.inch.isEmpty && body_.cm.isEmpty && body_.wt.isEmpty
            return blank || (parsed.isOK && body_.gender != nil)
        default: return true
        }
    }

    private func profile() -> Profile? {
        guard let goal, let experience else { return nil }
        var p = store.state.profile
        p.name = name.trimmingCharacters(in: .whitespaces)
        p.role = .lifter
        p.goal = goal
        p.experience = experience
        p.daysPerWeek = days
        p.equipment = equipment
        p.diet = diet
        p.allergies = allergies
        p.gender = body_.gender ?? p.gender
        p.units = body_.units
        if case let .ok(heightCm, weightKg) = parsed {
            p.heightCm = heightCm
            p.weightKg = weightKg
        }
        p.bodyStatsSet = parsed.isOK && body_.gender != nil
        return p
    }

    var body: some View {
        VStack(spacing: 0) {
            if step < 6 { StepPips(count: 6, current: step).padding(.horizontal, 24).padding(.top, 12) }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            if step < 6 {
                HStack {
                    Button("Back") { back() }.buttonStyle(.ghost)
                    Spacer()
                    Button("Continue") { next() }.buttonStyle(.primary).disabled(!ready).accessibilityIdentifier("continue")
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .screenBackground()
        .numberPadDone()
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let s = store.state
        name = s.profile.name
        goal = s.onboarded ? s.profile.goal : nil
        experience = s.onboarded ? s.profile.experience : nil
        days = s.profile.daysPerWeek
        equipment = s.profile.equipment
        diet = s.profile.diet
        allergies = s.profile.allergies
        body_ = BodyStats.form(from: s.profile)
        if router.onboardingStartStep == 3, body_.gender == nil {
            // Screenshot/demo hook: show the step filled in.
            body_ = BodyStats.Form(gender: .nonbinary, units: .imperial, ft: "5", inch: "10", cm: "", wt: "172")
            name = name.isEmpty ? "Matt" : name
            goal = goal ?? .muscle
            experience = experience ?? .some
        }
    }

    private func back() {
        if step > 0 { step -= 1 } else if store.state.onboarded { router.reset(to: .profile) } else { router.flow = .splash }
    }

    private func next() {
        guard ready else { return }
        if step < 5 { step += 1; return }
        guard let p = profile() else { return }
        store.onboard(p)
        step = 6
    }

    @ViewBuilder private var content: some View {
        switch step {
        case 0:
            Kicker("Welcome")
            Headline("What should we call you?")
            LabeledField(label: "Name", placeholder: "Your name", text: $name).accessibilityIdentifier("nameField")
        case 1:
            Kicker("Goal")
            Headline("What are you here to forge?")
            ForEach(Goal.allCases) { item in OptionRow(title: item.label, on: goal == item) { goal = item } }
        case 2:
            Kicker("Experience")
            Headline("How long have you been under a bar?")
            ForEach(Experience.allCases) { item in OptionRow(title: item.label, copy: item.copy, on: experience == item) { experience = item } }
        case 3:
            Kicker("About you")
            Headline("Your starting stats.")
            Lede("Height, weight, and gender are used for estimated calories. You can skip this and add them later in You.")
            BodyStatsFields(form: $body_)
            Button("Skip for now") {
                body_ = BodyStats.Form(units: body_.units)
                next()
            }
            .buttonStyle(.ghostFull)
        case 4:
            Kicker("Schedule")
            Headline("How often, and where you train.")
            Lede("Pick how many days you want, and the equipment you have. The week starts Monday through Sunday. You can move a session to another weekday later from Today.")
            HStack(spacing: 10) {
                ForEach([3, 4, 5, 6], id: \.self) { value in
                    Button { days = value } label: {
                        Text("\(value)").font(Fonts.display(22))
                            .foregroundStyle(days == value ? theme.btnInk : theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .background(RoundedRectangle(cornerRadius: 16).fill(days == value ? theme.accent : theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
                    }
                    .buttonStyle(.plain)
                }
            }
            Fine("\(days) days is used to suggest programs.")
            ForEach(Equipment.allCases) { item in OptionRow(title: item.label, on: equipment == item) { equipment = item } }
        case 5:
            Kicker("Food")
            Headline("How should the meals show up?")
            ForEach(Diet.allCases) { item in OptionRow(title: item.label, on: diet == item) { diet = item } }
            Kicker("Allergies")
            FlowLayout {
                ForEach(ALLERGENS, id: \.id) { item in
                    let on = allergies.contains(item.id)
                    Chip(label: item.label, on: on) {
                        if on { allergies.removeAll { $0 == item.id } } else { allergies.append(item.id) }
                    }
                }
            }
        default:
            suggestions
        }
    }

    @ViewBuilder private var suggestions: some View {
        let saved = store.state.profile
        Kicker("For you")
        Headline("Programs that fit.")
        Lede("Start one. You can browse the rest after.")
        ForEach(Logic.suggestPrograms(saved)) { program in
            Button { router.push(.program(program.id)) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    CoverView(program: program, height: 110)
                    Text(program.title).font(Fonts.display(20)).foregroundStyle(theme.ink)
                    Text(Logic.matchReason(program, saved)).font(.system(size: 14)).foregroundStyle(theme.muted)
                }
                .card(padding: 12)
            }
            .buttonStyle(.plain)
        }
        Button("Browse every program") { router.reset(to: .discover) }.buttonStyle(.ghostFull)
    }
}

/// Gender, height and weight with a unit toggle. Shared by onboarding and the Profile stats card.
struct BodyStatsFields: View {
    @Environment(\.theme) private var theme
    @Binding var form: BodyStats.Form

    var body: some View {
        let parsed = BodyStats.parse(form)
        let touchedHeight = form.units == .metric ? !form.cm.isEmpty : !form.ft.isEmpty
        let touchedWeight = !form.wt.isEmpty
        VStack(alignment: .leading, spacing: 14) {
            Kicker("Units")
            SegmentedPills(options: [(Units.imperial, "Imperial · ft, lb"), (Units.metric, "Metric · cm, kg")],
                           selection: Binding(get: { form.units }, set: { form = BodyStats.switchUnits(form, to: $0) }))
            Kicker("Gender")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Gender.allCases) { gender in
                    let on = form.gender == gender
                    Button { form.gender = gender } label: {
                        Text(gender.label)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(on ? theme.chipOnInk : theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Capsule().fill(on ? theme.chipOn : Color.clear))
                            .overlay(Capsule().stroke(on ? theme.chipOn : theme.line))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gender-\(gender.rawValue)")
                }
            }
            Kicker("Height")
            if form.units == .imperial {
                HStack(spacing: 10) {
                    LabeledField(label: "", placeholder: "", text: $form.ft, keyboard: .numberPad, suffix: "ft").accessibilityIdentifier("heightFeet")
                    LabeledField(label: "", placeholder: "", text: $form.inch, keyboard: .numberPad, suffix: "in").accessibilityIdentifier("heightInches")
                }
            } else {
                LabeledField(label: "", placeholder: "", text: $form.cm, keyboard: .decimalPad, suffix: "cm").accessibilityIdentifier("heightCm")
            }
            if touchedHeight, let error = parsed.heightError { FieldError(text: error) }
            Kicker("Weight")
            LabeledField(label: "", placeholder: "", text: $form.wt, keyboard: .decimalPad, suffix: BodyStats.weightUnit(form.units)).accessibilityIdentifier("weight")
            if touchedWeight, let error = parsed.weightError { FieldError(text: error) }
        }
    }
}

struct FieldError: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(Color(hex: 0xff8a7a))
    }
}
