import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// One repeating local reminder. `weekday` matches `Calendar` and `UNCalendarNotificationTrigger`: 1 = Sunday … 7 = Saturday.
struct DailyReminder: Equatable {
    var weekday: Int
    var identifier: String
    var title: String
    var body: String
}

enum DailyReminders {
    static let title = "Forgely"

    /// Monday-first app index (0 = Monday … 6 = Sunday) to Calendar weekday (1 = Sunday … 7 = Saturday).
    static func calendarWeekday(forAppWeekday index: Int) -> Int {
        index == 6 ? 1 : index + 2
    }

    static func identifier(forWeekday weekday: Int) -> String { "forgely.daily.\(weekday)" }

    /// Seven reminders for the active program, in calendar order. Empty when the plan toggle is off or no program is selected.
    static func schedule(_ state: AppState) -> [DailyReminder] {
        guard state.notifs.plan, let program = Logic.getProgram(state, state.activeProgramId), !program.days.isEmpty else { return [] }
        return (0..<7).map { index in
            let weekday = calendarWeekday(forAppWeekday: index)
            let day = Logic.trainingDay(program, weekday: index, state.profile)
            return DailyReminder(weekday: weekday, identifier: identifier(forWeekday: weekday), title: title, body: body(for: day))
        }.sorted { $0.weekday < $1.weekday }
    }

    static func needsSync(from old: AppState, to new: AppState) -> Bool {
        old.notifs.plan != new.notifs.plan
            || old.notifs.morningHour != new.notifs.morningHour
            || old.notifs.morningMinute != new.notifs.morningMinute
            || old.activeProgramId != new.activeProgramId
            || old.profile.weekSchedule != new.profile.weekSchedule
    }

    static func body(for day: TrainingDay?) -> String {
        guard let day else { return "Today: Rest" }
        if day.exercises.isEmpty {
            let note = day.focus.trimmingCharacters(in: .whitespacesAndNewlines)
            if note.isEmpty { return "Today: \(day.name)" }
            return "Today: \(day.name). \(note)"
        }
        return "Today: \(day.name)"
    }

    /// Schedules when iOS has already allowed notifications. Prompts only when `prompt` is true and permission is still undecided.
    static func sync(_ state: AppState, prompt: Bool) {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                apply(state, center: center)
            case .notDetermined where prompt && state.notifs.plan:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    if granted { apply(state, center: center) }
                }
            default:
                if !state.notifs.plan { clear(center) }
            }
        }
        #else
        _ = (state, prompt)
        #endif
    }

    /// Launch and return-to-app. Does not ask for permission.
    static func syncIfAuthorized(_ state: AppState) {
        sync(state, prompt: false)
    }

    #if canImport(UserNotifications)

    private static func apply(_ state: AppState, center: UNUserNotificationCenter) {
        clear(center)
        guard state.notifs.plan else { return }
        let hour = min(23, max(0, state.notifs.morningHour))
        let minute = min(59, max(0, state.notifs.morningMinute))
        for reminder in schedule(state) {
            var components = DateComponents()
            components.weekday = reminder.weekday
            components.hour = hour
            components.minute = minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger), withCompletionHandler: nil)
        }
    }

    private static func clear(_ center: UNUserNotificationCenter) {
        center.removePendingNotificationRequests(withIdentifiers: (1...7).map(identifier(forWeekday:)))
    }
    #endif
}
