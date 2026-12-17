import ActivityKit
import AppIntents
import Foundation
import UserNotifications

/// A habit's focus timer on the Lock Screen and Dynamic Island: the habit it is for, his plan in his own words,
/// and when it ends. Started from the habit card's start reminder (Start 60 minutes, Just 15 minutes); nothing
/// marks the habit when it ends, since the next morning's ring still waits for his tap. Shared by the app,
/// which starts it, and the widget, which draws it and runs its End early and Add 15 min buttons.
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endsAt: Date
    }

    let title: String
    let plan: String?
    /// The habit's Hermex paper name, so the timer wears the habit's glow.
    let paper: String?
}

/// End early: ends every running focus timer now.
struct EndFocusIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End early"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<FocusActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        FocusEndAlert.cancel()
        return .result()
    }
}

/// Add 15 min: moves every running focus timer's end 15 minutes later.
struct AddFocusMinutesIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add 15 minutes"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<FocusActivityAttributes>.activities {
            let base = max(activity.content.state.endsAt, Date())
            let endsAt = base.addingTimeInterval(15 * 60)
            await activity.update(ActivityContent(state: .init(endsAt: endsAt), staleDate: endsAt))
            await FocusEndAlert.schedule(title: activity.attributes.title, at: endsAt)
        }
        return .result()
    }
}

/// The one notification at a focus timer's end: the time is up, and the habit is still his to mark tomorrow.
enum FocusEndAlert {
    static let id = "focus.end"

    static func schedule(title: String, at endsAt: Date) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let seconds = endsAt.timeIntervalSinceNow
        guard seconds > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(title): time's up"
        content.body = "Mark it on tomorrow's card."
        content.sound = .default
        content.threadIdentifier = "habits"
        content.userInfo = ["habits": "end"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
