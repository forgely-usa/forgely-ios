import Foundation

/// Actions that stay available signed-out vs actions that need an account
/// once the backend is configured. Unconfigured builds stay fully local.
enum GatedAction: String, Equatable, CaseIterable {
    case browseDiscover
    case viewProgram
    case startProgram
    case logWorkout
    case logCardio
    case openFeed
    case publishProgram
}

enum AccessGate {
    /// Discover and program detail stay browsable without an account.
    static func requiresSignIn(
        _ action: GatedAction,
        backendConfigured: Bool,
        isSignedIn: Bool
    ) -> Bool {
        guard backendConfigured, !isSignedIn else { return false }
        switch action {
        case .browseDiscover, .viewProgram:
            return false
        case .startProgram, .logWorkout, .logCardio, .openFeed, .publishProgram:
            return true
        }
    }

    static func promptTitle(for action: GatedAction) -> String {
        switch action {
        case .browseDiscover, .viewProgram: return "Sign in"
        case .startProgram: return "Sign in to start this program"
        case .logWorkout: return "Sign in to log this workout"
        case .logCardio: return "Sign in to log cardio"
        case .openFeed: return "Sign in to open Feed"
        case .publishProgram: return "Sign in to publish"
        }
    }

    static func promptMessage(for action: GatedAction) -> String {
        switch action {
        case .browseDiscover, .viewProgram:
            return "You can browse programs without an account."
        case .startProgram:
            return "Create an account or sign in to start a program and keep your training in sync."
        case .logWorkout:
            return "Create an account or sign in to log sets. Workouts stay on this phone until you do."
        case .logCardio:
            return "Create an account or sign in to log cardio."
        case .openFeed:
            return "Create an account or sign in to open the program feed."
        case .publishProgram:
            return "Create an account or sign in to publish a program."
        }
    }
}
