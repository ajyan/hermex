import ActivityKit
import Foundation
import UserNotifications

/// Where the reminders wait to fire, and stay once they have.
protocol HabitReminderCenter {
    func pendingIDs() async -> [String]
    func remove(_ ids: [String])
    /// The ones in Notification Center.
    func deliveredIDs() async -> [String]
    func removeDelivered(_ ids: [String])
    func schedule(_ request: UNNotificationRequest) async
}

extension UNUserNotificationCenter: HabitReminderCenter {
    func pendingIDs() async -> [String] { await pendingNotificationRequests().map(\.identifier) }
    func remove(_ ids: [String]) { removePendingNotificationRequests(withIdentifiers: ids) }
    func deliveredIDs() async -> [String] { await deliveredNotifications().map(\.request.identifier) }
    func removeDelivered(_ ids: [String]) { removeDeliveredNotifications(withIdentifiers: ids) }
    func schedule(_ request: UNNotificationRequest) async { try? await add(request) }
}

/// The habit card's local notifications, all ones he set: today's start reminder at the time he picked under the
/// morning's plan, each habit's fixed `remind` time (weekdays only for a weekdays habit), and his plan for the
/// hard hour at its time. Rebuilt from today's card whenever it shows or the plan changes; nothing leaves the
/// device. Every id starts with `prefix`, so a rebuild replaces them all.
enum HabitReminders {
    static let prefix = "habits."
    /// Marks a habit notification in `userInfo`; the value is its kind (`start`, `remind`, `hardHour`).
    static let userInfoKey = "habits"
    static let startCategory = "habits.start"

    struct Planned: Equatable {
        let id: String
        let title: String
        let body: String
        let components: DateComponents
        let repeats: Bool
        let kind: String
        var habit: String?
    }

    /// The name of the paper the habit's dots wear (`habitPaper`), for the timer: never `opener`, else `plain`.
    static func paperName(_ habit: DeckHabit) -> String {
        guard let name = habit.paper, let paper = HermexPaper.named(name), paper != .opener else { return "plain" }
        return name
    }

    static func isHabit(_ userInfo: [AnyHashable: Any]) -> Bool {
        userInfo[userInfoKey] is String
    }

    /// What should be pending after today's card: nothing from another day's deck, since an old deck opened from
    /// the journal must not replace today's start reminder.
    static func plan(card: DeckCard, answer: DeckAnswer?, deckDate: String, now: Date,
                     calendar: Calendar = .current) -> [Planned] {
        guard deckDate == DailyDeckPaths.day(now, calendar: calendar) else { return [] }
        var out: [Planned] = []
        if let hid = card.askHabit, let time = answer?.time,
           let fire = DeckClock.date(time, on: now, calendar: calendar), fire > now {
            let label = card.habits.first { $0.id == hid }?.label ?? "Your plan"
            let words = answer?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            let small = card.askMinimum.map { "On a hard day, \($0.prefix(1).lowercased() + $0.dropFirst()) counts." }
            let body = [words?.isEmpty == false ? words : "It's time.", small].compactMap { $0 }.joined(separator: " ")
            out.append(Planned(id: prefix + "start." + deckDate, title: label, body: body,
                               components: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
                               repeats: false, kind: "start", habit: hid))
        }
        for habit in card.habits {
            guard let remind = habit.remind, let total = DeckClock.minutes(remind) else { continue }
            let body = [habit.rule, habit.minimum.map { "Or just: \($0.prefix(1).lowercased() + $0.dropFirst())." }]
                .compactMap { $0 }.joined(separator: ". ")
            let weekdays: [Int?] = habit.remindDays == "weekdays" ? [2, 3, 4, 5, 6] : [nil]
            for weekday in weekdays {
                var components = DateComponents(hour: total / 60, minute: total % 60)
                components.weekday = weekday
                out.append(Planned(id: prefix + "remind." + habit.id + (weekday.map { ".\($0)" } ?? ""),
                                   title: habit.label, body: body.isEmpty ? "It's time." : body,
                                   components: components, repeats: true, kind: "remind", habit: habit.id))
            }
        }
        if let hard = card.hardHour, let time = hard.time, let total = DeckClock.minutes(time) {
            out.append(Planned(id: prefix + "hardHour", title: "Your plan for the hard hour", body: hard.text,
                               components: DateComponents(hour: total / 60, minute: total % 60), repeats: true,
                               kind: "hardHour"))
        }
        return out
    }

    /// Replaces every pending habit notification with `plan`. Permission is asked when the Daily Brief first
    /// opens (`DailyBriefReminder`); without it the adds quietly do nothing. False when it was stopped on the way, by
    /// his pausing what is about her or by the card's leaving: the next one starts over.
    @discardableResult
    static func refresh(card: DeckCard, answer: DeckAnswer?, deckDate: String, now: Date = Date(),
                        center: any HabitReminderCenter = UNUserNotificationCenter.current()) async -> Bool {
        let planned = plan(card: card, answer: answer, deckDate: deckDate, now: now)
        guard deckDate == DailyDeckPaths.day(now) else { return true }
        await clear(center)
        for item in planned {
            guard !Task.isCancelled else { return false }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = "habits"
            var info: [String: String] = [userInfoKey: item.kind, "habit": item.habit ?? ""]
            if item.kind == "start" {
                // What the timer needs if he starts it from the notification: the habit, his words, its paper.
                info["title"] = item.title
                info["plan"] = answer?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                info["paper"] = card.habits.first { $0.id == item.habit }.map(HabitReminders.paperName) ?? "plain"
            }
            content.userInfo = info
            if item.kind == "start" { content.categoryIdentifier = startCategory }
            let trigger = UNCalendarNotificationTrigger(dateMatching: item.components, repeats: item.repeats)
            await center.schedule(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
        return true
    }

    static func clear(_ center: any HabitReminderCenter) async {
        center.remove(await center.pendingIDs().filter { $0.hasPrefix(prefix) })
    }

    /// Takes the ones that have fired out of Notification Center.
    static func clearDelivered(_ center: any HabitReminderCenter) async {
        center.removeDelivered(await center.deliveredIDs().filter { $0.hasPrefix(prefix) })
    }
}

/// Keeps the reminders to his choice about pages about her, wherever in the app he makes it. The phone can't tell
/// which are about her, so pausing takes them all, and the Mac's next card without her brings the rest back.
struct HabitHerPause {
    let server: URL
    let client: any DailyDeckDataClient
    var store = DailyDeckStore()
    var defaults = UserDefaults.standard
    var center: any HabitReminderCenter = UNUserNotificationCenter.current()
    var now: () -> Date = Date.init

    /// Call it when the pause changes, when the Mac has heard, and when he is back in the app. `isHeard`: the Mac serves
    /// his choice.
    func follow(isPaused: Bool, isHeard: Bool) async {
        if isPaused {
            if stage == nil || stage == .resumed {
                await HabitReminders.clear(center)
                await HabitReminders.clearDelivered(center)
                stage = .cleared
            }
            if isHeard, stage == .cleared, await rebuild(whilePaused: true) { stage = .rebuilt }
        } else if stage != nil {
            stage = .resumed
            if isHeard, await rebuild(whilePaused: false) { stage = nil }
        } else {
            // Another server's: what is pending is no longer only what its pause left.
            defaults.removeObject(forKey: Self.key)
        }
    }

    /// How far the pending reminders are, for the server whose pause they last followed. Nil when it isn't this one.
    private enum Stage: String { case cleared, rebuilt, resumed }
    private static let key = "habits.herPause"
    private var stage: Stage? {
        get {
            let kept = defaults.stringArray(forKey: Self.key) ?? []
            return kept.first == server.absoluteString ? kept.last.flatMap(Stage.init) : nil
        }
        nonmutating set { defaults.set(newValue.map { [server.absoluteString, $0.rawValue] }, forKey: Self.key) }
    }

    /// Sets them from this morning's card as the Mac serves it now. False when it couldn't be read, or isn't there yet.
    private func rebuild(whilePaused: Bool) async -> Bool {
        let day = DailyDeckPaths.day(now()), path = DailyDeckPaths.deck(date: day, kind: "morning")
        let filedPath = DailyDeckPaths.answers(date: day, kind: "morning")
        func isListed(_ path: String, in names: [String]) -> Bool { names.contains { path.hasSuffix("/" + $0) } }
        guard let session = store.latestSession(for: server)?.id,
              let names = try? await client.entryNames(sessionID: session, path: DailyDeckPaths.directory), isListed(path, in: names),
              let content = try? await client.fileContent(sessionID: session, path: path),
              let deck = try? DailyDeck.decode(content) else { return false }
        var answers = store.answers(for: server, date: day, kind: "morning")
        if answers.isEmpty, isListed(filedPath, in: names) {
            guard let filed = try? await client.fileContent(sessionID: session, path: filedPath) else { return false }
            answers = DeckAnswersFile.decodeAnswers(filed)
        }
        // He may have changed his mind meanwhile.
        guard !Task.isCancelled else { return false }
        if let card = deck.cards.first(where: { $0.type == .habits }) {
            return await HabitReminders.refresh(card: card, answer: answers[card.id], deckDate: day, now: now(), center: center)
        } else if whilePaused {
            await HabitReminders.clear(center)
        }
        return true
    }
}

extension HabitReminders {
    static let start60Action = "habits.start60"
    static let start15Action = "habits.start15"
    static let laterAction = "habits.later30"

    /// The start reminder's actions: Start 60 minutes and Just 15 minutes open the app to start the timer (a Live
    /// Activity can only start in the foreground); In 30 minutes asks again then, without opening anything.
    static func registerCategories(center: UNUserNotificationCenter = .current()) {
        center.setNotificationCategories([UNNotificationCategory(identifier: startCategory, actions: [
            UNNotificationAction(identifier: start60Action, title: "Start 60 minutes", options: [.foreground]),
            UNNotificationAction(identifier: start15Action, title: "Just 15 minutes", options: [.foreground]),
            UNNotificationAction(identifier: laterAction, title: "In 30 minutes", options: []),
        ], intentIdentifiers: [])])
    }

    /// The minutes a start reminder's action starts: 60 for a tap or Start 60, 15 for Just 15; nil for anything
    /// else (In 30 minutes, a dismissal, or a reminder that isn't a start).
    static func minutes(kind: String?, action: String) -> Int? {
        guard kind == "start" else { return nil }
        switch action {
        case UNNotificationDefaultActionIdentifier, start60Action: return 60
        case start15Action: return 15
        default: return nil
        }
    }

    /// A tap or an action on a habit notification: start the timer, or ask again in 30 minutes. Nothing while what is
    /// about her is paused, since this one may be.
    @MainActor
    static func respond(
        to action: String, content: UNNotificationContent, isHerPaused: Bool,
        center: any HabitReminderCenter = UNUserNotificationCenter.current(),
        start: (_ minutes: Int, _ title: String, _ plan: String?, _ paper: String?) async -> Void = {
            await FocusTimer.start(minutes: $0, title: $1, plan: $2, paper: $3)
        }
    ) async {
        guard !isHerPaused else { return }
        let info = content.userInfo
        let kind = info[userInfoKey] as? String
        if kind == "start", action == laterAction {
            let again = (content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)
            await center.schedule(UNNotificationRequest(identifier: prefix + "start.later", content: again, trigger: trigger))
            return
        }
        guard let minutes = minutes(kind: kind, action: action) else { return }
        let text = { (key: String) in (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        await start(minutes, text("title") ?? "Focus", text("plan"), text("paper"))
    }
}

/// Starts the habit focus timer (`FocusActivityAttributes`): one at a time, so a new one ends any running, with
/// one notification at its end. It never marks the habit.
enum FocusTimer {
    @MainActor
    static func start(minutes: Int, title: String, plan: String?, paper: String?, now: Date = Date()) async {
        for activity in Activity<FocusActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        let endsAt = now.addingTimeInterval(TimeInterval(minutes * 60))
        if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: FocusActivityAttributes(title: title, plan: plan, paper: paper),
                                      content: ActivityContent(state: .init(endsAt: endsAt), staleDate: endsAt))
        }
        await FocusEndAlert.schedule(title: title, at: endsAt)
    }
}
