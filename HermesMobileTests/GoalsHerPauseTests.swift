import XCTest
@testable import HermesMobile

/// While pages about her are paused, the server marks what is about her in its goals with `about_her`
/// (`api/vault_goals.py`). Nothing the app shows, counts or reminds of has it.
@MainActor
final class GoalsHerPauseTests: XCTestCase {
    private func row(_ id: String, _ action: String, hers: Bool = false) -> [String: Any] {
        var row: [String: Any] = ["id": id, "action": action, "target": 6, "due_today": true, "due_yesterday": true, "cue": "After dinner"]
        if hers { row["about_her"] = true }
        return row
    }

    private func goal(_ slug: String = "home", paused: Bool, whole: Bool = false) -> [String: Any] {
        func marked(_ thing: [String: Any]) -> [String: Any] { paused ? thing.merging(["about_her": true]) { $1 } : thing }
        let goal: [String: Any] = [
            "slug": slug, "title": "A calm house", "today": "2030-01-14", "yesterday": "2030-01-13", "finish_due": true,
            "next_milestone": marked(["id": "crib", "title": "Build the crib", "due": "2030-01-14"]),
            "week": ["commitments": [row("walk", "Walk"), row("read", "Read to her", hers: paused)]],
            "daily_checks": [["id": "foot", "question": "Foot today?", "options": ["better", "worse"]],
                             marked(["id": "talk", "question": "Said hello: to whom?", "options": ["her", "nobody"]])],
            "flags": ["miss_twice": ["read", "walk"], "escalations": [["check": "talk", "say": "Three quiet days."], ["check": "foot", "say": "Rest."]],
                      "unlock_ready": [["after": "read", "id": "song", "action": "Sing"], ["after": "walk", "id": "run", "action": "Run"]]],
            "milestones": [["id": "paint", "title": "Paint the hall"], marked(["id": "crib", "title": "Build the crib"])],
            "check_history": ["foot": [["date": "2030-01-13", "value": "better"]], "talk": [["date": "2030-01-13", "value": "her"]]],
        ]
        return whole ? marked(goal) : goal
    }

    /// A whole answer, as the server sends it.
    private func reading(_ answer: [String: Any], _ paused: Bool) -> [String: Any] {
        paused ? answer.merging(["her_paused": true]) { $1 } : answer
    }

    private func decode<Value: Decodable>(_ type: Value.Type, _ json: Any) throws -> Value {
        try PrepDecoding.decode(type, from: JSONSerialization.data(withJSONObject: json))
    }

    private func home(paused: Bool) throws -> GoalsHome {
        try decode(GoalsHome.self, reading([
            "today": "2030-01-14", "yesterday": "2030-01-13",
            "goals": [goal(paused: paused), goal("hers", paused: paused, whole: true)],
            "finished": [["slug": "old", "title": "Old"], paused ? ["slug": "room", "title": "Her room", "about_her": true] : ["slug": "room", "title": "Her room"]],
            "agent_goals": [paused ? ["slug": "names", "title": "Her name", "about_her": true] : ["slug": "names", "title": "Her name"]],
        ], paused))
    }

    func testAMarkedThingIsNowhere() throws {
        let home = try home(paused: true)
        XCTAssertEqual(home.goals.map(\.slug), ["home"], "a marked goal hides whole")
        XCTAssertEqual(home.finished.map(\.slug), ["old"])
        XCTAssertTrue(home.agentGoals.isEmpty)
        let goal = try XCTUnwrap(home.goals.first)
        XCTAssertEqual(goal.week.commitments.map(\.id), ["walk"])
        XCTAssertEqual(goal.dailyChecks.map(\.id), ["foot"])
        XCTAssertNil(goal.nextMilestone)
        XCTAssertFalse(goal.finishDue, "the question names the milestone that is due")
        XCTAssertEqual(goal.flags.missTwice, ["walk"])
        XCTAssertEqual(goal.flags.escalations.map(\.check), ["foot"])
        XCTAssertEqual(goal.flags.unlockReady.map(\.id), ["run"])

        XCTAssertEqual(AtlasWidgetGoals(server: URL(string: "https://a.example")!, home: home).items.map(\.commitment), ["walk"])
        XCTAssertEqual(GoalIntentCheckIns.entities(home).map(\.id), ["home/walk"])
        XCTAssertEqual(DrawerNoteCopy.goals(home), "1 left today")
        XCTAssertEqual(GoalsHomeViewModel.todayCues(goal).map(\.id), ["walk"])
    }

    func testTheGoalsScreenHidesThemToo() throws {
        let detail = try decode(GoalDetail.self, goal(paused: true))
        XCTAssertEqual(detail.milestones.map(\.id), ["paint"])
        XCTAssertEqual(Array(detail.checkHistory.keys), ["foot"])
        XCTAssertEqual(detail.summary.week.commitments.map(\.id), ["walk"])
        XCTAssertFalse(detail.summary.finishDue)
        let record = try decode(GoalRecord.self, [
            "slug": "old", "milestones": [["id": "a"], ["id": "b", "about_her": true]],
            "commitments": [["id": "a"], ["id": "b", "about_her": true]], "checks": [["id": "a"], ["id": "b", "about_her": true]],
        ])
        XCTAssertEqual(record.milestones.map(\.id), ["a"])
        XCTAssertEqual(record.commitments.map(\.id), ["a"])
        XCTAssertEqual(record.checks.map(\.id), ["a"])
    }

    func testNotPausedNothingIsHidden() throws {
        let home = try home(paused: false)
        XCTAssertEqual(home.goals.map(\.slug), ["home", "hers"])
        XCTAssertEqual(home.goals.first?.week.commitments.map(\.id), ["walk", "read"])
        XCTAssertEqual(home.goals.first?.dailyChecks.map(\.id), ["foot", "talk"])
        XCTAssertEqual(home.goals.first?.nextMilestone?.id, "crib")
        XCTAssertEqual(home.goals.first?.finishDue, true)
        XCTAssertEqual(home.goals.first?.flags.missTwice, ["read", "walk"])
        XCTAssertEqual(home.goals.first?.flags.unlockReady.count, 2)
        XCTAssertEqual(home.finished.count, 2)
    }

    /// An answer about one goal can be about a marked one: opened from an old screen, or paused elsewhere meanwhile.
    func testAMarkedGoalAskedForByNameIsNotShown() async throws {
        let detail = try decode(GoalDetail.self, goal(paused: true, whole: true))
        let model = GoalDetailViewModel(slug: "home", client: OneGoal(detail: detail))
        await model.load()
        XCTAssertEqual(model.state.phase, BrainLoadState<GoalDetail>.unavailable.phase)
        XCTAssertEqual(model.navigationTitle, "Goal")
    }

    /// Prose about her in a goal that isn't reads as empty, and his hidden reflection is never written over.
    func testNamedFieldsReadAsEmptyAndAreNeverSent() async throws {
        var json = goal(paused: true)
        json.merge(["why": "For her", "identity": "Her dad", "obstacle": "Late nights", "objective": "A room for her", "not_the_goal": "Not hers",
                    "done_when": [["text": "The hall is dry"], ["text": "Her door is up", "about_her": true]],
                    "her_fields": ["why", "identity", "objective", "not_the_goal"]]) { $1 }
        let detail = try decode(GoalDetail.self, json)
        XCTAssertEqual([detail.why, detail.summary.identity, detail.objective, detail.notTheGoal], ["", "", "", ""])
        XCTAssertEqual(detail.obstacle, "Late nights")
        XCTAssertEqual(detail.doneWhen.map(\.text), ["The hall is dry"])
        let row = try decode(GoalFinishedSummary.self, ["slug": "old", "identity": "Her dad", "her_fields": ["identity"]])
        XCTAssertEqual(row.identity, "")

        var fields: [String: Any] = ["slug": "old", "why": "For her", "reflection": "She slept.", "her_fields": ["why", "reflection"]]
        let record = try decode(GoalRecord.self, fields)
        XCTAssertEqual([record.why, record.reflection], ["", ""])
        let client = OneGoal(detail: detail, record: record)
        let hidden = GoalRecordViewModel(slug: "old", record: record, client: client)
        for text in ["", "New words"] {
            let isSaved = await hidden.saveReflection(text)
            XCTAssertFalse(isSaved)
        }
        XCTAssertNil(hidden.error, "nothing was sent")
        fields["her_fields"] = nil
        let shown = GoalRecordViewModel(slug: "old", record: try decode(GoalRecord.self, fields), client: client)
        XCTAssertEqual(shown.reflection, "She slept.")
        let isSaved = await shown.saveReflection("New words")
        XCTAssertTrue(isSaved)
    }

    /// A note about her hides alone: its commitment keeps its count and its +1, and what he can't see can't be taken off.
    func testANoteAboutHerHidesAlone() throws {
        var outreach = row("outreach", "Outreach")
        outreach.merge(["unit": "item", "done": 3, "target": 5, "items": [
            ["date": "2030-01-14", "note": "Acme"], ["date": "2030-01-14"], ["date": "2030-01-14", "note": "Her school", "about_her": true],
        ]]) { $1 }
        var goal = try decode(GoalSummary.self, ["slug": "home", "week": ["commitments": [outreach]]])
        func shown() throws -> GoalCommitmentProgress { try XCTUnwrap(goal.week.commitments.first) }
        XCTAssertEqual(GoalItemCopy.noteLine(try shown()), "Acme")
        XCTAssertEqual(try shown().done, 3)
        XCTAssertFalse(try shown().canRemoveLast)
        GoalCheckInEdit.addItem(1, note: "Pond", to: "outreach", on: "2030-01-14", in: &goal)
        XCTAssertEqual(try shown().done, 4)
        XCTAssertTrue(try shown().canRemoveLast)
        GoalCheckInEdit.addItem(-1, note: nil, to: "outreach", on: "2030-01-14", in: &goal)
        XCTAssertEqual(try shown().done, 3)
        XCTAssertFalse(try shown().canRemoveLast)
    }

    func testAMarkedHeadlineIsLeftOut() throws {
        let plain: [String: Any] = ["value": "40", "label": "letters to her"]
        let marked = plain.merging(["about_her": true]) { $1 }
        for (headline, isShown) in [(plain, true), (marked, false)] {
            let row = try decode(GoalFinishedSummary.self, ["slug": "old", "title": "Write more", "headline": headline])
            XCTAssertEqual(row.title, "Write more")
            XCTAssertEqual(row.headline != nil, isShown)
            XCTAssertEqual(try decode(GoalRecord.self, ["slug": "old", "headline": headline]).headline != nil, isShown)
        }
    }

    /// Each save made from a reading of a paused server says so, though he may have resumed since.
    func testEachSaveSaysItsReadingWasPaused() async throws {
        for paused in [true, false] {
            let mac = try GoalsMac(home: home(paused: paused), detail: decode(GoalDetail.self, reading(goal(paused: paused), paused)),
                                   record: decode(GoalRecord.self, reading(["slug": "home"], paused)),
                                   result: decode(GoalCheckInResult.self, ["goal": goal(paused: false), "today": "2030-01-14"]))
            let card = GoalsHomeViewModel(client: mac)
            await card.load()
            await card.checkIn(slug: "home", commitment: "walk", status: .done, day: .today)
            await card.checkIn(slug: "home", check: "foot", value: "better")
            await card.addItem(slug: "home", commitment: "walk", note: nil)
            _ = await card.noteItem(slug: "home", commitment: "walk", date: "2030-01-14", note: "Pond")
            XCTAssertEqual(mac.takeEchoes(), Array(repeating: paused, count: 5), "the card, also after an answer from after the pause")

            let screen = GoalDetailViewModel(slug: "home", client: mac)
            await screen.load()
            await screen.checkIn(commitment: "walk", status: .done)
            await screen.checkIn(commitment: "walk", status: .done, day: .yesterday)
            await screen.checkIn(check: "foot", value: "better")
            await screen.addItem(commitment: "walk", note: nil)
            _ = await screen.noteItem(commitment: "walk", date: "2030-01-14", note: "Pond")
            await screen.finish()
            XCTAssertEqual(mac.takeEchoes(), Array(repeating: paused, count: 7), "the goal's screen")

            let record = GoalRecordViewModel(slug: "home", client: mac)
            await record.load()
            await record.saveReflection("Slow and steady")
            _ = await record.reopen()
            XCTAssertEqual(mac.takeEchoes(), [paused, paused], "the record")

            let server = URL(string: "https://a.example")!
            _ = try await GoalIntentCheckIns.checkIn(id: "home/walk", status: .done, server: server, client: { _ in mac }, onSaved: { _, _ in })
            XCTAssertEqual(mac.takeEchoes(), [paused], "Siri")

            let suite = "GoalsHerPauseTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = AtlasWidgetGoalsStore(defaults: defaults)
            store.save(AtlasWidgetGoals(server: server, home: try home(paused: paused)))
            await GoalsWidgetSync.checkIn(slug: "home", commitment: "walk", store: store, activeServerID: { server.absoluteString }, client: { _ in mac })
            XCTAssertEqual(mac.takeEchoes(), [paused], "the widget")
        }
    }

    /// The other way round: an answer that came while paused left something out of what this screen has.
    func testAPausedAnswerMarksTheReading() async throws {
        let mac = try GoalsMac(home: home(paused: false), detail: decode(GoalDetail.self, goal(paused: false)),
                               record: decode(GoalRecord.self, ["slug": "home"]),
                               result: decode(GoalCheckInResult.self, reading(["goal": goal(paused: true), "today": "2030-01-14"], true)))
        let card = GoalsHomeViewModel(client: mac)
        await card.load()
        await card.checkIn(slug: "home", check: "foot", value: "better")
        await card.checkIn(slug: "home", check: "foot", value: "worse")
        XCTAssertEqual(mac.takeEchoes(), [false, true])
    }

    /// How a phone whose book is off hears of a pause made on another.
    @MainActor
    func testGoalsThatComePausedSaySo() async throws {
        let server = URL(string: "https://goals.example.test")!
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "GoalsHerPauseTests.said"))
        defer { defaults.removePersistentDomain(forName: "GoalsHerPauseTests.said") }
        for isPaused in [true, false] {
            let said = expectation(forNotification: .goalsSaidHerPaused, object: nil) { $0.object as? URL == server }
            said.isInverted = !isPaused
            GoalsWidgetSync.update(
                server: server, home: try home(paused: isPaused), store: AtlasWidgetGoalsStore(defaults: defaults),
                activeServerID: { server.absoluteString }
            )
            await fulfillment(of: [said], timeout: isPaused ? 5 : 0)
        }
    }

    func testAMarkedHabitIsNotRemindedOf() throws {
        func plan(paused: Bool) throws -> [HabitReminders.Planned] {
            let mark = paused ? #","about_her": true"# : ""
            let card = try XCTUnwrap(DailyDeck.decode(#"""
                {"date": "2030-01-14", "kind": "morning", "cards": [{"id": "habits", "type": "habits", "ask_habit": "read",
                 "habits": [{"id": "read", "label": "Read to her", "remind": "19:00"\#(mark)}, {"id": "walk", "label": "Walk", "remind": "12:00"}]}]}
                """#).cards.first)
            var answer = DeckAnswer(card: "habits")
            answer.time = "18:00"
            let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2030, month: 1, day: 14, hour: 8)))
            return HabitReminders.plan(card: card, answer: answer, deckDate: "2030-01-14", now: now)
        }
        XCTAssertEqual(try plan(paused: false).map(\.title), ["Read to her", "Read to her", "Walk"])
        XCTAssertEqual(try plan(paused: true).map(\.title), ["Walk"])
    }
}

/// Answers every goals call, and keeps whether each save it got said its reading was paused.
private final class GoalsMac: GoalsDataClient, @unchecked Sendable {
    private let served: GoalsHome, goal: GoalDetail, finished: GoalRecord, result: GoalCheckInResult
    private let lock = NSLock()
    private var echoes: [Bool] = []

    init(home: GoalsHome, detail: GoalDetail, record: GoalRecord, result: GoalCheckInResult) {
        (served, goal, finished, self.result) = (home, detail, record, result)
    }

    func takeEchoes() -> [Bool] { lock.withLock { defer { echoes = [] }; return echoes } }

    /// From the body as it is sent.
    private func got(_ save: some Encodable) throws {
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(save)) as? [String: Any]
        lock.withLock { echoes.append(body?["her_paused"] as? Bool ?? false) }
    }

    func home() async throws -> GoalsHome { served }
    func detail(slug: String) async throws -> GoalDetail { goal }
    func record(slug: String) async throws -> GoalRecord { finished }
    func checkIn(_ r: GoalCheckInRequest, clientID: String) async throws -> GoalCheckInResult {
        try got(GoalCheckInPost(request: r, clientID: clientID))
        return result
    }
    func confirmWeek(_ r: GoalWeekRequest) async throws -> GoalCheckInResult { try got(r); return result }
    func finish(_ r: GoalFinishRequest) async throws -> GoalRecord { try got(r); return finished }
    func reopen(_ r: GoalReopenRequest) async throws -> GoalDetail { try got(r); return goal }
    func saveReflection(_ r: GoalReflectionRequest) async throws -> GoalRecord { try got(r); return finished }
}

/// Serves one goal, and nothing else.
private struct OneGoal: GoalsDataClient {
    let detail: GoalDetail
    var record: GoalRecord?

    func detail(slug: String) async throws -> GoalDetail { detail }
    func reopen(_ r: GoalReopenRequest) async throws -> GoalDetail { detail }
    func home() async throws -> GoalsHome { throw URLError(.unsupportedURL) }
    func checkIn(_ r: GoalCheckInRequest, clientID: String) async throws -> GoalCheckInResult { throw URLError(.unsupportedURL) }
    func confirmWeek(_ r: GoalWeekRequest) async throws -> GoalCheckInResult { throw URLError(.unsupportedURL) }
    func finish(_ r: GoalFinishRequest) async throws -> GoalRecord { throw URLError(.unsupportedURL) }
    func record(slug: String) async throws -> GoalRecord { throw URLError(.unsupportedURL) }
    func saveReflection(_ r: GoalReflectionRequest) async throws -> GoalRecord { try record ?? { throw URLError(.unsupportedURL) }() }
}
