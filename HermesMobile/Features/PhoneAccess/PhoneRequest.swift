import Foundation

/// `phone_request`: the agent wants something done on this phone. It carries no arguments; the phone claims the
/// id to get them, once (fork-only, `api/phone_requests.py`).
struct PhoneRequestStreamEvent: Decodable, Equatable {
    let id: String?
    let operation: String?
    let sessionID: String?

    init(id: String?, operation: String?, sessionID: String?) {
        self.id = id
        self.operation = operation
        self.sessionID = sessionID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.decodeLossyStringIfPresent(forKey: .id)
        operation = container.decodeLossyStringIfPresent(forKey: .operation)
        sessionID = container.decodeLossyStringIfPresent(forKey: .sessionID)
    }

    private enum CodingKeys: String, CodingKey {
        case id, operation
        case sessionID = "session_id"
    }
}

/// A claimed request: what to do, and the token its result must carry.
struct PhoneRequestClaim: Decodable, Equatable {
    let id: String
    let token: String
    let operation: String
    let arguments: [String: JSONValue]?
}

/// What the phone was asked to do, from a claim's operation and arguments.
enum PhoneAction: Equatable {
    case setAlarm(label: String, time: AlarmTime)
    case startTimer(label: String, seconds: TimeInterval)
    case listAlarms
    case cancelAlarm(id: UUID)
    case location

    enum AlarmTime: Equatable {
        /// Once, at a moment.
        case at(Date)
        /// By the phone's clock: the next time it reads this, or every week on `days` (`monday`…`sunday`).
        case clock(hour: Int, minute: Int, days: [String])
    }

    init?(claim: PhoneRequestClaim) {
        let arguments = claim.arguments ?? [:]
        func string(_ key: String) -> String? {
            if case .string(let value)? = arguments[key] { return value }
            return nil
        }
        func number(_ key: String) -> Double? {
            if case .number(let value)? = arguments[key] { return value }
            return nil
        }
        switch claim.operation {
        case "alarm.set":
            let label = string("label") ?? "Alarm"
            if let at = number("at") {
                self = .setAlarm(label: label, time: .at(Date(timeIntervalSince1970: at)))
                return
            }
            let parts = (string("time") ?? "").split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
            var days: [String] = []
            if case .array(let values)? = arguments["days"] {
                for value in values {
                    // A day this build can't read must not turn a weekly alarm into another one.
                    guard case .string(let day) = value, PhoneAlarmRecord.weekdays.contains(day) else { return nil }
                    days.append(day)
                }
            }
            self = .setAlarm(label: label, time: .clock(hour: parts[0], minute: parts[1], days: days))
        case "timer.start":
            guard let seconds = number("seconds"), seconds >= 1 else { return nil }
            self = .startTimer(label: string("label") ?? "Timer", seconds: seconds)
        case "alarm.list":
            self = .listAlarms
        case "alarm.cancel":
            guard let id = string("id").flatMap(UUID.init(uuidString:)) else { return nil }
            self = .cancelAlarm(id: id)
        case "location.get":
            self = .location
        default:
            return nil
        }
    }

    var needsAlarms: Bool { self != .location }
}

/// Why the phone didn't do it, in words Atlas can pass on.
struct PhoneAccessError: LocalizedError, Equatable {
    let errorDescription: String?

    init(_ message: String) { errorDescription = message }
}

/// Settings → Phone access: what one server's agent may use on this phone. Both start off.
struct PhoneAccessSettings {
    enum Capability: String, CaseIterable {
        case alarms, location
    }

    let server: URL
    var defaults: UserDefaults = .standard

    func key(_ capability: Capability) -> String { "phoneAccess.\(capability.rawValue)::\(server.absoluteString)" }

    func isOn(_ capability: Capability) -> Bool { defaults.bool(forKey: key(capability)) }

    func set(_ capability: Capability, _ isOn: Bool) { defaults.set(isOn, forKey: key(capability)) }

    /// The server was removed: adding it again starts with both off.
    func forget() { Capability.allCases.forEach { defaults.removeObject(forKey: key($0)) } }
}

/// Does what the agent asked and answers the server. One claim per request: the server refuses a second, so a
/// replayed event does nothing.
@MainActor
struct PhoneRequestRunner {
    let server: URL
    let settings: PhoneAccessSettings
    let alarms: any PhoneAlarmSetting
    let location: any PhoneLocating
    let claim: (_ sessionID: String, _ id: String) async throws -> PhoneRequestClaim
    let report: (_ claim: PhoneRequestClaim, _ result: JSONValue?, _ error: String?) async throws -> Void

    init(
        server: URL,
        settings: PhoneAccessSettings,
        alarms: any PhoneAlarmSetting,
        location: any PhoneLocating,
        claim: @escaping (String, String) async throws -> PhoneRequestClaim,
        report: @escaping (PhoneRequestClaim, JSONValue?, String?) async throws -> Void
    ) {
        self.server = server
        self.settings = settings
        self.alarms = alarms
        self.location = location
        self.claim = claim
        self.report = report
    }

    init(client: APIClient) {
        self.init(
            server: client.baseURL,
            settings: PhoneAccessSettings(server: client.baseURL),
            alarms: PhoneAlarms.shared,
            location: PhoneLocation(),
            claim: { try await client.claimPhoneRequest(sessionID: $0, id: $1) },
            report: { try await client.reportPhoneRequest($0, result: $1, error: $2) }
        )
    }

    func handle(_ event: PhoneRequestStreamEvent, sessionID: String) async {
        guard let id = event.id, let claimed = try? await claim(sessionID, id) else { return }
        do {
            let result = try await perform(claimed)
            await answer(claimed, result: result, error: nil)
        } catch {
            await answer(claimed, result: nil, error: error.localizedDescription)
        }
    }

    /// One more try on a dropped connection. After that the server tells the agent it isn't sure.
    private func answer(_ claimed: PhoneRequestClaim, result: JSONValue?, error: String?) async {
        for _ in 0..<2 {
            if (try? await report(claimed, result, error)) != nil { return }
        }
    }

    private func perform(_ claimed: PhoneRequestClaim) async throws -> JSONValue {
        guard let action = PhoneAction(claim: claimed) else {
            throw PhoneAccessError("This version of Hermex can't do that yet.")
        }
        let capability: PhoneAccessSettings.Capability = action.needsAlarms ? .alarms : .location
        guard settings.isOn(capability) else {
            throw PhoneAccessError(
                "\(capability == .alarms ? "Setting alarms" : "Location") is off. Andrew can turn it on in Hermex: Settings → Phone access.")
        }
        switch action {
        case .setAlarm(let label, let time):
            return try await alarms.set(id: try alarmID(claimed), label: label, time: time, server: server).json
        case .startTimer(let label, let seconds):
            return try await alarms.startTimer(id: try alarmID(claimed), label: label, seconds: seconds, server: server).json
        case .listAlarms:
            return .object(["alarms": .array(try alarms.records().filter { $0.server == server.absoluteString }.map(\.json))])
        case .cancelAlarm(let id):
            guard let record = try alarms.records().first(where: { $0.id == id && $0.server == server.absoluteString }) else {
                throw PhoneAccessError("There is no alarm or timer with that id. It may have rung already.")
            }
            try alarms.cancel(id: id)
            return .object(["cancelled": record.json])
        case .location:
            return try await location.current().json
        }
    }

    /// The request's own id names the alarm, so asking again after a lost answer can't set a second one.
    private func alarmID(_ claimed: PhoneRequestClaim) throws -> UUID {
        guard let id = UUID(uuidString: claimed.id) else { throw PhoneAccessError("The request had no usable id.") }
        return id
    }
}
