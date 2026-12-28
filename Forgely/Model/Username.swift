import Foundation

enum UsernameStatus: Equatable {
    case idle
    case checking
    case available
    case taken
    case invalid
    case offline
    /// The typed value matches the signed-in user's current handle.
    case current

    var label: String {
        switch self {
        case .idle: return ""
        case .checking: return "Checking…"
        case .available: return "Available"
        case .taken: return "Already taken"
        case .invalid: return "Invalid format"
        case .offline: return "Could not check right now"
        case .current: return "This is your current username"
        }
    }

    var canSave: Bool { self == .available || self == .idle }
}

enum Username {
    static let minLength = 3
    static let maxLength = 24
    static let rules = "3–24 characters: lowercase letters, numbers, and underscores."

    /// Strip a leading `@`, trim, and lowercase. Does not validate.
    static func normalize(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while value.hasPrefix("@") { value.removeFirst() }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isValid(_ raw: String) -> Bool {
        let value = normalize(raw)
        guard (minLength...maxLength).contains(value.count) else { return false }
        return value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    static func display(_ raw: String) -> String {
        let value = normalize(raw)
        return value.isEmpty ? "" : "@\(value)"
    }

    static func formatMessage(_ raw: String) -> String? {
        let value = normalize(raw)
        if value.isEmpty { return "Pick a username." }
        if value.count < minLength { return "Use at least \(minLength) characters." }
        if value.count > maxLength { return "Use at most \(maxLength) characters." }
        if !isValid(value) { return "Use lowercase letters, numbers, and underscores." }
        return nil
    }

    /// True when `raw` is the same handle as `current`, ignoring case and a leading `@`.
    static func matches(_ raw: String, current: String) -> Bool {
        let value = normalize(raw)
        let mine = normalize(current)
        return !value.isEmpty && !mine.isEmpty && value == mine
    }
}

/// Pure validation for the Edit username pop-up and for saving name/bio
/// without treating the user's own handle as taken.
enum UsernameEdit {
    /// Status shown in the Edit username pop-up. Own handle is never "Already taken".
    static func status(for raw: String, current: String, remote: UsernameStatus) -> UsernameStatus {
        let value = Username.normalize(raw)
        if value.isEmpty { return .idle }
        if Username.matches(value, current: current) { return .current }
        if !Username.isValid(value) { return .invalid }
        if remote == .taken || remote == .available || remote == .checking || remote == .offline || remote == .invalid {
            return remote
        }
        return remote == .current ? .available : remote
    }

    static func label(for raw: String, current: String, status: UsernameStatus) -> String {
        let resolved = Self.status(for: raw, current: current, remote: status)
        if resolved == .invalid, let hint = Username.formatMessage(raw) { return hint }
        return resolved.label
    }

    /// Save stays off until the user enters a different, available username.
    static func canSave(raw: String, current: String, status: UsernameStatus, backendConfigured: Bool, demoMode: Bool) -> Bool {
        let value = Username.normalize(raw)
        guard Username.isValid(value) else { return false }
        if Username.matches(value, current: current) { return false }
        if demoMode || !backendConfigured { return true }
        let resolved = Self.status(for: raw, current: current, remote: status)
        return resolved == .available || resolved == .offline
    }

    /// Name and bio can save even when the current username would fail an availability check.
    static func nameBioCanSave(name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func currentHandle(profileHandle: String, creatorHandle: String) -> String {
        let profile = Username.normalize(profileHandle)
        if !profile.isEmpty { return profile }
        return Username.normalize(creatorHandle)
    }
}
