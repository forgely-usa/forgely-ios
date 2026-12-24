import Foundation

enum UsernameStatus: Equatable {
    case idle
    case checking
    case available
    case taken
    case invalid
    case offline

    var label: String {
        switch self {
        case .idle: return ""
        case .checking: return "Checking…"
        case .available: return "Available"
        case .taken: return "Already taken"
        case .invalid: return "Invalid format"
        case .offline: return "Could not check right now"
        }
    }

    var canSave: Bool { self == .available || self == .idle }
}

enum Username {
    static let minLength = 3
    static let maxLength = 24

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
}
