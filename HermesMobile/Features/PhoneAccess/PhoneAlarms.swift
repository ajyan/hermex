import ActivityKit
import AlarmKit
import Foundation
import SwiftUI

/// An alarm or timer Atlas set. AlarmKit keeps the schedule but not what it was for, so this is what the phone
/// remembers about it: enough for Atlas's list and the one in Settings.
struct PhoneAlarmRecord: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case alarm, timer }

    static let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    let id: UUID
    let server: String
    let kind: Kind
    let label: String
    /// When it rings, or for a weekly alarm the first time it does.
    let ringsAt: Date
    /// The days a weekly alarm repeats on; empty for one that rings once.
    let days: [String]

    /// What the agent reads: local clock time with its offset, never an epoch.
    var json: JSONValue {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return .object([
            "id": .string(id.uuidString),
            "kind": .string(kind.rawValue),
            "label": .string(label),
            "rings_at": .string(formatter.string(from: ringsAt)),
            "days": .array(days.map(JSONValue.string))
        ])
    }

    /// "Tomorrow at 6:00 AM", "Weekdays at 6:00 AM", "Rings at 3:12 PM".
    func summary(now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = ringsAt.formatted(date: .omitted, time: .shortened)
        if !days.isEmpty { return "\(Self.dayNames(days, calendar: calendar)) at \(time)" }
        if kind == .timer { return "Rings at \(time)" }
        if calendar.isDate(ringsAt, inSameDayAs: now) { return "Today at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(ringsAt, inSameDayAs: tomorrow) {
            return "Tomorrow at \(time)"
        }
        return "\(ringsAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) at \(time)"
    }

    private static func dayNames(_ days: [String], calendar: Calendar) -> String {
        let indexes = days.compactMap(weekdays.firstIndex(of:)).sorted()
        switch indexes {
        case Array(0..<7): return "Every day"
        case Array(0..<5): return "Weekdays"
        case [5, 6]: return "Weekends"
        default:
            // `shortWeekdaySymbols` starts on Sunday.
            return indexes.map { calendar.shortWeekdaySymbols[($0 + 1) % 7] }.joined(separator: ", ")
        }
    }

    /// The next moment the clock reads `hour:minute`, on one of `days` when there are any.
    static func next(hour: Int, minute: Int, days: [String], after now: Date, calendar: Calendar = .current) -> Date? {
        let time = DateComponents(hour: hour, minute: minute, second: 0)
        guard !days.isEmpty else { return calendar.nextDate(after: now, matching: time, matchingPolicy: .nextTime) }
        return days.compactMap(weekdays.firstIndex(of:)).compactMap { index in
            var components = time
            components.weekday = (index + 1) % 7 + 1  // Calendar counts Sunday as 1.
            return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
        }.min()
    }
}

/// Setting, listing and cancelling Atlas's alarms. Tests stand in for AlarmKit here.
@MainActor protocol PhoneAlarmSetting {
    /// The iOS permission, asked for the first time it's needed.
    func requestAccess() async throws
    func set(id: UUID, label: String, time: PhoneAction.AlarmTime, server: URL) async throws -> PhoneAlarmRecord
    func startTimer(id: UUID, label: String, seconds: TimeInterval, server: URL) async throws -> PhoneAlarmRecord
    /// Every alarm and timer Atlas set that is still on the phone, soonest first, from every server.
    func records() throws -> [PhoneAlarmRecord]
    func cancel(id: UUID) throws
}

/// The part of AlarmKit this uses.
@MainActor protocol AlarmScheduling {
    var isSupported: Bool { get }
    func requestAuthorization() async throws -> Bool
    func scheduledIDs() throws -> Set<UUID>
    func schedule(id: UUID, label: String, time: PhoneAction.AlarmTime) async throws
    func startTimer(id: UUID, label: String, seconds: TimeInterval) async throws
    func cancel(id: UUID) throws
}

@MainActor
struct PhoneAlarms: PhoneAlarmSetting {
    static let shared = PhoneAlarms()
    static let storeKey = "phoneAccess.alarmRecords"

    var system: any AlarmScheduling = SystemAlarms()
    var defaults: UserDefaults = .standard
    var now: () -> Date = Date.init

    var isSupported: Bool { system.isSupported }

    func requestAccess() async throws {
        guard system.isSupported else { throw PhoneAccessError("Alarms need iOS 26.1 or later.") }
        guard try await system.requestAuthorization() else {
            throw PhoneAccessError("iOS isn't letting Atlas set alarms. Turn on Alarms & Timers in the iPhone's Settings → Apps → Atlas.")
        }
    }

    func set(id: UUID, label: String, time: PhoneAction.AlarmTime, server: URL) async throws -> PhoneAlarmRecord {
        let ringsAt: Date?
        let days: [String]
        switch time {
        case .at(let date):
            ringsAt = date
            days = []
        case .clock(let hour, let minute, let weekdays):
            ringsAt = PhoneAlarmRecord.next(hour: hour, minute: minute, days: weekdays, after: now())
            days = weekdays
        }
        guard let ringsAt, ringsAt > now() else { throw PhoneAccessError("That time has already passed.") }
        let record = PhoneAlarmRecord(
            id: id, server: server.absoluteString, kind: .alarm, label: label, ringsAt: ringsAt, days: days)
        return try await add(record) { try await system.schedule(id: id, label: label, time: time) }
    }

    func startTimer(id: UUID, label: String, seconds: TimeInterval, server: URL) async throws -> PhoneAlarmRecord {
        let record = PhoneAlarmRecord(
            id: id, server: server.absoluteString, kind: .timer, label: label,
            ringsAt: now().addingTimeInterval(seconds), days: [])
        return try await add(record) { try await system.startTimer(id: id, label: label, seconds: seconds) }
    }

    /// Saves the record once iOS has the alarm. One already set under this id is returned as it is.
    private func add(_ record: PhoneAlarmRecord, schedule: () async throws -> Void) async throws -> PhoneAlarmRecord {
        try await requestAccess()
        let current = try records()
        if let existing = current.first(where: { $0.id == record.id }) { return existing }
        try await schedule()
        save(current + [record])
        return record
    }

    func records() throws -> [PhoneAlarmRecord] {
        guard system.isSupported else { return [] }
        let stored = defaults.data(forKey: Self.storeKey)
            .flatMap { try? JSONDecoder().decode([PhoneAlarmRecord].self, from: $0) } ?? []
        guard !stored.isEmpty else { return [] }
        // iOS drops an alarm once it has rung or been stopped.
        let live = try system.scheduledIDs()
        let kept = stored.filter { live.contains($0.id) }
        if kept.count != stored.count { save(kept) }
        return kept.sorted { $0.ringsAt < $1.ringsAt }
    }

    func cancel(id: UUID) throws {
        try system.cancel(id: id)
        save(try records().filter { $0.id != id })
    }

    private func save(_ records: [PhoneAlarmRecord]) {
        defaults.set(try? JSONEncoder().encode(records), forKey: Self.storeKey)
    }
}

/// AlarmKit itself.
@MainActor
struct SystemAlarms: AlarmScheduling {
    /// How long Snooze waits, as in the Clock app.
    private static let snooze: TimeInterval = 9 * 60

    var isSupported: Bool {
        if #available(iOS 26.1, *) { return true }
        return false
    }

    func requestAuthorization() async throws -> Bool {
        guard #available(iOS 26.1, *) else { return false }
        switch AlarmManager.shared.authorizationState {
        case .authorized: return true
        case .denied: return false
        case .notDetermined: return try await AlarmManager.shared.requestAuthorization() == .authorized
        @unknown default: return false
        }
    }

    func scheduledIDs() throws -> Set<UUID> {
        guard #available(iOS 26.1, *) else { return [] }
        return Set(try AlarmManager.shared.alarms.map(\.id))
    }

    func schedule(id: UUID, label: String, time: PhoneAction.AlarmTime) async throws {
        guard #available(iOS 26.1, *) else { return }
        let schedule: Alarm.Schedule = switch time {
        case .at(let date):
            .fixed(date)
        case .clock(let hour, let minute, let days):
            .relative(.init(
                time: .init(hour: hour, minute: minute),
                repeats: days.isEmpty ? .never : .weekly(days.compactMap(Self.weekday))
            ))
        }
        let snoozeButton = AlarmButton(text: "Snooze", textColor: HermexPaper.tool.onGlow, systemImageName: "zzz")
        let alert = AlarmPresentation.Alert(
            title: "\(label)", secondaryButton: snoozeButton, secondaryButtonBehavior: .countdown)
        _ = try await AlarmManager.shared.schedule(id: id, configuration: .init(
            countdownDuration: .init(preAlert: nil, postAlert: Self.snooze),
            schedule: schedule,
            attributes: Self.attributes(label: label, alert: alert)
        ))
    }

    func startTimer(id: UUID, label: String, seconds: TimeInterval) async throws {
        guard #available(iOS 26.1, *) else { return }
        _ = try await AlarmManager.shared.schedule(id: id, configuration: .timer(
            duration: seconds,
            attributes: Self.attributes(label: label, alert: AlarmPresentation.Alert(title: "\(label)"))
        ))
    }

    func cancel(id: UUID) throws {
        guard #available(iOS 26.1, *) else { return }
        try AlarmManager.shared.cancel(id: id)
    }

    @available(iOS 26.1, *)
    private static func attributes(label: String, alert: AlarmPresentation.Alert) -> AlarmAttributes<AtlasAlarmMetadata> {
        AlarmAttributes(
            presentation: AlarmPresentation(alert: alert, countdown: .init(title: "\(label)")),
            metadata: AtlasAlarmMetadata(label: label),
            tintColor: HermexPaper.tool.glow
        )
    }

    private static func weekday(_ name: String) -> Locale.Weekday? {
        switch name {
        case "monday": .monday
        case "tuesday": .tuesday
        case "wednesday": .wednesday
        case "thursday": .thursday
        case "friday": .friday
        case "saturday": .saturday
        case "sunday": .sunday
        default: nil
        }
    }
}
