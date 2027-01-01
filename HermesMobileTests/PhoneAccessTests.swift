import XCTest
@testable import HermesMobile

/// What Atlas may do on the phone: read a request, do it at most once, and never say more than happened.
@MainActor
final class PhoneAccessTests: XCTestCase {
    private let server = URL(string: "https://one.example.test")!
    private let other = URL(string: "https://two.example.test")!
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() async throws {
        suite = "PhoneAccessTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - The wire

    func testThePhoneRequestEventDecodes() {
        let event = SSEEventDecoder.decode(
            eventType: "phone_request", data: #"{"id":"r1","operation":"alarm.set","session_id":"s1","later":1}"#)
        XCTAssertEqual(event, .phoneRequest(PhoneRequestStreamEvent(id: "r1", operation: "alarm.set", sessionID: "s1")))
        XCTAssertEqual(SSEEventDecoder.decode(eventType: "phone_request", data: "{}"), .ignored)
    }

    func testClaimsReadAsActions() {
        XCTAssertEqual(
            action("alarm.set", ["label": .string("Up"), "time": .string("06:05"), "days": .array([.string("monday")])]),
            .setAlarm(label: "Up", time: .clock(hour: 6, minute: 5, days: ["monday"])))
        XCTAssertEqual(
            action("alarm.set", ["label": .string("Flight"), "at": .number(1_800_000_000)]),
            .setAlarm(label: "Flight", time: .at(Date(timeIntervalSince1970: 1_800_000_000))))
        XCTAssertEqual(
            action("timer.start", ["label": .string("Pasta"), "seconds": .number(720)]),
            .startTimer(label: "Pasta", seconds: 720))
        XCTAssertNil(action("alarm.set", ["time": .string("25:00")]))
        XCTAssertNil(action("alarm.set", ["time": .string("06:00"), "days": .array([.string("someday")])]))
        XCTAssertNil(action("contacts.read", [:]))
    }

    // MARK: - Running a request

    func testNothingRunsUntilItsSwitchIsOn() async {
        let system = FakeAlarmSystem()
        let answers = await run(alarmClaim(), system: system)
        XCTAssertNil(answers.first?.result)
        XCTAssertEqual(answers.first?.error, "Setting alarms is off. Andrew can turn it on in Hermex: Settings → Phone access.")
        XCTAssertTrue(system.scheduled.isEmpty)
        XCTAssertFalse(system.askedPermission)
    }

    func testTheSwitchesBelongToOneServerAndEndWithIt() {
        let mine = PhoneAccessSettings(server: server, defaults: defaults)
        mine.set(.alarms, true)
        XCTAssertTrue(mine.isOn(.alarms))
        XCTAssertFalse(mine.isOn(.location))
        XCTAssertFalse(PhoneAccessSettings(server: other, defaults: defaults).isOn(.alarms))
        mine.forget()
        XCTAssertFalse(mine.isOn(.alarms))
    }

    func testAnAlarmIsSetUnderTheRequestsIDAndASecondAskDoesNotAddAnother() async {
        turnOn(.alarms)
        let system = FakeAlarmSystem()
        let claim = alarmClaim()
        let first = await run(claim, system: system)
        let again = await run(claim, system: system)
        XCTAssertEqual(system.scheduled.map(\.uuidString), [claim.id])
        XCTAssertNotNil(first.first?.result)
        XCTAssertEqual(first.first?.result, again.first?.result)
    }

    func testAnAlarmIOSRefusesIsReportedAndNotKept() async throws {
        turnOn(.alarms)
        let system = FakeAlarmSystem()
        system.failure = PhoneAccessError("Too many alarms.")
        let answers = await run(alarmClaim(), system: system)
        XCTAssertEqual(answers.first?.error, "Too many alarms.")
        XCTAssertNil(answers.first?.result)
        XCTAssertEqual(try alarms(system).records(), [])
    }

    func testARefusedPermissionSetsNothing() async {
        turnOn(.alarms)
        let system = FakeAlarmSystem()
        system.isAuthorized = false
        let answers = await run(alarmClaim(), system: system)
        XCTAssertNotNil(answers.first?.error)
        XCTAssertTrue(system.scheduled.isEmpty)
    }

    func testARequestTheServerWontHandOverDoesNothing() async {
        turnOn(.alarms)
        let system = FakeAlarmSystem()
        var answered = false
        let runner = PhoneRequestRunner(
            server: server, settings: PhoneAccessSettings(server: server, defaults: defaults), alarms: alarms(system),
            location: FakeLocation(),
            claim: { _, _ in throw URLError(.badServerResponse) },
            report: { _, _, _ in answered = true })
        await runner.handle(PhoneRequestStreamEvent(id: "r1", operation: "alarm.set", sessionID: "s1"), sessionID: "s1")
        XCTAssertFalse(answered)
        XCTAssertTrue(system.scheduled.isEmpty)
    }

    func testAnAnswerThatDoesNotArriveIsSentOnceMore() async {
        turnOn(.alarms)
        let answers = await run(alarmClaim(), system: FakeAlarmSystem(), dropping: 1)
        XCTAssertEqual(answers.count, 2)
        XCTAssertEqual(answers[0].result, answers[1].result)
    }

    func testListAndCancelStayWithTheServerThatSetTheAlarm() async throws {
        turnOn(.alarms)
        let system = FakeAlarmSystem()
        let theirs = UUID()
        _ = try await alarms(system).startTimer(id: theirs, label: "Theirs", seconds: 60, server: other)

        let listed = await run(claim("alarm.list"), system: system)
        XCTAssertEqual(listed.first?.result, .object(["alarms": .array([])]))
        let cancelled = await run(claim("alarm.cancel", ["id": .string(theirs.uuidString)]), system: system)
        XCTAssertNotNil(cancelled.first?.error)
        XCTAssertEqual(try alarms(system).records().map(\.id), [theirs])
    }

    func testCancelRemovesTheAlarmFromIOSAndTheList() async throws {
        turnOn(.alarms)
        let system = FakeAlarmSystem()
        let set = alarmClaim()
        _ = await run(set, system: system)
        let answers = await run(claim("alarm.cancel", ["id": .string(set.id)]), system: system)
        XCTAssertNotNil(answers.first?.result)
        XCTAssertTrue(system.scheduled.isEmpty)
        XCTAssertEqual(try alarms(system).records(), [])
    }

    func testAnAlarmThatRangLeavesTheList() async throws {
        let system = FakeAlarmSystem()
        let phone = alarms(system)
        _ = try await phone.startTimer(id: UUID(), label: "Tea", seconds: 60, server: server)
        system.scheduled = []
        XCTAssertEqual(try phone.records(), [])
    }

    func testLocationAnswersWithAPlaceAndRoundedCoordinates() async {
        turnOn(.location)
        let answers = await run(claim("location.get"), system: FakeAlarmSystem())
        XCTAssertEqual(answers.first?.result, .object([
            "place": .string("Mission District, San Francisco, CA"),
            "latitude": .number(37.76), "longitude": .number(-122.419), "accuracy_meters": .number(100)
        ]))
    }

    func testAPlaceNameSkipsBlanksAndRepeats() {
        XCTAssertEqual(PhonePlace.name(neighborhood: nil, city: "New York", region: "New York"), "New York")
        XCTAssertNil(PhonePlace.name(neighborhood: nil, city: "", region: nil))
    }

    // MARK: - When it rings

    func testNextClockTimeAndItsWords() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        calendar.locale = Locale(identifier: "en_US")
        func date(_ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
        }
        let monday = try date(21, 15)
        func next(_ hour: Int, _ days: [String]) -> Date? {
            PhoneAlarmRecord.next(hour: hour, minute: 0, days: days, after: monday, calendar: calendar)
        }
        XCTAssertEqual(next(16, []), try date(21, 16))
        XCTAssertEqual(next(6, []), try date(22, 6))
        XCTAssertEqual(next(6, ["monday", "friday"]), try date(25, 6))
        XCTAssertEqual(next(6, ["sunday"]), try date(27, 6))

        func words(_ days: [String], _ ringsAt: Date) -> String {
            PhoneAlarmRecord(id: UUID(), server: "", kind: .alarm, label: "Up", ringsAt: ringsAt, days: days)
                .summary(now: monday, calendar: calendar)
        }
        XCTAssertTrue(words([], try date(21, 16)).hasPrefix("Today at"))
        XCTAssertTrue(words([], try date(22, 6)).hasPrefix("Tomorrow at"))
        XCTAssertTrue(words(["monday", "tuesday", "wednesday", "thursday", "friday"], try date(22, 6)).hasPrefix("Weekdays at"))
        XCTAssertTrue(words(["sunday", "monday"], try date(27, 6)).hasPrefix("Mon, Sun at"))
    }

    // MARK: - In the chat and on a call

    func testThePhoneToolReadsPlainly() {
        let call = ToolCall(name: "phone", preview: nil, args: [
            "action": .string("set_alarm"), "time": .string("06:00"), "label": .string("Up")
        ])
        let row = ToolCallSummaryFormatter.row(for: call, isLive: true)
        XCTAssertEqual(row?.summary, "iPhone")
        XCTAssertEqual(row?.detail, "Alarm · 06:00 · Up")
        XCTAssertEqual(row?.icon, "iphone")
        XCTAssertEqual(VoiceCallToolActivity.of(call).label, "Asking your phone")
    }

    // MARK: - Helpers

    private struct Answer: Equatable {
        let result: JSONValue?
        let error: String?
    }

    private func turnOn(_ capability: PhoneAccessSettings.Capability) {
        PhoneAccessSettings(server: server, defaults: defaults).set(capability, true)
    }

    private func alarms(_ system: FakeAlarmSystem) -> PhoneAlarms {
        PhoneAlarms(system: system, defaults: defaults)
    }

    private func action(_ operation: String, _ arguments: [String: JSONValue]) -> PhoneAction? {
        PhoneAction(claim: PhoneRequestClaim(id: "r", token: "t", operation: operation, arguments: arguments))
    }

    private func claim(_ operation: String, _ arguments: [String: JSONValue] = [:]) -> PhoneRequestClaim {
        PhoneRequestClaim(id: UUID().uuidString, token: "t", operation: operation, arguments: arguments)
    }

    private func alarmClaim() -> PhoneRequestClaim {
        claim("alarm.set", ["label": .string("Up"), "time": .string("06:00"), "days": .array([])])
    }

    /// Runs one request against the fake phone; the first `dropping` answers fail to send.
    private func run(_ claim: PhoneRequestClaim, system: FakeAlarmSystem, dropping: Int = 0) async -> [Answer] {
        var answers: [Answer] = []
        let runner = PhoneRequestRunner(
            server: server, settings: PhoneAccessSettings(server: server, defaults: defaults), alarms: alarms(system),
            location: FakeLocation(),
            claim: { _, _ in claim },
            report: { _, result, error in
                answers.append(Answer(result: result, error: error))
                if answers.count <= dropping { throw URLError(.networkConnectionLost) }
            })
        await runner.handle(
            PhoneRequestStreamEvent(id: claim.id, operation: claim.operation, sessionID: "s1"), sessionID: "s1")
        return answers
    }
}

@MainActor
private final class FakeAlarmSystem: AlarmScheduling {
    var isSupported = true
    var isAuthorized = true
    var askedPermission = false
    var failure: PhoneAccessError?
    var scheduled: [UUID] = []

    func requestAuthorization() async throws -> Bool {
        askedPermission = true
        return isAuthorized
    }

    func scheduledIDs() throws -> Set<UUID> { Set(scheduled) }

    func schedule(id: UUID, label: String, time: PhoneAction.AlarmTime) async throws { try add(id) }

    func startTimer(id: UUID, label: String, seconds: TimeInterval) async throws { try add(id) }

    func cancel(id: UUID) throws { scheduled.removeAll { $0 == id } }

    private func add(_ id: UUID) throws {
        if let failure { throw failure }
        scheduled.append(id)
    }
}

@MainActor
private struct FakeLocation: PhoneLocating {
    let permission = PhonePermission.allowed

    func requestAccess() async throws {}

    func current() async throws -> PhonePlace {
        PhonePlace(name: PhonePlace.name(neighborhood: "Mission District", city: "San Francisco", region: "CA"),
                   latitude: 37.75991, longitude: -122.41912, accuracyMeters: 42)
    }
}
