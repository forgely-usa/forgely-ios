import Foundation

/// Routing after splash sign-in, and whether the optional account step appears.
enum OnboardingGate {
    enum ReturningDestination: Equatable {
        case today
        case lifter
    }

    /// A returning account already finished setup, or already has training on file.
    static func shouldSkipOnboarding(_ state: AppState) -> Bool {
        if state.onboarded { return true }
        if let id = state.activeProgramId, !id.isEmpty { return true }
        if !state.logs.isEmpty { return true }
        if !state.cardioLogs.isEmpty { return true }
        return false
    }

    static func destinationAfterSignIn(_ state: AppState) -> ReturningDestination {
        shouldSkipOnboarding(state) ? .today : .lifter
    }

    /// Optional account step after Food/Allergies. Hidden when already signed in or local-only.
    static func shouldShowAccountStep(backendConfigured: Bool, isSignedIn: Bool) -> Bool {
        backendConfigured && !isSignedIn
    }

    /// Splash sign-in is available whenever this phone is signed out.
    /// The existing auth sheet already explains local-only builds.
    static func shouldShowSplashSignIn(isSignedIn: Bool) -> Bool {
        !isSignedIn
    }

    static func preferredName(profileName: String, providerName: String?) -> String {
        let profile = profileName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !profile.isEmpty { return profile }
        return (providerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
