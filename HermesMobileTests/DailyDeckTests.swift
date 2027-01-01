import SwiftUI
import UserNotifications
import XCTest
import Foundation
import AVFoundation
@testable import HermesMobile

final class DailyDeckTests: XCTestCase {
    private let server = URL(string: "https://brain.example.test")!
    private let otherServer = URL(string: "https://other.example.test")!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "DailyDeckTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private var store: DailyDeckStore { DailyDeckStore(defaults: defaults) }

    /// 2026-10-04 09:00 in the device's calendar, so `DailyDeckPaths.day` is stable.
    private var morning: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 4, hour: 9))!
    }

    // MARK: - Decoding

    func testDecodesEveryCardTypeAndToleratesUnknownTypesAndFields() throws {
        let deck = try DailyDeck.decode(Self.deckJSON)
        XCTAssertEqual(deck.date, "2026-10-04")
        XCTAssertEqual(deck.cards.map(\.type), [.headline, .prompt, .decision, .reflect, .item, .unknown("poll"), .close])
        XCTAssertEqual(deck.cards[1].question, "What is the one action today?")
        XCTAssertEqual(deck.cards[2].actions.map(\.id), ["answer", "skip"])
        XCTAssertTrue(deck.cards[2].actions[0].takesText)
        XCTAssertEqual(deck.cards[4].itemKind, "book")
        XCTAssertEqual(deck.cards[5].fallback, "A newer card")
        XCTAssertEqual(deck.cards[6].lines, [])
    }

    /// A card several KB inline overflowed the iPhone's 1 MB main-thread stack in a Debug build's
    /// `DeckCardView.body`, so its fields stay behind one reference.
    func testCardStaysOneReferenceOnTheStackAndComparesByValue() throws {
        XCTAssertEqual(MemoryLayout<DeckCard>.size, MemoryLayout<AnyObject>.size)
        let first = try DailyDeck.decode(Self.deckJSON).cards
        let second = try DailyDeck.decode(Self.deckJSON).cards
        XCTAssertEqual(first, second, "two decodes of the same deck are equal")
        XCTAssertNotEqual(first[1], first[2])
    }

    func testMorningChecksDecodeTolerantly() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-10-04","kind":"morning","cards":[],"checks":[
          {"card":"q1","part":"question","defect":"judge:on_idea","action":"kept","extra":1},
          {"card":"b1","part":7,"defect":"empty"},
          {"part":"card","action":"ok"},
          "junk"
        ]}
        """#)
        XCTAssertEqual(deck.checks.map(\.card), ["q1", "b1"], "a check without its card is dropped, never the deck")
        XCTAssertTrue(deck.checks[0].judgeFailed)
        XCTAssertEqual(deck.checks[0].action, "kept")
        XCTAssertNil(deck.checks[1].part, "a wrong-typed field reads as missing")
        XCTAssertFalse(deck.checks[1].judgeFailed, "only a `judge:` defect is the judge's")
        XCTAssertEqual(try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[]}"#).checks, [])
        XCTAssertEqual(try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[],"checks":"x"}"#).checks, [])
    }

    func testGoalCardDecodes() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"goal","type":"goal","goals":["nyc-marathon-2026"],"color":"wiki","fallback":"Nightly stretch 2/6","extra":1},
          {"id":"goal-2","type":"goal","goals":"nope"}]}
        """#)
        let card = deck.cards[0]
        XCTAssertEqual(card.type, .goal)
        XCTAssertEqual(card.goals, ["nyc-marathon-2026"])
        XCTAssertEqual(card.fallback, "Nightly stretch 2/6")
        XCTAssertTrue(card.takesText)
        XCTAssertFalse(card.takesFeedback)
        XCTAssertEqual(deck.cards[1].goals, [])
        XCTAssertEqual(DeckPalette.of(card).name, "Goals")
    }

    func testAskCardDecodes() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-10-19","kind":"morning","cards":[
          {"id":"ask","type":"ask","title":"Today's Ask","reason":"From your job search",
           "fallback":"Apply: Harvey — Applied AI Engineer · Ramp — Applied AI Engineer"}]}
        """#)
        let card = deck.cards[0]
        XCTAssertEqual(card.type, .ask)
        XCTAssertEqual(card.fallback, "Apply: Harvey — Applied AI Engineer · Ramp — Applied AI Engineer")
        XCTAssertFalse(card.takesText)
        XCTAssertFalse(card.takesFeedback)
        XCTAssertEqual(DeckPalette.of(card).name, "Today's Ask")
    }

    func testSearchCardDecodes() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-11-02","kind":"morning","cards":[
          {"id":"search","type":"search","title":"Your job search","reason":"From your job search",
           "fallback":"Obin AI first round Tue Nov 10 · 11 applications open"}]}
        """#)
        let card = deck.cards[0]
        XCTAssertEqual(card.type, .search)
        XCTAssertFalse(card.takesText)
        XCTAssertFalse(card.takesFeedback)
        XCTAssertEqual(DeckPalette.of(card).name, "Your job search")
    }

    // MARK: - What changed

    func testChangesCardDecodes() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-10-18","kind":"weekly","cards":[
          {"id":"changes","type":"changes","title":"What changed","rows":[
            {"id":"fb-1","said":"The deck keeps asking the same question","change":"Rotate deck questions","state":"shipped","recurred":0,"undoable":true},
            {"id":"fb-2","said":"Mandarin audio too fast","change":"Slow Mandarin playback","state":"recurred","recurred":2,"undoable":false,"extra":{"x":1}},
            {"said":"No id, dropped"},
            {"id":"fb-3","said":"x","change":"y","state":"teleported"},
            {"id":"fb-4","state":"reverted"}]}]}
        """#)
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(card.type, .changes)
        XCTAssertEqual(card.title, "What changed")
        XCTAssertEqual(card.rows.map(\.id), ["fb-1", "fb-2", "fb-3", "fb-4"], "a row without an id is dropped alone")
        XCTAssertEqual(card.rows[0].said, "The deck keeps asking the same question")
        XCTAssertEqual(card.rows[0].change, "Rotate deck questions")
        XCTAssertEqual(card.rows[0].state, .shipped)
        XCTAssertEqual(card.rows[0].undoable, true)
        XCTAssertEqual(card.rows[1].state, .recurred)
        XCTAssertEqual(card.rows[1].recurred, 2)
        XCTAssertEqual(card.rows[2].state, .unknown("teleported"))
        XCTAssertNil(card.rows[2].undoable)
        XCTAssertEqual(card.rows[3].said, "")
        XCTAssertFalse(card.takesFeedback)
        XCTAssertFalse(card.takesText)
        XCTAssertEqual(DeckPalette.of(card).name, "What changed")
    }

    func testChangeRowStateLabels() throws {
        func row(_ state: String, recurred: Int? = nil) throws -> DeckChangeRow {
            var object: [String: Any] = ["id": "fb", "said": "s", "change": "c", "state": state]
            if let recurred { object["recurred"] = recurred }
            return try JSONDecoder().decode(DeckChangeRow.self, from: JSONSerialization.data(withJSONObject: object))
        }
        XCTAssertEqual(try row("shipped").state.label(recurred: nil), "Shipped")
        XCTAssertEqual(try row("merged").state.label(recurred: nil), "Merged")
        XCTAssertEqual(try row("held").state.label(recurred: nil), "Held")
        XCTAssertEqual(try row("recurred", recurred: 3).state.label(recurred: 3), "Recurred ×3")
        XCTAssertEqual(try row("recurred").state.label(recurred: nil), "Recurred")
        XCTAssertEqual(try row("reverted").state.label(recurred: nil), "Undone")
    }

    func testChangesCardMissingRowsDecodes() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"weekly","cards":[{"id":"changes","type":"changes","title":"What changed"},
                                             {"id":"changes-2","type":"changes","rows":"nope"}]}
        """#)
        XCTAssertEqual(deck.cards.map(\.type), [.changes, .changes])
        XCTAssertEqual(deck.cards[0].rows, [])
        XCTAssertEqual(deck.cards[1].rows, [])
    }

    func testOlderTypeStaysUnknown() throws {
        let deck = try DailyDeck.decode(#"{"date":"d","kind":"weekly","cards":[{"id":"c","type":"changes_v2","rows":[]}]}"#)
        XCTAssertEqual(deck.cards[0].type, .unknown("changes_v2"))
    }

    @MainActor
    func testUndoChangePostsUndoAndFlipsRow() async throws {
        let feedback = DeckFeedbackStub()
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: [], deck: Self.deckJSON), feedback: feedback)
        let row = try Self.changeRow(id: "fb-1", state: "shipped", undoable: true)
        XCTAssertTrue(viewModel.canUndo(row))

        await viewModel.undoChange(row)

        let decisions = await feedback.decisions
        XCTAssertEqual(decisions.map(\.id), ["fb-1"])
        XCTAssertEqual(decisions.map(\.decision), [.undo])
        XCTAssertEqual(viewModel.changeState(row), .reverted)
        XCTAssertFalse(viewModel.canUndo(row), "an undone row offers no second Undo")
        XCTAssertNil(viewModel.changeErrors[row.id])
        XCTAssertNil(viewModel.undoingChangeID)
    }

    @MainActor
    func testUndoChange409ShowsMessage() async throws {
        let feedback = DeckFeedbackStub()
        await feedback.fail(with: APIError.http(statusCode: 409, body: #"{"error": "The vault has uncommitted edits to tools/deck_pool.py.", "revert_sha": "abc123"}"#))
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: [], deck: Self.deckJSON), feedback: feedback)
        let row = try Self.changeRow(id: "fb-1", state: "shipped", undoable: true)

        await viewModel.undoChange(row)

        XCTAssertEqual(viewModel.changeErrors["fb-1"], "The vault has uncommitted edits to tools/deck_pool.py.")
        XCTAssertEqual(viewModel.changeState(row), .shipped, "nothing changes until the server says so")
        XCTAssertTrue(viewModel.canUndo(row))
    }

    @MainActor
    func testUndoChangeConflictSayingRevertedFlipsTheRowWithoutAStatusField() async throws {
        let feedback = DeckFeedbackStub()
        await feedback.fail(with: APIError.http(statusCode: 409, body: #"{"error": "cannot go from reverted to reverted"}"#))
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: [], deck: Self.deckJSON), feedback: feedback)
        let row = try Self.changeRow(id: "fb-1", state: "shipped", undoable: true)

        await viewModel.undoChange(row)

        XCTAssertEqual(viewModel.changeState(row), .reverted)
        XCTAssertEqual(viewModel.changeNotices["fb-1"], "Already undone")
        XCTAssertNil(viewModel.changeErrors["fb-1"], "not shown as a failure")
        XCTAssertFalse(viewModel.canUndo(row))
    }

    @MainActor
    func testUndoChangeOtherFailureShowsGenericMessage() async throws {
        let feedback = DeckFeedbackStub()
        await feedback.fail(with: APIError.http(statusCode: 500, body: nil))
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: [], deck: Self.deckJSON), feedback: feedback)
        let row = try Self.changeRow(id: "fb-1", state: "shipped", undoable: true)

        await viewModel.undoChange(row)

        XCTAssertEqual(viewModel.changeErrors["fb-1"], "Couldn't undo that. Try again.")
        XCTAssertEqual(viewModel.changeState(row), .shipped)
    }

    @MainActor
    func testRowThatIsNotUndoableIsNotSent() async throws {
        let feedback = DeckFeedbackStub()
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: [], deck: Self.deckJSON), feedback: feedback)
        let row = try Self.changeRow(id: "fb-2", state: "merged", undoable: false)

        XCTAssertFalse(viewModel.canUndo(row))
        await viewModel.undoChange(row)

        let decisions = await feedback.decisions
        XCTAssertTrue(decisions.isEmpty)
    }

    static func changeRow(id: String, state: String, undoable: Bool) throws -> DeckChangeRow {
        let object: [String: Any] = ["id": id, "said": "Note", "change": "Change", "state": state, "recurred": 0, "undoable": undoable]
        return try JSONDecoder().decode(DeckChangeRow.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testCardWithWrongFieldTypesStillDecodes() throws {
        let deck = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"x","type":"item","title":7,"lines":"no"}]}"#)
        XCTAssertNil(deck.cards[0].title)
        XCTAssertEqual(deck.cards[0].lines, [])
    }

    // MARK: - Payload

    func testPayloadKeepsDeckOrderDropsEmptyAnswersAndTrimsText() throws {
        let deck = try DailyDeck.decode(Self.deckJSON)
        let answers: [String: DeckAnswer] = [
            "book": DeckAnswer(card: "book", text: "It does."),
            "advisor": DeckAnswer(card: "advisor", text: "  Ship it.\n"),
            "media-1": DeckAnswer(card: "media-1", text: "   "),
            "followup-3": DeckAnswer(card: "followup-3", action: "skip")
        ]
        let unfinished = DeckAnswersPayload(deck: deck, answers: ["followup-3": DeckAnswer(card: "followup-3", action: "answer")], completedAt: morning)
        XCTAssertEqual(unfinished.answers, [], "Answer chosen with no text says nothing")
        let payload = DeckAnswersPayload(deck: deck, answers: answers, completedAt: morning)
        XCTAssertEqual(payload.answers.map(\.card), ["advisor", "followup-3", "book"])
        XCTAssertEqual(payload.answers[0].text, "Ship it.")
    }

    func testMessageNamesTheFileAndCommandAndCarriesSnakeCaseJSON() throws {
        let deck = try DailyDeck.decode(Self.deckJSON)
        let payload = DeckAnswersPayload(deck: deck, answers: ["advisor": DeckAnswer(card: "advisor", text: "Ship it.")], completedAt: morning)
        let message = try payload.message()
        XCTAssertTrue(message.contains("briefs/2026-10-04.morning.answers.json"))
        XCTAssertTrue(message.contains("`bin/brain brief file 2026-10-04 morning --run-steps`"))
        let json = try XCTUnwrap(message.components(separatedBy: "```json\n").last?.components(separatedBy: "\n```").first)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 1)
        XCTAssertNotNil(object["completed_at"])
        XCTAssertEqual((object["answers"] as? [[String: Any]])?.first?["text"] as? String, "Ship it.")
    }

    func testFollowUpMessageNamesTheRulesForItsKindOfBrief() throws {
        func message(kind: String) throws -> String {
            let deck = try DailyDeck.decode(Self.deckJSON.replacingOccurrences(of: "\"morning\"", with: "\"\(kind)\""))
            return DeckAnswersPayload(deck: deck, answers: [:], completedAt: morning).followUpMessage(steps: ["Text Sam"])
        }
        XCTAssertTrue(try message(kind: "morning").contains("per followups/AGENTS.md"))
        XCTAssertTrue(try message(kind: "monthly").contains("per monthly-checkins/AGENTS.md"))
        XCTAssertTrue(try message(kind: "monthly").hasSuffix("- Text Sam"))
    }

    // MARK: - Store

    func testStoreIsPerServerAndRemoveClearsOnlyThatServer() {
        store.setWorkspace("/vault", for: server)
        store.setSession("s1", for: server, date: "2026-10-04")
        store.setWorkspace("/elsewhere", for: otherServer)

        XCTAssertEqual(store.session(for: server, date: "2026-10-04"), "s1")
        XCTAssertNil(store.session(for: otherServer, date: "2026-10-04"))

        store.remove(for: server)
        XCTAssertNil(store.workspace(for: server))
        XCTAssertNil(store.session(for: server, date: "2026-10-04"))
        XCTAssertEqual(store.workspace(for: otherServer), "/elsewhere")
    }

    func testStoreKeepsDraftsPerDeckForAWeekAndOneReadingSession() {
        store.setAnswers(["a": DeckAnswer(card: "a", text: "x")], for: server, date: "2026-10-03", kind: "morning")
        store.setAnswers(["b": DeckAnswer(card: "b", text: "y")], for: server, date: "2026-10-04", kind: "morning")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-03", kind: "morning")["a"]?.text, "x")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")["b"]?.text, "y")

        for day in 5...12 {
            store.setAnswers(["c": DeckAnswer(card: "c", text: "\(day)")], for: server, date: String(format: "2026-10-%02d", day), kind: "morning")
        }
        XCTAssertEqual(store.answers(for: server, date: "2026-10-05", kind: "morning"), [:], "older than the last 7 decks")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-12", kind: "morning")["c"]?.text, "12")

        store.setSession("s3", for: server, date: "2026-10-03")
        store.setSession("s4", for: server, date: "2026-10-04")
        XCTAssertEqual(store.session(for: server, date: "2026-10-03"), "s4", "one session is kept, whichever day asks")
        XCTAssertEqual(store.session(for: server, date: "2026-10-09"), "s4", "and it serves the days after")
        XCTAssertNil(store.session(for: otherServer, date: "2026-10-04"), "never another server's")
    }

    // MARK: - View model

    @MainActor
    func testFirstLoadAdoptsTheOnlyWorkspaceCreatesANamedSessionAndShowsTheDeck() async {
        let client = ScriptedDailyDeckClient(workspaces: ["/vault"], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(viewModel.cards.count, 7)
        XCTAssertEqual(client.createdWorkspaces, ["/vault"])
        XCTAssertEqual(client.renamed.first?.0, "new-1")
        XCTAssertEqual(client.renamed.first?.1, "Daily Brief", "the reading session serves every day, so it names none")
        XCTAssertEqual(store.workspace(for: server), "/vault")
        XCTAssertEqual(store.session(for: server, date: "2026-10-04"), "new-1")
    }

    @MainActor
    func testSeveralWorkspacesAskTheUserToChoose() async {
        let client = ScriptedDailyDeckClient(workspaces: ["/a", "/b"], names: [], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .needsWorkspace(["/a", "/b"]))
        XCTAssertTrue(client.createdWorkspaces.isEmpty)
    }

    @MainActor
    func testRemembersTodaysSessionAndReplacesItOnceWhenTheServerLostIt() async {
        store.setWorkspace("/vault", for: server)
        store.setSession("gone", for: server, date: "2026-10-04")
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.vanished = ["gone"]
        let viewModel = makeViewModel(client)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(client.listedSessions, ["gone", "new-1"])
        XCTAssertEqual(store.session(for: server, date: "2026-10-04"), "new-1")
    }

    /// Today's session made under another profile (opened while a Mandarin chat had switched it)
    /// answers 409 `session_profile_mismatch` once the profile is back; it is replaced like a lost one.
    @MainActor
    func testReplacesTodaysSessionWhenItBelongsToAnotherProfile() async {
        store.setWorkspace("/vault", for: server)
        store.setSession("mandarin-made", for: server, date: "2026-10-04")
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.otherProfile = ["mandarin-made"]
        let viewModel = makeViewModel(client)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(client.listedSessions, ["mandarin-made", "new-1"])
        XCTAssertEqual(store.session(for: server, date: "2026-10-04"), "new-1")
    }

    @MainActor
    func testMissingFolderOrDeckIsNoDeck() async {
        store.setWorkspace("/vault", for: server)

        let noFolder = ScriptedDailyDeckClient(workspaces: [], names: nil, deck: Self.deckJSON)
        let first = makeViewModel(noFolder)
        await first.load()
        XCTAssertEqual(first.state, .noDeck)

        let otherDay = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-03.morning.json"], deck: Self.deckJSON)
        let second = makeViewModel(otherDay)
        await second.load()
        XCTAssertEqual(second.state, .noDeck)
    }

    @MainActor
    func testAFiledDeckReopensWithItsAnswersAndTracksEdits() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-04.morning.answers.json"], deck: Self.deckJSON)
        client.files["briefs/2026-10-04.morning.answers.json"] = """
        {"version": 1, "date": "2026-10-04", "kind": "morning", "completed_at": "x",
         "answers": [{"card": "advisor", "text": "Ship it."}, {"card": "followup-3", "action": "skip"}]}
        """
        let viewModel = makeViewModel(client)
        await viewModel.load()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertTrue(viewModel.isFiled)
        XCTAssertFalse(viewModel.hasChanges)
        XCTAssertEqual(viewModel.answer(for: viewModel.cards[1])?.text, "Ship it.")

        viewModel.setText("Ship it today.", for: viewModel.cards[1])
        XCTAssertTrue(viewModel.hasChanges)
        viewModel.setText("Ship it.", for: viewModel.cards[1])
        XCTAssertFalse(viewModel.hasChanges, "back to what was filed")

        viewModel.setText("Ship it today.", for: viewModel.cards[1])
        viewModel.screenDisappeared()  // leaving writes the draft
        let reopened = makeViewModel(client)
        await reopened.load()
        XCTAssertEqual(reopened.answer(for: reopened.cards[1])?.text, "Ship it today.", "unsent edits win over the filed copy")

        _ = await reopened.file()
        XCTAssertTrue(client.sent.last?.message.hasPrefix("File my edits to the 2026-10-04 morning brief") == true)
        XCTAssertFalse(reopened.hasChanges)
    }

    @MainActor
    func testPastDaysAreListedNewestFirstAndOpenable() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: [
            "2026-10-02.morning.json", "2026-10-04.morning.json", "2026-10-03.morning.json",
            "2026-10-03.morning.answers.json", "2026-10-03.morning.filed.json", "notes.md"
        ], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        XCTAssertEqual(viewModel.availableDates, ["2026-10-04", "2026-10-03", "2026-10-02"])
        XCTAssertFalse(viewModel.isFiled)

        await viewModel.show(date: "2026-10-03")
        XCTAssertEqual(viewModel.date, "2026-10-03")
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertTrue(viewModel.isFiled)
        XCTAssertEqual(client.listedSessions, ["new-1", "new-1"], "the reading session is reused for other days")
        XCTAssertTrue(client.readPaths.contains("briefs/2026-10-03.morning.answers.json"))
    }

    @MainActor
    func testAnswersSurviveANewViewModelAndToggleOff() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let decision = viewModel.cards[2], answer = decision.actions[0], skip = decision.actions[1]

        viewModel.choose(answer, for: decision)
        XCTAssertEqual(viewModel.answeredCount, 0, "Answer with no text says nothing yet")
        viewModel.setText("Enough as-is.", for: decision)
        XCTAssertEqual(viewModel.answeredCount, 1)
        viewModel.choose(skip, for: decision)
        XCTAssertNil(viewModel.answer(for: decision)?.text, "Skip drops the typed answer")
        viewModel.choose(skip, for: decision)  // second tap clears it
        XCTAssertNil(viewModel.answer(for: decision))
        viewModel.setText("Still true.", for: viewModel.cards[3])
        viewModel.screenDisappeared()  // leaving writes the draft

        let reopened = makeViewModel(client)
        await reopened.load()
        XCTAssertEqual(reopened.answer(for: reopened.cards[3])?.text, "Still true.")
    }

    /// A follow-up with a contact's number: "Text Sina" opens the phone's Messages sheet; only a
    /// sent text answers the card, and filing carries it to the server with no chat.
    @MainActor
    func testTextedFollowUpAnswersOnlyOnceSentAndFilesWithoutAChat() async throws {
        let deckJSON = #"{"date":"2026-10-04","kind":"morning","cards":[{"id":"followup-5","type":"decision","title":"Sina","ref":{"followup":5,"person":"Sina"},"actions":[{"id":"text","label":"Text Sina","message":{"to":"+15550001111","body":" Yo! How've you been? "}},{"id":"skip","label":"Not now"}]},{"id":"close","type":"close"}]}"#
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: deckJSON)
        client.filer = .success(BriefFileResponse(ok: true, summary: "Filed.", ran: [.init(step: "touch 5", ok: true)], agentSteps: []))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[0], text = try XCTUnwrap(card.actions.first)
        XCTAssertEqual(text.message, DeckMessage(to: "+15550001111", body: " Yo! How've you been? "))
        XCTAssertNil(viewModel.answer(for: card), "nothing is recorded until Messages reports the text went out")

        viewModel.markTexted(text, for: card)
        XCTAssertEqual(viewModel.answer(for: card)?.action, "text")
        XCTAssertEqual(viewModel.answer(for: card)?.text, "Yo! How've you been?")
        XCTAssertEqual(viewModel.answeredCount, 1)

        let result = await viewModel.file()
        XCTAssertEqual(result, .filed, "the vault logs the contact itself; no follow-up chat")
        XCTAssertTrue(client.sent.isEmpty)
        let answer = try XCTUnwrap(client.fileRequests.first?.answers.answers.first)
        XCTAssertEqual(answer.action, "text")
        XCTAssertEqual(answer.text, "Yo! How've you been?")
    }

    /// Words edited on the card are what the sheet opened with, so they're what filing records.
    @MainActor
    func testTextedFollowUpRecordsTheEditedWords() async throws {
        let deckJSON = #"{"date":"2026-10-04","kind":"morning","cards":[{"id":"followup-5","type":"decision","title":"Sina","ref":{"followup":5,"person":"Sina"},"actions":[{"id":"text","label":"Text Sina","message":{"to":"+15550001111","body":"Yo!"}}]},{"id":"close","type":"close"}]}"#
        store.setWorkspace("/vault", for: server)
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: deckJSON))
        await viewModel.load()
        let card = viewModel.cards[0], text = try XCTUnwrap(card.actions.first)

        viewModel.markTexted(text, body: " Yo! Coffee Saturday? ", for: card)

        XCTAssertEqual(viewModel.answer(for: card)?.text, "Yo! Coffee Saturday?")
        XCTAssertEqual(viewModel.answer(for: card)?.action, "text")
    }

    func testTextActionWithoutABodyOrWithABadMessageStillDecodes() throws {
        let deck = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"f","type":"decision","actions":[{"id":"text","label":"Text Pat","message":{"to":"pat@example.com"}},{"id":"broken","label":"Broken","message":{"body":"no recipient"}},{"id":"skip","label":"Not now"}]}]}"#)
        let actions = try XCTUnwrap(deck.cards.first?.actions)
        XCTAssertEqual(actions.map(\.id), ["text", "skip"], "an action with a malformed message drops only itself")
        XCTAssertEqual(actions[0].message, DeckMessage(to: "pat@example.com", body: nil))
        XCTAssertNil(actions[1].message)
    }

    // MARK: - The week's question

    func testSectionCardDecodesAndIsNotAnswerable() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-11-25","kind":"morning","cards":[
          {"id":"week","type":"section","title":"What does being a father ask of you?",
           "lines":["This week · Being a father","Day 3 · 4 answers so far"],
           "recap":"Oct 31: “Work hard on things you chose.”",
           "ref":{"link":"wiki/views/fatherhood"},
           "week":{"area":"fatherhood","question":"What does being a father ask of you?","monday":"2026-11-23"}}]}
        """#)
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(card.type, .section)
        XCTAssertEqual(card.title, "What does being a father ask of you?")
        XCTAssertEqual(card.lines, ["This week · Being a father", "Day 3 · 4 answers so far"])
        XCTAssertEqual(card.recap, "Oct 31: “Work hard on things you chose.”")
        XCTAssertEqual(card.link, "wiki/views/fatherhood")
        XCTAssertEqual(card.sourceRoute, .page(.wiki, "wiki/views/fatherhood.md"))
        XCTAssertEqual(DeckCard.openTitle(for: try XCTUnwrap(card.sourceRoute)), "Open the page")
        XCTAssertFalse(card.takesText)
        XCTAssertFalse(card.takesFeedback)
        XCTAssertEqual(card.sectionSpokenLabel, "This week, Being a father, What does being a father ask of you?")
        XCTAssertEqual(DeckPalette.of(card).colors, DeckPalette.opener.colors, "the divider wears the opener's paper")
        XCTAssertEqual(DeckPalette.of(card).name, "This week")
    }

    func testSectionDecodesIntentionLine() throws {
        let card = try XCTUnwrap(DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"week","type":"section","title":"Q","intention":{"text":"Send five asks","if_then":"If it is 9am, then I write."}},
          {"id":"week2","type":"section","title":"Q","intention":{"text":"Rest"}},
          {"id":"week3","type":"section","title":"Q","intention":"nope"}]}
        """#).cards.first)
        XCTAssertEqual(card.intention, DeckIntentionLine(text: "Send five asks", ifThen: "If it is 9am, then I write."))
        XCTAssertEqual(card.intention?.line, "Your intention: Send five asks \u{b7} If it is 9am, then I write.")
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"week2","type":"section","title":"Q","intention":{"text":"Rest"}},
          {"id":"week3","type":"section","title":"Q","intention":"nope"},
          {"id":"week4","type":"section","title":"Q","intention":{"text":"  ","if_then":"x"}},
          {"id":"week5","type":"section","title":"Q"},
          {"id":"week6","type":"section","title":"Q","intention":{"text":"Rest","if_then":4}}]}
        """#)
        XCTAssertEqual(deck.cards[0].intention?.line, "Your intention: Rest")
        XCTAssertNil(deck.cards[1].intention)
        XCTAssertNil(deck.cards[2].intention, "no text, no line")
        XCTAssertNil(deck.cards[3].intention)
        XCTAssertEqual(deck.cards[4].intention?.line, "Your intention: Rest", "a mistyped if_then drops only itself")
    }

    func testSectionCardWithNoLinkOrRecapDecodes() throws {
        let card = try XCTUnwrap(DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[{"id":"week","type":"section","title":"Q","lines":["This week · Money","No sources fit today"]}]}
        """#).cards.first)
        XCTAssertEqual(card.type, .section)
        XCTAssertNil(card.recap)
        XCTAssertNil(card.sourceRoute)
        XCTAssertEqual(card.lines.last, "No sources fit today")
    }

    func testOpenerSplitsTodayAndThisWeek() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"open","type":"headline","title":"Today"},
          {"id":"t1","type":"prompt"},{"id":"f1","type":"decision"},{"id":"t2","type":"reflect"},{"id":"f2","type":"decision"},
          {"id":"week","type":"section","title":"Q"},
          {"id":"w1","type":"reflect","kind":"journal"},{"id":"w2","type":"reflect","kind":"crm"},
          {"id":"close","type":"close"}]}
        """#)
        let acts = DeckCardView.acts(DeckPage.pages(for: deck.cards))
        XCTAssertEqual(acts.map(\.name), ["Today", "This week"])
        XCTAssertEqual(acts[0].pages.map(\.id), ["t1", "followups-f1", "t2"], "follow-ups are one page; the opener is not listed")
        XCTAssertEqual(acts[1].pages.map(\.id), ["w1", "w2"], "the divider and close are not listed")
        // The opener is never listed, and a deck with no section is all one act.
        let plain = DeckCardView.acts(DeckPage.pages(for: try DailyDeck.decode(Self.deckJSON).cards))
        XCTAssertEqual(plain.map(\.name), ["Today"])
        XCTAssertEqual(plain[0].pages.count, 5)
    }

    /// The five-minute deck arranged by season front (vault deck_fronts, 2026-10-26): the opener carries
    /// yesterday's one thing and a group per divider; a divider carries its week as dots and its one thing.
    func testFrontDeckGroupsTheOpenerAndDecodesItsCards() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"open","type":"headline","title":"Today","yesterday_one":{"label":"Reach out: Evan Leonard","front":"relationships"},
           "options":[{"id":"done","label":"Done"},{"id":"partly","label":"Partly"},{"id":"not","label":"Not today"}]},
          {"id":"advisor","type":"prompt","voice":"Dad"},
          {"id":"week","type":"section","title":"Q","lines":["This week · Landing the AI role"],"week":{"area":"ai","variant":0},
           "intention":{"text":"Get my sleep in a good place and make a real plan","short":"Make a real plan for sleep"},
           "today":"Outreach: Anthropic, from Today's Ask",
           "week_rows":[{"label":"Outreach","kind":"pips","done":1,"target":5,"goal":"land-ai-role","commitment":"outreach"}]},
          {"id":"ask","type":"ask"},
          {"id":"front-living-well","type":"front","front":"living-well","title":"Body","lines":["Cross the finish line · in 5 days"],
           "today":"Nightly stretch: 30 s knee hugs",
           "week_rows":[{"label":"Nightly stretch","kind":"days","done":1,"target":6,"goal":"run","commitment":"stretch",
             "days":[{"date":"2026-10-26","state":"done"},{"date":"2026-10-27","state":"today"},{"date":"2026-10-28","state":"ahead"},
                     {"date":"2026-10-29","state":"ahead"},{"date":"2026-10-30","state":"ahead"},{"date":"2026-10-31","state":"ahead"},
                     {"date":"2026-11-01","state":"ahead"}]}]},
          {"id":"sleep","type":"sleep"},
          {"id":"front-tail","type":"front","front":"tail","title":"Also","lines":["Outside this season's fronts"]},
          {"id":"year-ago","type":"reflect","kind":"on_this_day"},
          {"id":"close","type":"close","question":"Your one thing today",
           "options":[{"id":"ai-1","label":"Outreach: Anthropic","front":"ai"},{"id":"living-well-2","label":"Nightly stretch","front":"living-well"}]}]}
        """#)
        let acts = DeckCardView.acts(DeckPage.pages(for: deck.cards))
        XCTAssertEqual(acts.map(\.name), ["Today", "Landing the AI role", "Body", "Also"])
        XCTAssertEqual(acts.map { $0.pages.map(\.id) }, [["advisor"], ["ask"], ["sleep"], ["year-ago"]])
        XCTAssertEqual(acts.map { $0.divider?.id }, [nil, "week", "front-living-well", "front-tail"])
        let cards = Dictionary(uniqueKeysWithValues: deck.cards.map { ($0.id, $0) })
        XCTAssertEqual(cards["open"]?.yesterdayOne, DeckYesterdayOne(label: "Reach out: Evan Leonard", front: "relationships"))
        XCTAssertEqual(cards["open"]?.options.map(\.label), ["Done", "Partly", "Not today"])
        let body = try XCTUnwrap(cards["front-living-well"])
        XCTAssertEqual(body.type, .front)
        XCTAssertEqual(DeckPalette.of(body).name, "Body")
        XCTAssertEqual(DeckPalette.of(body).symbol, "figure.run")
        XCTAssertEqual(body.todayAction, "Nightly stretch: 30 s knee hugs")
        let stretch = try XCTUnwrap(body.weekRows.first)
        XCTAssertEqual(stretch.kind, .days)
        XCTAssertEqual(stretch.days.map(\.state), ["done", "today", "ahead", "ahead", "ahead", "ahead", "ahead"])
        XCTAssertEqual(stretch.goal, "run")
        XCTAssertEqual(stretch.commitment, "stretch")
        let week = try XCTUnwrap(cards["week"])
        XCTAssertEqual(week.frontName, "Landing the AI role")
        XCTAssertEqual(week.intention?.short, "Make a real plan for sleep")
        XCTAssertEqual(week.weekRows.first?.kind, .pips)
        XCTAssertEqual(week.weekRows.first?.done, 1)
        XCTAssertEqual(cards["close"]?.options.map(\.front), ["ai", "living-well"])
        XCTAssertEqual(DeckPalette.of(cards["front-tail"]!).name, "Also")
        XCTAssertFalse(cards["front-tail"]!.takesFeedback)
    }

    /// The dots that show a front's week share one column grid, so day dots and pips line up.
    func testDayDotsAndPipsShareOneColumnGrid() {
        XCTAssertEqual(DeckDots.weekdays.count, 7)
        XCTAssertGreaterThan(DeckDots.column, DeckDots.dot, "every dot sits centered in a fixed column")
    }

    func testAnUnloggedYesterdayAsksRatherThanReadingAsMissed() {
        XCTAssertEqual(DeckFrontRowView.liveState(nil, isToday: false, deckState: "missed"), "ask")
        XCTAssertEqual(DeckFrontRowView.liveState(.clear, isToday: false, deckState: "ask"), "ask")
        XCTAssertEqual(DeckFrontRowView.liveState(.miss, isToday: false, deckState: "ask"), "missed")
        XCTAssertEqual(DeckFrontRowView.liveState(.min, isToday: false, deckState: "ask"), "done")
        XCTAssertEqual(DeckFrontRowView.liveState(.skip, isToday: false, deckState: "ask"), "skip")
        XCTAssertEqual(DeckFrontRowView.liveState(nil, isToday: true, deckState: "today"), "today")
        XCTAssertEqual(DeckFrontRowView.liveState(nil, isToday: false, deckState: "off"), "off")
    }

    func testOpenerCountsThreeTodayAndTwoThisWeek() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"a","type":"prompt"},{"id":"b","type":"reflect"},{"id":"c","type":"reflect"},
          {"id":"week","type":"section"},
          {"id":"d","type":"reflect"},{"id":"e","type":"reflect"},{"id":"close","type":"close"}]}
        """#)
        let acts = DeckCardView.acts(DeckPage.pages(for: deck.cards))
        XCTAssertEqual(acts.map(\.pages.count), [3, 2])
    }

    /// A deck by job (vault 2026-10-27): every card but the headline and close names its act.
    private static let jobDeckJSON = #"""
    {"date":"2026-10-28","kind":"morning","advisor":"Roger Federer","cards":[
      {"id":"open","type":"headline","title":"Wed, Oct 28","lines":["Check-in: Roger Federer"],"recap":"Old line.",
       "tags":[{"icon":"advisor","text":"Check-in: Roger Federer"},{"icon":"race","text":"NYC Marathon: Sunday · 4 days"},
               {"icon":"due","text":"She’s due Jan 16 · 80 days"},{"icon":"comet","text":"Something new"},{"text":7}],
       "today_one":{"label":"Draft one interview story","front":"ai","quote":"…rather than at least getting my own stories right."},
       "yesterday_one":{"label":"Letter to her","front":"fatherhood"},
       "options":[{"id":"done","label":"Done"},{"id":"partly","label":"Partly"},{"id":"not","label":"Not today"}]},
      {"id":"ask","type":"ask","act":"today"},
      {"id":"week-0-1","type":"reflect","kind":"video","act":"ideas","title":"Make the loop you have trustworthy",
       "source":"Marina Wyss · AI Agents Are Not Complicated","week_question":"What do I actually believe about building with AI?",
       "gist":"An agent is a simple loop.","body":"An agent is a simple loop.","reason":"fits the week",
       "quotes":[{"text":"Over 10 steps, 95% per step works out to about 60%.","at":"Marina Wyss"},{"text":"  "},{"at":"x"}],
       "parts":[{"label":"The loop","text":"text in, text out"},{"label":"Evals","text":"20–50 real failed tasks"},{"label":"x"}],
       "question":"Is she right that evals matter more?",
       "linked":{"label":"You wrote, Oct 27","quote":"Evals are the job.","at":"You, on a check-in"}},
      {"id":"week-0-2","type":"reflect","kind":"video","act":"ideas","title":"Code is cheap now","question":"Q?"},
      {"id":"advisor","type":"prompt","act":"writing","voice":"Roger Federer","context":"Old message.",
       "question":"Which story will you get match-ready today?",
       "thread":{"label":"Picking up from yesterday","quote":"I haven’t put all my efforts in yet.","at":"You, to David Goggins, Tue"}},
      {"id":"letter","type":"prompt","kind":"letter","act":"writing","lines":["80 days to go","Due Jan 16"],
       "question":"Tell her about your dad.","thread":{"label":"Yesterday's letter","quote":"…her father’s work ethic."},
       "from_idea":{"id":"week-0-1","title":"Make the loop you have trustworthy","kind":"video"}},
      {"id":"year-ago","type":"reflect","kind":"on_this_day","act":"writing","title":"Feeling better after a good night.",
       "body":"Flying to Denver on Thursday.","date_label":"Tue, Oct 28, 2025","question":"What did that rhythm protect?"},
      {"id":"sleep","type":"sleep","act":"body"},
      {"id":"f1","type":"decision","act":"people","title":"Douglas Fisher"},
      {"id":"close","type":"close","question":"Your one thing today",
       "options":[{"id":"ai-1","label":"Draft one interview story","front":"ai"}],
       "week_rows":[
         {"label":"Prep practice","kind":"days","done":1,"target":6,"front":"ai","front_name":"Landing the AI role",
          "days":[{"date":"2026-10-26","state":"done"},{"date":"2026-10-27","state":"ask"},{"date":"2026-10-28","state":"today"}]},
         {"label":"Outreach","kind":"pips","done":0,"target":5,"front":"ai","front_name":"Landing the AI role"},
         {"label":"Nightly stretch","kind":"days","done":0,"target":6,"front":"living-well","front_name":"Body"},
         {"label":"Morning stretch with a much longer label than fits","kind":"days","front":"living-well","front_name":"Body"},
         {"label":"Applications","kind":"pips","target":5,"front":"ai","front_name":"Landing the AI role"}]}]}
    """#

    func testLetterCarriesTheAdvisorsComment() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-10-31","kind":"morning","cards":[
          {"id":"open","type":"headline","title":"Sat, Oct 31",
           "today_one":{"label":"Draft star stories bullets","front":"ai",
                        "quote":"Done will look like having bullets for the different star stories.","at":"You, to Brené Brown, Fri"}},
          {"id":"letter","type":"prompt","kind":"letter","act":"writing","question":"Tell her about your dad.",
           "context":"Yesterday you promised her every single day. Say what that looks like on an ordinary one.",
           "context_from":"Brené Brown"},
          {"id":"advisor","type":"prompt","act":"writing","voice":"Brené Brown","context":"A story is vulnerable.","context_from":""}]}
        """#)
        let cards = Dictionary(uniqueKeysWithValues: deck.cards.map { ($0.id, $0) })
        XCTAssertEqual(cards["letter"]?.contextFrom, "Brené Brown")
        XCTAssertNil(cards["letter"]?.thread)
        XCTAssertNil(cards["advisor"]?.contextFrom, "a blank speaker is no speaker")
    }

    func testThreadCardDecodesDatedLinesAndItsSave() throws {
        let json = """
        {"id": "past", "type": "prompt", "kind": "past", "title": "Letting go of needing to impress",
         "question": "What did you stop doing?", "reason": "Looking back · A thread", "files_to": "past",
         "ref": {"topic": "thread", "subject": "impress"}, "context": "You keep returning to it.",
         "thread": {"label": "In your words", "quote": "“Then.”\\n\\n“Now.”", "at": "Sep 13, 2024, Dec 12, 2026",
                    "lines": [{"quote": "Then.", "at": "Sep 13, 2024 · Journal"}, {"quote": " ", "at": "x"},
                              {"at": "no quote"}, {"quote": "Now.", "at": "Dec 12, 2026 · Letter to her"}]},
         "saved": {"title": "Talk to Yourself Like a Buddhist", "path": "wiki/sources/a.md"}}
        """
        let card = try JSONDecoder().decode(DeckCard.self, from: Data(json.utf8))
        XCTAssertEqual(card.thread?.lines, [DeckThread.Line(quote: "Then.", at: "Sep 13, 2024 · Journal"),
                                            DeckThread.Line(quote: "Now.", at: "Dec 12, 2026 · Letter to her")],
                       "a blank or quoteless line drops alone")
        XCTAssertEqual(card.saved, DeckSaved(title: "Talk to Yourself Like a Buddhist", path: "wiki/sources/a.md"))
        XCTAssertEqual(DeckPalette.of(card).name, "Looking back")
        let plain = try JSONDecoder().decode(DeckCard.self, from: Data(#"{"id": "a", "type": "prompt", "thread": {"quote": "Hi."}}"#.utf8))
        XCTAssertEqual(plain.thread, DeckThread(label: nil, quote: "Hi.", at: nil), "a thread without lines decodes as before")
        XCTAssertNil(plain.saved)
    }

    func testJobDeckDecodesItsNewFields() throws {
        let deck = try DailyDeck.decode(Self.jobDeckJSON)
        let cards = Dictionary(uniqueKeysWithValues: deck.cards.map { ($0.id, $0) })
        let open = try XCTUnwrap(cards["open"])
        XCTAssertEqual(open.headlineTags.map(\.text), ["Check-in: Roger Federer", "NYC Marathon: Sunday · 4 days",
                                                       "She’s due Jan 16 · 80 days", "Something new"], "a tag without text drops alone")
        XCTAssertEqual(open.headlineTags.map(\.symbol), ["bubble.left", "flag", "figure.and.child.holdinghands", "smallcircle.filled.circle"])
        XCTAssertTrue(open.tags.isEmpty, "the headline's tags are not a sleep card's")
        XCTAssertNil(open.act)

        let idea = try XCTUnwrap(cards["week-0-1"])
        XCTAssertEqual(idea.act, "ideas")
        XCTAssertEqual(idea.weekQuestion, "What do I actually believe about building with AI?")
        XCTAssertEqual(idea.gist, "An agent is a simple loop.")
        XCTAssertEqual(idea.quotes, [DeckPiece.Quote(text: "Over 10 steps, 95% per step works out to about 60%.", at: "Marina Wyss")],
                       "a blank or textless quote drops")
        XCTAssertEqual(idea.parts.map(\.label), ["The loop", "Evals"], "a part without text drops")
        XCTAssertEqual(DeckPalette.of(idea).name, "Video")
        XCTAssertEqual(idea.linked, DeckThread(label: "You wrote, Oct 27", quote: "Evals are the job.", at: "You, on a check-in"))
        XCTAssertNil(cards["week-0-2"]?.linked)
        XCTAssertEqual(cards["letter"]?.fromIdea,
                       DeckFromIdea(id: "week-0-1", title: "Make the loop you have trustworthy", kind: "video"))
        XCTAssertNil(cards["advisor"]?.fromIdea)
        XCTAssertEqual(DeckPalette.of(try XCTUnwrap(cards["ask"])).colors, HermexPaper.prep, "the job search wears Prep's paper")

        let advisor = try XCTUnwrap(cards["advisor"])
        XCTAssertEqual(advisor.thread, DeckThread(label: "Picking up from yesterday", quote: "I haven’t put all my efforts in yet.",
                                                  at: "You, to David Goggins, Tue"))
        XCTAssertNil(cards["letter"]?.thread?.at)
        XCTAssertEqual(cards["year-ago"]?.dateLabel, "Tue, Oct 28, 2025")

        let close = try XCTUnwrap(cards["close"])
        XCTAssertEqual(close.weekRows.map(\.front), ["ai", "ai", "living-well", "living-well", "ai"])
        XCTAssertEqual(close.weekRows.first?.frontName, "Landing the AI role")
    }

    func testJobDeckGroupsTheOpenerByAct() throws {
        let deck = try DailyDeck.decode(Self.jobDeckJSON)
        let pages = DeckPage.pages(for: deck.cards)
        XCTAssertTrue(DeckAct.isByJob(pages))
        let acts = DeckCardView.acts(pages)
        XCTAssertEqual(acts.map(\.name), ["Today", "Ideas", "Writing", "People"], "the body cards list under Today")
        XCTAssertEqual(acts.map { $0.pages.map(\.id) },
                       [["ask", "sleep"], ["week-0-1", "week-0-2"], ["advisor", "letter", "year-ago"], ["followups-f1"]])
        XCTAssertTrue(acts.allSatisfy { $0.divider == nil }, "a deck by job has no front groups")
        XCTAssertEqual(DeckAheadRow.title(pages.first { $0.id == "year-ago" }!), "Tue, Oct 28, 2025", "a year-ago row names its day")

        // An act with no cards is left out, in the fixed order whatever order the cards ship in.
        let shuffled = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[{"id":"open","type":"headline"},
          {"id":"s","type":"sleep","act":"body"},{"id":"i","type":"reflect","act":"ideas"},{"id":"x","type":"reflect","act":"later"},
          {"id":"n","type":"reflect"},{"id":"close","type":"close"}]}
        """#)
        let shuffledActs = DeckCardView.acts(DeckPage.pages(for: shuffled.cards))
        XCTAssertEqual(shuffledActs.map(\.name), ["Today", "Ideas", "Later"])
        XCTAssertEqual(shuffledActs.map { $0.pages.map(\.id) }, [["s", "n"], ["i"], ["x"]])
        XCTAssertFalse(DeckAct.isByJob(DeckPage.pages(for: try DailyDeck.decode(Self.deckJSON).cards)), "an older deck isn't by job")
    }

    func testJobCardKindLabels() throws {
        let deck = try DailyDeck.decode(Self.jobDeckJSON)
        let cards = Dictionary(uniqueKeysWithValues: deck.cards.map { ($0.id, $0) })
        let label = { (id: String) -> String in
            let card = cards[id]!
            return card.kindLabel(DeckPalette.of(card), advisor: deck.advisor)
        }
        XCTAssertEqual(label("advisor"), "Check-in · Roger Federer")
        XCTAssertEqual(label("letter"), "Letter to her · 80 days to go")
        XCTAssertEqual(label("year-ago"), "A year ago · Tue, Oct 28, 2025")
        XCTAssertEqual(DeckCard.quoted("words"), "“words”")
        XCTAssertEqual(DeckCard.quoted("“words”"), "“words”", "words already in quotes aren't quoted twice")
    }

    /// The close's grid: the day and count columns are fixed, so a label of any length leaves every dot under its letter.
    func testCloseGridKeepsDotsInFixedColumns() throws {
        let deck = try DailyDeck.decode(Self.jobDeckJSON)
        let rows = try XCTUnwrap(deck.cards.last).weekRows
        XCTAssertEqual(DeckWeekGridLayout.dayColumn, DeckDots.column)
        XCTAssertGreaterThan(DeckWeekGridLayout.dayColumn, DeckDots.dot)
        XCTAssertEqual(DeckWeekGridLayout.trailingWidth, DeckWeekGridLayout.dayColumn * 7,
                       "the count sits under the label, so only the day columns are fixed")
        // Every row of a card is the same width; where a dot sits depends on that and the day alone.
        for day in 0..<7 {
            XCTAssertEqual(DeckWeekGridLayout.dotCenter(day: day, rowWidth: 342),
                           342 - DeckWeekGridLayout.trailingWidth + DeckDots.column * (CGFloat(day) + 0.5))
        }
        XCTAssertEqual(DeckWeekGridLayout.dotCenter(day: 6, rowWidth: 342) + DeckDots.column / 2, 342)

        let days = DeckWeekGridLayout.groups(rows, kind: .days)
        XCTAssertEqual(days.map(\.name), ["Landing the AI role", "Body"])
        XCTAssertEqual(days.map { $0.rows.map(\.label) },
                       [["Prep practice"], ["Nightly stretch", "Morning stretch with a much longer label than fits"]])
        let counts = DeckWeekGridLayout.groups(rows, kind: .pips)
        XCTAssertEqual(counts.map(\.name), ["Landing the AI role"])
        XCTAssertEqual(counts.first?.rows.map(\.label), ["Outreach", "Applications"], "counts sit apart, not under the day letters")

        XCTAssertEqual(DeckWeekGridLayout.pipColumn(pips: 5, addsOne: true), DeckDots.column)
        XCTAssertEqual(DeckWeekGridLayout.pipColumn(pips: 13, addsOne: true), DeckDots.column / 2,
                       "a long count shares the day columns' width instead of pushing the count column")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        XCTAssertEqual(DeckWeekGridLayout.weekdayIndex(of: "2026-10-28", calendar: calendar), 2, "Wednesday")
        XCTAssertEqual(DeckWeekGridLayout.weekdayIndex(of: "2026-11-01", calendar: calendar), 6, "Sunday")
        XCTAssertNil(DeckWeekGridLayout.weekdayIndex(of: "d", calendar: calendar))
    }

    private static let weekDeckJSON = #"""
    {"date":"2026-10-04","kind":"morning","cards":[
      {"id":"open","type":"headline","title":"Today"},
      {"id":"t1","type":"prompt","question":"Today?"},
      {"id":"week","type":"section","title":"Q0?","question":"Q0?","alt_questions":["Q1?","Q2?"],
       "lines":["This week · AI"],"week":{"area":"ai","question":"Q0?","monday":"2026-10-26","variant":0,"questions":["Q0?","Q1?","Q2?"]}},
      {"id":"week-0-1","type":"reflect","kind":"journal","week":{"area":"ai","question":"Q0?","monday":"2026-10-26","variant":0}},
      {"id":"week-0-2","type":"reflect","kind":"crm","week":{"area":"ai","question":"Q0?","monday":"2026-10-26","variant":0}},
      {"id":"week-1-1","type":"reflect","kind":"journal","week":{"area":"ai","question":"Q1?","monday":"2026-10-26","variant":1}},
      {"id":"week-2-1","type":"reflect","kind":"journal","week":{"area":"ai","question":"Q2?","monday":"2026-10-26","variant":2}},
      {"id":"close","type":"close"}]}
    """#

    func testWeekSourceCardsDecodeTheirVariant() throws {
        let deck = try DailyDeck.decode(Self.weekDeckJSON)
        XCTAssertEqual(deck.cards.map(\.weekVariant), [nil, nil, 0, 0, 0, 1, 2, nil])
        XCTAssertEqual(deck.cards[2].altQuestions, ["Q1?", "Q2?"])
    }

    @MainActor
    func testNewQuestionStepsTheWeekVariantAndSwapsTheSourceCards() async throws {
        let viewModel = try await loadedViewModel(Self.weekDeckJSON)
        let section = try XCTUnwrap(viewModel.cards.first { $0.type == .section })
        let ids = { viewModel.visiblePages.map(\.id) }
        XCTAssertEqual(viewModel.weekVariant, 0)
        XCTAssertEqual(ids(), ["open", "t1", "week", "week-0-1", "week-0-2", "close"])

        viewModel.index = 2
        viewModel.regenerateQuestion(for: section)
        XCTAssertEqual(viewModel.weekVariant, 1)
        XCTAssertEqual(viewModel.question(for: section), "Q1?")
        XCTAssertEqual(ids(), ["open", "t1", "week", "week-1-1", "close"])
        XCTAssertEqual(viewModel.currentPage?.id, "week", "the divider stays on screen")
        let acts = DeckCardView.acts(viewModel.visiblePages)
        XCTAssertEqual(acts.last?.pages.map(\.id), ["week-1-1"], "the opener lists the shown question's cards")
        XCTAssertEqual(acts.first?.pages.map(\.id), ["t1"])

        viewModel.regenerateQuestion(for: section)
        XCTAssertEqual(viewModel.weekVariant, 2)
        XCTAssertEqual(ids(), ["open", "t1", "week", "week-2-1", "close"])
        viewModel.regenerateQuestion(for: section)
        XCTAssertEqual(viewModel.weekVariant, 0, "wraps back to the first question")
        XCTAssertEqual(ids(), ["open", "t1", "week", "week-0-1", "week-0-2", "close"])
        XCTAssertNil(viewModel.answer(for: section))
    }

    @MainActor
    func testWeekSectionAnswerIsFiledWithoutCountingAsAnAnsweredCard() async throws {
        let viewModel = try await loadedViewModel(Self.weekDeckJSON)
        let section = try XCTUnwrap(viewModel.cards.first { $0.type == .section })
        viewModel.regenerateQuestion(for: section)
        viewModel.setNote("  Too abstract.  ", for: section)
        XCTAssertEqual(viewModel.answeredCount, 0, "the divider is not an answered card")
        XCTAssertTrue(viewModel.hasChanges)

        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertEqual(payload.answers.map(\.card), ["week"])
        XCTAssertEqual(payload.answers.first?.question, "Q1?")
        XCTAssertEqual(payload.answers.first?.text, "Too abstract.")

        viewModel.setNote("   ", for: section)
        let blank = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertNil(blank.answers.first?.text, "a blank note files as none")
        XCTAssertEqual(blank.answers.first?.question, "Q1?")
        viewModel.setNote("", for: section)
        XCTAssertNil(viewModel.answer(for: section)?.text, "an emptied field clears it")
        viewModel.regenerateQuestion(for: section)
        viewModel.regenerateQuestion(for: section)
        XCTAssertNil(viewModel.answer(for: section))
    }

    @MainActor
    func testWeekNoteKeepsALeadingSpaceWhileTypingAndFilesTrimmed() async throws {
        let viewModel = try await loadedViewModel(Self.weekDeckJSON)
        let section = try XCTUnwrap(viewModel.cards.first { $0.type == .section })
        viewModel.setNote(" ", for: section)
        XCTAssertEqual(viewModel.answer(for: section)?.text, " ", "the space typed first stays in the field")
        let blank = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertTrue(blank.answers.isEmpty)

        viewModel.setNote(" Too abstract ", for: section)
        XCTAssertEqual(viewModel.answer(for: section)?.text, " Too abstract ")
        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertEqual(payload.answers.map(\.card), ["week"])
        XCTAssertEqual(payload.answers.first?.text, "Too abstract")
    }

    func testDividerSecondLineFollowsTheShownQuestion() {
        let lines = ["This week · AI", "Day 3 · 2 answers so far"]
        XCTAssertEqual(DailyDeckViewModel.sectionLines(lines, variant: 0, hasSources: true, date: "2026-10-28"), lines,
                       "the original question keeps the vault's line")
        XCTAssertEqual(DailyDeckViewModel.sectionLines(lines, variant: 1, hasSources: true, date: "2026-10-28"),
                       ["This week · AI", "Day 3"], "the answer count is the original question's")
        XCTAssertEqual(DailyDeckViewModel.sectionLines(lines, variant: 2, hasSources: false, date: "2026-10-28"),
                       ["This week · AI", "No sources fit today"])
        let none = ["This week · AI", "No sources fit today"]
        XCTAssertEqual(DailyDeckViewModel.sectionLines(none, variant: 0, hasSources: false, date: "2026-10-28"), none)
        XCTAssertEqual(DailyDeckViewModel.sectionLines(none, variant: 1, hasSources: true, date: "2026-10-28"),
                       ["This week · AI", "Day 3"], "a Wednesday, counted from the deck's date")
        XCTAssertEqual(DailyDeckViewModel.sectionLines(none, variant: 1, hasSources: true, date: "2026-11-01"),
                       ["This week · AI", "Day 7"])
        XCTAssertEqual(DailyDeckViewModel.sectionLines(none, variant: 1, hasSources: true, date: "bad"), ["This week · AI"])
        XCTAssertEqual(DailyDeckViewModel.sectionLines(["This week · AI"], variant: 1, hasSources: false, date: "2026-10-28"),
                       ["This week · AI"])
    }

    @MainActor
    func testDividerLinesSwapWithTheQuestion() async throws {
        let json = Self.weekDeckJSON
            .replacingOccurrences(of: #""lines":["This week · AI"]"#, with: #""lines":["This week · AI","Day 1 · 1 answer so far"]"#)
            .replacingOccurrences(of: #","alt_questions":["Q1?","Q2?"]"#, with: #","alt_questions":["Q1?","Q2?","Q3?"]"#)
        let viewModel = try await loadedViewModel(json)
        let section = try XCTUnwrap(viewModel.cards.first { $0.type == .section })
        XCTAssertEqual(viewModel.sectionLines(for: section), ["This week · AI", "Day 1 · 1 answer so far"])
        viewModel.regenerateQuestion(for: section)
        XCTAssertEqual(viewModel.sectionLines(for: section), ["This week · AI", "Day 1"])
        viewModel.regenerateQuestion(for: section)
        viewModel.regenerateQuestion(for: section)
        XCTAssertEqual(viewModel.question(for: section), "Q3?")
        XCTAssertEqual(viewModel.sectionLines(for: section), ["This week · AI", "No sources fit today"],
                       "Q3? has no source cards")
        viewModel.regenerateQuestion(for: section)
        XCTAssertEqual(viewModel.sectionLines(for: section), ["This week · AI", "Day 1 · 1 answer so far"])
    }

    @MainActor
    func testWeekNoteAloneIsFiled() async throws {
        let viewModel = try await loadedViewModel(Self.weekDeckJSON)
        let section = try XCTUnwrap(viewModel.cards.first { $0.type == .section })
        viewModel.setNote("Keep this one.", for: section)
        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertEqual(payload.answers.map(\.card), ["week"])
        XCTAssertNil(payload.answers.first?.question)
        XCTAssertEqual(viewModel.answeredCount, 0)
    }

    /// Pausing pages about her while the deck is open: hers go, the card on screen stays, and what he answered is kept.
    @MainActor
    func testPausingPagesAboutHerKeepsHisPlaceAndHisAnswers() async throws {
        let viewModel = try await loadedViewModel(#"""
        {"date":"2026-10-04","kind":"morning","cards":[
          {"id":"dad","type":"front","front":"fatherhood"},{"id":"her","type":"prompt","kind":"letter","question":"What waits?"},
          {"id":"goal","type":"goal","front":"fatherhood","title":"Read to her"},{"id":"a","type":"reflect"},{"id":"b","type":"reflect"}]}
        """#)
        let letter = try XCTUnwrap(viewModel.cards.first { $0.id == "her" })
        viewModel.setNote("The first snow.", for: letter)
        let all = viewModel.visiblePages.map(\.id)
        XCTAssertTrue(all.contains("goal"))
        viewModel.index = try XCTUnwrap(all.firstIndex(of: "a"))
        viewModel.pauseHer(true)
        XCTAssertEqual(viewModel.visiblePages.map(\.id), all.filter { !["dad", "her", "goal"].contains($0) })
        XCTAssertEqual(viewModel.currentPage?.id, "a")
        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertEqual(payload.answers.map(\.card), ["her"])

        viewModel.pauseHer(false)
        XCTAssertEqual(viewModel.visiblePages.map(\.id), all)
        XCTAssertEqual(viewModel.currentPage?.id, "a")
        viewModel.index = try XCTUnwrap(all.firstIndex(of: "her"))
        viewModel.pauseHer(true)
        XCTAssertEqual(viewModel.currentPage?.id, "a", "the next card takes its place")
    }

    @MainActor
    func testDeckWithoutWeekVariantsIsUnchanged() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        XCTAssertEqual(viewModel.weekVariant, 0)
        XCTAssertEqual(viewModel.visiblePages.count, 4)
        // A section with no alternatives and week cards with no variant stay as they were.
        let plain = try await loadedViewModel(#"""
        {"date":"2026-10-04","kind":"morning","cards":[{"id":"week","type":"section","title":"Q"},{"id":"w1","type":"reflect"}]}
        """#)
        XCTAssertEqual(plain.visiblePages.map(\.id), ["week", "w1"])
        // Week cards in a deck with no divider are all shown.
        let noDivider = try await loadedViewModel(#"""
        {"date":"2026-10-04","kind":"morning","cards":[
          {"id":"a","type":"reflect","week":{"variant":0}},{"id":"b","type":"reflect","week":{"variant":1}}]}
        """#)
        XCTAssertEqual(noDivider.visiblePages.map(\.id), ["a", "b"])
    }

    func testViewTakeDecisionKeepsEntriesContextAndTextActions() throws {
        let card = try XCTUnwrap(DailyDeck.decode(#"""
        {"date":"2026-11-29","kind":"weekly","cards":[
          {"id":"view-take","type":"decision","kind":"view_take","title":"What does being a father ask of you?",
           "lines":["This week · Being a father"],
           "entries":[{"label":"Tue · Dr K","text":"Be present."},{"label":"Thu · Notes","text":"Slow down."}],
           "body":"Four answers.","context":"Last time (Oct 31): “Work hard on things you chose.”",
           "question":"Your take, in a sentence",
           "actions":[{"id":"open","label":"Still open","input":"text"},{"id":"settled","label":"Settled","input":"text"}],
           "week":{"area":"fatherhood","question":"Q","monday":"2026-11-23"}}]}
        """#).cards.first)
        XCTAssertEqual(card.type, .decision)
        XCTAssertEqual(card.lines, ["This week · Being a father"])
        XCTAssertEqual(card.entries.map(\.label), ["Tue · Dr K", "Thu · Notes"])
        XCTAssertEqual(card.context, "Last time (Oct 31): “Work hard on things you chose.”")
        XCTAssertEqual(card.question, "Your take, in a sentence")
        XCTAssertEqual(card.actions.map(\.label), ["Still open", "Settled"])
        XCTAssertTrue(card.actions.allSatisfy(\.takesText))
        XCTAssertEqual(card.answerPrompt(chosen: "settled"), "Your take, in a sentence")
        XCTAssertEqual(card.answerPrompt(chosen: "edit"), "Your version")
        let plain = try XCTUnwrap(DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"f","type":"decision"}]}"#).cards.first)
        XCTAssertEqual(plain.answerPrompt(chosen: "answer"), "Your answer")
    }

    func testWeekSourceKindsWearExistingPapers() throws {
        func palette(_ kind: String) throws -> DeckPalette {
            DeckPalette.of(try XCTUnwrap(DailyDeck.decode(
                #"{"date":"d","kind":"morning","cards":[{"id":"x","type":"reflect","kind":"\#(kind)","title":"T"}]}"#).cards.first))
        }
        let journal = try palette("journal")
        XCTAssertEqual(journal, DeckPalette.journal)
        XCTAssertEqual(journal.name, "Your journal", "a week's journal entry is not the year-ago card")
        XCTAssertEqual(journal.colors, HermexPaper.knowledge)
        let yearAgo = try palette("on_this_day")
        XCTAssertEqual(yearAgo.name, "A year ago")
        XCTAssertEqual(yearAgo.colors, journal.colors, "same journal paper")
        let crm = try palette("crm")
        XCTAssertEqual(crm, DeckPalette.people)
        XCTAssertNotEqual(crm.name, DeckPalette.followUps.name, "a person's card is not the follow-ups page")
        XCTAssertEqual(crm.colors, BrainModuleID.people.paper, "a person wears the People pages' paper")
        let email = try palette("email")
        XCTAssertEqual(email, DeckPalette.plain)
        XCTAssertEqual(email.colors, try palette("nonsense").colors, "email reads like the inbox item card: the plain paper")
    }

    func testJournalWeekCardsLeadInTheSerifLikeTheYearAgoCard() throws {
        let cards = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[{"id":"j","type":"reflect","kind":"journal"},
          {"id":"y","type":"reflect","kind":"on_this_day"},{"id":"w","type":"reflect","kind":"wiki"}]}
        """#).cards
        let lead = "Read to her for an hour."
        XCTAssertEqual(DeckCardText.leadFont(for: cards[0], lead: lead), DeckCardText.leadFont(for: cards[1], lead: lead))
        XCTAssertNotEqual(DeckCardText.leadFont(for: cards[0], lead: lead), DeckCardText.leadFont(for: cards[2], lead: lead))
    }

    func testTheSundayQuestionIsItsOwnPageNotAFollowUp() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-11-01","kind":"weekly","cards":[
          {"id":"headline","type":"headline","title":"Week of Oct 26"},
          {"id":"view-take","type":"decision","kind":"view_take","title":"Is the model the product?",
           "lines":["This week · AI & the industry"],
           "entries":[{"label":"Wed · Dr K","text":"Maybe."}],"body":"Wed · Dr K: Maybe.",
           "actions":[{"id":"open","label":"Still open","input":"text"},{"id":"settled","label":"Settled","input":"text"}]},
          {"id":"view-next","type":"prompt","question":"A new question?"},
          {"id":"close","type":"close"}]}
        """#)
        let pages = DeckPage.pages(for: deck.cards)
        XCTAssertEqual(pages.map(\.id), ["headline", "view-take", "view-next", "close"], "no follow-ups page")
        guard case .card(let take) = pages[1] else { return XCTFail("Expected the question's own page") }
        XCTAssertTrue(take.isViewTake)
        XCTAssertFalse(take.isFollowUp)
        XCTAssertTrue(pages[1].answersInPlace, "its answer box needs the keyboard inset")
        XCTAssertEqual(DeckAheadRow.title(pages[1]), "Is the model the product?")
        let palette = DeckPalette.of(pages[1])
        XCTAssertEqual(palette, DeckPalette.weekQuestion)
        XCTAssertEqual(palette.name, "This week's question")
        XCTAssertNotEqual(palette.name, DeckPalette.followUps.name)
        XCTAssertNil(take.decisionBody, "the entries are drawn; their plain copy is not shown again")
        let empty = try XCTUnwrap(DailyDeck.decode(#"""
        {"date":"d","kind":"weekly","cards":[{"id":"view-take","type":"decision","kind":"view_take","title":"Q",
          "body":"No answers this week."}]}
        """#).cards.first)
        XCTAssertEqual(empty.decisionBody, "No answers this week.")
    }

    func testTheSundayQuestionKeepsItsOwnPageInAV2WeeklyReview() throws {
        let deck = try DailyDeck.decode(#"""
        {"version":2,"date":"2026-11-01","kind":"weekly","cards":[
          {"id":"cover","type":"cover","title":"The week you tapered"},
          {"id":"story","type":"story","chapter":"remember","draft":"You tapered."},
          {"id":"view-take","type":"decision","kind":"view_take","chapter":"steer","title":"Is the model the product?",
           "actions":[{"id":"open","label":"Still open","input":"text"},{"id":"settled","label":"Settled","input":"text"}]},
          {"id":"view-steer","type":"prompt","chapter":"steer","question":"Keep the question or change it?","files_to":"steer"},
          {"id":"close","type":"close","title":"Seal the week"}]}
        """#)
        let pages = DeckPage.pages(for: deck.cards)
        XCTAssertEqual(pages.map(\.id), ["cover", "story", "view-take", "view-steer", "close"], "no follow-ups page")
        XCTAssertEqual(DeckAheadRow.title(pages[2]), "Is the model the product?")
        let take = DeckPalette.of(pages[2], inV2Weekly: true)
        XCTAssertEqual(take, DeckPalette.weekQuestion, "the week's paper doesn't take over the question's page")
        XCTAssertEqual(take.name, "This week's question")
        XCTAssertTrue(pages[2].answersInPlace)
        XCTAssertEqual(DeckPalette.of(pages[3], inV2Weekly: true), DeckPalette.week, "a chaptered prompt wears the week's paper")
        XCTAssertEqual(DeckPalette.of(pages[4], inV2Weekly: true), DeckPalette.week)
    }

    func testFollowUpsStillGatherBesideTheSundayQuestion() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"weekly","cards":[{"id":"f1","type":"decision","title":"Sam"},
          {"id":"view-take","type":"decision","kind":"view_take","title":"Q"},{"id":"f2","type":"decision","title":"Pat"}]}
        """#)
        let pages = DeckPage.pages(for: deck.cards)
        XCTAssertEqual(pages.map(\.id), ["followups-f1", "view-take"])
        guard case .followUps(let cards) = pages[0] else { return XCTFail("Expected follow-ups") }
        XCTAssertEqual(cards.map(\.id), ["f1", "f2"])
        XCTAssertEqual(DeckAheadRow.title(pages[0]), "2 follow-ups")
        XCTAssertEqual(cards[0].decisionBody, nil)
    }

    func testABirthdayHasItsOwnPageAndNamesThePerson() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[{"id":"birthday-linda-chen","type":"decision","title":"Linda turns 31 today"},
          {"id":"a","type":"prompt"},{"id":"followup-2","type":"decision","title":"Brian McGovern"}]}
        """#)
        let pages = DeckPage.pages(for: deck.cards)
        XCTAssertEqual(pages.map(\.id), ["followups-birthday-linda-chen", "a", "followups-followup-2"])
        XCTAssertEqual(DeckAheadRow.title(pages[0]), "Linda turns 31 today")
        XCTAssertEqual(DeckAheadRow.title(pages[2]), "Brian McGovern", "one follow-up is named, not counted")
        XCTAssertTrue(pages[0].answersInPlace)
    }

    func testWritingCardsOfferAQuestionSwapFromTheSwipeUp() throws {
        let cards = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"idea","type":"reflect","question":"Q?","gist":"Saying it back lets them correct you.","alt_questions":["R?"]},
          {"id":"past","type":"prompt","question":"Q?","context":"Q?"},
          {"id":"plain","type":"item","title":"No question"},
          {"id":"zh","type":"prompt","kind":"mandarin","question":"Q?"},
          {"id":"sleep","type":"sleep","question":"How did you sleep?"},
          {"id":"pattern-1","type":"month_question","question":"Q?","alt_questions":["R?"]},
          {"id":"proud","type":"month_question","question":"Q?"}]}
        """#).cards
        XCTAssertEqual(cards.filter(\.takesQuestionSwap).map(\.id), ["idea", "past", "pattern-1"])
        XCTAssertEqual(cards[0].writingCue(under: "Q?")?.text, "Saying it back lets them correct you.")
        XCTAssertNil(cards[1].writingCue(under: "Q?"), "a cue never repeats the question")
        let quote = try XCTUnwrap(DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[{"id":"q","type":"reflect","kind":"book","body":"Habit is a flywheel. It keeps us."}]}
        """#).cards.first)
        XCTAssertNil(quote.writingCue(under: "“Habit is a flywheel. It keeps us.”"), "nor the words that lead the sheet")
        XCTAssertEqual(quote.writingCue(under: "Q?")?.isSavedWords, true)
    }

    func testAThreadCardsSavedChipOpensItsPage() throws {
        let card = try XCTUnwrap(DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[{"id":"t","type":"prompt","saved":{"title":"Deep work","path":"wiki/focus.md"}}]}
        """#).cards.first)
        XCTAssertEqual(card.saved?.route, .page(.wiki, "wiki/focus.md"))
        XCTAssertNil(DeckSaved(title: "Old").route)
    }

    func testFollowUpsShareOnePageWhereTheFirstOneSat() throws {
        let deck = try DailyDeck.decode(Self.deckJSON)
        let extra = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"a","type":"prompt"},{"id":"f1","type":"decision"},{"id":"b","type":"reflect"},{"id":"f2","type":"decision"},{"id":"close","type":"close"}]}"#)
        XCTAssertEqual(DeckPage.pages(for: extra.cards).map(\.id), ["a", "followups-f1", "b", "close"])
        guard case .followUps(let cards) = DeckPage.pages(for: extra.cards)[1] else { return XCTFail("Expected follow-ups") }
        XCTAssertEqual(cards.map(\.id), ["f1", "f2"])
        XCTAssertEqual(DeckPage.pages(for: deck.cards).count, deck.cards.count)
    }

    @MainActor
    func testFilingSendsOneMessageInAFreshSessionAndClearsTheDraft() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        let opened = await viewModel.file()

        XCTAssertEqual(client.fileRequests.count, 1, "the server filer is tried first")
        XCTAssertEqual(opened, .openSession("new-2"), "Filing gets its own session, not the one that read the deck")
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertTrue(viewModel.isFiled, "the filed deck stays open to reread")
        XCTAssertEqual(client.sent.map(\.sessionID), ["new-2"])
        XCTAssertEqual(store.session(for: server, date: "2026-10-04"), "new-2")
        XCTAssertEqual(viewModel.sessionID, "new-2")
        XCTAssertEqual(client.sent.first?.workspace, "/vault")
        XCTAssertTrue(client.sent.first?.message.contains("\"text\" : \"Ship it.\"") == true)
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning"), [:])
    }

    @MainActor
    func testFailedFilingKeepsTheAnswersAndReportsTheError() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.sendError = APIError.http(statusCode: 500, body: nil)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        let opened = await viewModel.file()

        XCTAssertNil(opened)
        XCTAssertEqual(viewModel.state, .ready)
        guard case .failed = viewModel.filing else { return XCTFail("Expected a failed filing") }
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")["advisor"]?.text, "Ship it.")
    }

    @MainActor
    func testServerFilerFilesWithoutAChatAndShowsItsReport() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .success(BriefFileResponse(
            ok: true, summary: " Filed 1 answer to the journal. ",
            ran: [.init(step: "journal", ok: true), .init(step: "goals", ok: false, error: "goals/ missing")],
            agentSteps: ["  "]))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        let result = await viewModel.file()

        XCTAssertEqual(result, .filed)
        XCTAssertEqual(client.createdWorkspaces, ["/vault"], "only the reading session; filing opens no chat")
        XCTAssertTrue(client.sent.isEmpty)
        let request = try XCTUnwrap(client.fileRequests.first)
        XCTAssertEqual(request.date, "2026-10-04")
        XCTAssertEqual(request.kind, "morning")
        XCTAssertEqual(request.answers.answers.map(\.text), ["Ship it."])
        XCTAssertTrue(viewModel.isFiled)
        XCTAssertFalse(viewModel.hasChanges)
        XCTAssertEqual(viewModel.filing, .idle)
        XCTAssertEqual(viewModel.filedNote, DailyDeckFiledNote(summary: "Filed 1 answer to the journal.", failures: ["goals: goals/ missing"]))
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning"), [:])
    }

    @MainActor
    func testServerFilerWithAgentStepsOpensASessionForTheFollowUpsOnly() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .success(BriefFileResponse(ok: true, summary: "Filed.", agentSteps: ["Install the plugin", "Email Sam"]))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        let result = await viewModel.file()

        XCTAssertEqual(result, .openSession("new-2"))
        XCTAssertEqual(client.sent.map(\.sessionID), ["new-2"])
        XCTAssertEqual(client.sent.first?.message, """
        Finish filing the 2026-10-04 morning brief. Its answers are already filed. Do these follow-up steps in order, per followups/AGENTS.md:
        - Install the plugin
        - Email Sam
        """)
        XCTAssertTrue(viewModel.isFiled)
        XCTAssertEqual(store.session(for: server, date: "2026-10-04"), "new-2")
    }

    @MainActor
    func testServerFilerErrorFailsWithoutFallingBackToTheAgent() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .failure(BriefFileError(message: "Filing failed: bad kind"))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        let result = await viewModel.file()

        XCTAssertNil(result)
        XCTAssertEqual(viewModel.filing, .failed("Filing failed: bad kind"))
        XCTAssertTrue(client.sent.isEmpty, "no second filing through the agent")
        XCTAssertEqual(client.createdWorkspaces, ["/vault"])
        XCTAssertFalse(viewModel.isFiled)
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")["advisor"]?.text, "Ship it.")
    }

    @MainActor
    func testServerFilerReportingNotOKFails() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .success(BriefFileResponse(ok: false, error: "journal locked"))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        let result = await viewModel.file()

        XCTAssertNil(result)
        XCTAssertEqual(viewModel.filing, .failed("journal locked"))
        XCTAssertTrue(client.sent.isEmpty)
        XCTAssertFalse(viewModel.isFiled)
    }

    /// Holds the next filing at the server until `release` is called; `reached` is fulfilled once it gets there.
    private func holdFiling(_ client: ScriptedDailyDeckClient) -> (reached: XCTestExpectation, release: () -> Void) {
        let reached = expectation(description: "filing reached the server")
        let (gate, open) = AsyncStream<Void>.makeStream()
        client.fileGate = {
            reached.fulfill()
            for await _ in gate { break }
        }
        return (reached, { open.finish() })
    }

    @MainActor
    func testTextTypedWhileFilingStaysUnsent() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .success(BriefFileResponse(ok: true, summary: "Filed."))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let advisor = viewModel.cards[1]
        viewModel.setText("Ship it.", for: advisor)
        let (reached, release) = holdFiling(client)

        let filing = Task { await viewModel.file() }
        await fulfillment(of: [reached], timeout: 5)
        viewModel.setText("Ship it today.", for: advisor)
        release()
        let result = await filing.value

        XCTAssertEqual(result, .filed)
        XCTAssertEqual(client.fileRequests.first?.answers.answers.map(\.text), ["Ship it."])
        XCTAssertEqual(viewModel.filedAnswers?["advisor"]?.text, "Ship it.", "only what was sent is filed")
        XCTAssertTrue(viewModel.hasChanges, "the later edit still needs filing")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")["advisor"]?.text, "Ship it today.")
    }

    @MainActor
    func testOpeningAnotherDayWhileFilingLeavesThatDayAlone() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-03.morning.json", "2026-10-04.morning.json"], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])
        store.setAnswers(["book": DeckAnswer(card: "book", text: "Yesterday's draft.")], for: server, date: "2026-10-03", kind: "morning")
        let (reached, release) = holdFiling(client)

        let filing = Task { await viewModel.file() }
        await fulfillment(of: [reached], timeout: 5)
        await viewModel.show(date: "2026-10-03")
        release()
        let result = await filing.value

        XCTAssertEqual(result, .openSession("new-2"))
        XCTAssertEqual(client.renamed.last?.1, DailyDeckViewModel.sessionTitle(for: "2026-10-04"), "the session is named for the filed day")
        XCTAssertEqual(viewModel.date, "2026-10-03")
        XCTAssertFalse(viewModel.isFiled, "the day on screen was not filed")
        XCTAssertEqual(viewModel.answer(for: viewModel.cards[4])?.text, "Yesterday's draft.")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-03", kind: "morning")["book"]?.text, "Yesterday's draft.")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning"), [:], "the filed day's draft is cleared")
        XCTAssertEqual(viewModel.filing, .idle)
    }

    @MainActor
    func testReturningOnANewDayMovesTodaysBriefForward() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-05.morning.json"], deck: Self.deckJSON)
        let clock = TestDeckClock(morning)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock.now })
        await viewModel.load()
        let reads = client.readPaths.count

        await viewModel.refreshDay()
        XCTAssertEqual(client.readPaths.count, reads, "same day: nothing reloads")

        clock.now = morning.addingTimeInterval(24 * 60 * 60)
        await viewModel.refreshDay()

        XCTAssertEqual(viewModel.today, "2026-10-05")
        XCTAssertEqual(viewModel.date, "2026-10-05")
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(client.readPaths.last, "briefs/2026-10-05.morning.json")
    }

    @MainActor
    func testReturningOnANewDayKeepsAPastDayTheUserOpened() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-03.morning.json", "2026-10-04.morning.json"], deck: Self.deckJSON)
        let clock = TestDeckClock(morning)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock.now })
        await viewModel.load()
        await viewModel.show(date: "2026-10-03")
        let reads = client.readPaths.count

        clock.now = morning.addingTimeInterval(24 * 60 * 60)
        await viewModel.refreshDay()

        XCTAssertEqual(viewModel.today, "2026-10-05")
        XCTAssertEqual(viewModel.date, "2026-10-03")
        XCTAssertEqual(client.readPaths.count, reads)
    }

    func testOneMalformedCardActionOrAnswerDropsOnlyItself() throws {
        let deck = try DailyDeck.decode("""
        {"date": "d", "kind": "morning", "cards": [
          {"id": "a", "type": "prompt"},
          {"type": "item", "title": "no id"},
          "not a card",
          {"id": "f", "type": "decision", "actions": [
            {"id": "answer", "label": "Answer", "input": "text"}, {"label": "no id"}, {"id": "skip", "label": "Skip"}]},
          {"id": "close", "type": "close"}
        ]}
        """)
        XCTAssertEqual(deck.cards.map(\.id), ["a", "f", "close"])
        XCTAssertEqual(deck.cards[1].actions.map(\.id), ["answer", "skip"])

        let answers = DeckAnswersFile.decodeAnswers("""
        {"version": 1, "answers": [
          {"card": "a", "text": "Ship it."},
          {"card": "b", "feedback": {"verdict": "meh"}},
          {"text": "no card"},
          {"card": "c", "feedback": {"verdict": "less"}}
        ]}
        """)
        XCTAssertEqual(answers.keys.sorted(), ["a", "c"])
        XCTAssertEqual(answers["a"]?.text, "Ship it.")
        XCTAssertEqual(answers["c"]?.feedback, DeckFeedback(verdict: .less), "missing reasons read as none")
    }

    func testBriefFileRequestCarriesTheAnswersPayloadInSnakeCase() throws {
        let deck = try DailyDeck.decode(Self.deckJSON)
        let payload = DeckAnswersPayload(deck: deck, answers: ["advisor": DeckAnswer(card: "advisor", text: "Ship it.")], completedAt: morning)
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let data = try encoder.encode(BriefFileRequest(date: payload.date, kind: payload.kind, answers: payload))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["date"] as? String, "2026-10-04")
        XCTAssertEqual(object["kind"] as? String, "morning")
        let answers = try XCTUnwrap(object["answers"] as? [String: Any])
        XCTAssertNotNil(answers["completed_at"])
        XCTAssertEqual((answers["answers"] as? [[String: Any]])?.first?["text"] as? String, "Ship it.")
    }

    // MARK: - Card text

    func testCardsLeadWithTheQuoteOrTakeawayAndScrollIntoTheRest() throws {
        let deck = try DailyDeck.decode("""
        {"date": "d", "kind": "morning", "cards": [
          {"id": "q", "type": "reflect", "kind": "quote", "title": "Seneca", "body": "We suffer more in imagination.", "source": "Letters"},
          {"id": "b", "type": "reflect", "kind": "book", "title": "Outlive", "body": "Deep foundations.", "source": "Outlive by Peter Attia", "context": "Stability first."},
          {"id": "w", "type": "reflect", "kind": "wiki", "title": "Atomic Habits", "body": "Habits. Results are lagging measures of your inputs. Systems beat goals.", "why": "habit work"},
          {"id": "p", "type": "prompt", "voice": "Ted", "context": "Long check-in.", "question": "What is the one action?"},
          {"id": "e", "type": "reflect", "kind": "insight", "title": "Preparation shows respect"}
        ]}
        """)
        let quote = DeckCardText(deck.cards[0])
        XCTAssertEqual(quote.lead, "We suffer more in imagination.")
        XCTAssertEqual(quote.attribution, "Seneca, Letters")
        let book = DeckCardText(deck.cards[1])
        XCTAssertEqual(book.lead, "“Deep foundations.”")
        XCTAssertEqual(book.attribution, "Outlive by Peter Attia")
        XCTAssertEqual(book.detail, "Stability first.")
        let wiki = DeckCardText(deck.cards[2])
        XCTAssertEqual(wiki.lead, "Habits. Results are lagging measures of your inputs.", "a fragment pulls in the next sentence")
        XCTAssertEqual(wiki.attribution, "Atomic Habits")
        XCTAssertEqual(wiki.detail, "Systems beat goals.\n\nWhy you saved it: habit work")
        let prompt = DeckCardText(deck.cards[3])
        XCTAssertEqual(prompt.lead, "Long check-in.", "the advisor's whole message leads")
        XCTAssertEqual(prompt.attribution, "Ted")
        XCTAssertFalse(prompt.leadIsQuestion)
        XCTAssertEqual(DeckCardText(deck.cards[4]).lead, "Preparation shows respect", "no body: the title leads")
    }

    func testRecapEntriesDecodeAndReplaceThePlainBody() throws {
        let deck = try DailyDeck.decode(#"{"date":"d","kind":"weekly","cards":[{"id":"r","type":"item","kind":"recap","title":"How the week went","body":"Mon: ran","entries":[{"label":"Mon, Oct 5","text":"Ran."},{"text":"Untitled item"},{"label":7}]}]}"#)
        XCTAssertEqual(deck.cards[0].entries.map(\.text), ["Ran.", "Untitled item"], "a malformed entry is dropped alone")
        let good = try DailyDeck.decode(#"{"date":"d","kind":"weekly","cards":[{"id":"r","type":"item","kind":"recap","title":"How the week went","body":"Mon: ran","entries":[{"label":"Mon, Oct 5","text":"Ran."},{"text":"Untitled item"}]}]}"#)
        XCTAssertEqual(good.cards[0].entries.map(\.label), ["Mon, Oct 5", nil])
        let text = DeckCardText(good.cards[0])
        XCTAssertEqual(text.lead, "How the week went")
        XCTAssertNil(text.detail, "the list replaces the plain copy")
    }

    func testWrappedCardsDecodeTheirHighlightsPointsAndMeters() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"weekly","cards":[
          {"id":"headline","type":"headline","title":"Your week","lines":["Weekly review"],"recap":"You tapered and slept more.","entries":[{"label":"Fri, Oct 9","text":"You slept nine hours."},{"label":3}]},
          {"id":"theme-1","type":"item","kind":"theme","title":"Taper and rest","context":"You slept more.","body":"You slept more.\nFri: quote","entries":[{"label":"Fri, Oct 9","text":"“Slept nine hours.”"}]},
          {"id":"mood","type":"item","kind":"mood","title":"Energy and mood","body":"Tue: 4","points":[{"label":"Mon","energy":null,"mood":null,"note":""},{"label":"Tue","energy":8,"mood":7,"sleep":7.4,"quote":"Felt strong.","note":"a strong run"},{"label":"Wed","energy":"high"}]},
          {"id":"goals","type":"item","kind":"goals","title":"Your goals","color":"wiki","body":"x","meters":[{"group":"Marathon","label":"Stretch","done":7,"target":6},{"label":"bad"}]}
        ]}
        """#)
        XCTAssertEqual(deck.cards[0].recap, "You tapered and slept more.")
        XCTAssertEqual(deck.cards[0].entries.map(\.text), ["You slept nine hours."], "a malformed highlight is dropped alone")
        XCTAssertEqual(deck.cards[2].points.map(\.energy), [nil, 8], "a malformed point is dropped alone")
        XCTAssertEqual(deck.cards[2].points[1].sleep, 7.4)
        XCTAssertEqual(deck.cards[2].points[1].quote, "Felt strong.")
        XCTAssertEqual(deck.cards[3].meters.count, 1)
        XCTAssertEqual(deck.cards[3].meters[0].fraction, 1, "a meter never overfills")

        let theme = DeckCardText(deck.cards[1])
        XCTAssertEqual(theme.lead, "Taper and rest")
        XCTAssertEqual(theme.detail, "You slept more.", "a theme's summary, not its plain copy")
        XCTAssertNil(DeckCardText(deck.cards[2]).detail, "the chart replaces the plain copy")
        XCTAssertNil(DeckCardText(deck.cards[3]).detail, "the meters replace the plain copy")
        XCTAssertEqual(deck.cards.map { DeckPalette.of($0).name }, ["Today", "Theme", "Energy and mood", "Goals"])
        XCTAssertEqual(DeckPalette.of(try DailyDeck.decode(#"{"date":"d","kind":"weekly","cards":[{"id":"r","type":"item","kind":"recap"}]}"#).cards[0]).name, "Recap")
        XCTAssertEqual(DeckPalette.of(deck.cards[3]).colors, HermexPaper.wiki, "the goals card wears its goal's paper")
    }

    func testEveryCardKindHasItsOwnPaper() throws {
        let deck = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"1","type":"reflect","kind":"book"},{"id":"2","type":"reflect","kind":"wiki"},{"id":"3","type":"reflect","kind":"quote"},{"id":"4","type":"headline"}]}"#)
        XCTAssertEqual(deck.cards.map { DeckPalette.of($0).name }, ["Book highlight", "From your wiki", "Quote", "Today"])
    }

    // MARK: - Mandarin

    private static let mandarinDeckJSON = """
    {"date": "2026-11-21", "kind": "morning", "cards": [
      {"id": "mandarin", "type": "prompt", "kind": "mandarin", "files_to": "mandarin",
       "title": "Mom asks how he has been sleeping",
       "question": "你睡得好吗？", "question_pinyin": "Nǐ shuì de hǎo ma?",
       "question_ruby": ["nǐ", "shuì", "de", "hǎo", "ma", ""],
       "question_en": "Are you sleeping well?", "hook": "You've been up late studying.", "speaker": "mom",
       "progress": {"phrases": 36}, "reason": "Mandarin practice"}
    ]}
    """

    func testMandarinCardDecodesTheRetellCard() throws {
        let card = try DailyDeck.decode(Self.mandarinDeckJSON).cards[0]
        XCTAssertTrue(card.isMandarin)
        XCTAssertFalse(card.isLetter)
        XCTAssertEqual(card.questionRuby, ["nǐ", "shuì", "de", "hǎo", "ma", ""])
        XCTAssertEqual(card.hook, "You've been up late studying.")
        XCTAssertEqual(card.mandarinScene, "Mom asks")
        XCTAssertEqual(card.questionEn, "Are you sleeping well?")
    }

    func testMandarinFieldsAreOptional() throws {
        let old = #"{"date":"d","kind":"morning","cards":[{"id":"m","type":"prompt","kind":"mandarin","question":"你好吗？","scene":"Mom asks about the move","phrases":[{"hanzi":"其实"}],"yesterday":{"said":"x"}}]}"#
        let card = try DailyDeck.decode(old).cards[0]
        XCTAssertTrue(card.isMandarin, "a card from the warm-up days still decodes")
        XCTAssertNil(card.questionRuby)
        XCTAssertNil(card.hook)
        XCTAssertEqual(card.mandarinScene, "Mom asks about the move", "an older card names its scene")
        XCTAssertTrue(card.takesText)
    }

    func testMandarinRubyTokensKeepLatinRunsWhole() {
        let tokens = MandarinRubyText.tokens("我跟Alex说", ruby: ["wǒ", "gēn", "", "", "", "", "shuō"], emphasis: ["跟Alex"])
        XCTAssertEqual(tokens?.map(\.text), ["我", "跟", "Alex", "说"])
        XCTAssertEqual(tokens?.map(\.pinyin), ["wǒ", "gēn", "", "shuō"])
        XCTAssertEqual(tokens?.map(\.emphasized), [false, true, true, false])
        XCTAssertNil(MandarinRubyText.tokens("你好", ruby: ["nǐ"], emphasis: []), "ruby that doesn't line up shows plain")
        XCTAssertNil(MandarinRubyText.tokens("你好", ruby: nil, emphasis: []))
        // A closing mark that doesn't fit brings the character before it to the next line.
        XCTAssertEqual(MandarinRubyText.lineStarts(widths: [10, 10, 10, 10], clings: [false, false, false, true], width: 30), [0, 2])
        XCTAssertEqual(MandarinRubyText.lineStarts(widths: [10, 10, 10], clings: [false, false, false], width: 20), [0, 2])
        XCTAssertEqual(MandarinRubyText.lineStarts(widths: [30, 10], clings: [false, true], width: 30), [0, 1])
        XCTAssertEqual(MandarinRubyText.lineStarts(widths: [10, 10, 28], clings: [false, false, true], width: 30), [0, 2], "never wider than the line")
        XCTAssertEqual(DeckKindLabel.bound("Saved email · 44 min read"), "Saved email · 44\u{00A0}min\u{00A0}read")
    }

    func testMandarinCardWearsItsPaper() throws {
        let card = try DailyDeck.decode(Self.mandarinDeckJSON).cards[0]
        XCTAssertEqual(DeckPalette.of(card).name, "Mandarin practice")
        XCTAssertEqual(DeckPalette.of(card).colors, HermexPaper.mandarin)
        XCTAssertTrue(HermexPaper.all.contains(HermexPaper.mandarin))
    }

    @MainActor
    func testMandarinSpeakerPlaysAndStopsOnASecondTap() {
        let synth = MandarinSpySynthesizer()
        let session = MandarinSpySession()
        let speaker = MandarinSpeaker(synthesizer: synth, audioSession: session)
        speaker.toggle("你好")
        XCTAssertEqual(session.activations, 1, "playback sets up the Listen session, so it isn't stuck on the earpiece")
        XCTAssertEqual(synth.spoken.map(\.speechString), ["你好"])
        XCTAssertEqual(synth.spoken.first?.rate, AVSpeechUtteranceDefaultSpeechRate * 0.85)
        XCTAssertEqual(speaker.speaking, "你好")
        speaker.toggle("你好")
        XCTAssertEqual(synth.stops, 1)
        XCTAssertNil(speaker.speaking, "a second tap stops it")
        XCTAssertEqual(synth.spoken.count, 1)
        XCTAssertEqual(session.deactivations, 1)
    }

    @MainActor
    func testMandarinSpeakerSwitchesPhrasesAndClearsWhenDone() {
        let synth = MandarinSpySynthesizer()
        let session = MandarinSpySession()
        let speaker = MandarinSpeaker(synthesizer: synth, audioSession: session)
        speaker.toggle("你好")
        speaker.toggle("谢谢")
        XCTAssertEqual(synth.stops, 1, "the first phrase stops before the next plays")
        XCTAssertEqual(speaker.speaking, "谢谢")
        speaker.utteranceEnded(ObjectIdentifier(synth.spoken[0]))
        XCTAssertEqual(speaker.speaking, "谢谢", "a stale finish leaves the playing phrase alone")
        speaker.utteranceEnded(ObjectIdentifier(synth.spoken[1]))
        XCTAssertNil(speaker.speaking)
        XCTAssertEqual(session.activations, session.deactivations, "every playback hands the session back")
    }

    func testMandarinQuestionFollowsTheOneHeAsked() throws {
        let card = try DailyDeck.decode(Self.mandarinDeckJSON).cards[0]
        let own = card.mandarinQuestion(asked: "你今天怎么样？")
        XCTAssertEqual(own.hanzi, "你今天怎么样？")
        XCTAssertNil(own.ruby, "the deck's pinyin belongs to the deck's question")
        XCTAssertNil(own.english)
        XCTAssertNil(own.hook)
        let deck = card.mandarinQuestion(asked: try XCTUnwrap(card.question))
        XCTAssertEqual(deck.ruby, card.questionRuby)
        XCTAssertEqual(deck.hook, card.hook)
    }

    // MARK: - Sleep

    private static let sleepDeckJSON = """
    {"date": "2026-10-04", "kind": "morning", "cards": [
      {"id": "sleep", "type": "sleep", "question": "How did you sleep?", "scale": ["Very poor", "Poor", "Fair", "Good", "Very good"],
       "sleep": {"headline": "8.5 h of 9 h needed", "lines": ["Asleep 10:31 pm · up 7:19 am"],
                 "nights": [{"day": "Sun", "hours": 7.6, "need": 9, "hrv": 92}, {"day": "Mon", "hours": null}, {"day": 3, "hours": "x"}],
                 "insight": "4 wake-ups against 2 on a usual night: a broken night.",
                 "tiles": [{"label": "Wake-ups", "value": "4", "note": "usually 2 · 54 min awake"}, {"label": "Asleep", "value": "11:05 pm", "note": null}, {"label": 5}],
                 "coach": {"name": "Dr. Mara Quinn", "text": "Finish dinner by 7:30 pm."},
                 "hrv_band": [85, 104], "hrv_status": "balanced"},
       "tags": [{"id": "late_meal", "label": "Late meal"}, {"id": "ill"}, {"id": "ill", "label": "Ill"}],
       "fallback": "How did you sleep? Last night: 8.5 h of 9 h needed.", "reason": "From your Garmin"},
      {"id": "close", "type": "close"}
    ]}
    """

    func testSleepCardDecodesItsScaleAndNumbersTolerantly() throws {
        let card = try DailyDeck.decode(Self.sleepDeckJSON).cards[0]
        XCTAssertEqual(card.type, .sleep)
        XCTAssertEqual(card.scale.count, 5)
        let sleep = try XCTUnwrap(card.sleep)
        XCTAssertEqual(sleep.headline, "8.5 h of 9 h needed")
        XCTAssertEqual(sleep.nights.map(\.day), ["Sun", "Mon", ""], "a malformed night keeps its place")
        XCTAssertEqual(sleep.nights.map(\.hours), [7.6, nil, nil])
        XCTAssertEqual(sleep.nights[0].need, 9)
        XCTAssertTrue(card.takesText)
        XCTAssertFalse(card.takesFeedback, "the deck's own check-in, not material it picked")
        XCTAssertEqual(DeckPalette.of(card).name, "Sleep")
        let text = DeckCardText(card)
        XCTAssertEqual(text.lead, "How did you sleep?")
        XCTAssertTrue(text.leadIsQuestion)
        let unsynced = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"sleep","type":"sleep","sleep":{"lines":["Garmin hasn't synced last night yet."]}}]}"#).cards[0]
        XCTAssertNil(unsynced.sleep?.headline)
        XCTAssertEqual(unsynced.sleep?.nights, [])
    }

    func testTheDadCardIsALetterPromptWithItsCountdown() throws {
        let json = #"""
        {"date": "2026-10-16", "kind": "morning", "cards": [
          {"id": "letter", "type": "prompt", "kind": "letter", "voice": "Dad", "title": "To her",
           "lines": ["92 days to go", "Due Jan 16 · 26 weeks along"],
           "question": "Tell her how you met her mom.", "alt_questions": ["Tell her about your dad."],
           "reason": "A letter for her · Her mom", "files_to": "letters"},
          {"id": "advisor", "type": "prompt", "voice": "Dad", "question": "What's the gap?"}
        ]}
        """#
        let cards = try DailyDeck.decode(json).cards
        let letter = cards[0]
        XCTAssertTrue(letter.isLetter)
        XCTAssertFalse(cards[1].isLetter, "a plain check-in stays a check-in")
        XCTAssertEqual(letter.lines, ["92 days to go", "Due Jan 16 · 26 weeks along"])
        XCTAssertTrue(letter.takesText)
        XCTAssertEqual(letter.altQuestions, ["Tell her about your dad."])
        XCTAssertEqual(DeckPalette.of(letter).name, "Letter to her")
        XCTAssertEqual(DeckPalette.of(letter).colors, HermexPaper.advisor, "the Dad advisor's paper")
        XCTAssertEqual(DeckPalette.of(cards[1]).name, "Check-in")
        let text = DeckCardText(letter)
        XCTAssertEqual(text.lead, "Tell her how you met her mom.")
        XCTAssertTrue(text.leadIsQuestion, "the prompt leads and isn't asked twice")
        XCTAssertEqual(text.attribution, "Dad")
    }

    static let timeCardsJSON = #"""
    {"date": "2026-10-04", "kind": "morning", "cards": [
      {"id": "past", "type": "prompt", "kind": "past", "title": "Stony Brook", "files_to": "past",
       "question": "Who were you at Stony Brook?", "alt_questions": ["What did you carry out of it?"],
       "ref": {"topic": "era", "subject": "Stony Brook"}},
      {"id": "future", "type": "prompt", "kind": "future", "title": "A message to future you", "files_to": "future",
       "question": "What should future you remember?", "ref": {"topic": "message"},
       "returns": [{"id": "1m", "label": "1 month"}, {"id": "1y", "label": "1 year"}, {"id": "5y"}]}
    ]}
    """#

    func testLookingBackAndAheadArePromptsWithTheirOwnPapers() throws {
        let cards = try DailyDeck.decode(Self.timeCardsJSON).cards
        let (past, future) = (cards[0], cards[1])
        XCTAssertTrue(past.isPast && !past.isFuture && !past.isLetter)
        XCTAssertTrue(future.isFuture && !future.isPast)
        XCTAssertTrue(past.takesText && future.takesText)
        XCTAssertEqual(DeckPalette.of(past).name, "Looking back")
        XCTAssertEqual(DeckPalette.of(past).colors, HermexPaper.dusk)
        XCTAssertEqual(DeckPalette.of(future).name, "Looking ahead")
        XCTAssertEqual(DeckPalette.of(future).colors, HermexPaper.dusk)
        XCTAssertEqual(past.kindLabel(.of(past), advisor: "Coach"), "Looking back · Stony Brook",
                       "the subject, not the day's advisor")
        XCTAssertEqual(future.returns.map(\.id), ["1m", "1y"], "a return without a label is dropped")
        XCTAssertEqual(past.returns, [])
        XCTAssertEqual(DeckCopy.invitation(for: past), "Write it down")
        XCTAssertEqual(DeckCopy.invitation(for: future), "Write to future you")
        let back = try DailyDeck.decode(#"""
        {"date": "d", "kind": "morning", "cards": [{"id": "future", "type": "prompt", "kind": "future",
          "title": "From you, Sep 4, 2026", "question": "What would you tell the you who wrote it?",
          "thread": {"label": "From you, Sep 4, 2026", "quote": "Keep going."}}]}
        """#).cards[0]
        XCTAssertEqual(back.thread?.quote, "Keep going.")
        XCTAssertEqual(DeckCopy.invitation(for: back), "Write back")
    }

    static let storyJSON = #"""
    {"date": "2026-10-04", "kind": "morning", "cards": [{"id": "story", "type": "prompt", "kind": "story",
      "files_to": "story", "title": "You were 9", "question": "When did you get caught doing something you weren't supposed to?",
      "alt_questions": ["What was the best day of that fall?"], "reason": "Tell a story · Fall 2003",
      "context": "Growing up in New York",
      "thread": {"label": "Watch for · your note on Thursday", "quote": "I go flat when I get to the part that matters.", "at": "2026-10-01"},
      "techniques": [{"id": "peak", "name": "Start at the peak", "how": "Open on the moment you got caught.", "why": "from your notes"},
                     {"id": "pause", "name": "Pause before the key line"}, {"name": "no id"}],
      "ref": {"topic": "story", "year": 2003, "season": "fall", "age": 9}}]}
    """#

    func testTellAStoryIsAPromptInThePracticePaper() throws {
        let card = try DailyDeck.decode(Self.storyJSON).cards[0]
        XCTAssertTrue(card.isStory && !card.isPast && !card.isFuture)
        XCTAssertEqual(card.techniques.map(\.id), ["peak", "pause"], "a technique without an id is dropped")
        XCTAssertEqual(card.techniques.first?.how, "Open on the moment you got caught.")
        XCTAssertNil(card.techniques.last?.how)
        XCTAssertEqual(card.techniques.first?.why, "from your notes")
        XCTAssertNil(card.techniques.last?.why)
        XCTAssertEqual(card.thread?.label, "Watch for · your note on Thursday")
        XCTAssertEqual(card.thread?.quote, "I go flat when I get to the part that matters.")
        XCTAssertEqual(DeckPalette.of(card).name, "Tell a story")
        XCTAssertEqual(DeckPalette.of(card).colors, HermexPaper.notes)
        XCTAssertEqual(card.kindLabel(.of(card), advisor: "Coach"), "Tell a story · Fall 2003",
                       "the time from the reason, not the advisor")
        XCTAssertEqual(DeckCopy.invitation(for: card), "What did you notice?")
        XCTAssertEqual(card.context, "Growing up in New York")
        XCTAssertTrue(try DailyDeck.decode(Self.timeCardsJSON).cards.allSatisfy { $0.techniques.isEmpty })
    }

    @MainActor
    func testAStorysTechniqueAndRatingsAnswerItAndRatingsToggle() async throws {
        store.setWorkspace("/vault", for: server)
        let model = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.storyJSON))
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isStory })
        model.setStatus("technique", "peak", for: card)
        model.setScore("voice", 3, for: card)
        model.setScore("energy", 4, for: card)
        model.setScore("energy", 4, for: card)
        let answer = try XCTUnwrap(model.answer(for: card))
        XCTAssertEqual(answer.statuses?["technique"], "peak")
        XCTAssertEqual(answer.scores, ["voice": 3], "tapping the chosen rating again clears it")
        XCTAssertTrue(answer.isAnswer(for: card))
    }

    @MainActor
    func testATellingHeardBackKeepsItsTranscriptAndObservationForFiling() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.storyJSON)
        client.storyListen = .success(StoryListen(transcript: "So the bus doors closed.",
                                                  observation: .init(text: "Your last ten seconds were the fastest. Did it feel rushed?", at: 42)))
        let model = makeViewModel(client)
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isStory })
        model.setStatus("technique", "peak", for: card)
        let video = URL(fileURLWithPath: "/tmp/none.mov")
        await model.listen(to: video, for: card) { _ in Data("audio".utf8) }.value
        XCTAssertNil(model.storyListen(for: card))
        XCTAssertEqual(client.listenedTechnique, "peak")
        let notes = try XCTUnwrap(model.answer(for: card)?.notes)
        XCTAssertEqual(notes["transcript"], "So the bus doors closed.")
        XCTAssertEqual(notes["observation"], "Your last ten seconds were the fastest. Did it feel rushed?")
        XCTAssertEqual(notes["observationAt"], "42.0")

        client.storyListen = .failure(APIError.http(statusCode: 503, body: nil))
        await model.listen(to: video, for: card) { _ in Data("audio".utf8) }.value
        XCTAssertEqual(model.storyListen(for: card), .failed("Your Mac couldn't hear it back just now."))
        XCTAssertNil(model.answer(for: card)?.notes?["transcript"], "a retake that couldn't be heard drops the last take's words")
        XCTAssertFalse(model.storyListenUnavailable)

        client.storyListen = nil
        await model.listen(to: video, for: card) { _ in Data("audio".utf8) }.value
        XCTAssertNil(model.storyListen(for: card), "a server without the route shows no failure")
        XCTAssertTrue(model.storyListenUnavailable)
    }

    @MainActor
    func testAWrittenTellingShowsInPlaceOfTheVideoAndFilesAsItsTranscript() async throws {
        store.setWorkspace("/vault", for: server)
        let model = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.storyJSON))
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isStory })
        XCTAssertEqual(DeckStoryStage.of(model.answer(for: card), hasVideo: false), .record)

        model.setStatus("technique", "peak", for: card)
        model.setWrittenTelling("The bus doors closed behind me.", for: card)
        let answer = try XCTUnwrap(model.answer(for: card))
        XCTAssertEqual(answer.notes?["transcript"], "The bus doors closed behind me.")
        XCTAssertEqual(answer.statuses?["told"], "written")
        XCTAssertEqual(DeckStoryStage.of(answer, hasVideo: false), .written("The bus doors closed behind me."))
        XCTAssertEqual(DeckStoryStage.of(answer, hasVideo: true), .watch, "a video on the phone wins")
        XCTAssertEqual(DeckStoryStage.of(DeckAnswer(card: card.id, notes: ["transcript": "Heard back."]), hasVideo: false), .record,
                       "a recording's transcript alone isn't a written telling")

        let filed = try XCTUnwrap(DeckAnswersPayload(deck: try XCTUnwrap(model.deck), answers: model.answers, completedAt: morning)
            .answers.first { $0.card == card.id })
        XCTAssertEqual(filed.notes?["transcript"], "The bus doors closed behind me.", "the vault files it under the story's Transcript")
        XCTAssertNil(filed.statuses?["recorded"], "so the vault files it as not recorded")
        XCTAssertNil(filed.scores)

        model.setWrittenTelling("  ", for: card)
        XCTAssertNil(model.answer(for: card)?.notes?["transcript"])
        XCTAssertNil(model.answer(for: card)?.statuses?["told"], "an emptied telling clears both")
        XCTAssertEqual(DeckStoryStage.of(model.answer(for: card), hasVideo: false), .record)
    }

    @MainActor
    func testRecordingAfterWritingReplacesTheWrittenTelling() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.storyJSON)
        client.storyListen = .success(StoryListen(transcript: "So the bus doors closed.", observation: nil))
        let model = makeViewModel(client)
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isStory })
        model.setWrittenTelling("Typed first.", for: card)
        model.setStatus("recorded", "yes", for: card)
        await model.listen(to: URL(fileURLWithPath: "/tmp/none.mov"), for: card) { _ in Data("audio".utf8) }.value
        let answer = try XCTUnwrap(model.answer(for: card))
        XCTAssertNil(answer.statuses?["told"], "recording clears told")
        XCTAssertEqual(answer.notes?["transcript"], "So the bus doors closed.", "the newer telling wins")
    }

    @MainActor
    func testARetakesListenReplacesTheOneStillInFlight() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.storyJSON)
        client.storyListen = .success(StoryListen(transcript: "Second take.", observation: nil))
        let model = makeViewModel(client)
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isStory })
        let (gate, open) = AsyncStream<Void>.makeStream()
        let first = model.listen(to: URL(fileURLWithPath: "/tmp/a.mov"), for: card) { _ in
            for await _ in gate { break }
            return Data("first".utf8)
        }
        await model.listen(to: URL(fileURLWithPath: "/tmp/b.mov"), for: card) { _ in Data("second".utf8) }.value
        open.yield()
        await first.value
        XCTAssertEqual(model.answer(for: card)?.notes?["transcript"], "Second take.",
                       "the first take finishing late never writes over the retake")
        XCTAssertNil(model.storyListen(for: card))
    }

    static let storyPickJSON = #"""
    {"date": "2026-10-04", "kind": "morning", "cards": [{"id": "story-pick", "type": "prompt", "kind": "story_pick",
      "files_to": "story_pick", "title": "Keep your best telling", "reason": "Your stories this week", "chapter": "Reflect",
      "tellings": [{"date": "2026-09-29", "age": 12, "technique": "Pause before the key line", "words": 3, "voice": 2},
                   {"date": "2026-10-02", "age": 15, "technique": "Start at the peak", "energy": 4}, {"age": 3}]}]}
    """#

    func testTheSundayPickWearsTheStoryPaperAndReadsItsTellings() throws {
        let card = try DailyDeck.decode(Self.storyPickJSON).cards[0]
        XCTAssertTrue(card.isStoryPick && !card.isStory)
        XCTAssertEqual(DeckPalette.of(card).colors, HermexPaper.notes, "the pick is the story card's, not the review's dusk")
        XCTAssertEqual(card.tellings.map(\.date), ["2026-09-29", "2026-10-02"], "a telling without a date is dropped")
        XCTAssertEqual(card.tellings[0].ratings, [3, 2, nil, nil])
        XCTAssertEqual(DeckCopy.invitation(for: card), "What did you like about it?")
    }

    @MainActor
    func testKeepingATellingUploadsItThenRecordsThePickAndAnotherReplacesIt() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.storyPickJSON)
        let model = makeViewModel(client)
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isStoryPick })
        let videos = StoryVideoStore(server: server)
        for date in ["2026-09-29", "2026-10-02"] {
            let file = FileManager.default.temporaryDirectory.appending(path: "pick-\(UUID().uuidString).mov")
            try Data("ftyp".utf8).write(to: file)
            _ = try videos.save(file, for: date, today: morning)
        }
        defer { for date in ["2026-09-29", "2026-10-02"] { try? FileManager.default.removeItem(at: videos.url(for: date)) } }

        await model.keepTelling("2026-09-29", for: card).value
        XCTAssertEqual(client.keptDates, ["2026-09-29"])
        XCTAssertEqual(model.answer(for: card)?.statuses?["kept"], "2026-09-29")
        XCTAssertFalse(videos.isKeeping("2026-09-29"), "uploaded, so the phone no longer holds it past its days")

        await model.keepTelling("2026-10-02", for: card).value
        XCTAssertEqual(client.keptDates, ["2026-09-29", "2026-10-02"])
        XCTAssertEqual(client.unkeptDates, ["2026-09-29"], "the earlier pick comes off the Mac only after the new one is there")
        XCTAssertEqual(model.answer(for: card)?.statuses?["kept"], "2026-10-02")

        client.keepError = APIError.network(underlying: URLError(.notConnectedToInternet))
        await model.keepTelling("2026-09-29", for: card).value
        XCTAssertEqual(model.storyKeep(for: card), .failed("2026-09-29", "Couldn't reach your Mac. Try again when you're connected."))
        XCTAssertEqual(model.answer(for: card)?.statuses?["kept"], "2026-10-02", "a failed upload never changes the pick")
        XCTAssertTrue(videos.isKeeping("2026-09-29"), "held on the phone until it reaches the Mac")
        videos.unmarkKeeping("2026-09-29")

        model.clearStoryKeepFailure(for: card)
        XCTAssertNil(model.storyKeep(for: card), "picking another row clears the failure")

        let removal = try XCTUnwrap(model.unkeepTelling(for: card))
        XCTAssertEqual(model.storyKeep(for: card), .removing("2026-10-02"))
        await removal.value
        XCTAssertEqual(client.unkeptDates, ["2026-09-29", "2026-10-02"])
        XCTAssertNil(model.answer(for: card)?.statuses?["kept"])
        XCTAssertNil(model.storyKeep(for: card))
    }

    @MainActor
    func testAMessagesReturnDefaultsToAYearAndFilesOnlyWhenPicked() async throws {
        store.setWorkspace("/vault", for: server)
        let model = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.timeCardsJSON))
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.isFuture })
        XCTAssertEqual(model.returns(for: card), "1y")
        model.setReturns("1m", for: card)
        XCTAssertEqual(model.returns(for: card), "1m")
        XCTAssertEqual(model.answeredCount, 0, "a return alone isn't an answer")
        model.setText("Keep going.", for: card)
        let deck = try DailyDeck.decode(Self.timeCardsJSON)
        let payload = DeckAnswersPayload(deck: deck, answers: ["future": try XCTUnwrap(model.answer(for: card))], completedAt: morning)
        let json = try XCTUnwrap(try payload.message().components(separatedBy: "```json\n").last?.components(separatedBy: "\n```").first)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual((object["answers"] as? [[String: Any]])?.first?["returns"] as? String, "1m")
        model.setReturns("1y", for: card)
        XCTAssertNil(model.answer(for: card)?.returns, "the default is stored as none")
        model.setText("", for: card)
        XCTAssertNil(model.answer(for: card), "no words and the default return: nothing to file")
    }

    func testAtlasQuestionsFromLastNightWearTheirOwnMarkAndLeadWithTheTitle() throws {
        let json = #"""
        {"date": "2026-10-25", "kind": "morning", "cards": [
          {"id": "dream-2", "type": "prompt", "kind": "dream", "voice": "Atlas", "context": "Diagrams",
           "question": "Is the diagram skill still a goal, or is it parked?",
           "reason": "From Atlas's review of Sat, Oct 24", "files_to": "dream",
           "ref": {"link": "dreams/2026-10-24.md", "n": 2}},
          {"id": "advisor", "type": "prompt", "voice": "Ted", "question": "What's the one thing?"}
        ]}
        """#
        let cards = try DailyDeck.decode(json).cards
        let dream = cards[0]
        XCTAssertTrue(dream.isDream)
        XCTAssertFalse(cards[1].isDream, "a plain check-in stays a check-in")
        XCTAssertTrue(dream.takesText)
        XCTAssertEqual(DeckPalette.of(dream).name, "Atlas asks")
        XCTAssertEqual(DeckPalette.of(dream).colors, HermexPaper.plain, "Atlas's own cards wear the plain paper")
        XCTAssertEqual(DeckPalette.of(cards[1]).name, "Check-in")
        let text = DeckCardText(dream)
        XCTAssertEqual(text.lead, "Diagrams", "the short title leads; the question follows it")
        XCTAssertFalse(text.leadIsQuestion)
        XCTAssertEqual(text.attribution, "Atlas")
    }

    func testARatingAloneAnswersTheSleepCardAndIsFiledAsSnakeCaseJSON() throws {
        let deck = try DailyDeck.decode(Self.sleepDeckJSON)
        let rated = DeckAnswer(card: "sleep", rating: 4)
        XCTAssertFalse(rated.isEmpty)
        XCTAssertTrue(rated.isAnswer(for: deck.cards[0]))
        let payload = DeckAnswersPayload(deck: deck, answers: ["sleep": rated], completedAt: morning)
        XCTAssertEqual(payload.answers, [rated])
        let json = try XCTUnwrap(try payload.message().components(separatedBy: "```json\n").last?.components(separatedBy: "\n```").first)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual((object["answers"] as? [[String: Any]])?.first?["rating"] as? Int, 4)
    }

    @MainActor
    func testRatingTheSleepCardTogglesAndCountsAsAnAnswer() async throws {
        store.setWorkspace("/vault", for: server)
        let model = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.sleepDeckJSON))
        await model.load()
        let card = try XCTUnwrap(model.cards.first)
        model.rate(2, for: card)
        XCTAssertEqual(model.answer(for: card)?.rating, 2)
        XCTAssertEqual(model.answeredCount, 1)
        model.rate(4, for: card)
        XCTAssertEqual(model.answer(for: card)?.rating, 4, "another rating replaces it")
        model.rate(4, for: card)
        XCTAssertNil(model.answer(for: card), "tapping the chosen rating clears it")
        XCTAssertEqual(model.answeredCount, 0)
    }

    func testTheWorkEthicCardIsRatedByTraitNotTyped() throws {
        let deck = try DailyDeck.decode(Self.selfRatingDeckJSON)
        let rating = deck.cards[0], other = deck.cards[1]
        XCTAssertEqual(rating.selfRatings, ["Consistency", "Intensity", "Focus", "Boredom tolerance", "Sacrifice"])
        XCTAssertFalse(rating.takesText, "the picker replaces the reflection box")
        XCTAssertNil(other.selfRatings)
        XCTAssertTrue(other.takesText)
    }

    func testSelfRatingTextReadsTypedScoresAndWritesThemInTraitOrder() {
        let traits = ["Consistency", "Intensity", "Focus", "Boredom tolerance", "Sacrifice"]
        let typed = DeckSelfRatings.scores(in: "Consistency8, intensity 6, focus 5, boredom tolerance 3, sacrifice 4", traits: traits)
        XCTAssertEqual(typed, ["Consistency": 8, "Intensity": 6, "Focus": 5, "Boredom tolerance": 3, "Sacrifice": 4])
        XCTAssertEqual(DeckSelfRatings.scores(in: "Consistency: 10, focus: 1", traits: traits), ["Consistency": 10, "Focus": 1])
        XCTAssertEqual(DeckSelfRatings.text(typed, traits: traits),
                       "Consistency: 8, intensity: 6, focus: 5, boredom tolerance: 3, sacrifice: 4")
        XCTAssertEqual(DeckSelfRatings.text(["Focus": 7], traits: traits), "focus: 7")
        XCTAssertNil(DeckSelfRatings.text([:], traits: traits))
    }

    @MainActor
    func testRatingTraitsBuildsTheAnswerAndClearingThemAllDropsIt() async throws {
        store.setWorkspace("/vault", for: server)
        let model = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.selfRatingDeckJSON))
        await model.load()
        let card = try XCTUnwrap(model.cards.first { $0.id == "q-hormozi" })
        model.rateTrait("Intensity", 6, for: card)
        model.rateTrait("Consistency", 8, for: card)
        XCTAssertEqual(model.answer(for: card)?.text, "Consistency: 8, intensity: 6")
        XCTAssertEqual(model.traitScores(for: card), ["Consistency": 8, "Intensity": 6])
        model.rateTrait("Consistency", 9, for: card)
        XCTAssertEqual(model.answer(for: card)?.text, "Consistency: 9, intensity: 6", "another score replaces it")
        model.rateTrait("Consistency", 9, for: card)
        XCTAssertEqual(model.answer(for: card)?.text, "intensity: 6", "tapping the chosen score clears it")
        model.rateTrait("Intensity", 6, for: card)
        XCTAssertNil(model.answer(for: card), "no scores, no answer")
        model.rateTrait("Focus", 5, for: card)
        let deck = try DailyDeck.decode(Self.selfRatingDeckJSON)
        let payload = DeckAnswersPayload(deck: deck, answers: ["q-hormozi": try XCTUnwrap(model.answer(for: card))], completedAt: morning)
        XCTAssertEqual(payload.answers.first?.text, "focus: 5", "filed as text, like a typed answer")
    }

    func testSleepCardDecodesItsTagsTilesCoachAndHRV() throws {
        let card = try DailyDeck.decode(Self.sleepDeckJSON).cards[0]
        XCTAssertEqual(card.tags.map(\.id), ["late_meal", "ill"], "a tag without a label is dropped")
        let sleep = try XCTUnwrap(card.sleep)
        XCTAssertEqual(sleep.insight, "4 wake-ups against 2 on a usual night: a broken night.")
        XCTAssertEqual(sleep.tiles.map(\.label), ["Wake-ups", "Asleep"], "a malformed tile is dropped")
        XCTAssertEqual(sleep.tiles[0].note, "usually 2 · 54 min awake")
        XCTAssertNil(sleep.tiles[1].note)
        XCTAssertEqual(sleep.coach, DeckSleepCoach(name: "Dr. Mara Quinn", text: "Finish dinner by 7:30 pm."))
        XCTAssertEqual(sleep.hrvBand, 85...104)
        XCTAssertEqual(sleep.hrvStatus, "balanced")
        XCTAssertEqual(sleep.nights.map(\.hrv), [92, nil, nil])
        let bare = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"sleep","type":"sleep","sleep":{"hrv_band":[104,85],"coach":{"name":"x"}}}]}"#).cards[0]
        XCTAssertEqual(bare.tags, [])
        XCTAssertNil(bare.sleep?.insight)
        XCTAssertEqual(bare.sleep?.tiles, [])
        XCTAssertNil(bare.sleep?.coach, "a note without text is dropped")
        XCTAssertNil(bare.sleep?.hrvBand, "a backwards range is dropped")
    }

    @MainActor
    func testTaggingTheSleepCardTogglesFilesAndClears() async throws {
        store.setWorkspace("/vault", for: server)
        let model = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.sleepDeckJSON))
        await model.load()
        let card = try XCTUnwrap(model.cards.first)
        model.toggleTag("late_meal", for: card)
        XCTAssertEqual(model.answer(for: card)?.tags, ["late_meal"])
        XCTAssertEqual(model.answeredCount, 1, "a tag alone answers the card")
        model.rate(1, for: card)
        model.toggleTag("late_meal", for: card)
        XCTAssertEqual(model.answer(for: card), DeckAnswer(card: "sleep", rating: 1),
                       "untapping every tag leaves the answer as it was before, so it isn't an edit")
        model.toggleTag("ill", for: card)
        let deck = try DailyDeck.decode(Self.sleepDeckJSON)
        let payload = DeckAnswersPayload(deck: deck, answers: ["sleep": try XCTUnwrap(model.answer(for: card))], completedAt: morning)
        let json = try XCTUnwrap(try payload.message().components(separatedBy: "```json\n").last?.components(separatedBy: "\n```").first)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual((object["answers"] as? [[String: Any]])?.first?["tags"] as? [String], ["ill"])
        model.toggleTag("ill", for: card)
        model.rate(1, for: card)
        XCTAssertNil(model.answer(for: card), "no rating and no tags: nothing to file")
    }

    // MARK: - Not for Me and questions

    func testDecodesReasonAndAlternativeQuestions() throws {
        let deck = try DailyDeck.decode(Self.feedbackDeckJSON)
        XCTAssertEqual(deck.cards[1].reason, "Fits today's thread")
        XCTAssertEqual(deck.cards[1].altQuestions, ["Second?", "Third?"])
        XCTAssertEqual(deck.cards[2].altQuestions, [])
        XCTAssertEqual(deck.cards.map(\.takesFeedback), [false, true, true, false])
    }

    @MainActor
    func testRegenerateStepsThroughTheQuestionsAndWrapsBackToTheCardsOwn() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        let card = viewModel.cards[1]

        viewModel.regenerateQuestion(for: card)
        XCTAssertEqual(viewModel.question(for: card), "Second?")
        viewModel.regenerateQuestion(for: card)
        XCTAssertEqual(viewModel.question(for: card), "Third?")
        viewModel.regenerateQuestion(for: card)
        XCTAssertEqual(viewModel.question(for: card), "First?")
        XCTAssertNil(viewModel.answer(for: card), "back to the card's own question leaves nothing to file")
    }

    @MainActor
    func testOwnQuestionIsFiledWithTheAnswerAndClearsWhenEmpty() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        let card = viewModel.cards[2]

        viewModel.setOwnQuestion("  What would I build?  ", for: card)
        XCTAssertEqual(viewModel.question(for: card), "What would I build?")
        XCTAssertEqual(viewModel.answeredCount, 0, "a question alone isn't an answer")
        viewModel.setText("A running app.", for: card)
        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: ["wiki": try XCTUnwrap(viewModel.answer(for: card))], completedAt: morning)
        XCTAssertEqual(payload.answers.first?.question, "What would I build?")

        viewModel.setOwnQuestion(" ", for: card)
        XCTAssertEqual(viewModel.question(for: card), "Own?")
    }

    @MainActor
    func testNotForMeHidesTheCardFilesTheFeedbackAndUndoBringsItBack() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        let book = viewModel.cards[1]
        viewModel.index = 1
        viewModel.setText("Half a thought", for: book)

        viewModel.dismiss(book, feedback: DeckFeedback(verdict: .less, reasons: ["topic"], note: "  stale  "))

        XCTAssertEqual(viewModel.visiblePages.map(\.id), ["headline", "wiki", "close"])
        XCTAssertEqual(viewModel.currentPage?.id, "wiki", "the next card takes its place")
        XCTAssertEqual(viewModel.skippedCount, 1)
        XCTAssertEqual(viewModel.answeredCount, 1, "its text is kept")
        let feedback = try XCTUnwrap(viewModel.answer(for: book)?.feedback)
        XCTAssertEqual(feedback, DeckFeedback(verdict: .less, reasons: ["topic"], note: "stale"))
        let message = try DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: ["book": try XCTUnwrap(viewModel.answer(for: book))], completedAt: morning).message()
        XCTAssertTrue(message.contains("\"verdict\" : \"less\""))

        viewModel.undoDismissal()
        XCTAssertNil(viewModel.lastDismissal)
        XCTAssertEqual(viewModel.currentPage?.id, "book")
        XCTAssertEqual(viewModel.answer(for: book), DeckAnswer(card: "book", text: "Half a thought"))
    }

    @MainActor
    func testFeedbackAloneIsFiledAndRestoreSkippedBringsEveryCardBack() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        viewModel.index = 2
        viewModel.dismiss(viewModel.cards[2], feedback: DeckFeedback(verdict: .skip))
        XCTAssertEqual(viewModel.currentPage?.id, "close", "dismissing the last card before close lands on close")
        viewModel.dismiss(viewModel.cards[1], feedback: DeckFeedback(verdict: .skip))
        XCTAssertEqual(viewModel.answeredCount, 0)
        XCTAssertTrue(viewModel.hasChanges)
        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: morning)
        XCTAssertEqual(payload.answers.map(\.card), ["book", "wiki"])

        viewModel.restoreSkipped()
        XCTAssertEqual(viewModel.skippedCount, 0)
        XCTAssertEqual(viewModel.visiblePages.count, 4)
        XCTAssertEqual(viewModel.answers, [:])
    }

    // MARK: - Style signals

    @MainActor
    func testToggleStyleTwiceClears() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        let book = try XCTUnwrap(viewModel.cards.first { $0.id == "book" })
        viewModel.toggleStyle(.tooLong, on: book)
        viewModel.toggleStyle(.voice, on: book)
        viewModel.setStyleNote("  say it plainly ", on: book)
        XCTAssertEqual(viewModel.signals.style["book"], DeckStyleMark(chips: ["too-long", "voice"], note: "say it plainly"))
        XCTAssertEqual(store.signals(for: server, date: "2026-10-04", kind: "morning"), viewModel.signals, "kept as a draft")
        viewModel.setStyleNote("", on: book)
        XCTAssertEqual(viewModel.signals.style["book"]?.note, "say it plainly", "reopening the sheet with an empty note keeps his words")
        viewModel.toggleStyle(.tooLong, on: book)
        viewModel.toggleStyle(.voice, on: book)
        XCTAssertTrue(viewModel.signals.isEmpty)
    }

    @MainActor
    func testFilingSendsSignalsAndUsageAloneIsNoChange() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let book = try XCTUnwrap(viewModel.cards.first { $0.id == "book" })
        viewModel.toggleStyle(.jargon, on: book)
        _ = await viewModel.file()
        XCTAssertEqual(client.fileRequests.first?.answers.style, [DeckSignalRows.Style(card: "book", chips: ["jargon"], note: nil)])
        XCTAssertFalse(viewModel.hasChanges)
        viewModel.choose("a", on: book)
        XCTAssertTrue(viewModel.hasChanges, "a pick after filing asks to file again")
    }

    @MainActor
    func testUndoAfterFilingMarksChanges() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: try XCTUnwrap(viewModel.cards.first { $0.id == "book" }))
        _ = await viewModel.file()
        XCTAssertFalse(viewModel.hasChanges)
        viewModel.undoLearned("wiki.length.shorter")
        XCTAssertTrue(viewModel.hasChanges, "the close card offers to file the undo")
        XCTAssertEqual(viewModel.signals.undo, ["wiki.length.shorter"])
        viewModel.undoLearned("wiki.length.shorter")
        XCTAssertFalse(viewModel.hasChanges)
        XCTAssertEqual(viewModel.signals.undo, [])
    }

    @MainActor
    func testVariantCardAndPick() async throws {
        let viewModel = try await loadedViewModel(DeckVariantTests.deckJSON)
        let card = try XCTUnwrap(viewModel.variantCard)
        XCTAssertEqual(card.id, "pick-1", "the first card with a variant")
        viewModel.choose("b", on: card)
        XCTAssertEqual(viewModel.signals.pick, DeckPick(card: "pick-1", chose: "b"))
        viewModel.choose("a", on: card)
        XCTAssertEqual(viewModel.signals.pick, DeckPick(card: "pick-1", chose: "a"), "choosing the other face replaces it")
        viewModel.choose("a", on: card)
        XCTAssertNil(viewModel.signals.pick, "choosing it again clears the pick")
    }

    @MainActor
    func testUsageFoldsIntoSignals() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        viewModel.screenAppeared()
        viewModel.index = 1
        viewModel.showCard(viewModel.currentCardID)
        viewModel.reachedEnd("book")
        viewModel.reachedEnd("wiki")  // not on screen: ignored
        viewModel.opened("map", on: "book")
        viewModel.opened("map", on: "book")
        viewModel.opened("source", on: "book")
        viewModel.showCard(nil)
        let usage = try XCTUnwrap(viewModel.signals.usage["book"])
        XCTAssertTrue(usage.reachedEnd)
        XCTAssertEqual(usage.opened, ["map", "source"])
        XCTAssertGreaterThanOrEqual(usage.seconds, 0)
        XCTAssertNil(viewModel.signals.usage["wiki"])
    }

    @MainActor
    func testFiledUsageCarriesAnswerLength() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let book = try XCTUnwrap(viewModel.cards.first { $0.id == "book" })
        viewModel.showCard("book")
        viewModel.opened("map", on: "book")  // the test clock stands still, so time alone makes no usage row
        viewModel.setText("Twelve chars", for: book)
        viewModel.showCard(nil)
        _ = await viewModel.file()
        XCTAssertEqual(client.fileRequests.first?.answers.usage?.first?.answerChars, 12)
    }

    @MainActor
    func testFilingCountsTheTimeOnTheCardOnScreen() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        var clock = morning
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock })
        await viewModel.load()
        viewModel.screenAppeared()
        viewModel.showCard("book")
        clock += 30
        _ = await viewModel.file()
        XCTAssertEqual(client.fileRequests.first?.answers.usage?.first { $0.card == "book" }?.seconds, 30)
        clock += 5
        viewModel.showCard(nil)
        XCTAssertEqual(viewModel.signals.usage["book"]?.seconds, 35, "the clock runs on after filing")
    }

    @MainActor
    func testAnUnfiledDeckReopensOnThePageHeLeft() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        let first = makeViewModel(client)
        await first.load()
        first.screenAppeared()
        first.index = 2
        let page = try XCTUnwrap(first.currentPage?.id)
        first.screenDisappeared()

        let again = makeViewModel(client)
        again.showKeptCopy()
        XCTAssertEqual(again.currentPage?.id, page, "from the device copy, before any read")
        await again.appeared()
        XCTAssertEqual(again.currentPage?.id, page)
        XCTAssertNil(store.place(for: URL(string: "https://other.example")!, date: "2026-10-04", kind: "morning"))

        again.index = 0
        again.screenDisappeared()
        XCTAssertNil(store.place(for: server, date: "2026-10-04", kind: "morning"), "the first page is where it opens anyway")
    }

    @MainActor
    func testPrefetchKeepsTodaysBriefOnceAndOnlyBeforeItIsFiled() async throws {
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        await DailyDeckViewModel.prefetchToday(server: server, client: client, store: store, now: morning)
        XCTAssertTrue(client.listedPaths.isEmpty, "no workspace chosen, nothing read")
        store.setWorkspace("/vault", for: server)
        store.setSession("s1", for: server, date: "2026-10-03")
        await DailyDeckViewModel.prefetchToday(server: server, client: client, store: store, now: morning)
        XCTAssertNotNil(store.deckCopy(for: server, date: "2026-10-04", kind: "morning"))
        let reads = client.readPaths.count
        await DailyDeckViewModel.prefetchToday(server: server, client: client, store: store, now: morning)
        XCTAssertEqual(client.readPaths.count, reads, "the copy is here")
        XCTAssertTrue(client.createdWorkspaces.isEmpty, "a prefetch never makes a session")
    }

    @MainActor
    func testReachedEndCountsTheCardOnScreenWhateverOrderTheViewsReport() async throws {
        let viewModel = try await loadedViewModel(Self.feedbackDeckJSON)
        viewModel.reachedEnd("book")  // drawn as the next card under the headline: ignored
        XCTAssertNil(viewModel.signals.usage["book"])
        viewModel.index = 1  // swiped to it; the card view re-reports its end before the deck view calls showCard
        viewModel.reachedEnd("book")
        XCTAssertEqual(viewModel.signals.usage["book"]?.reachedEnd, true)
    }

    @MainActor
    func testTheClockRunsWhileTheDeckOrItsOpenCardIsOnScreen() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.feedbackDeckJSON)
        var clock = morning
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock })
        await viewModel.load()
        viewModel.screenAppeared()
        viewModel.index = 1
        viewModel.showCard(viewModel.currentCardID)
        clock += 10
        viewModel.screenAppeared()     // the card opens full screen
        viewModel.screenDisappeared()  // the deck under it goes away
        clock += 20
        viewModel.scenePhaseChanged(active: false)
        clock += 600                   // backgrounded
        viewModel.scenePhaseChanged(active: true)
        clock += 5
        viewModel.screenDisappeared()  // the open card closes...
        clock += 100                   // ...and nothing shows the deck (another tab)
        viewModel.screenAppeared()
        clock += 5
        viewModel.showCard(nil)
        XCTAssertEqual(viewModel.signals.usage["book"]?.seconds, 40)
    }

    // MARK: Landing a written answer

    @MainActor
    func testWordsTypedInTheSheetDoNotShowOnTheCardUntilItCloses() async throws {
        let viewModel = try await loadedViewModel(Self.deckJSON)
        let card = viewModel.cards[1]
        let pip = { viewModel.progressPips.first { $0.id == viewModel.visiblePages[1].id }?.isAnswered }
        XCTAssertEqual(viewModel.visiblePages[1].id, DeckPage.card(card).id)

        viewModel.beginWriting(card)
        viewModel.setText("Ship it today.", for: card)
        XCTAssertEqual(viewModel.answer(for: card)?.text, "Ship it today.", "the words are kept as they are typed")
        XCTAssertNil(viewModel.shownText(for: card), "but the card behind the sheet stays as it was")
        XCTAssertEqual(pip(), false)
        XCTAssertEqual(viewModel.landing.count, 0)

        XCTAssertTrue(viewModel.endWriting(card))
        XCTAssertEqual(viewModel.shownText(for: card), "Ship it today.")
        XCTAssertEqual(pip(), true)
        XCTAssertEqual(viewModel.landing.count, 1)
        XCTAssertEqual(viewModel.landing.card, card.id)
    }

    @MainActor
    func testClosingTheSheetWithNothingNewLandsNothing() async throws {
        let viewModel = try await loadedViewModel(Self.deckJSON)
        let card = viewModel.cards[1]
        viewModel.beginWriting(card)
        XCTAssertFalse(viewModel.endWriting(card), "opened and closed")

        viewModel.setText("Ship it.", for: card)
        viewModel.beginWriting(card)
        viewModel.setText("Ship it. ", for: card)
        XCTAssertFalse(viewModel.endWriting(card), "only a trailing space")

        viewModel.beginWriting(card)
        viewModel.setText("", for: card)
        XCTAssertFalse(viewModel.endWriting(card), "emptied: nothing lands")
        XCTAssertEqual(viewModel.landing.count, 0)
        XCTAssertFalse(viewModel.endWriting(card), "a second close has nothing to end")
    }

    @MainActor
    func testALandedAnswerAsksWhatItConnectsToOnce() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.connectionsAnswer = .success([BrainRef(module: .wiki, id: "wiki/shipping.md", title: "Shipping")])
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[1]

        viewModel.beginWriting(card)
        viewModel.setText(" Ship it today. ", for: card)
        XCTAssertTrue(client.connectionRequests.isEmpty, "typing asks nothing")
        viewModel.endWriting(card)
        await viewModel.connectionLookup(for: card)?.value

        XCTAssertEqual(client.connectionRequests.map(\.text), ["Ship it today."])
        XCTAssertEqual(client.connectionRequests.first?.date, "2026-10-04")
        XCTAssertEqual(viewModel.connections[card.id]?.pages.map(\.id), ["wiki/shipping.md"])
    }

    @MainActor
    func testConnectionsForWordsThatHaveSinceChangedAreDropped() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.connectionsAnswer = .success([BrainRef(module: .wiki, id: "wiki/shipping.md", title: "Shipping")])
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[1]
        let (held, release) = AsyncStream<Void>.makeStream()
        client.connectionsGate = { for await _ in held { break } }

        viewModel.beginWriting(card)
        viewModel.setText("Ship it today.", for: card)
        viewModel.endWriting(card)
        let lookup = viewModel.connectionLookup(for: card)
        // He edits the answer while the lookup is out.
        viewModel.setText("Rest today.", for: card)
        release.yield()
        await lookup?.value

        XCTAssertNil(viewModel.connections[card.id], "an answer never wears another answer's connections")
    }

    @MainActor
    func testAServerWithoutTheRouteShowsNoConnectionsAndIsAskedOnce() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[1]
        viewModel.beginWriting(card)
        viewModel.setText("Ship it today.", for: card)
        XCTAssertTrue(viewModel.endWriting(card), "the answer still lands")
        await viewModel.connectionLookup(for: card)?.value
        XCTAssertNil(viewModel.connections[card.id])

        viewModel.beginWriting(card)
        viewModel.setText("Ship it tomorrow.", for: card)
        XCTAssertTrue(viewModel.endWriting(card))
        XCTAssertNil(viewModel.connectionLookup(for: card), "a server that said 404 isn't asked again")
        XCTAssertEqual(client.connectionRequests.count, 1)
    }

    @MainActor
    func testANewAnswerDropsTheOldConnectionsAndCountsOnItsOwnCard() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.connectionsAnswer = .success([BrainRef(module: .wiki, id: "wiki/shipping.md", title: "Shipping"),
                                             BrainRef(module: .wiki, id: "", title: "No page")])
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[1], other = viewModel.cards[3]

        viewModel.beginWriting(card)
        viewModel.setText("Ship it today.", for: card)
        viewModel.endWriting(card)
        await viewModel.connectionLookup(for: card)?.value
        XCTAssertEqual(viewModel.connections[card.id]?.pages.map(\.id), ["wiki/shipping.md"], "a page with no id is dropped")

        // He opens the sheet again: the lookup's words are still what the card shows.
        viewModel.beginWriting(card)
        viewModel.setText("Ship it today, then rest.", for: card)
        XCTAssertNotNil(viewModel.connections[card.id], "typing leaves the card as it was")
        viewModel.endWriting(card)
        XCTAssertNil(viewModel.connections[card.id], "new words: the old connections are gone until theirs come")
        await viewModel.connectionLookup(for: card)?.value
        XCTAssertEqual(client.connectionRequests.map(\.text), ["Ship it today.", "Ship it today, then rest."])

        viewModel.beginWriting(other)
        viewModel.setText("Still true.", for: other)
        viewModel.endWriting(other)
        XCTAssertEqual(viewModel.landing.perCard[card.id], 2, "another card's landing never replays this card's seal")
        XCTAssertEqual(viewModel.landing.perCard[other.id], 1)
        XCTAssertEqual(viewModel.landing.count, 3)

        viewModel.beginWriting(card)
        viewModel.setText("", for: card)
        viewModel.endWriting(card)
        XCTAssertNil(viewModel.connections[card.id], "a cleared answer connects to nothing")
    }

    @MainActor
    func testConnectionsThatComeBackWhileTheSheetIsOpenAgainAreKept() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.connectionsAnswer = .success([BrainRef(module: .wiki, id: "wiki/shipping.md", title: "Shipping")])
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[1]
        let (held, release) = AsyncStream<Void>.makeStream()
        client.connectionsGate = { for await _ in held { break } }

        viewModel.beginWriting(card)
        viewModel.setText("Ship it today.", for: card)
        viewModel.endWriting(card)
        let lookup = viewModel.connectionLookup(for: card)
        viewModel.beginWriting(card)
        viewModel.setText("Ship it today!", for: card)
        release.yield()
        await lookup?.value
        XCTAssertNotNil(viewModel.connections[card.id], "the card still shows the landed words")

        viewModel.setText("Ship it today.", for: card)
        XCTAssertFalse(viewModel.endWriting(card), "back to the landed words: nothing new")
        XCTAssertNotNil(viewModel.connections[card.id])
    }

    @MainActor
    func testAnotherDaysDeckNeverWearsThisDaysHoldOrConnections() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-03.morning.json", "2026-10-04.morning.json"], deck: Self.deckJSON)
        client.connectionsAnswer = .success([BrainRef(module: .wiki, id: "wiki/shipping.md", title: "Shipping")])
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[1]
        viewModel.beginWriting(card)
        viewModel.setText("Ship it today.", for: card)
        viewModel.endWriting(card)
        await viewModel.connectionLookup(for: card)?.value
        XCTAssertNotNil(viewModel.connections[card.id])
        viewModel.beginWriting(card)

        await viewModel.show(date: "2026-10-03")

        XCTAssertNil(viewModel.connections[card.id], "the same card id on another day")
        XCTAssertNil(viewModel.writingHold)
        XCTAssertFalse(viewModel.endWriting(card), "the other day's sheet lands nothing here")
    }

    func testConnectionsDecodeTolerantly() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let json = #"{"connections": [{"module": "wiki", "id": "wiki/a.md", "title": "A", "tags": ["x"], "extra": 1},"# +
            #"{"module": "a-module-from-the-future", "id": "x"}, 7, {"module": "people", "id": "crm/contacts/B.md"}], "more": true}"#
        let decoded = try decoder.decode(BriefConnections.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.connections.map(\.id), ["wiki/a.md", "crm/contacts/B.md"])
        XCTAssertEqual(try decoder.decode(BriefConnections.self, from: Data("{}".utf8)).connections, [])
    }

    func testTwoPagesWithOneTitleShowAsOneConnection() throws {
        let json = #"{"connections": [{"module": "people", "id": "crm/contacts/Sam Lee.md", "title": "Sam Lee"},"# +
            #"{"module": "wiki", "id": "wiki/sam-lee.md", "title": "sam lee"}, {"module": "wiki", "id": "wiki/b.md", "title": "B"}]}"#
        let decoded = try JSONDecoder().decode(BriefConnections.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.connections.map(\.id), ["crm/contacts/Sam Lee.md", "wiki/b.md"], "the nearer page keeps the name")
    }

    func testOnlyAJustLandedAnswerOrJustFoundConnectionsLightUp() {
        let now = Date(timeIntervalSince1970: 1_000)
        let landing = DeckLanding(count: 1, card: "a", at: now)
        XCTAssertTrue(landing.isFresh(for: "a", now: now.addingTimeInterval(0.5)))
        XCTAssertFalse(landing.isFresh(for: "b", now: now), "another card's landing")
        XCTAssertFalse(landing.isFresh(for: "a", now: now.addingTimeInterval(10)), "drawn again later, it is simply there")
        let found = DeckConnections(pages: [], at: now)
        XCTAssertTrue(found.isFresh(now: now.addingTimeInterval(1)))
        XCTAssertFalse(found.isFresh(now: now.addingTimeInterval(10)))
    }

    @MainActor
    private func loadedViewModel(_ json: String) async throws -> DailyDeckViewModel {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: json)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .ready)
        return viewModel
    }

    static let feedbackDeckJSON = """
    {"date": "2026-10-04", "kind": "morning", "cards": [
      {"id": "headline", "type": "headline", "title": "Rest is part of the training"},
      {"id": "book", "type": "reflect", "kind": "book", "title": "Four Thousand Weeks", "body": "A quote.",
       "question": "First?", "alt_questions": ["Second?", "Third?"], "reason": "Fits today's thread"},
      {"id": "wiki", "type": "reflect", "kind": "on_this_day", "title": "Oct 8, 2025", "question": "Own?"},
      {"id": "close", "type": "close"}
    ]}
    """

    // MARK: - Journal calendar

    func testMonthGridPadsToTheFirstWeekday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1  // Sunday
        let grid = DailyDeckJournal.grid(year: 2026, month: 10, calendar: calendar)  // Oct 1 2026 is a Thursday
        XCTAssertEqual(grid.prefix(5).map { $0 }, [nil, nil, nil, nil, 1])
        XCTAssertEqual(grid.compactMap { $0 }.count, 31)
        calendar.firstWeekday = 2  // Monday
        XCTAssertEqual(DailyDeckJournal.grid(year: 2026, month: 10, calendar: calendar).prefix(4).map { $0 }, [nil, nil, nil, 1])
    }

    func testReadableEntryDropsFrontMatterAndAgentMarkers() {
        let text = "---\ntype: journal\n---\n# 2026-10-05\n\n<!-- brain:briefing generated=x -->\nGood morning.\n<!-- brain:deck 2026-10-05 morning -->\n- Ship it."
        XCTAssertEqual(DailyDeckJournal.readable(text), "# 2026-10-05\n\nGood morning.\n- Ship it.")
    }

    func testFiledDaysComeFromAnswersFiles() {
        XCTAssertEqual(DailyDeckViewModel.filedDates(in: ["2026-10-04.morning.json", "2026-10-04.morning.answers.json",
                                                         "2026-10-05.morning.json", "2026-10-05.morning.filed.json"], kind: "morning"),
                       ["2026-10-04"])
    }

    @MainActor
    func testJournalDaysFindTheMonthFolderAndEntry() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.listings["journal/2026"] = ["03-March", "10-October"]
        client.listings["journal/2026/10-October"] = ["2026-10-01.md", "2026-10-04.md", "notes.txt"]
        client.files["journal/2026/10-October/2026-10-04.md"] = "# 2026-10-04\n<!-- brain:deck x -->\n- Ran."
        let viewModel = makeViewModel(client)
        await viewModel.load()

        let days = await viewModel.journalDays(year: 2026, month: 10)
        XCTAssertEqual(days, ["2026-10-01", "2026-10-04"])
        let none = await viewModel.journalDays(year: 2026, month: 11)
        XCTAssertEqual(none, [])
        let entry = try await viewModel.journalEntry(for: "2026-10-04")
        XCTAssertEqual(entry, "# 2026-10-04\n- Ran.")
    }

    // MARK: - Diagrams

    static let diagramDeckJSON = """
    {"date": "2026-10-04", "kind": "morning", "cards": [
      {"id": "email", "type": "item", "kind": "email", "title": "api gateway", "ref": {"link": "email_ingest/summaries/api-gateway-summary.md"}},
      {"id": "pick-2", "type": "reflect", "kind": "media", "title": "Elasticsearch", "ref": {"link": "wiki/sources/elastic-search", "pool": "media:elastic-search"}},
      {"id": "quote", "type": "reflect", "kind": "quote", "title": "Marcus Aurelius", "ref": {"pool": "quote:abc"}}
    ]}
    """

    static let diagramIndexJSON = """
    {"version": 1, "diagrams": [
      {"topic": "api-gateway", "title": "API gateway", "keys": ["email_ingest/summaries/api-gateway-summary", "media:api-gateway"]},
      {"topic": "elasticsearch", "title": "Elasticsearch", "keys": ["media:elastic-search"]}
    ]}
    """

    @MainActor
    func testDiagramChipsComeFromTheVaultIndexAndFragmentsAreReadOnce() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.diagramDeckJSON)
        client.files[BriefDiagramIndex.path] = Self.diagramIndexJSON
        client.files["diagrams/api-gateway.html"] = "<title>API gateway</title><p>Router</p>"
        let viewModel = makeViewModel(client)

        await viewModel.load()

        let cards = viewModel.cards
        XCTAssertEqual(viewModel.diagram(for: cards[0])?.topic, "api-gateway", "an email card matches by its link")
        XCTAssertEqual(viewModel.diagram(for: cards[1])?.topic, "elasticsearch", "a pool card matches by its pool key")
        XCTAssertNil(viewModel.diagram(for: cards[2]))

        let entry = try XCTUnwrap(viewModel.diagram(for: cards[0]))
        let first = try await viewModel.diagramFragment(entry)
        let second = try await viewModel.diagramFragment(entry)
        XCTAssertEqual(first, "<title>API gateway</title><p>Router</p>")
        XCTAssertEqual(second, first)
        XCTAssertEqual(client.readPaths.filter { $0 == "diagrams/api-gateway.html" }.count, 1)
    }

    private func pieceCard(_ json: String) throws -> DeckCard {
        try JSONDecoder().decode(DeckCard.self, from: Data(json.utf8))
    }

    func testAPieceCardDecodesItsArgumentAndLeadsWithTheHeadline() throws {
        let item = try pieceCard("""
        {"id": "youtube", "type": "item", "kind": "youtube", "title": "RAG isn't dead.", "source": "Learn RAG · 3 hours · 15 parts",
         "context": "How it gets there.", "body": null,
         "piece": {"map": "rag", "meta": "3 hours · 15 parts",
                   "steps": [{"name": "Basics", "claim": "Index, fetch, prompt.", "span": "Parts 1–2 · from 0:00"},
                             {"claim": "  "}, {"claim": "Grade what came back."}, {"nope": 1}],
                   "quotes": [{"text": "RAG is not dead but it will change", "at": "Part 14 · ~2:36"}, {"text": ""}]}}
        """)
        let piece = try XCTUnwrap(item.piece)
        XCTAssertEqual(piece.steps.map(\.claim), ["Index, fetch, prompt.", "Grade what came back."], "blank and broken steps drop")
        XCTAssertEqual(piece.steps[0].span, "Parts 1–2 · from 0:00")
        XCTAssertNil(piece.steps[1].span)
        XCTAssertEqual(piece.quotes.map(\.text), ["RAG is not dead but it will change"])
        let text = DeckCardText(item)
        XCTAssertEqual(text.lead, "RAG isn't dead.")
        XCTAssertEqual(text.attribution, "Learn RAG · 3 hours · 15 parts")
        XCTAssertEqual(text.detail, "How it gets there.")

        let noSteps = try pieceCard(#"{"id": "x", "type": "item", "piece": {"steps": [], "quotes": [{"text": "q"}]}}"#)
        XCTAssertNil(noSteps.piece, "a piece with no argument isn't drawn")
    }

    func testAMapEntryIsLabelledAsAMap() throws {
        let index = BriefDiagramIndex.decode("""
        {"version": 1, "diagrams": [
          {"topic": "map-rag", "title": "The map: RAG", "kind": "map", "keys": ["video:rag"]},
          {"topic": "kafka", "title": "Kafka", "keys": ["media:kafka"]}
        ]}
        """)
        XCTAssertEqual(index.diagrams.map(\.isMap), [true, false])
        let pick = try pieceCard(#"{"id": "pick-1", "type": "reflect", "ref": {"pool": "video:rag"}}"#)
        XCTAssertEqual(index.diagram(for: pick)?.topic, "map-rag")
    }

    func testAPieceCardShowsItsMapThenItsTopicDiagram() throws {
        let index = BriefDiagramIndex.decode("""
        {"version": 1, "diagrams": [
          {"topic": "rag-pipeline", "title": "RAG pipeline", "keys": ["video:rag", "media:other"]},
          {"topic": "rag-2", "title": "Another", "keys": ["video:rag"]},
          {"topic": "map-rag", "title": "The map: RAG", "kind": "map", "keys": ["video:rag"]}
        ]}
        """)
        let pick = try pieceCard(#"{"id": "pick-1", "type": "reflect", "ref": {"pool": "video:rag"}}"#)
        XCTAssertEqual(index.diagrams(for: pick).map(\.topic), ["map-rag", "rag-pipeline"], "the map, then one diagram")
        let other = try pieceCard(#"{"id": "pick-2", "type": "reflect", "ref": {"pool": "media:other"}}"#)
        XCTAssertEqual(index.diagrams(for: other).map(\.topic), ["rag-pipeline"])
    }

    @MainActor
    func testAVaultWithoutDiagramsShowsNoChips() async throws {
        let viewModel = try await loadedViewModel(Self.diagramDeckJSON)
        XCTAssertTrue(viewModel.cards.allSatisfy { viewModel.diagram(for: $0) == nil })
    }

    // MARK: - Appearing again

    /// Coming back from a Goal, Brain, Meals or Body page a card opened: the deck, its page and
    /// its cards stay, and nothing is read again.
    @MainActor
    func testAppearingAgainKeepsTheDeckAndItsPage() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let clock = TestDeckClock(morning)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock.now })
        await viewModel.appeared()
        XCTAssertEqual(viewModel.state, .ready)
        viewModel.index = 2
        let (reads, listings) = (client.readPaths.count, client.listedPaths.count)

        clock.now = morning.addingTimeInterval(60)
        await viewModel.appeared()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(viewModel.index, 2, "still on the card it was on")
        XCTAssertEqual(client.readPaths.count, reads, "a fresh deck isn't read again")
        XCTAssertEqual(client.listedPaths.count, listings)
    }

    /// A deck on screen past `revalidateAfter` is read again without the spinner, and stays on its card
    /// even when the deck changed on the server.
    @MainActor
    func testAStaleDeckIsReadAgainInPlace() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let clock = TestDeckClock(morning)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock.now })
        await viewModel.appeared()
        viewModel.index = 3
        let page = viewModel.currentPage?.id
        viewModel.setText("Typed before leaving.", for: viewModel.cards[1])

        client.files["briefs/2026-10-04.morning.json"] = Self.deckJSON.replacingOccurrences(of: "Sun, Oct 4", with: "Sunday")
        let seen = StateLog()
        client.readGate = { await MainActor.run { seen.states.append(viewModel.state) } }
        clock.now = morning.addingTimeInterval(DailyDeckViewModel.revalidateAfter + 1)
        await viewModel.appeared()

        XCTAssertEqual(seen.states.first, .ready, "the deck stays up while it is read again")
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(viewModel.cards.first?.title, "Sunday", "the server's newer deck shows")
        XCTAssertEqual(viewModel.currentPage?.id, page, "on the same card")
        XCTAssertEqual(viewModel.answer(for: viewModel.cards[1])?.text, "Typed before leaving.")

        // A read that fails keeps what's on screen.
        client.readGate = nil
        client.listingErrors[DailyDeckPaths.directory] = URLError(.notConnectedToInternet)
        clock.now = clock.now.addingTimeInterval(DailyDeckViewModel.revalidateAfter + 1)
        await viewModel.appeared()
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertFalse(viewModel.isOfflineCopy)
        XCTAssertEqual(viewModel.currentPage?.id, page)
    }

    /// Back on a new day, a screen left on yesterday's brief opens today's from its first card.
    @MainActor
    func testAppearingOnANewDayLoadsItsBrief() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-05.morning.json"], deck: Self.deckJSON)
        let clock = TestDeckClock(morning)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock.now })
        await viewModel.appeared()
        viewModel.index = 2

        clock.now = morning.addingTimeInterval(24 * 60 * 60)
        await viewModel.appeared()

        XCTAssertEqual(viewModel.date, "2026-10-05")
        XCTAssertEqual(viewModel.index, 0)
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertTrue(client.readPaths.contains("briefs/2026-10-05.morning.json"))
    }

    // MARK: - Drafts

    /// Typing (and dictation's partials) changes `answers` at once; the store is written once it settles,
    /// or right away when the screen leaves, the app backgrounds, or the deck is filed.
    @MainActor
    func testAnswersAreSavedOnceTypingSettlesOrTheScreenLeaves() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let now = morning
        let held = DailyDeckViewModel(server: server, client: client, store: store, now: { now }, draftDelay: .seconds(3600))
        await held.load()
        let card = held.cards[1]

        held.setText("S", for: card)
        held.setText("Sh", for: card)
        held.setText("Ship", for: card)
        XCTAssertEqual(held.answer(for: card)?.text, "Ship")
        XCTAssertTrue(store.answers(for: server, date: "2026-10-04", kind: "morning").isEmpty, "no write per keystroke")

        held.screenAppeared()
        held.screenDisappeared()
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")[card.id]?.text, "Ship")

        held.setText("Ship it", for: card)
        held.scenePhaseChanged(active: false)
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")[card.id]?.text, "Ship it")

        let settles = DailyDeckViewModel(server: server, client: client, store: store, now: { now }, draftDelay: .zero)
        await settles.load()
        settles.setText("Ship it today", for: card)
        await settles.draftSave?.value
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")[card.id]?.text, "Ship it today")
    }

    /// Filing sends what's typed even before it settles, and opening another day keeps it with its own deck.
    @MainActor
    func testFilingAndOpeningAnotherDaySaveTheDraftFirst() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-03.morning.json"], deck: Self.deckJSON)
        let now = morning
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { now }, draftDelay: .seconds(3600))
        await viewModel.load()
        let card = viewModel.cards[1]

        viewModel.setText("Ship it.", for: card)
        await viewModel.show(date: "2026-10-03")
        XCTAssertEqual(store.answers(for: server, date: "2026-10-04", kind: "morning")[card.id]?.text, "Ship it.")
        XCTAssertNil(viewModel.answer(for: card), "the other day's deck has its own answers")

        await viewModel.show(date: "2026-10-04")
        XCTAssertEqual(viewModel.answer(for: card)?.text, "Ship it.")
        viewModel.setText("Ship it today.", for: card)
        _ = await viewModel.file()
        XCTAssertEqual(client.fileRequests.last?.answers.answers.first { $0.card == card.id }?.text, "Ship it today.")
        XCTAssertTrue(store.answers(for: server, date: "2026-10-04", kind: "morning").isEmpty, "filed, so no draft is left")
    }

    /// The stack's pages hang on Not for Me and the week's question, never on the words being typed.
    @MainActor
    func testTypingAnAnswerDoesNotRedrawTheStack() async throws {
        store.setWorkspace("/vault", for: server)
        let viewModel = makeViewModel(ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON))
        await viewModel.load()
        let card = viewModel.cards[1]

        let typed = Flag()
        withObservationTracking { _ = viewModel.visiblePages } onChange: { typed.value = true }
        viewModel.setText("Typing away", for: card)
        XCTAssertFalse(typed.value)

        let skipped = Flag()
        withObservationTracking { _ = viewModel.visiblePages } onChange: { skipped.value = true }
        viewModel.dismiss(card, feedback: DeckFeedback(verdict: .skip, reasons: [], note: nil))
        XCTAssertTrue(skipped.value)
        XCTAssertFalse(viewModel.visiblePages.contains { $0.id == card.id })
        XCTAssertEqual(viewModel.skippedCount, 1)
    }

    // MARK: - Side reads

    /// The calendar lists a year's month folders once per screen; sleep is read once while fresh, and
    /// Reload reads both again.
    @MainActor
    func testJournalListingAndSleepAreReadOncePerScreen() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.listings["journal/2026"] = ["09-September", "10-October"]
        client.listings["journal/2026/10-October"] = ["2026-10-04.md"]
        client.listings["journal/2026/09-September"] = ["2026-09-30.md"]
        client.files[SleepHistoryPaths.history] = "not json"
        let viewModel = makeViewModel(client)
        await viewModel.load()

        _ = await viewModel.journalDays(year: 2026, month: 10)
        _ = await viewModel.journalDays(year: 2026, month: 9)
        _ = try await viewModel.journalEntry(for: "2026-10-04")
        XCTAssertEqual(client.listedPaths.filter { $0 == "journal/2026" }.count, 1)

        let sleepReads = { client.readPaths.filter { $0 == SleepHistoryPaths.history }.count }
        _ = try? await viewModel.sleepHistory()
        _ = try? await viewModel.sleepHistory()
        XCTAssertEqual(sleepReads(), 2, "a read that fails isn't kept")
        client.files[SleepHistoryPaths.history] = #"{"columns":["date","sleep_hours"],"nights":[["2026-10-03",7.5]],"stages":{}}"#
        let history = try await viewModel.sleepHistory()
        XCTAssertEqual(history?.nights.count, 1)
        _ = try await viewModel.sleepHistory()
        XCTAssertEqual(sleepReads(), 3, "a fresh read serves the next sheet")

        await viewModel.reload()
        _ = await viewModel.journalDays(year: 2026, month: 10)
        _ = try await viewModel.sleepHistory()
        XCTAssertEqual(client.listedPaths.filter { $0 == "journal/2026" }.count, 2, "Reload lists again")
        XCTAssertEqual(sleepReads(), 4)
    }

    // MARK: - Housekeeping

    @MainActor
    func testTheBriefReusesOneReadingSessionDayAfterDay() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-05.morning.json"], deck: Self.deckJSON)
        let clock = TestDeckClock(morning)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { clock.now })
        await viewModel.load()
        XCTAssertEqual(client.createdWorkspaces.count, 1)

        clock.now = morning.addingTimeInterval(24 * 60 * 60)
        await viewModel.refreshDay()
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(client.createdWorkspaces.count, 1, "a new day opens no new session: the file routes only need one")

        // A session the server lost is still replaced, once.
        client.vanished = ["new-1"]
        await viewModel.load()
        XCTAssertEqual(client.createdWorkspaces.count, 2)
        XCTAssertEqual(viewModel.state, .ready)
    }

    @MainActor
    func testTodaysBriefOpensFromItsSavedCopyWhenTheServerIsOut() async throws {
        store.setWorkspace("/vault", for: server)
        store.setWorkspace("/vault", for: otherServer)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-03.morning.json"], deck: Self.deckJSON)
        let online = makeViewModel(client)
        await online.load()
        XCTAssertEqual(online.state, .ready)
        XCTAssertFalse(online.isOfflineCopy)
        let cards = online.cards.map(\.id)

        client.listingErrors[DailyDeckPaths.directory] = URLError(.notConnectedToInternet)
        let offline = makeViewModel(client)
        await offline.load()
        XCTAssertEqual(offline.state, .ready, "today's brief can be reread without the server")
        XCTAssertTrue(offline.isOfflineCopy)
        XCTAssertEqual(offline.cards.map(\.id), cards)

        await offline.show(date: "2026-10-03")
        guard case .failed = offline.state else { return XCTFail("only today's brief is kept") }
        XCTAssertFalse(offline.isOfflineCopy)

        let elsewhere = DailyDeckViewModel(server: otherServer, client: client, store: store, now: { [morning] in morning })
        await elsewhere.load()
        guard case .failed = elsewhere.state else { return XCTFail("one server's copy never shows under another") }

        client.listingErrors = [:]
        await offline.show(date: "2026-10-04")
        XCTAssertFalse(offline.isOfflineCopy, "back online, the server's deck replaces the copy")

        store.remove(for: server)
        XCTAssertNil(store.deckCopy(for: server, date: "2026-10-04", kind: "morning"), "removing a server removes its copy")
    }

    /// Today's kept brief shows at once (no placeholder) while the server's is read, and File It waits for
    /// that read; the server's deck then replaces the copy in place, on the same card.
    @MainActor
    func testTodaysBriefOpensFromItsCopyThenReadsInPlace() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        await makeViewModel(client).load()  // keeps today's copy
        client.files["briefs/2026-10-04.morning.json"] = Self.deckJSON.replacingOccurrences(of: "Sun, Oct 4", with: "Sunday")

        let viewModel = makeViewModel(client)
        let seen = StateLog()
        let midRead = CopyReadLog()
        client.readGate = {
            await MainActor.run {
                seen.states.append(viewModel.state)
                midRead.title = midRead.title ?? viewModel.cards.first?.title
                midRead.canFile = midRead.canFile ?? viewModel.canFile
                midRead.isOfflineCopy = midRead.isOfflineCopy ?? viewModel.isOfflineCopy
            }
            if midRead.filed == nil { midRead.filed = .some(await viewModel.file()) }
        }
        await viewModel.load()

        XCTAssertEqual(seen.states.first, .ready, "the copy is up before the server answers")
        XCTAssertEqual(midRead.title, "Sun, Oct 4", "the device's copy")
        XCTAssertEqual(midRead.canFile, false, "filing waits for the server's deck")
        XCTAssertEqual(midRead.isOfflineCopy, false, "a copy being read again isn't offline")
        XCTAssertNotNil(midRead.filed, "File It was tried mid-read")
        XCTAssertNil(midRead.filed ?? nil, "File It does nothing until the read lands")
        XCTAssertTrue(client.fileRequests.isEmpty)

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(viewModel.cards.first?.title, "Sunday", "the server's deck replaces the copy")
        XCTAssertFalse(viewModel.isAwaitingLiveRead)
        XCTAssertFalse(viewModel.isOfflineCopy)
        XCTAssertTrue(viewModel.canFile)
    }

    /// A copy shown first whose read then fails stays up, marked as the offline copy.
    @MainActor
    func testACopyWhoseReadFailsBecomesTheOfflineCopy() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        await makeViewModel(client).load()

        client.listingErrors[DailyDeckPaths.directory] = URLError(.notConnectedToInternet)
        let viewModel = makeViewModel(client)
        let seen = StateLog()
        client.readGate = { await MainActor.run { seen.states.append(viewModel.state) } }
        await viewModel.load()

        XCTAssertFalse(seen.states.contains(.loading))
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertTrue(viewModel.isOfflineCopy, "the header says Offline copy")
        XCTAssertFalse(viewModel.isAwaitingLiveRead)
    }

    /// A server that answers with an error was reached: the copy stays up, but not as the offline copy.
    @MainActor
    func testACopyWhoseReadFailsOnAReachableServerIsNotTheOfflineCopy() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        await makeViewModel(client).load()

        client.listingErrors[DailyDeckPaths.directory] = URLError(.badServerResponse)
        let viewModel = makeViewModel(client)
        await viewModel.load()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertFalse(viewModel.isOfflineCopy)
        XCTAssertFalse(viewModel.isAwaitingLiveRead)
    }

    /// Choosing another workspace drops the last one's deck copy, so it never opens as the new one's brief.
    @MainActor
    func testChangingTheWorkspaceDropsTheLastWorkspacesCopy() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        await makeViewModel(client).load()
        XCTAssertNotNil(store.deckCopy(for: server, date: "2026-10-04", kind: "morning"))

        store.setWorkspace("/vault", for: server)
        XCTAssertNotNil(store.deckCopy(for: server, date: "2026-10-04", kind: "morning"), "the same workspace keeps it")
        store.setWorkspace("/other", for: server)
        XCTAssertNil(store.deckCopy(for: server, date: "2026-10-04", kind: "morning"))
    }

    /// A day the device hasn't kept, and a brief whose workspace isn't chosen, read behind the placeholder.
    @MainActor
    func testOnlyAKeptBriefInAChosenWorkspaceOpensFromItsCopy() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: ["/vault", "/other"],
                                             names: ["2026-10-04.morning.json", "2026-10-03.morning.json"], deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()

        let seen = StateLog()
        client.readGate = { await MainActor.run { seen.states.append(viewModel.state) } }
        await viewModel.show(date: "2026-10-03")
        XCTAssertEqual(seen.states.first, .loading, "only today's brief is kept")
        XCTAssertEqual(viewModel.state, .ready)

        store.setWorkspace(nil, for: server)
        let fresh = makeViewModel(client)
        await fresh.load()
        XCTAssertEqual(fresh.state, .needsWorkspace(["/vault", "/other"]), "a workspace being chosen never shows the last one's brief")
        XCTAssertFalse(fresh.isAwaitingLiveRead)
    }

    // MARK: - Motion

    /// The close card's success haptic plays from this counter: once per filing the server took.
    @MainActor
    func testOnlyAFilingTheServerTookCountsAsLanded() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .success(BriefFileResponse(ok: false, error: "journal locked"))
        let viewModel = makeViewModel(client)
        await viewModel.load()
        viewModel.setText("Ship it.", for: viewModel.cards[1])

        _ = await viewModel.file()
        XCTAssertEqual(viewModel.landedFilings, 0, "a filing the server refused lands nothing")

        client.filer = .failure(BriefFileError(message: "Filing failed: bad kind"))
        _ = await viewModel.file()
        XCTAssertEqual(viewModel.landedFilings, 0, "a filing that failed lands nothing")

        client.filer = .success(nil)
        let handedOff = await viewModel.file()
        XCTAssertEqual(handedOff, .openSession("new-2"), "no filer on the server: the agent files it from a message")
        XCTAssertTrue(viewModel.isFiled)
        XCTAssertEqual(viewModel.landedFilings, 0, "a message sent is not a filing landed")

        viewModel.setText("Ship it today.", for: viewModel.cards[1])
        client.filer = .success(BriefFileResponse(ok: true, summary: "Filed."))
        let result = await viewModel.file()
        XCTAssertEqual(result, .filed)
        XCTAssertEqual(viewModel.landedFilings, 1)
    }

    /// A brief this device kept is on screen before anything is awaited, so the screen's first frame is the
    /// deck and not the placeholder; a day it hasn't kept stays idle for the load to show the placeholder.
    @MainActor
    func testAKeptBriefShowsBeforeTheFirstRead() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        let cold = makeViewModel(client)
        cold.showKeptCopy()
        XCTAssertEqual(cold.state, .idle, "nothing kept yet: the load shows the placeholder")
        await cold.load()

        let viewModel = makeViewModel(client)
        viewModel.showKeptCopy()
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(viewModel.cards.first?.title, "Sun, Oct 4")
        XCTAssertTrue(viewModel.isAwaitingLiveRead, "the server's deck is still to be read")
        XCTAssertFalse(viewModel.canFile, "filing waits for that read")

        let seen = StateLog()
        client.readGate = { await MainActor.run { seen.states.append(viewModel.state) } }
        await viewModel.appeared()
        XCTAssertEqual(seen.states.first, .ready, "the read happens under the deck")
        XCTAssertFalse(seen.states.contains(.loading))
        XCTAssertFalse(viewModel.isAwaitingLiveRead)
        XCTAssertTrue(viewModel.canFile)
    }

    /// Filing writes the answers into this device's copy, so the brief reopens filed with its answers, and the
    /// server's read then changes nothing on screen.
    @MainActor
    func testAFiledBriefReopensFiledFromItsKeptCopy() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.deckJSON)
        client.filer = .success(BriefFileResponse(ok: true, summary: "Filed."))
        let first = makeViewModel(client)
        await first.load()
        first.setText("Ship it.", for: first.cards[1])
        let filed = await first.file()
        XCTAssertEqual(filed, .filed)

        // The server as the filing left it: the answers file beside the deck.
        let after = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-04.morning.answers.json"],
                                            deck: Self.deckJSON)
        after.files[DailyDeckPaths.answers(date: "2026-10-04", kind: "morning")] =
            try XCTUnwrap(client.fileRequests.first).answers.fileContent()
        let viewModel = makeViewModel(after)
        viewModel.showKeptCopy()

        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertTrue(viewModel.isFiled, "the first frame is the filed deck")
        XCTAssertFalse(viewModel.hasChanges)
        XCTAssertEqual(viewModel.answer(for: viewModel.cards[1])?.text, "Ship it.")
        let shown = viewModel.answers

        let seen = StateLog()
        after.readGate = { await MainActor.run { seen.states.append(viewModel.state) } }
        await viewModel.appeared()
        XCTAssertEqual(seen.states.first, .ready)
        XCTAssertFalse(viewModel.isAwaitingLiveRead, "the server's deck was read")
        XCTAssertTrue(viewModel.isFiled)
        XCTAssertFalse(viewModel.hasChanges)
        XCTAssertEqual(viewModel.answers, shown, "the read changes nothing on screen")
    }

    /// The selection haptic answers a chip's own tap flipping it in the same update, either way, and nothing else.
    func testAChoiceTicksOnlyWhenItsOwnTapFlipsIt() {
        let resting = ChoicePick(taps: 0, isSelected: false)
        XCTAssertTrue(ChoicePick.isPick(from: resting, to: ChoicePick(taps: 1, isSelected: true)), "a tap that picks")
        XCTAssertTrue(ChoicePick.isPick(from: ChoicePick(taps: 1, isSelected: true), to: ChoicePick(taps: 2, isSelected: false)),
                      "a tap that clears")
        XCTAssertFalse(ChoicePick.isPick(from: resting, to: ChoicePick(taps: 1, isSelected: false)), "a tap that changes nothing")
        // That tap leaves nothing armed: the flip that follows on its own is silent.
        XCTAssertFalse(ChoicePick.isPick(from: ChoicePick(taps: 1, isSelected: false), to: ChoicePick(taps: 1, isSelected: true)),
                       "a flip from a save answering, typing or a read")
        XCTAssertFalse(ChoicePick.isPick(from: ChoicePick(taps: 1, isSelected: true), to: ChoicePick(taps: 1, isSelected: false)),
                       "the neighbor a pick clears")
    }

    /// The close's ring draws once per deck: the card coming back finds it played, another deck doesn't.
    @MainActor
    func testAnEntrancePlaysOncePerDeck() async {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json", "2026-10-03.morning.json"],
                                             deck: Self.deckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        XCTAssertFalse(viewModel.hasPlayedEntrance(MonthCloseHero.entrance))

        viewModel.playedEntrance(MonthCloseHero.entrance)
        XCTAssertTrue(viewModel.hasPlayedEntrance(MonthCloseHero.entrance))
        XCTAssertFalse(viewModel.hasPlayedEntrance("another"))

        await viewModel.show(date: "2026-10-03")
        XCTAssertFalse(viewModel.hasPlayedEntrance(MonthCloseHero.entrance), "another deck plays its own")
        await viewModel.show(date: "2026-10-04")
        XCTAssertTrue(viewModel.hasPlayedEntrance(MonthCloseHero.entrance), "coming back doesn't replay it")
    }

    /// The pips row is drawn again only when a pip, the page on top or the ink changes.
    @MainActor
    func testProgressPipsCompareEqualUntilAPipOrThePageChanges() {
        let pips = [DeckProgressPips.Pip(id: "a", isAnswered: false), DeckProgressPips.Pip(id: "b", isAnswered: false)]
        let row = DeckProgressPips(pips: pips, index: 0, ink: .hxTextPrimary)
        XCTAssertEqual(row, DeckProgressPips(pips: pips, index: 0, ink: .hxTextPrimary))
        XCTAssertNotEqual(row, DeckProgressPips(pips: pips, index: 1, ink: .hxTextPrimary))
        XCTAssertNotEqual(row, DeckProgressPips(pips: pips, index: 0, ink: .hxTextSecondary))
        let answered = [DeckProgressPips.Pip(id: "a", isAnswered: true), pips[1]]
        XCTAssertNotEqual(row, DeckProgressPips(pips: answered, index: 0, ink: .hxTextPrimary))
    }

    /// Pips that fill together land one after another from the first new one; the rest don't wait.
    func testPipsThatFillTogetherLandOneAfterAnother() {
        XCTAssertEqual(DeckPips.landingDelay(of: 2, from: 2), 0, "the first to fill lands at once")
        XCTAssertEqual(DeckPips.landingDelay(of: 3, from: 2), HXMotion.dotStagger, accuracy: 0.0001)
        XCTAssertEqual(DeckPips.landingDelay(of: 4, from: 2), HXMotion.dotStagger * 2, accuracy: 0.0001)
        XCTAssertEqual(DeckPips.landingDelay(of: 0, from: 2), 0, "a pip that was filled already doesn't move")
        XCTAssertEqual(DeckPips.landingDelay(of: 1, from: 3), 0, "a pip that empties doesn't wait")
    }

    func testAHabitsSupportingInkIsNeverTheGlowFaded() {
        XCTAssertEqual(DeckPalette.book.secondaryInk, HermexPaper.knowledge.secondaryInk)
        XCTAssertEqual(DeckPalette.opener.secondaryInk, Color.hxTextSecondary, "a neutral card's supporting text is neutral")
    }

    // MARK: - Helpers

    @MainActor
    private func makeViewModel(_ client: ScriptedDailyDeckClient, feedback: (any FeedbackDataClient)? = nil) -> DailyDeckViewModel {
        let now = morning
        return DailyDeckViewModel(server: server, client: client, store: store, feedback: feedback, now: { now })
    }

    static let selfRatingDeckJSON = """
    {"version": 1, "date": "2026-10-04", "kind": "morning", "cards": [
      {"id": "q-hormozi", "type": "prompt", "question": "Rate yourself 1–10 on consistency, intensity, focus, boredom tolerance, and sacrifice."},
      {"id": "q-week", "type": "prompt", "question": "What went well this week?"}
    ]}
    """

    static let deckJSON = """
    {"version": 1, "date": "2026-10-04", "kind": "morning", "generated_at": "2026-10-04T08:00:00-04:00",
     "advisor": "Ted", "future_field": {"x": 1},
     "cards": [
      {"id": "headline", "type": "headline", "title": "Sun, Oct 4", "lines": ["Advisor: Ted"]},
      {"id": "advisor", "type": "prompt", "voice": "Ted", "context": "Believe.", "question": "What is the one action today?", "files_to": "thoughts"},
      {"id": "followup-3", "type": "decision", "ref": {"followup": 3, "key": "thread:b"}, "title": "Install it?",
       "actions": [{"id": "answer", "label": "Answer", "input": "text"}, {"id": "skip", "label": "Skip", "command": "skip 3"}]},
      {"id": "media-1", "type": "reflect", "ref": {"link": "x"}, "title": "Mental load", "question": "What do you think now?"},
      {"id": "book", "type": "item", "kind": "book", "title": "A Book", "body": "A quote."},
      {"id": "poll", "type": "poll", "fallback": "A newer card"},
      {"id": "close", "type": "close"}
     ]}
    """

    /// The lead sizes the Daily Deck and Brain review bites share.
    func testLeadStyleShrinksAsTheLeadGrows() {
        XCTAssertEqual(DeckCardText.leadStyle(length: 900, isQuote: true), .title)
        XCTAssertEqual(DeckCardText.leadStyle(length: 220, isQuote: false), .title2)
        XCTAssertEqual(DeckCardText.leadStyle(length: 221, isQuote: false), .title3)
        XCTAssertEqual(DeckCardText.leadStyle(length: 480, isQuote: false), .title3)
        XCTAssertEqual(DeckCardText.leadStyle(length: 481, isQuote: false), .body)
    }
}

/// `APIClient.fileBrief` against `URLProtocol` mocks.
final class BriefFileHTTPTests: APIClientTestCase {
    private var request: BriefFileRequest {
        BriefFileRequest(date: "2026-10-04", kind: "morning", answers: DeckAnswersPayload(
            deck: try! DailyDeck.decode(#"{"date":"2026-10-04","kind":"morning","cards":[]}"#),
            answers: [:], completedAt: Date(timeIntervalSince1970: 0)))
    }

    func testPostsAndDecodesTolerantly() async throws {
        let client = makeClient { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/brief/file")
            let body = try apiTestJSONBody(from: request)
            XCTAssertEqual(body["date"] as? String, "2026-10-04")
            XCTAssertEqual((body["answers"] as? [String: Any])?["kind"] as? String, "morning")
            return apiTestJSONResponse(
                #"{"ok":true,"summary":"Filed.","ran":[{"step":"journal","ok":false,"error":"x"},{"step":7}],"agent_steps":["Email Sam"],"extra":1}"#,
                for: request)
        }
        let response = try await client.fileBrief(request)
        XCTAssertEqual(response?.summary, "Filed.")
        XCTAssertEqual(response?.agentSteps, ["Email Sam"])
        XCTAssertEqual(response?.ran, [.init(step: "journal", ok: false, error: "x"), .init(step: nil, ok: nil)])
    }

    func testNotFoundMeansNoFiler() async throws {
        let client = makeClient { request in
            apiTestJSONResponse(#"{"error":"unavailable"}"#, for: request, status: 404)
        }
        let response = try await client.fileBrief(request)
        XCTAssertNil(response)
    }

    func testServerErrorCarriesTheServersMessage() async {
        let client = makeClient { request in
            apiTestJSONResponse(#"{"error":"brain CLI exited 2"}"#, for: request, status: 500)
        }
        do {
            _ = try await client.fileBrief(request)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? BriefFileError, BriefFileError(message: "Filing failed: brain CLI exited 2"))
        }
    }
}

/// A stale What changed card's Undo against `URLProtocol` mocks: the server's transition 409.
final class DeckUndoHTTPTests: APIClientTestCase {
    @MainActor
    private func undo(answering body: String) async throws -> (DailyDeckViewModel, DeckChangeRow) {
        let client = makeClient { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/feedback/fb-1/decision")
            return apiTestJSONResponse(body, for: request, status: 409)
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DeckUndoHTTPTests.\(UUID().uuidString)"))
        let viewModel = DailyDeckViewModel(
            server: URL(string: "https://example.test")!,
            client: ScriptedDailyDeckClient(workspaces: [], names: [], deck: DailyDeckTests.deckJSON),
            store: DailyDeckStore(defaults: defaults),
            feedback: APIClientFeedbackAdapter(apiClient: client))
        let row = try DailyDeckTests.changeRow(id: "fb-1", state: "shipped", undoable: true)
        await viewModel.undoChange(row)
        return (viewModel, row)
    }

    @MainActor
    func testAlreadyUndoneSaysSoAndFlipsTheRow() async throws {
        let (viewModel, row) = try await undo(answering: #"{"error": "cannot go from reverted to reverted", "status": "reverted"}"#)

        XCTAssertEqual(viewModel.changeNotices["fb-1"], "Already undone")
        XCTAssertNil(viewModel.changeErrors["fb-1"], "the raw transition error never shows")
        XCTAssertEqual(viewModel.changeState(row), .reverted)
        XCTAssertFalse(viewModel.canUndo(row))
    }

    @MainActor
    func testAnotherConflictStillShowsTheServersReason() async throws {
        let (viewModel, row) = try await undo(answering: #"{"error": "The vault has uncommitted edits to tools/deck_pool.py.", "status": "shipped"}"#)

        XCTAssertEqual(viewModel.changeErrors["fb-1"], "The vault has uncommitted edits to tools/deck_pool.py.")
        XCTAssertNil(viewModel.changeNotices["fb-1"])
        XCTAssertEqual(viewModel.changeState(row), .shipped)
        XCTAssertTrue(viewModel.canUndo(row))
    }
}

/// A clock the test moves by hand.
/// The feedback API as the What changed card uses it: decisions only.
actor DeckFeedbackStub: FeedbackDataClient {
    struct Decided: Sendable {
        let id: String
        let decision: FeedbackDecision
    }

    private(set) var decisions: [Decided] = []
    private var decisionError: Error?

    func fail(with error: Error) { decisionError = error }

    func list() async throws -> [FeedbackEntry] { [] }
    func plan(id: String) async throws -> FeedbackPlan { FeedbackPlan(markdown: "") }
    func create(_ body: FeedbackCreate) async throws -> FeedbackEntry { throw APIError.http(statusCode: 500, body: nil) }

    func decide(id: String, _ decision: FeedbackDecision) async throws -> FeedbackEntry {
        decisions.append(Decided(id: id, decision: decision))
        if let decisionError { throw decisionError }
        return try FeedbackDecoding.decode(FeedbackEntry.self, from: Data(#"{"id":"\#(id)","status":"reverted"}"#.utf8))
    }

    func isAvailable() async -> Bool { true }
}

@MainActor
final class StateLog {
    var states: [DailyDeckState] = []
}

/// What a deck opened from its copy showed while the server's read was in flight.
final class CopyReadLog: @unchecked Sendable {
    var title: String?
    var canFile: Bool?
    var isOfflineCopy: Bool?
    /// What File It returned mid-read; nil until tried.
    var filed: DailyDeckFilingResult??
}

final class Flag: @unchecked Sendable {
    var value = false
}

final class TestDeckClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

/// A scripted server: one workspace list, one `briefs/` listing, one deck body.
final class ScriptedDailyDeckClient: DailyDeckDataClient, @unchecked Sendable {
    struct Sent { let sessionID: String; let message: String; let workspace: String }

    let workspaces: [String]
    /// Names in `briefs/`; nil means the folder is missing (404).
    let names: [String]?
    let deck: String
    var vanished: Set<String> = []
    var otherProfile: Set<String> = []
    var sendError: Error?
    /// The server filer's answer; nil (the default) is a server without one.
    var filer: Result<BriefFileResponse?, Error> = .success(nil)
    /// The keep route's answer: nil succeeds; dates kept and taken off, in order.
    var keepError: Error?
    private(set) var keptDates: [String] = []
    private(set) var unkeptDates: [String] = []
    /// The stories route's answer; nil is a server without it.
    var storyListen: Result<StoryListen, Error>?
    private(set) var listenedTechnique: String?
    /// Runs inside `fileBrief` before it answers, to hold a filing in flight.
    var fileGate: (@Sendable () async -> Void)?
    private(set) var fileRequests: [BriefFileRequest] = []
    /// What `uploadWeekPhoto` does; succeeds by default.
    var photoUpload: Result<Void, Error> = .success(())
    /// What `deleteWeekPhoto` does; succeeds by default.
    var photoDelete: Result<Void, Error> = .success(())
    private(set) var uploadedPhotos: [(weekEnding: String, jpeg: Data)] = []
    private(set) var deletedPhotos: [String] = []
    /// Bytes `rawFile` returns by path; a path not here is a 404.
    var rawFiles: [String: Data] = [:]
    /// Bodies by path; anything else reads as `deck`.
    var files: [String: String] = [:]
    /// Folder listings other than `briefs/`.
    var listings: [String: [String]] = [:]
    /// Errors a listing throws instead, by path.
    var listingErrors: [String: Error] = [:]
    private(set) var createdWorkspaces: [String] = []
    private(set) var renamed: [(String, String)] = []
    private(set) var listedSessions: [String] = []
    private(set) var readPaths: [String] = []
    /// Every folder listed, `briefs/` and the rest, in order.
    private(set) var listedPaths: [String] = []
    /// Runs inside `fileContent` before it answers, to look at the screen mid-read.
    var readGate: (@Sendable () async -> Void)?
    private let readLock = NSLock()
    private(set) var sent: [Sent] = []
    /// What `draftIntention` answers; an empty draft (the route's `{}`) by default.
    var intentionDraft: Result<WeekIntentionDraft, Error> = .success(WeekIntentionDraft())
    /// Runs inside `draftIntention` before it answers, to hold a draft in flight.
    var intentionGate: (@Sendable () async -> Void)?
    private(set) var intentionRequests: [(date: String, answers: DeckAnswersPayload)] = []
    /// The Goals server's today, sent back as `as_of`.
    var serverToday: Result<String, Error> = .success("2026-10-25")
    var servesHerPause = false
    /// What `confirmWeek` does; succeeds by default.
    var weekConfirm: Result<Void, Error> = .success(())
    /// Runs inside `confirmWeek` before it answers, to hold a confirm in flight.
    var confirmGate: (@Sendable () async -> Void)?
    private(set) var weekRequests: [GoalWeekRequest] = []

    init(workspaces: [String], names: [String]?, deck: String) {
        self.workspaces = workspaces
        self.names = names
        self.deck = deck
    }

    func workspacePaths() async throws -> [String] { workspaces }

    func createSession(workspace: String) async throws -> String {
        createdWorkspaces.append(workspace)
        return "new-\(createdWorkspaces.count)"
    }

    func renameSession(id: String, title: String) async throws { renamed.append((id, title)) }

    func entryNames(sessionID: String, path: String) async throws -> [String] {
        readLock.withLock { listedPaths.append(path) }
        if let error = listingErrors[path] { throw error }
        if let listing = listings[path] { return listing }
        if path != DailyDeckPaths.directory { throw APIError.http(statusCode: 404, body: #"{"error": "Not a directory"}"#) }
        listedSessions.append(sessionID)
        if vanished.contains(sessionID) { throw APIError.http(statusCode: 404, body: #"{"error": "Session not found"}"#) }
        if otherProfile.contains(sessionID) {
            throw APIError.http(statusCode: 409, body: #"{"error": "Session belongs to a different profile", "code": "session_profile_mismatch"}"#)
        }
        guard let names else { throw APIError.http(statusCode: 404, body: #"{"error": "Not a directory"}"#) }
        return names
    }

    func fileContent(sessionID: String, path: String) async throws -> String {
        // Week records are read concurrently.
        readLock.withLock { readPaths.append(path) }
        await readGate?()
        return files[path] ?? deck
    }

    func startChat(sessionID: String, message: String, workspace: String) async throws {
        if let sendError { throw sendError }
        sent.append(Sent(sessionID: sessionID, message: message, workspace: workspace))
    }

    func fileBrief(_ request: BriefFileRequest) async throws -> BriefFileResponse? {
        fileRequests.append(request)
        await fileGate?()
        return try filer.get()
    }

    func rawFile(sessionID: String, path: String) async throws -> Data {
        guard let data = rawFiles[path] else { throw APIError.http(statusCode: 404, body: nil) }
        return data
    }

    func keepStory(date: String, video: Data) async throws {
        if let keepError { throw keepError }
        keptDates.append(date)
    }

    func unkeepStory(date: String) async throws { unkeptDates.append(date) }

    /// What `setPhotoHidden` does; succeeds by default. Each call, in order.
    var photoHideResult: Result<Void, Error> = .success(())
    private(set) var photoHides: [(id: String, hide: Bool)] = []

    func setPhotoHidden(id: String, _ hide: Bool) async throws {
        photoHides.append((id, hide))
        try photoHideResult.get()
    }

    func listenToStory(audio: Data, date: String, technique: String?, question: String?) async throws -> StoryListen {
        listenedTechnique = technique
        guard let storyListen else { throw APIError.http(statusCode: 404, body: nil) }
        return try storyListen.get()
    }

    func uploadWeekPhoto(weekEnding: String, jpeg: Data) async throws {
        uploadedPhotos.append((weekEnding, jpeg))
        try photoUpload.get()
    }

    func deleteWeekPhoto(weekEnding: String) async throws {
        deletedPhotos.append(weekEnding)
        try photoDelete.get()
    }

    func draftIntention(date: String, answers: DeckAnswersPayload) async throws -> WeekIntentionDraft {
        intentionRequests.append((date, answers))
        await intentionGate?()
        try Task.checkCancellation()  // as `URLSession` does when the caller's task is cancelled
        return try intentionDraft.get()
    }

    func goalsToday() async throws -> (day: String, isHerPaused: Bool) { (try serverToday.get(), servesHerPause) }

    /// The connects route's answer; a 404 (the default) is a server without it.
    var connectionsAnswer: Result<[BrainRef], Error> = .failure(APIError.http(statusCode: 404, body: nil))
    /// Runs inside `connections` before it answers, to hold a lookup in flight.
    var connectionsGate: (@Sendable () async -> Void)?
    private(set) var connectionRequests: [(text: String, date: String)] = []

    func connections(text: String, date: String) async throws -> [BrainRef] {
        connectionRequests.append((text, date))
        await connectionsGate?()
        return try connectionsAnswer.get()
    }

    func confirmWeek(_ request: GoalWeekRequest) async throws {
        weekRequests.append(request)
        await confirmGate?()
        try weekConfirm.get()
    }
}

final class DailyBriefReminderTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    func testAWeekOfHalfPastSevenNotificationsAndQuarterToNineRemindersFollow() {
        let plan = DailyBriefReminder.plan(now: at(8, 5), filedOn: nil, calendar: calendar)
        let ready = plan.filter { !$0.isReminder && $0.review == nil }
        let reminders = plan.filter(\.isReminder)
        XCTAssertEqual(ready.first, .init(id: "dailyBrief.ready.2026-10-08",
                                          components: DateComponents(year: 2026, month: 10, day: 8, hour: 7, minute: 30),
                                          repeats: false, isReminder: false))
        XCTAssertEqual(reminders.map(\.id).first, "dailyBrief.reminder.2026-10-08")
        XCTAssertEqual([ready.count, reminders.count], [7, 7])
        XCTAssertTrue(ready.allSatisfy { !$0.repeats && $0.components.hour == 7 && $0.components.minute == 30 })
        XCTAssertTrue(reminders.allSatisfy { !$0.repeats && $0.components.hour == 8 && $0.components.minute == 45 })
    }

    func testFilingTodaysBriefSkipsOnlyTodaysNotifications() {
        let plan = DailyBriefReminder.plan(now: at(8, 6, 30), filedOn: "2026-10-08", calendar: calendar)
        XCTAssertEqual(plan.filter { !$0.isReminder && $0.review == nil }.map(\.id).first, "dailyBrief.ready.2026-10-09")
        XCTAssertEqual(plan.filter(\.isReminder).map(\.id).first, "dailyBrief.reminder.2026-10-09")
        XCTAssertEqual(plan.filter(\.isReminder).count, 6)
        XCTAssertEqual(plan.compactMap(\.review), [.init(date: "2026-10-11", kind: "weekly")], "Sunday's review")
    }

    func testStartingTodaysBriefDropsOnlyTodaysReminder() {
        let plan = DailyBriefReminder.plan(now: at(8, 6, 30), filedOn: nil, startedOn: "2026-10-08", calendar: calendar)
        XCTAssertEqual(plan.filter { !$0.isReminder && $0.review == nil }.map(\.id).first, "dailyBrief.ready.2026-10-08")
        XCTAssertEqual(plan.filter(\.isReminder).map(\.id).first, "dailyBrief.reminder.2026-10-09")
        XCTAssertEqual(plan.filter(\.isReminder).count, 6)
    }

    func testUnfiledAtQuarterToEightOnlyTodaysReminderIsLeft() {
        let plan = DailyBriefReminder.plan(now: at(8, 7, 45), filedOn: nil, calendar: calendar)
        XCTAssertEqual(plan.filter { !$0.isReminder && $0.review == nil }.map(\.id).first, "dailyBrief.ready.2026-10-09")
        XCTAssertEqual(plan.filter(\.isReminder).map(\.id).first, "dailyBrief.reminder.2026-10-08")
    }

    func testDailyBriefDeepLinkRoundTrips() throws {
        let url = try XCTUnwrap(HermesDeepLink.dailyBriefURL)
        XCTAssertTrue(HermesDeepLink.isDailyBriefURL(url))
        XCTAssertFalse(HermesDeepLink.isNewChatURL(url))
        XCTAssertTrue(DailyBriefReminder.isDailyBrief(["dailyBrief": true]))
        XCTAssertFalse(DailyBriefReminder.isDailyBrief([:]))
    }
}

final class DeckReviewTests: XCTestCase {
    func testReviewsAreFoundInBriefsAndLabelled() {
        let reviews = DeckReview.all(in: [
            "2026-10-04.weekly.json", "2026-10-04.weekly.answers.json", "2026-10-11.weekly.json",
            "2026-09-30.monthly.json", "2026-10-09.morning.json"
        ])
        XCTAssertEqual(reviews.map(\.id), ["2026-10-11.weekly", "2026-10-04.weekly", "2026-09-30.monthly"])
        XCTAssertEqual(reviews.map(\.isFiled), [false, true, false])
        XCTAssertEqual(reviews[1].label, "Week ending Oct 4")
        XCTAssertEqual(reviews[2].label, "September review")
    }

    func testReviewNotificationsComeOnSundaysAndTheMonthsLastDayAndOpenTheirDeck() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let friday = calendar.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 7))!
        let reviews = DailyBriefReminder.plan(now: friday, filedOn: nil, calendar: calendar).compactMap(\.review)
        XCTAssertEqual(reviews, [
            .init(date: "2026-10-31", kind: "monthly"),
            .init(date: "2026-11-01", kind: "weekly")
        ], "Saturday Oct 31 ends the month, then Sunday Nov 1 ends the week")
        let url = try XCTUnwrap(DailyBriefReminder.url(for: ["dailyBrief": true, "date": "2026-11-01", "kind": "weekly"]))
        XCTAssertTrue(HermesDeepLink.isDailyBriefURL(url))
        XCTAssertEqual(HermesDeepLink.dailyBriefDeck(from: url)?.date, "2026-11-01")
        XCTAssertNil(HermesDeepLink.dailyBriefDeck(from: try XCTUnwrap(HermesDeepLink.dailyBriefURL)))
    }

    @MainActor
    func testAReviewOpensWithItsOwnTitleAndPaths() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DeckReviewTests.\(UUID().uuidString)"))
        let server = URL(string: "https://brain.example.test")!
        let store = DailyDeckStore(defaults: defaults)
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.weekly.json", "2026-10-09.morning.json"],
                                             deck: #"{"date":"2026-10-04","kind":"weekly","cards":[{"id":"q-proud","type":"prompt","question":"Proud?"},{"id":"close","type":"close"}]}"#)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { Date(timeIntervalSince1970: 1_791_600_000) })
        await viewModel.show(date: "2026-10-04", kind: "weekly")
        XCTAssertEqual(viewModel.state, .ready)
        XCTAssertEqual(viewModel.title, "Weekly Review")
        XCTAssertTrue(client.readPaths.contains("briefs/2026-10-04.weekly.json"))
        viewModel.setText("Ran 18 miles.", for: viewModel.cards[0])
        _ = await viewModel.file()
        XCTAssertTrue(client.sent.last?.message.contains("`bin/brain brief file 2026-10-04 weekly --run-steps`") == true)
        XCTAssertEqual(DailyDeckViewModel.sessionTitle(for: "2026-10-04", kind: "weekly"), "Weekly Review · Oct 4")
    }

    // MARK: - Opener

    func testHeadlineDecodesTheRecapOfYesterdayAndIgnoresABlankOne() throws {
        let deck = try DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"headline","type":"headline","title":"T","recap":"You ran 21 miles."},{"id":"x","type":"headline","recap":"  "}]}"#)
        XCTAssertEqual(deck.cards[0].recap, "You ran 21 miles.")
        XCTAssertNil(deck.cards[1].recap)
    }
}

final class CardFanTests: XCTestCase {
    func testFanFitsTheStackAndCentersOnTheMiddleCard() {
        let width: CGFloat = 360
        for count in [2, 5, 10, 14] {
            let first = CardFan.spot(of: 0, count: count, width: width, picked: 0)
            let last = CardFan.spot(of: count - 1, count: count, width: width, picked: 0)
            XCTAssertLessThanOrEqual(last.x - first.x, width * 0.7 + 0.001, "\(count) cards fit the stack")
            XCTAssertEqual(first.x, -last.x, accuracy: 0.001, "the fan is centered")
            XCTAssertEqual(first.degrees, -last.degrees, accuracy: 0.001, "the ends turn the same amount")
        }
    }

    func testAFingerPicksTheCardUnderItAndClampsToTheEnds() {
        let width: CGFloat = 360, count = 10
        let spacing = CardFan.spacing(count: count, width: width)
        for position in 0..<count {
            let x = width / 2 + CardFan.spot(of: position, count: count, width: width, picked: 0).x
            XCTAssertEqual(CardFan.index(atX: x, count: count, width: width), position)
            XCTAssertEqual(CardFan.index(atX: x + spacing * 0.4, count: count, width: width), position)
        }
        XCTAssertEqual(CardFan.index(atX: -500, count: count, width: width), 0)
        XCTAssertEqual(CardFan.index(atX: 5000, count: count, width: width), count - 1)
        XCTAssertEqual(CardFan.index(atX: 200, count: 1, width: width), 0)
    }

    func testThePickedCardRisesAboveTheRest() {
        let count = 6
        let picked = CardFan.spot(of: 4, count: count, width: 360, picked: 4)
        let resting = CardFan.spot(of: 4, count: count, width: 360, picked: 1)
        XCTAssertTrue(picked.isPicked)
        XCTAssertFalse(resting.isPicked)
        XCTAssertLessThan(picked.y, resting.y, "the picked card lifts")
        XCTAssertGreaterThan(picked.scale, resting.scale)
        for position in 0..<count where position != 4 {
            XCTAssertGreaterThan(picked.zIndex, CardFan.spot(of: position, count: count, width: 360, picked: 4).zIndex)
        }
    }
}

final class DeckMessageSMSTests: XCTestCase {
    func testTheBodyKeepsAmpersandsAndPlusSigns() throws {
        let url = try XCTUnwrap(DeckMessage(to: "+15550100100", body: "Drinks & dinner? 2+2=4 #soon").smsURL)
        XCTAssertEqual(url.absoluteString, "sms:+15550100100&body=Drinks%20%26%20dinner%3F%202%2B2%3D4%20%23soon")
    }

    func testAFormattedNumberStillMakesALink() throws {
        XCTAssertEqual(DeckMessage(to: " +1 (555) 010-0100", body: nil).smsURL?.absoluteString, "sms:+15550100100")
        XCTAssertEqual(DeckMessage(to: "555-010+0100", body: "").smsURL?.absoluteString, "sms:5550100100",
                       "only a leading + is kept")
    }

    func testAnEmailRecipientIsKeptWhole() {
        XCTAssertEqual(DeckMessage(to: "pat@example.com", body: "Hi").smsURL?.absoluteString, "sms:pat@example.com&body=Hi")
    }
}

/// What changed shows the same card before and after a fix, when the vault sends both.
final class DeckChangeProofTests: XCTestCase {
    private func rows(_ json: String) throws -> [DeckChangeRow] {
        try XCTUnwrap(DailyDeck.decode(#"{"date":"d","kind":"weekly","cards":[{"id":"c","type":"changes","rows":\#(json)}]}"#).cards.first).rows
    }

    func testARowCarriesTheCardBeforeAndAfterTheFix() throws {
        let row = try XCTUnwrap(rows(#"""
        [{"id":"f","said":"Titles are just the book's name","change":"Idea titles are a full sentence","state":"shipped",
          "before":{"kind":"book","title":"Mindset","source":"Carol Dweck","body":"“It’s a learning process.”","question":"Old question?"},
          "after":{"kind":"book","title":"A mistake is data, not a verdict.","quotes":[{"text":"“What can I learn from this?”"},{"text":"second"}],
                   "take":"Treat the miss as information.","gist":"ignored","question":"New question?","future_field":{"x":1}}}]
        """#).first)
        let proof = try XCTUnwrap(row.proof)
        XCTAssertEqual(proof.before.title, "Mindset")
        XCTAssertEqual(proof.before.quote, "It’s a learning process.", "an old highlight's body is its quote")
        XCTAssertNil(proof.before.text)
        XCTAssertEqual(proof.before.question, "Old question?")
        XCTAssertEqual(proof.after.title, "A mistake is data, not a verdict.")
        XCTAssertEqual(proof.after.quote, "What can I learn from this?", "the first line, without its marks")
        XCTAssertEqual(proof.after.text, "Treat the miss as information.", "the take wins over the gist")
    }

    func testARowWithoutBothFacesRendersAsBefore() throws {
        let rows = try rows(#"""
        [{"id":"a","change":"No proof","state":"held"},
         {"id":"b","change":"Only after","state":"shipped","after":{"title":"T"}},
         {"id":"c","change":"Empty faces","state":"shipped","before":{},"after":{"title":"  "}},
         {"id":"d","change":"Not objects","state":"shipped","before":"text","after":7},
         {"id":"e","change":"Nothing changed","state":"shipped","before":{"title":"Same"},"after":{"title":"Same"}}]
        """#)
        XCTAssertEqual(rows.map(\.id), ["a", "b", "c", "d", "e"], "a malformed proof never costs the row")
        XCTAssertTrue(rows.allSatisfy { $0.proof == nil })
    }
}

/// Brief cards lead to the module they are about, and a chat opened from a module names its way back.
final class DeckModuleLinkTests: XCTestCase {
    func testAGoalDinnerAndTrainingCardEachOpenTheirModule() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"g1","type":"goal","goals":["marathon"]},{"id":"g2","type":"goal","goals":["marathon","land-ai-role"]},
          {"id":"dinner","type":"dinner"},{"id":"training","type":"training"},{"id":"idea","type":"reflect","act":"ideas"},
          {"id":"close","type":"close","week_rows":[
            {"label":"Prep practice","kind":"days","goal":"land-ai-role","commitment":"prep","front":"ai"},
            {"label":"Lifted","kind":"days","front":"living-well"},{"label":"Sleep by 11","kind":"days","front":"living-well"},
            {"label":"Mandarin","kind":"days","front":"relationships"}]}]}
        """#)
        let cards = Dictionary(uniqueKeysWithValues: deck.cards.map { ($0.id, $0) })
        XCTAssertEqual(cards["g1"]?.moduleDestination?.screen, .goal("marathon"))
        XCTAssertEqual(cards["g1"]?.moduleDestination?.title, "Open the goal")
        XCTAssertEqual(cards["g2"]?.moduleDestination?.screen, .goals, "a card with several goals opens Goals")
        XCTAssertEqual(cards["dinner"]?.moduleDestination?.screen, .meals)
        XCTAssertEqual(cards["training"]?.moduleDestination?.screen, .body)
        XCTAssertNil(cards["idea"]?.moduleDestination, "an idea opens its source's page, not a module")
        XCTAssertEqual(cards["close"]?.weekRows.map(\.moduleDestination), [.goal("land-ai-role"), .body, nil, nil],
                       "a habit whose card is in the deck has nowhere else to open")
    }

    func testTheWayBackNamesTheScreenTheChatWasOpenedOver() {
        var state = ShellNavigationState()
        XCTAssertNil(state.returnTitle)
        let cases: [([ShellPushDestination], String)] = [
            ([.dailyDeck], "Back to the Brief"), ([.money], "Back to Money"), ([.brain], "Back to Brain"),
            ([.brain, .brainRoute(.prep(.home))], "Back to Prep"), ([.brainRoute(.module(.people))], "Back to Brain"),
            ([.goals, .goal("marathon")], "Back to Goals"), ([.meals, .mealsBook], "Back to Meals"),
            ([.body, .bodyWorkout(nil)], "Back to Body"),
        ]
        for (screens, title) in cases {
            state.select(PendingNewChatRoute(initialDraft: "hi"), returningTo: screens)
            XCTAssertEqual(state.returnTitle, title)
        }
        state.returnToSavedScreens()
        XCTAssertNil(state.returnTitle, "once back, there is nothing to go back to")
        state.select(PendingNewChatRoute())
        XCTAssertNil(state.returnTitle, "a plain new chat keeps no way back")
    }
}

/// The close card as the week's habit tracker.
final class DeckHabitTrackerTests: XCTestCase {
    private func close(_ rows: String) throws -> DeckCard {
        try XCTUnwrap(DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[{"id":"close","type":"close","week_rows":\#(rows)}]}"#).cards.first)
    }

    func testEachHabitsDotsWearItsOwnPaper() throws {
        let card = try close(#"""
        [{"label":"Sleep by 11","kind":"days","front":"living-well"},{"label":"Lifted","kind":"days","front":"living-well"},
         {"label":"Mandarin","kind":"days","front":"relationships"},{"label":"Letters to her","kind":"days","front":"fatherhood"},
         {"label":"Prep practice","kind":"days","front":"ai","goal":"g","commitment":"prep"},
         {"label":"Applications","kind":"pips","front":"ai","target":5,"done":2},
         {"label":"Call a friend","kind":"days","front":"relationships"},{"label":"Read","kind":"days","paper":"book","front":"ai"},
         {"label":"Unfiled","kind":"days"},{"label":"Stretch","kind":"days","paper":"opener","front":"living-well"}]
        """#)
        XCTAssertEqual(card.weekRows.map(\.habitPaper),
                       [.video, .video, .mandarin, .advisor, .orchid, .orchid, BrainModuleID.people.paper, .book, .plain, .video],
                       "sleep, lifting, Mandarin, the letter and the job search each keep their kind's paper; the vault's name "
                       + "wins, except opener, which falls back to the habit's own paper")
        XCTAssertFalse(card.weekRows.contains { $0.habitPaper == .opener }, "amber means waiting on you, so no habit wears it")
    }

    func testTheTrackerIsANeutralCardAndACloseWithoutRowsIsUnchanged() throws {
        let tracker = DeckPalette.of(try close(#"[{"label":"Lifted","kind":"days"}]"#))
        XCTAssertTrue(tracker.isNeutralCard, "it sums up the week's habits, so it sits neutral among the glow cards")
        XCTAssertEqual(tracker.name, "This week")
        XCTAssertEqual(DeckPalette.of(try close("[]")), .quote)
    }

    func testOnlyTodaysAndYesterdaysDotsLog() {
        XCTAssertEqual(DeckRowCheckIn.loggedDay("2026-11-10", today: "2026-11-10", yesterday: "2026-11-09"), .today)
        XCTAssertEqual(DeckRowCheckIn.loggedDay("2026-11-09", today: "2026-11-10", yesterday: "2026-11-09"), .yesterday)
        XCTAssertNil(DeckRowCheckIn.loggedDay("2026-11-08", today: "2026-11-10", yesterday: "2026-11-09"))
        XCTAssertNil(DeckRowCheckIn.loggedDay("2026-11-11", today: "2026-11-10", yesterday: "2026-11-09"), "a day ahead can't be logged")
    }

    func testDayRowsComeBeforeCountsWhateverTheirOrderOnTheWire() throws {
        let rows = try close(#"""
        [{"label":"Outreach","kind":"pips","front":"ai","front_name":"AI"},{"label":"Prep","kind":"days","front":"ai","front_name":"AI"},
         {"label":"Lifted","kind":"days","front":"living-well","front_name":"Body"}]
        """#).weekRows
        XCTAssertEqual(DeckWeekGridLayout.groups(rows, kind: .days).flatMap(\.rows).map(\.label), ["Prep", "Lifted"])
        XCTAssertEqual(DeckWeekGridLayout.groups(rows, kind: .pips).flatMap(\.rows).map(\.label), ["Outreach"])
    }
}

/// Every idea card reads in one layout (`DeckIdea`), whichever of the four shapes its deck wrote it in.
final class DeckIdeaLayoutTests: XCTestCase {
    private func idea(_ json: String) throws -> DeckIdea {
        let card = try XCTUnwrap(DailyDeck.decode(#"{"date":"d","kind":"morning","cards":[\#(json)]}"#).cards.first)
        XCTAssertTrue(card.isIdea)
        return DeckIdea(card, palette: DeckPalette.of(card))
    }

    func testAnIdeaWithItsSourcesLinesLeadsWithThemThenTheTakeAndHisWords() throws {
        let idea = try idea(#"""
        {"id":"i","type":"reflect","kind":"book","act":"ideas","title":"A habit isn't yours until it runs without exceptions.",
         "source":"William James, Habit","gist":"Old gist.","take":"Willpower installs a habit; it doesn't run it.",
         "quotes":[{"text":"“Never suffer an exception to occur.”.","at":"William James, 1890"},{"text":"Make the nervous system our ally."}],
         "parts":[{"label":"Exceptions","text":"One slip undoes many wins.","quote":"“Never suffer an exception.”"},{"label":"Blank","text":" "},
                  {"label":"Ally","text":"Train the body.","quote":"Make the nervous system our ally."}],
         "linked":{"label":"You wrote, Oct 25","quote":"Sleep is my one thing again.","at":"You, on the weekly review"},
         "question":"Is he right?"}
        """#)
        XCTAssertEqual(idea.kindLine, "Book highlight · William James, Habit")
        XCTAssertEqual(idea.sentence, "A habit isn't yours until it runs without exceptions.")
        XCTAssertEqual(idea.quotes, [DeckPiece.Quote(text: "Never suffer an exception to occur.", at: "William James, 1890"),
                                     DeckPiece.Quote(text: "Make the nervous system our ally.", at: nil)],
                       "the row draws the quote mark, so the words lose theirs and the stray full stop")
        XCTAssertEqual(idea.take, "Willpower installs a habit; it doesn't run it.", "the take wins over the gist")
        XCTAssertEqual(idea.linked?.quote, "Sleep is my one thing again.")
        XCTAssertEqual(idea.parts, [DeckPart(label: "Exceptions", text: "One slip undoes many wins.", quote: "Never suffer an exception."),
                                    DeckPart(label: "Ally", text: "Train the body.", quote: nil)],
                       "the source's parts are drawn again, an empty one left out, a line already up top not repeated")
        XCTAssertFalse(idea.isSummary)
    }

    func testACardWrittenFromASummarySaysSoAndHasNoQuoteSlots() throws {
        // The gist-and-parts shape: no words from the source, so it is a summary without being told.
        let derived = try idea(#"""
        {"id":"i","type":"reflect","kind":"insight","act":"ideas","title":"Write down why your work mattered","source":"Your notes",
         "gist":"Your contributions fade unless you document them.","body":"Your contributions fade unless you document them.",
         "quotes":[],"parts":[{"label":"Memory fades","text":"Work disappears.","quote":"Not the source's words."}],"question":"Q?"}
        """#)
        XCTAssertTrue(derived.isSummary)
        XCTAssertEqual(derived.parts, [DeckPart(label: "Memory fades", text: "Work disappears.", quote: nil)],
                       "a summary card's parts carry the source's substance, never a line in the source's voice")
        XCTAssertEqual(derived.kindLine, "From your notes · summary", "\"Your notes\" isn't said twice")
        XCTAssertEqual(derived.take, "Your contributions fade unless you document them.")
        XCTAssertTrue(derived.quotes.isEmpty)

        // The vault's marker wins either way, under either name.
        let marked = try idea(#"""
        {"id":"i","type":"reflect","kind":"media","act":"ideas","title":"T","source":"A Life Engineered","summary":true,
         "quotes":[{"text":"A line that should not show."}]}
        """#)
        XCTAssertEqual(marked.kindLine, "From your reading · summary · A Life Engineered")
        XCTAssertTrue(marked.quotes.isEmpty, "a summary card leaves the quote slots out")
        XCTAssertTrue(try idea(#"{"id":"i","type":"reflect","kind":"media","act":"ideas","source_text":false,"quotes":[{"text":"x y"}]}"#).isSummary)
        XCTAssertFalse(try idea(#"{"id":"i","type":"reflect","kind":"media","act":"ideas","summary":false,"title":"T"}"#).isSummary)
    }

    func testAnOldBookHighlightShowsItsHighlightAsTheQuoteNotTheBooksNameAsTheIdea() throws {
        let idea = try idea(#"""
        {"id":"i","type":"reflect","kind":"book","act":"ideas","title":"Mindset","source":"Carol Dweck",
         "body":"“What can I learn from this?” It’s a learning process.","context":"The quote reframes mistakes as data.","question":"Q?"}
        """#)
        XCTAssertNil(idea.sentence, "a book's name is not the idea")
        XCTAssertEqual(idea.kindLine, "Book highlight · Carol Dweck, Mindset")
        XCTAssertEqual(idea.quotes.map(\.text), ["“What can I learn from this?” It’s a learning process."],
                       "marks inside the words stay")
        XCTAssertEqual(idea.take, "The quote reframes mistakes as data.")
        XCTAssertFalse(idea.isSummary)
    }

    func testAPieceCardsQuotesAreItsLinesAndItsStepsAreLeftToTheMap() throws {
        let idea = try idea(#"""
        {"id":"i","type":"reflect","kind":"media","act":"ideas","title":"Teams drive real progress","source":"A Life Engineered · 9 min read",
         "gist":"Solitary effort is a myth.","quotes":[],
         "piece":{"meta":"9 min read","steps":[{"name":"Reject the Lone Myth","claim":"Teams, not solo effort."}],
                  "quotes":[{"text":"Coaching is the closest thing we have to time travel."}]}}
        """#)
        XCTAssertEqual(idea.quotes.map(\.text), ["Coaching is the closest thing we have to time travel."])
        XCTAssertEqual(idea.kindLine, "From your reading · A Life Engineered · 9 min read")
        XCTAssertEqual(idea.take, "Solitary effort is a myth.")
    }

    func testADeckFromBeforeActsReadsInTheSameLayout() throws {
        let wiki = try idea(#"""
        {"id":"w","type":"reflect","kind":"wiki","title":"NYC Marathon","source":"Wiki",
         "body":"Run the first half slower than feels right. The race starts at mile 20.","context":"From your race plan."}
        """#)
        XCTAssertEqual(wiki.sentence, "Run the first half slower than feels right.")
        XCTAssertEqual(wiki.kindLine, "From your wiki · summary · NYC Marathon · Wiki")
        XCTAssertEqual(wiki.take, "The race starts at mile 20.\n\nFrom your race plan.")

        let quote = try idea(#"{"id":"q","type":"reflect","kind":"quote","title":"Seneca","source":"Letters","body":"We suffer more in imagination."}"#)
        XCTAssertNil(quote.sentence)
        XCTAssertEqual(quote.quotes.map(\.text), ["We suffer more in imagination."])
        XCTAssertEqual(quote.kindLine, "Quote · Seneca, Letters")
    }

    func testOnlyIdeasTakeTheIdeaLayout() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"d","kind":"morning","cards":[
          {"id":"a","type":"reflect","kind":"on_this_day","act":"writing"},{"id":"b","type":"reflect","kind":"on_this_day"},
          {"id":"c","type":"reflect","kind":"book","chapter":"remember"},{"id":"d","type":"prompt","act":"writing"},
          {"id":"e","type":"reflect","kind":"video","act":"ideas"},{"id":"f","type":"reflect","kind":"wiki"}]}
        """#)
        XCTAssertEqual(deck.cards.filter(\.isIdea).map(\.id), ["e", "f"])
    }
}

final class DeckCardSourceTests: XCTestCase {
    private func card(_ json: String) throws -> DeckCard {
        try JSONDecoder().decode(DeckCard.self, from: Data(json.utf8))
    }

    func testACardReadsItsVaultLinkAndOpensThatBrainPage() throws {
        let wiki = try card(#"{"id": "w", "type": "reflect", "kind": "wiki", "ref": {"link": "wiki/nyc-marathon", "pool": "wiki:nyc-marathon"}}"#)
        XCTAssertEqual(wiki.link, "wiki/nyc-marathon")
        XCTAssertEqual(wiki.sourceRoute, .page(.wiki, "wiki/nyc-marathon.md"))
        XCTAssertEqual(DeckCard.openTitle(for: try XCTUnwrap(wiki.sourceRoute)), "Open the page")
    }

    func testAPersonFollowUpOpensTheirPage() throws {
        let followUp = try card(#"{"id": "followup-6", "type": "decision", "title": "Pat Doe", "ref": {"followup": 6, "key": "person:Pat Doe", "person": "Pat Doe", "link": "crm/contacts/Pat Doe.md"}}"#)
        XCTAssertTrue(followUp.isFollowUp)
        XCTAssertEqual(followUp.sourceRoute, .page(.people, "crm/contacts/Pat Doe.md"))
        XCTAssertEqual(DeckCard.openTitle(for: try XCTUnwrap(followUp.sourceRoute)), "Open their page")
    }

    func testEachVaultFolderOpensItsModule() {
        XCTAssertEqual(DeckCard.brainRoute(forLink: "journal/2025/10-October/2025-10-10"),
                       .page(.journal, "journal/2025/10-October/2025-10-10.md"))
        XCTAssertEqual(DeckCard.brainRoute(forLink: "email_ingest/summaries/america-summary.md"),
                       .page(.articles, "email_ingest/summaries/america-summary.md"))
        XCTAssertEqual(DeckCard.brainRoute(forLink: "wiki/sources/agent-complexity-ladder"),
                       .page(.wiki, "wiki/sources/agent-complexity-ladder.md"))
        XCTAssertEqual(DeckCard.brainRoute(forLink: "crm/contacts/alex"), .page(.people, "crm/contacts/alex.md"))
        XCTAssertEqual(DeckCard.brainRoute(forLink: "daughter/letters/2026-10-15.md"),
                       .page(.letters, "daughter/letters/2026-10-15.md"))
        XCTAssertNil(DeckCard.brainRoute(forLink: "briefs/2026-10-15.morning.json"), "not a Brain folder")
    }

    func testPooledMaterialWithoutAPageHasNoSource() throws {
        let book = try card(#"{"id": "b", "type": "reflect", "kind": "book", "ref": {"link": null, "pool": "book:a76c4922f1b4"}}"#)
        XCTAssertNil(book.link)
        XCTAssertNil(book.sourceRoute)
        let followUp = try card(#"{"id": "f", "type": "decision", "ref": {"followup": 4, "key": "thread:f27b25f4cce6"}}"#)
        XCTAssertNil(followUp.sourceRoute)
        let bare = try card(#"{"id": "c", "type": "close"}"#)
        XCTAssertNil(bare.link)
    }

    func testADiagramMatchesALinkOrPoolKeyAndIgnoresUnsafeTopics() throws {
        let index = BriefDiagramIndex.decode(#"""
        {"diagrams": [
          {"topic": "kafka", "title": "Kafka", "keys": ["wiki/sources/kafka", "media:kafka"]},
          {"topic": "../secrets", "keys": ["media:redis"]},
          {"title": "no topic", "keys": ["media:x"]}
        ]}
        """#)
        XCTAssertEqual(index.diagrams.map(\.topic), ["kafka"], "a topic that isn't a plain file name is dropped")
        XCTAssertEqual(index.diagrams.first?.fragmentPath, "diagrams/kafka.html")

        let byLink = try card(#"{"id": "a", "type": "reflect", "ref": {"link": "/wiki/sources/kafka.md"}}"#)
        let byPool = try card(#"{"id": "b", "type": "reflect", "ref": {"link": null, "pool": "MEDIA:kafka"}}"#)
        let unsafe = try card(#"{"id": "c", "type": "reflect", "ref": {"pool": "media:redis"}}"#)
        let bare = try card(#"{"id": "d", "type": "close"}"#)
        XCTAssertEqual(byPool.pool, "MEDIA:kafka")
        XCTAssertEqual(index.diagram(for: byLink)?.topic, "kafka")
        XCTAssertEqual(index.diagram(for: byPool)?.topic, "kafka")
        XCTAssertNil(index.diagram(for: unsafe))
        XCTAssertNil(index.diagram(for: bare))
        XCTAssertEqual(BriefDiagramIndex.decode("not json"), .empty)
    }
}

private final class MandarinSpySynthesizer: ChatSpeechSynthesizing {
    weak var delegate: (any AVSpeechSynthesizerDelegate)?
    var isSpeaking = false
    var isPaused = false
    private(set) var spoken: [AVSpeechUtterance] = []
    private(set) var stops = 0

    func speak(_ utterance: AVSpeechUtterance) {
        spoken.append(utterance)
        isSpeaking = true
    }

    @discardableResult
    func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        stops += 1
        isSpeaking = false
        return true
    }
}

private final class MandarinSpySession: ListenAudioSessionControlling {
    private(set) var activations = 0
    private(set) var deactivations = 0
    func activate() { activations += 1 }
    func deactivate() { deactivations += 1 }
}

/// A scripted Mandarin API: each answer succeeds with what's queued, or throws.
private final class FakeMandarinClient: MandarinPracticeClient, @unchecked Sendable {
    var answers: [MandarinAnswerRequest] = []
    var results: [Result<MandarinAnswerResponse, Error>] = []

    func answer(_ request: MandarinAnswerRequest) async throws -> MandarinAnswerResponse {
        answers.append(request)
        return try (results.isEmpty ? .success(MandarinAnswerResponse(feedback: nil)) : results.removeFirst()).get()
    }
}

@MainActor
final class MandarinPracticeTests: XCTestCase {
    private static let deckJSON = """
    {"date": "2026-11-21", "kind": "morning", "cards": [
      {"id": "mandarin", "type": "prompt", "kind": "mandarin", "title": "Mom asks how he has been sleeping",
       "question": "你最近睡得怎么样？", "question_ruby": ["nǐ","zuì","jìn","shuì","de","zěn","me","yàng",""],
       "hook": "You've been up late studying.", "speaker": "mom"}
    ]}
    """

    private static let feedbackJSON = """
    {"feedback": {"said": "我昨天很早起来", "natural": "我昨天起得很早。",
                  "natural_ruby": ["wǒ","zuó","tiān","qǐ","de","hěn","zǎo",""],
                  "upgrades": [{"said": "很早起来", "better": "起得很早", "better_ruby": ["qǐ","de","hěn","zǎo"],
                                "en": "got up early", "why": "How early goes after the verb.", "from_before": false},
                               {"said": "熬夜", "better": "熬夜", "en": "stay up late", "from_before": true},
                               {"better": "missing said, dropped"}]},
     "used": [], "progress": {"phrases": 9}}
    """

    private var defaults: UserDefaults!
    private let server = URL(string: "https://hermes.example")!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "MandarinPracticeTests.\(UUID().uuidString)")
    }

    private func card(_ json: String = deckJSON) throws -> DeckCard { try DailyDeck.decode(json).cards[0] }

    private func practice(_ card: DeckCard, client: FakeMandarinClient?) -> MandarinPractice {
        MandarinPractice(card: card, date: "2026-11-21", server: server, client: client,
                         store: MandarinPracticeStore(defaults: defaults))
    }

    private func response(_ json: String = feedbackJSON) throws -> MandarinAnswerResponse {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase  // as APIClient decodes
        return try decoder.decode(MandarinAnswerResponse.self, from: Data(json.utf8))
    }

    func testDecodesRetellFeedback() throws {
        let feedback = try XCTUnwrap(try response().feedback)
        XCTAssertEqual(feedback.natural, "我昨天起得很早。")
        XCTAssertEqual(feedback.naturalRuby?.count, 8)
        XCTAssertEqual(feedback.upgrades.map(\.better), ["起得很早", "熬夜"], "an upgrade without his words is dropped")
        XCTAssertEqual(feedback.upgrades.map(\.fromBefore), [false, true])
        XCTAssertEqual(DeckMandarinCard.note(feedback.upgrades[0]), "很早起来 → 起得很早\nHow early goes after the verb.")
        XCTAssertEqual(DeckMandarinCard.note(feedback.upgrades[1]), "stay up late", "a phrase from before names its English")
    }

    func testDecodesOldFeedback() throws {
        let old = #"{"feedback":{"natural":"我要多喝水。","natural_pinyin":"Wǒ yào","fixes":[{"said":"a","natural":"b"}],"flow":{"transition":"不过"}},"used":["还不错"]}"#
        let feedback = try XCTUnwrap(try response(old).feedback)
        XCTAssertEqual(feedback.natural, "我要多喝水。")
        XCTAssertEqual(feedback.upgrades, [])
        XCTAssertNil(feedback.naturalRuby)
    }

    func testAnOldPracticeRecordStillDecodes() throws {
        let old = #"{"warmStarted":true,"warmed":{"其实":true},"recalled":{},"answeredText":"我很累"}"#
        let record = try JSONDecoder().decode(MandarinPracticeRecord.self, from: Data(old.utf8))
        XCTAssertEqual(record.answeredText, "我很累")
    }

    func testStepsTellHearAgain() async throws {
        let client = FakeMandarinClient()
        client.results = [.success(try response()),
                          .success(try response(#"{"feedback":null,"used":["起得很早"]}"#))]
        let p = practice(try card(), client: client)
        XCTAssertEqual(p.step, .tell)
        XCTAssertFalse(p.canOpen(.hear), "Hear it waits for a retelling")

        await p.submit("我昨天很早起来", question: nil)
        XCTAssertEqual(p.step, .hear)
        XCTAssertEqual(p.feedback?.upgrades.count, 2)
        XCTAssertTrue(p.canOpen(.again))

        p.step = .again
        let told = await p.tellAgain("我昨天起的很早")
        XCTAssertTrue(told)
        XCTAssertEqual(client.answers.last?.again, true)
        XCTAssertEqual(p.used, ["起得很早"])
        XCTAssertEqual(p.feedback?.natural, "我昨天起得很早。", "the second telling keeps the first one's retelling")

        let reopened = practice(try card(), client: client)
        XCTAssertEqual(reopened.step, .again, "the card resumes where he left it")
        XCTAssertEqual(reopened.used, ["起得很早"])
    }

    func testNoRetellingStaysOnTellWithTryAgain() async throws {
        let client = FakeMandarinClient()
        client.results = [.success(MandarinAnswerResponse(feedback: nil)), .success(try response())]
        let p = practice(try card(), client: client)
        await p.submit("我很累", question: nil)
        XCTAssertEqual(p.step, .tell)
        XCTAssertNotNil(p.result)
        await p.retry()
        XCTAssertEqual(client.answers.map(\.text), ["我很累", "我很累"])
        XCTAssertEqual(p.step, .hear)
    }

    func testAFailedTellingKeepsTheCardAndRetries() async throws {
        let client = FakeMandarinClient()
        client.results = [.failure(URLError(.notConnectedToInternet)), .success(try response())]
        let p = practice(try card(), client: client)
        await p.submit("我很累", question: "你好吗？")
        XCTAssertEqual(p.answering, .failed("Couldn't reach the server. Try again."))
        XCTAssertNil(p.record.answeredText)
        await p.retry()
        XCTAssertEqual(client.answers.last?.question, "你好吗？", "Try again resends what failed")
        XCTAssertEqual(p.step, .hear)
    }

    func testTellingAgainNeedsARetelling() async throws {
        let client = FakeMandarinClient()
        let p = practice(try card(), client: client)
        let told = await p.tellAgain("我很累")
        XCTAssertFalse(told)
        XCTAssertTrue(client.answers.isEmpty)
    }

    func testTheSceneNamesTheCardInTheOpenersList() throws {
        let card = try card(#"{"date":"d","kind":"morning","cards":[{"id":"m","type":"prompt","kind":"mandarin","title":"His mother is talking to him about the move.","scene":"Mom asks about the move","question":"你好吗？"}]}"#)
        XCTAssertEqual(DeckAheadRow.title(.card(card)), "Mom asks about the move")
        let newer = try self.card()
        XCTAssertEqual(DeckAheadRow.title(.card(newer)), "Mom asks", "a retell card names who he talks with, not its brief")
    }
}

/// Deck cards hosted in a real window on stand-in words, written as PNGs for manual review.
@MainActor
final class DeckRenderTests: XCTestCase {
    /// A morning deck of stand-in cards: an idea in each shape decks have carried, then the cards a review looks at.
    static let deckJSON = #"""
    {"version":1,"date":"2026-11-10","kind":"morning","advisor":"Roger Federer","cards":[
      {"id":"headline","type":"headline","title":"Tue, Nov 10","tags":[{"icon":"advisor","text":"Check-in: Roger Federer"}],
       "learned":[{"id":"note.1","text":"Idea titles are a full sentence","state":"learned"},
                  {"id":"note.2","text":"Letter prompts never say what to tell her","state":"learned"}]},
      {"id":"idea-quotes","type":"reflect","kind":"book","act":"ideas","ref":{"pool":"book:habit"},
       "title":"A habit isn't yours until it runs without exceptions.","source":"William James, Habit",
       "gist":"Willpower is for installing a habit, not for running it.",
       "take":"Willpower is for installing a habit, not for running it. One skipped day costs more than one extra day earns.",
       "quotes":[{"text":"The great thing, then, in all education, is to make our nervous system our ally instead of our enemy."},
                 {"text":"Never suffer an exception to occur till the new habit is securely rooted in your life.","at":"William James, 1890"}],
       "linked":{"label":"You wrote, Oct 25","quote":"Sleep is my one thing again this week.","at":"You, on the weekly review"},
       "question":"James says one exception undoes many repetitions. Is he right, or is he overstating it?"},
      {"id":"idea-parts","type":"reflect","kind":"insight","act":"ideas","ref":{"link":"wiki/career","pool":"insight:career_1"},
       "title":"Make your impact memorable","source":"Your notes","week_question":"What do I want her to learn from watching how I work?",
       "gist":"Promotion depends on making your impact memorable and showing how your growth helps the team.",
       "body":"Promotion depends on making your impact memorable and showing how your growth helps the team.","quotes":[],
       "parts":[{"label":"Impact memory","text":"Make your impact easy to remember."},
                {"label":"Team growth","text":"Show how your growth helps the whole team."},
                {"label":"Style over volume","text":"How you work matters more than how much you work."}],
       "reason":"For this week's question","question":"How do you currently explain why a recent project mattered to the team?"},
      {"id":"idea-book","type":"reflect","kind":"book","act":"ideas","ref":{"pool":"book:mindset"},"title":"Mindset","source":"Carol Dweck",
       "body":"“What can I learn from this? What will I do next time when I’m in this situation?” It’s a learning process, not a battle between the bad you and the good you.",
       "context":"The quote reframes mistakes as data, not moral failures. It turns self-improvement into a loop of observation and action.",
       "week_question":"What do I want her to learn from watching how I work?",
       "question":"When you hit a wall, what do you want her to see you do?"},
      {"id":"idea-piece","type":"reflect","kind":"media","act":"ideas","ref":{"link":"email_ingest/summaries/sample","pool":"email:sample"},
       "title":"Teams and precise questions drive real progress","source":"A Sample Letter · 9 min read",
       "gist":"Solitary effort is a myth. Teams and one-on-one guidance speed growth by skipping trial and error.","quotes":[],"parts":[],
       "piece":{"meta":"9 min read","steps":[{"name":"Reject the lone myth","claim":"Great work relies on teams and patrons."},
                {"name":"Define problems precisely","claim":"A specific diagnosis lets others give a targeted fix."},
                {"name":"Find local solutions","claim":"Answers often sit inside your own network."}],
                "quotes":[{"text":"Coaching is the closest thing we have to time travel."}]},
       "linked":{"label":"You wrote, Nov 7","quote":"If someone is watching me work, I want them to see that I listen first.","at":"You, on a check-in"},
       "question":"How does defining a problem precisely change the help you get?"},
      {"id":"goal","type":"goal","act":"body","goals":["sample-goal"],"color":"wiki","fallback":"Run 3 of 4 this week."},
      {"id":"dinner","type":"dinner","act":"body","date":"2026-11-09","question":"What was last night's dinner?",
       "options":[{"id":"hamachi","label":"Hamachi collar"},{"id":"other","label":"Something else"},{"id":"out","label":"Ate out"}]},
      {"id":"changes","type":"changes","title":"What changed","rows":[
        {"id":"fix-1","said":"The idea titles are just the book's name","change":"Idea titles are a full sentence","state":"shipped","undoable":true,
         "before":{"kind":"book","title":"Mindset","source":"Carol Dweck","body":"It’s a learning process, not a battle.","question":"When you hit a wall, what do you want her to see you do?"},
         "after":{"kind":"book","title":"A mistake is data, not a verdict.","source":"Carol Dweck, Mindset",
                  "quotes":[{"text":"What can I learn from this? What will I do next time?"}],
                  "take":"Treat the miss as information and the next attempt as the answer.","question":"Dweck says a miss is only data. Where is she wrong?"}},
        {"id":"fix-2","said":"Stop telling me what to write to her","change":"Letter prompts never say what to tell her","state":"held"}]},
      {"id":"close","type":"close","week_rows":[
        {"label":"Sleep by 11","kind":"days","done":2,"front":"living-well","front_name":"Body","days":[
          {"date":"2026-11-09","state":"done"},{"date":"2026-11-10","state":"today"},{"date":"2026-11-11","state":"ahead"},
          {"date":"2026-11-12","state":"ahead"},{"date":"2026-11-13","state":"ahead"},{"date":"2026-11-14","state":"ahead"},{"date":"2026-11-15","state":"ahead"}]},
        {"label":"Lifted","kind":"days","done":1,"front":"living-well","front_name":"Body","days":[
          {"date":"2026-11-09","state":"done"},{"date":"2026-11-10","state":"today"},{"date":"2026-11-11","state":"ahead"},
          {"date":"2026-11-12","state":"ahead"},{"date":"2026-11-13","state":"ahead"},{"date":"2026-11-14","state":"ahead"},{"date":"2026-11-15","state":"ahead"}]},
        {"label":"Mandarin","kind":"days","done":1,"front":"relationships","front_name":"People","days":[
          {"date":"2026-11-09","state":"done"},{"date":"2026-11-10","state":"today"},{"date":"2026-11-11","state":"ahead"},
          {"date":"2026-11-12","state":"ahead"},{"date":"2026-11-13","state":"ahead"},{"date":"2026-11-14","state":"ahead"},{"date":"2026-11-15","state":"ahead"}]},
        {"label":"Letters to her","kind":"days","done":1,"front":"fatherhood","front_name":"Becoming a dad","days":[
          {"date":"2026-11-09","state":"done"},{"date":"2026-11-10","state":"today"},{"date":"2026-11-11","state":"ahead"},
          {"date":"2026-11-12","state":"ahead"},{"date":"2026-11-13","state":"ahead"},{"date":"2026-11-14","state":"ahead"},{"date":"2026-11-15","state":"ahead"}]},
        {"label":"Prep practice","goal":"sample-goal","commitment":"prep","target":6,"kind":"days","done":0,"front":"ai","front_name":"Landing the AI role","days":[
          {"date":"2026-11-09","state":"missed"},{"date":"2026-11-10","state":"today"},{"date":"2026-11-11","state":"ahead"},
          {"date":"2026-11-12","state":"ahead"},{"date":"2026-11-13","state":"ahead"},{"date":"2026-11-14","state":"ahead"},{"date":"2026-11-15","state":"ahead"}]},
        {"label":"Applications","goal":"sample-goal","commitment":"applications","target":5,"kind":"pips","done":2,"front":"ai","front_name":"Landing the AI role"},
        {"label":"Outreach","goal":"sample-goal","commitment":"outreach","target":5,"kind":"pips","done":1,"front":"ai","front_name":"Landing the AI role"}]}
    ]}
    """#

    /// Writes each named card as `<card>-<light|dark>.png`, only when `DECK_RENDERS` names a folder
    /// (`TEST_RUNNER_DECK_RENDERS=<folder>`). `DECK_RENDER_CARDS` (comma-separated ids) narrows it. Stand-in words only.
    func testRenderFixturesForReview() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["DECK_RENDERS"] else {
            throw XCTSkip("Set TEST_RUNNER_DECK_RENDERS to write review renders")
        }
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let suite = "DeckRenderTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DailyDeckStore(defaults: defaults)
        let server = URL(string: "https://deck-render-tests.invalid")!
        store.setWorkspace("/vault", for: server)
        let morning = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 9))!
        let client = ScriptedDailyDeckClient(workspaces: [], names: [
            "2026-11-10.morning.json", "2026-11-09.morning.json", "2026-11-09.morning.answers.json", "2026-11-06.morning.json",
            "2026-11-05.morning.json", "2026-11-05.morning.answers.json", "2026-11-04.morning.json", "2026-11-04.morning.answers.json",
        ], deck: Self.deckJSON)
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { morning })
        await viewModel.load()
        let wanted = environment["DECK_RENDER_CARDS"].map { Set($0.split(separator: ",").map(String.init)) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)

        for (index, page) in viewModel.visiblePages.enumerated() where wanted?.contains(page.id) ?? true {
            viewModel.index = index
            for (name, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
                let appeared = expectation(description: "\(page.id) appeared")
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 402, height: 1040)
                window.overrideUserInterfaceStyle = style
                window.rootViewController = UIHostingController(rootView:
                    DeckPageView(page: page, viewModel: viewModel, file: {})
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.hxCanvas.ignoresSafeArea())
                        .onAppear { appeared.fulfill() })
                window.makeKeyAndVisible()
                await fulfillment(of: [appeared], timeout: 5)
                window.layoutIfNeeded()
                let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                try XCTUnwrap(image.pngData()).write(to: directory.appendingPathComponent("\(page.id)-\(name).png"))
                window.isHidden = true
                window.rootViewController = nil
            }
        }
        // The journal calendar, whose dots say which days' briefs are filed.
        guard wanted?.contains("calendar") ?? true else { return }
        for (name, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            let appeared = expectation(description: "calendar appeared")
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 402, height: 640)
            window.overrideUserInterfaceStyle = style
            window.rootViewController = UIHostingController(rootView:
                DeckCalendarView(viewModel: viewModel, weeks: nil, openDeck: { _, _ in }).onAppear { appeared.fulfill() })
            window.makeKeyAndVisible()
            await fulfillment(of: [appeared], timeout: 5)
            window.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try XCTUnwrap(image.pngData()).write(to: directory.appendingPathComponent("calendar-\(name).png"))
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    /// The Mandarin card at each step (Tell, Hear it, Tell again), light and dark, as PNGs in the same folder.
    func testRenderMandarinStepsForReview() async throws {
        guard let folder = ProcessInfo.processInfo.environment["DECK_RENDERS"] else {
            throw XCTSkip("Set TEST_RUNNER_DECK_RENDERS to write review renders")
        }
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let deck = #"""
        {"version":1,"date":"2026-11-10","kind":"morning","cards":[
          {"id":"mandarin","type":"prompt","kind":"mandarin","files_to":"mandarin","act":"writing",
           "title":"Mom asks how he has been sleeping","question":"你最近睡得怎么样？",
           "question_ruby":["nǐ","zuì","jìn","shuì","de","zěn","me","yàng",""],"question_en":"How have you been sleeping?",
           "hook":"You've been studying late, and the baby is due in January.","speaker":"mom"}]}
        """#
        let said = "我最近睡得不好比如说我昨天很早起来 可是如果我们太晚去 睡觉来不及了"
        let feedback = #"""
        {"feedback":{"natural":"我最近睡得不好。比如说，我昨天起得很早。可是如果我们睡得太晚，就来不及了。",
          "natural_ruby":["wǒ","zuì","jìn","shuì","de","bù","hǎo","","bǐ","rú","shuō","","wǒ","zuó","tiān","qǐ","de","hěn","zǎo","","kě","shì","rú","guǒ","wǒ","men","shuì","de","tài","wǎn","","jiù","lái","bù","jí","le",""],
          "upgrades":[{"said":"很早起来","better":"起得很早","better_ruby":["qǐ","de","hěn","zǎo"],"en":"got up early","why":"How early goes after the verb, with 得."},
                      {"said":"太晚去 睡觉","better":"睡得太晚","better_ruby":["shuì","de","tài","wǎn"],"en":"slept too late","why":"Same pattern: verb, 得, then how."}]},
         "used":[]}
        """#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let first = try decoder.decode(MandarinAnswerResponse.self, from: Data(feedback.utf8))
        var heard = MandarinPracticeRecord()
        heard.answeredText = said
        heard.result = first
        var again = heard
        again.againText = "我最近睡得不好，比如说我昨天起的很早。可是我们太晚睡觉就来不及了。"
        again.againResult = MandarinAnswerResponse(feedback: nil, used: ["起得很早"])

        let server = URL(string: "https://deck-render-tests.invalid")!
        let morning = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 9))!
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let practiceStore = MandarinPracticeStore()
        defer { UserDefaults.standard.removeObject(forKey: "dailyDeck.mandarin|\(server.absoluteString)") }
        for (step, record) in [("tell", MandarinPracticeRecord()), ("hear", heard), ("again", again)] {
            practiceStore.setRecord(record, for: server, date: "2026-11-10")
            let suite = "DeckRenderTests.mandarin"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            let store = DailyDeckStore(defaults: defaults)
            store.setWorkspace("/vault", for: server)
            let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-11-10.morning.json"], deck: deck)
            let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { morning })
            await viewModel.load()
            let page = try XCTUnwrap(viewModel.visiblePages.first { $0.id == "mandarin" })
            viewModel.index = try XCTUnwrap(viewModel.visiblePages.firstIndex { $0.id == "mandarin" })
            for (name, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
                let appeared = expectation(description: "\(step) appeared")
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 402, height: 1100)
                window.overrideUserInterfaceStyle = style
                window.rootViewController = UIHostingController(rootView:
                    DeckPageView(page: page, viewModel: viewModel, file: {})
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.hxCanvas.ignoresSafeArea())
                        .onAppear { appeared.fulfill() })
                window.makeKeyAndVisible()
                await fulfillment(of: [appeared], timeout: 5)
                window.layoutIfNeeded()
                let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                try XCTUnwrap(image.pngData()).write(to: directory.appendingPathComponent("mandarin-\(step)-\(name).png"))
                window.isHidden = true
                window.rootViewController = nil
            }
            defaults.removePersistentDomain(forName: suite)
        }
    }
}

final class DeckOpenerCalendarTests: XCTestCase {
    private func timed(_ title: String, _ start: Int, _ end: Int) -> DeckDayCalendar.Event {
        DeckDayCalendar.Event(title: title, allDay: false, start: start, end: end)
    }

    func testOpenerDecodesItsCalendarAndDropsItsCalendarLines() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-11-11","kind":"morning","cards":[
          {"id":"headline","type":"headline","title":"Wed, Nov 11",
           "tags":[{"icon":"due","text":"She’s due Jan 16 · 66 days"},{"icon":"calendar","text":"11:00 Edra"}],
           "calendar":{"week":[{"date":"2026-11-09","count":1},{"date":"2026-11-10"},{"count":2}],
                       "today":[{"title":"Veterans Day","all_day":true},{"title":"Edra","start":660,"end":690},
                                {"title":"No times"},{"title":"Backwards","start":700,"end":600},{"start":1,"end":2}]}}]}
        """#)
        let open = try XCTUnwrap(deck.cards.first)
        let calendar = try XCTUnwrap(open.calendar)
        XCTAssertEqual(calendar.week, [.init(date: "2026-11-09", count: 1), .init(date: "2026-11-10", count: 0)],
                       "a day without a date drops; a missing count is none")
        XCTAssertEqual(calendar.allDay.map(\.title), ["Veterans Day"])
        XCTAssertEqual(calendar.timed, [timed("Edra", 660, 690)], "an event without a usable time drops")
        XCTAssertEqual(open.openerTags.map(\.text), ["She’s due Jan 16 · 66 days"], "the calendar replaces its lines")
    }

    func testOpenerWithoutACalendarKeepsItsCalendarLines() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-11-13","kind":"morning","cards":[
          {"id":"headline","type":"headline","title":"Fri, Nov 13",
           "tags":[{"icon":"calendar","text":"Calendar didn't load"}],"calendar":{"week":[],"today":[]}}]}
        """#)
        let open = try XCTUnwrap(deck.cards.first)
        XCTAssertNil(open.calendar, "an empty block is no calendar")
        XCTAssertEqual(open.openerTags.map(\.text), ["Calendar didn't load"])
    }

    func testTimelineGroupsCloseEventsAndSaysWhenYoureFree() {
        let pieces = DeckTimelineLayout.pieces([timed("Nandini", 780, 840), timed("Edra", 660, 690),
                                                timed("Tenex", 720, 750), timed("Dinner", 1110, 1200)])
        XCTAssertEqual(pieces, [
            .stretch(.init(startHour: 11, endHour: 14, lanes: 1, blocks: [
                .init(title: "Edra", start: 660, end: 690, lane: 0),
                .init(title: "Tenex", start: 720, end: 750, lane: 0),
                .init(title: "Nandini", start: 780, end: 840, lane: 0)])),
            .free("Free 2:00–6:30"),
            .stretch(.init(startHour: 18, endHour: 20, lanes: 1, blocks: [.init(title: "Dinner", start: 1110, end: 1200, lane: 0)])),
            .free("Free after 8:00"),
        ])
    }

    func testOverlappingEventsSitSideBySide() {
        let pieces = DeckTimelineLayout.pieces([timed("A", 540, 660), timed("B", 600, 630), timed("C", 630, 690)])
        guard case .stretch(let stretch) = pieces.first else { return XCTFail("a stretch first") }
        XCTAssertEqual(stretch.lanes, 2)
        XCTAssertEqual(stretch.blocks.map(\.lane), [0, 1, 1], "C starts as B ends, so it reuses B's lane")
    }

    func testALateDayEndsWithoutAFreeLine() {
        XCTAssertEqual(DeckTimelineLayout.pieces([timed("Show", 1200, 1350)]).count, 1)
        XCTAssertEqual(DeckTimelineLayout.pieces([]), [])
    }

    func testClockReadsLikeTheDeck() {
        XCTAssertEqual([0, 660, 720, 780, 1110, 1440].map(DeckTimelineLayout.clock), ["12:00", "11:00", "12:00", "1:00", "6:30", "12:00"])
    }
}

/// A Looking back card's photo from the Mac's Takeout index (`GET /api/photos/<id>`).
final class DeckPhotoTests: APIClientTestCase {
    private func card(_ photo: String) throws -> DeckCard {
        let deck = try DailyDeck.decode(#"{"date":"2026-11-24","kind":"morning","cards":[{"id":"past","type":"prompt","kind":"past","title":"June 2021","question":"What do you remember?","photo":"# + photo + "}]}")
        return try XCTUnwrap(deck.cards.first)
    }

    func testDecodesThePhotoAndItsCaption() throws {
        let photo = try XCTUnwrap(card(#"{"id":"0123456789ab","date":"2021-06-01","when":"June 2021","people":["Sam Lee",7],"url":"/api/photos/0123456789ab"}"#).photo)
        XCTAssertEqual(photo, DeckPhoto(id: "0123456789ab", when: "June 2021", people: ["Sam Lee"]))
    }

    func testAnIDThatIsNotTwelveHexIsNoPhoto() throws {
        for id in ["../secret", "0123456789AB", "0123456789a", ""] {
            XCTAssertNil(try card(#"{"id":"\#(id)"}"#).photo, id)
        }
        XCTAssertNil(try card(#""not an object""#).photo)
        XCTAssertEqual(try card(#""not an object""#).question, "What do you remember?")
    }

    func testFetchesTheJPEGByID() async throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let client = makeClient { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/photos/0123456789ab")
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/jpeg"])!, jpeg)
        }
        let data = try await client.photoData(id: "0123456789ab")
        XCTAssertEqual(data, jpeg)
    }

    func testABadIDNeverReachesTheServer() async {
        let client = makeClient { request in
            XCTFail("Requested \(request.url?.absoluteString ?? "")")
            return apiTestJSONResponse("{}", for: request)
        }
        do {
            _ = try await client.photoData(id: "../../etc")
            XCTFail("Expected an error")
        } catch {
            guard case APIError.http(404, _) = error else { return XCTFail("\(error)") }
        }
    }
}


/// The Looking back photo's own actions: Tell Atlas more starts the photo-interview chat, Not this one hides it.
extension DailyDeckTests {
    static let photoDeckJSON = #"{"date":"2026-10-04","kind":"morning","cards":[{"id":"past","type":"prompt","kind":"past","files_to":"past","title":"June 2021","question":"What do you remember about this day?","photo":{"id":"0123456789ab","when":"June 2021","people":["Sam Lee"]}},{"id":"close","type":"close"}]}"#

    @MainActor
    func testTellAtlasMoreStartsAFreshChatWithThePhotoAndOpensIt() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.photoDeckJSON)
        let viewModel = makeViewModel(client)
        var opened: [String] = []
        viewModel.openSession = { opened.append($0) }
        await viewModel.load()
        let card = viewModel.cards[0]
        let deckSession = viewModel.sessionID

        await viewModel.tellPhotoStory(card)
        XCTAssertTrue(client.sent.isEmpty, "no answer yet, no chat")

        viewModel.setText("  We drove to the coast.  ", for: card)
        await viewModel.tellPhotoStory(card)
        let sent = try XCTUnwrap(client.sent.first)
        XCTAssertEqual(opened, [sent.sessionID])
        XCTAssertEqual(viewModel.sessionID, deckSession, "the deck keeps its own session")
        XCTAssertEqual(client.renamed.last?.1, "Photo · June 2021")
        XCTAssertEqual(sent.message, """
        Use the photo-interview skill.

        Photo 0123456789ab, taken June 2021, from my Looking back card on 2026-10-04.
        Google Photos tagged: Sam Lee.

        The card asked: What do you remember about this day?

        My answer:
        We drove to the coast.
        """)
        XCTAssertEqual(viewModel.answer(for: card)?.text, "  We drove to the coast.  ", "the answer stays on the card to file")
        XCTAssertNil(viewModel.startingPhotoChat)
        XCTAssertEqual(MessageBubbleView.displayText(forUserMessage: sent.message),
                       "About my photo from June 2021\n\nWe drove to the coast.", "the bubble hides the skill's instructions")
    }

    func testOnlyThePhotoChatsOwnFirstMessageIsShownShort() {
        let photo = DeckPhoto(id: "0123456789ab", when: nil, people: [])
        let message = DailyDeckViewModel.photoStoryMessage(photo: photo, date: "2026-10-04", question: nil,
                                                           answer: "First line.\n\nSecond paragraph.")
        XCTAssertEqual(MessageBubbleView.displayText(forUserMessage: message), "About my photo\n\nFirst line.\n\nSecond paragraph.")
        let typed = "Use the photo-interview skill. on this one please"
        XCTAssertEqual(MessageBubbleView.displayText(forUserMessage: typed), typed, "a message he typed is shown as typed")
        let noAnswer = "Use the photo-interview skill.\n\nPhoto 0123456789ab, from my Looking back card on 2026-10-04."
        XCTAssertEqual(MessageBubbleView.displayText(forUserMessage: noAnswer), noAnswer)
    }

    @MainActor
    func testAChatThatDoesntStartSaysSoUnderItsCard() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.photoDeckJSON)
        client.sendError = APIError.http(statusCode: 500, body: nil)
        let viewModel = makeViewModel(client)
        var opened: [String] = []
        viewModel.openSession = { opened.append($0) }
        await viewModel.load()
        viewModel.setText("We drove.", for: viewModel.cards[0])
        await viewModel.tellPhotoStory(viewModel.cards[0])
        XCTAssertTrue(opened.isEmpty)
        XCTAssertEqual(viewModel.photoError?.card, "past")
        XCTAssertEqual(viewModel.photoError?.message, "The chat didn't start. Try again.")
    }

    @MainActor
    func testNotThisOneHidesOnlyOnceTheServerHasItAndUndoBringsItBack() async throws {
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-10-04.morning.json"], deck: Self.photoDeckJSON)
        let viewModel = makeViewModel(client)
        await viewModel.load()
        let card = viewModel.cards[0]

        client.photoHideResult = .failure(APIError.http(statusCode: 500, body: nil))
        await viewModel.setPhotoHidden(true, on: card)
        XCTAssertTrue(viewModel.hiddenPhotos.isEmpty)
        XCTAssertEqual(viewModel.photoError?.message, "The photo wasn't hidden. Try again.")

        client.photoHideResult = .success(())
        await viewModel.setPhotoHidden(true, on: card)
        XCTAssertEqual(viewModel.hiddenPhotos, ["0123456789ab"])
        XCTAssertNil(viewModel.photoError)

        await viewModel.setPhotoHidden(false, on: card)
        XCTAssertTrue(viewModel.hiddenPhotos.isEmpty)
        XCTAssertEqual(client.photoHides.map(\.hide), [true, true, false])
        XCTAssertEqual(Set(client.photoHides.map(\.id)), ["0123456789ab"])
    }
}

/// `POST`/`DELETE /api/photos/hide?id=`.
final class PhotoHideHTTPTests: APIClientTestCase {
    func testHideAndUndoUseTheirMethodsWithTheID() async throws {
        var seen: [(String?, String?)] = []
        let client = makeClient { request in
            seen.append((request.httpMethod, request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first?.value))
            XCTAssertEqual(request.url?.path, "/api/photos/hide")
            return apiTestJSONResponse(#"{"ok":true}"#, for: request)
        }
        try await client.setPhotoHidden(id: "0123456789ab", true)
        try await client.setPhotoHidden(id: "0123456789ab", false)
        XCTAssertEqual(seen.map(\.0), ["POST", "DELETE"])
        XCTAssertEqual(seen.map(\.1), ["0123456789ab", "0123456789ab"])
    }
}

// A Looking back photo opens full screen to zoom in (feedback 57279f14fc60, 2026-12-01).
extension DailyDeckTests {
    func testDeckPhotoCaptionAndSpokenLabel() {
        let full = DeckPhoto(id: "0123456789ab", when: "June 2021", people: ["Sam Lee", "Pat"])
        XCTAssertEqual(full.caption, "June 2021 · Sam Lee, Pat")
        XCTAssertEqual(full.spokenLabel, "Your photo from June 2021, with Sam Lee, Pat")
        XCTAssertEqual(full.lightboxTitle, "June 2021")

        let bare = DeckPhoto(id: "0123456789ab", when: nil, people: [])
        XCTAssertEqual(bare.caption, "")
        XCTAssertEqual(bare.spokenLabel, "Your photo")
        XCTAssertEqual(bare.lightboxTitle, "Photo")

        let peopleOnly = DeckPhoto(id: "0123456789ab", when: nil, people: ["Pat"])
        XCTAssertEqual(peopleOnly.caption, "Pat")
        XCTAssertEqual(peopleOnly.spokenLabel, "Your photo, with Pat")
    }

    func testAMacPhotoCopyZoomsToAboutFourTimesOnAPhone() {
        XCTAssertEqual(ImageLightboxGesturePolicy.maximumZoomScale(imagePixelWidth: 1600, fittedWidth: 393),
                       1600 / 393, accuracy: 0.001)
    }
}

// briefs/ past /api/list's cap: the fork's /api/briefs stands in when it read the same workspace (2026-12-04).
extension DailyDeckTests {
    private func listing(_ names: [String], workspace: String?) -> DirectoryListResponse {
        DirectoryListResponse(entries: names.map { WorkspaceEntry(name: $0, path: "briefs/\($0)") },
                              path: "briefs", workspace: workspace, error: nil)
    }

    func testBriefsListingUsesTheFullListForTheSameWorkspace() {
        let capped = listing(["2026-12-02.morning.json"], workspace: "/Users/a/Code/second-brain")
        let full = listing(["2026-12-02.morning.json", "2026-12-04.morning.json"], workspace: "/Users/a/Code/second-brain/")
        XCTAssertEqual(APIClient.briefsListing(capped: capped, full: full).entries?.compactMap(\.name),
                       ["2026-12-02.morning.json", "2026-12-04.morning.json"])
    }

    func testBriefsListingKeepsTheCappedListOtherwise() {
        let capped = listing(["2026-12-02.morning.json"], workspace: "/Users/a/journal")
        let other = listing(["2026-12-04.morning.json"], workspace: "/Users/a/Code/second-brain")
        XCTAssertEqual(APIClient.briefsListing(capped: capped, full: other), capped, "another workspace's decks never show")
        XCTAssertEqual(APIClient.briefsListing(capped: capped, full: nil), capped, "a server without /api/briefs")
        XCTAssertEqual(APIClient.briefsListing(capped: capped, full: listing([], workspace: nil)), capped)
    }

    // MARK: The habit card

    func testHabitCardDecodesItsHabitsAndTheDayHeMarks() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-12-03","kind":"morning","cards":[
          {"id":"habits","type":"habits","title":"This week","yesterday":"2026-12-02",
           "hard_hour":{"text":"When it is 9, I plug my phone in.","time":"20:30"},
           "habits":[
             {"id":"focus","label":"One focused work hour","paper":"quote","streak":2,
              "days":[{"date":"2026-11-30","state":"done"},{"date":"2026-12-01","state":"done"},
                      {"date":"2026-12-02","state":"ask"},{"date":"2026-12-03","state":"today"}]},
             {"id":"move","label":"Move every day","paper":"opener"},
             {"label":"No id"}]}]}
        """#)
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(card.type, .habits)
        XCTAssertEqual(card.habitsDay, "2026-12-02")
        XCTAssertEqual(card.hardHour, DeckHardHour(text: "When it is 9, I plug my phone in.", time: "20:30"))
        XCTAssertEqual(card.habits.map(\.id), ["focus", "move"], "a habit with no id is left out, not the card")
        XCTAssertEqual(card.habits[0].days.map(\.state), ["done", "done", "ask", "today"])
        XCTAssertEqual(card.habits[0].habitPaper, HermexPaper.named("quote"))
        XCTAssertEqual(card.habits[1].habitPaper, .plain, "amber means waiting on you, never a habit")
        XCTAssertTrue(DeckPalette.of(card).isNeutralCard)
        XCTAssertFalse(card.takesFeedback)
    }

    func testAHabitMarkShowsOnYesterdayOnlyAndATapIsDoneOrClear() {
        let yesterday = DeckDay(date: "2026-12-02", state: "ask")
        let monday = DeckDay(date: "2026-11-30", state: "missed")
        XCTAssertEqual(DeckHabitMarks.state(yesterday, marked: nil, yesterday: "2026-12-02"), "ask")
        XCTAssertEqual(DeckHabitMarks.state(yesterday, marked: "done", yesterday: "2026-12-02"), "done")
        XCTAssertEqual(DeckHabitMarks.state(monday, marked: "done", yesterday: "2026-12-02"), "missed")
        XCTAssertEqual(DeckHabitMarks.tap(on: "ask"), "done")
        XCTAssertEqual(DeckHabitMarks.tap(on: "missed"), "done")
        XCTAssertNil(DeckHabitMarks.tap(on: "done"), "a second tap clears; a miss is only ever said from the menu")
    }

    func testAHabitRowSpeaksItsWeekAndYesterday() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-12-03","kind":"morning","cards":[{"id":"habits","type":"habits","yesterday":"2026-12-02",
          "habits":[{"id":"focus","label":"One focused work hour","streak":2,"days":[]}]}]}
        """#)
        let habit = try XCTUnwrap(deck.cards.first?.habits.first)
        XCTAssertEqual(DeckHabitMarks.spoken(habit, states: ["done", "min", "ask", "today"], yesterday: "ask"),
                       "One focused work hour, done Monday, minimum Tuesday, yesterday not marked yet")
        XCTAssertEqual(DeckHabitMarks.spoken(habit, states: ["missed", "missed", "missed"], yesterday: "missed", todayCounts: true),
                       "One focused work hour, today counts, none done this week, yesterday missed")
    }

    func testYesterdaysPlanReadsAsOneLineUnderTheWeek() {
        XCTAssertEqual(DeckHabitMarks.planLine(day: "Saturday", planned: "Work on the marathon set."),
                       "Saturday's plan: Work on the marathon set.")
        XCTAssertEqual(DeckHabitMarks.planLine(day: nil, planned: "Meditate at the park"),
                       "Yesterday's plan: Meditate at the park")
        XCTAssertEqual(DeckHabitMarks.planLabel(day: "Saturday"), "Saturday's plan: ")
    }

    func testAHabitCarriesItsRuleAndPlanAndAWeekendIsOff() throws {
        let deck = try DailyDeck.decode(#"""
        {"date":"2026-12-07","kind":"morning","cards":[{"id":"habits","type":"habits","yesterday":"2026-12-06",
          "question":"What's today's focused hour for?","ask_habit":"focus",
          "habits":[
            {"id":"focus","label":"One focused hour","rule":"An hour of one thing","planned":"Meditate at the park",
             "streak":3,"days":[{"date":"2026-12-06","state":"ask"}]},
            {"id":"move","label":"Midday movement break","rule":"","days":[{"date":"2026-12-06","state":"off"}]}]}]}
        """#)
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(card.question, "What's today's focused hour for?")
        XCTAssertEqual(card.habits[0].rule, "An hour of one thing")
        XCTAssertEqual(card.habits[0].planned, "Meditate at the park")
        XCTAssertNil(card.habits[1].rule, "an empty rule is no rule")
        XCTAssertNil(card.habits[1].planned)
        XCTAssertEqual(DeckHabitMarks.spoken(card.habits[0], states: ["ask"], yesterday: "ask"),
                       "One focused hour, An hour of one thing, planned: Meditate at the park, none done this week, yesterday not marked yet")
        XCTAssertEqual(DeckHabitMarks.spoken(card.habits[1], states: ["off"], yesterday: "off"),
                       "Midday movement break, none done this week, not due yesterday")
    }

    private func habitsV2Deck(date: String = "2026-12-17") throws -> DailyDeck {
        try DailyDeck.decode(#"""
        {"date":"\#(date)","kind":"morning","cards":[{"id":"habits","type":"habits","yesterday":"2026-12-16",
          "question":"What's today's focused hour for?","ask_habit":"focus","ask_minimum":"15 minutes on the one task",
          "times":["09:00","13:00","nope","20:00"],"reasons":["Tired","No plan",""],
          "hard_hour":{"text":"When it is 9, I plug my phone in.","time":"20:30"},
          "habits":[
            {"id":"focus","label":"One focused hour","minimum":"15 minutes","rule":"Deep work",
             "days":[{"date":"2026-12-16","state":"ask"},{"date":"2026-12-17","state":"today"}]},
            {"id":"move","label":"Midday break","remind":"12:30","remind_days":"weekdays","rule":"A stretch at lunch",
             "minimum":"A 2-minute stretch","days":[{"date":"2026-12-16","state":"ask"},{"date":"2026-12-17","state":"today"}]},
            {"id":"read","label":"Read a chapter","remind":"9pm","days":[{"date":"2026-12-16","state":"missed"},{"date":"2026-12-17","state":"off"}]}]}]}
        """#)
    }

    func testHabitCardV2DecodesTheMinimumRemindersReasonsAndTimes() throws {
        let card = try XCTUnwrap(try habitsV2Deck().cards.first)
        XCTAssertEqual(card.habits[0].minimum, "15 minutes")
        XCTAssertEqual(card.habits[1].remind, "12:30")
        XCTAssertEqual(card.habits[1].remindDays, "weekdays")
        XCTAssertNil(card.habits[2].remind, "a reminder that isn't HH:mm is none")
        XCTAssertEqual(card.habitReasons, ["Tired", "No plan"])
        XCTAssertEqual(card.startTimes, ["09:00", "13:00", "20:00"], "a time that isn't one is dropped")
        XCTAssertEqual(card.askHabit, "focus")
        XCTAssertEqual(card.askMinimum, "15 minutes on the one task")
        XCTAssertEqual(card.hardHour?.time, "20:30")
    }

    func testAMissMakesTodayCountOnlyWhenTheHabitIsDueToday() throws {
        let card = try XCTUnwrap(try habitsV2Deck().cards.first)
        XCTAssertTrue(DeckHabitMarks.todayCounts(card.habits[0], shown: "missed"))
        XCTAssertFalse(DeckHabitMarks.todayCounts(card.habits[0], shown: "min"), "the minimum kept it")
        XCTAssertFalse(DeckHabitMarks.todayCounts(card.habits[2], shown: "missed"), "not due today, so nothing counts today")
        XCTAssertEqual(DeckHabitMarks.tap(on: "min"), "done", "a tap on a half dot makes it whole")
    }

    func testTheHabitCardsLinesSayWhatToDo() {
        XCTAssertEqual(DeckHabitMarks.hint(day: "Wednesday", anyMinimum: true),
                       "Tap Wednesday's ring if you kept it. Hold for Minimum or Missed. A half dot is the minimum.")
        XCTAssertEqual(DeckHabitMarks.hint(day: "Wednesday", anyMinimum: false),
                       "Tap Wednesday's ring if you kept it. Hold for Missed.")
        XCTAssertEqual(DeckHabitMarks.planNote(missedDay: "Wednesday", time: "13:00", minimum: "15 minutes on the one task"),
                       "Wednesday slipped, so today counts. 15 minutes on the one task is enough.")
        XCTAssertEqual(DeckHabitMarks.planNote(missedDay: nil, time: nil, minimum: "A short walk"),
                       "On a hard day, a short walk counts.")
        XCTAssertNil(DeckHabitMarks.planNote(missedDay: nil, time: nil, minimum: nil))
        XCTAssertTrue(DeckHabitMarks.planNote(missedDay: nil, time: "13:00", minimum: nil)?.hasPrefix("One reminder at ") == true)
    }

    func testDeckClockReadsOnlyRealTimesAndStepsOtherPastTheOffered() throws {
        XCTAssertEqual(DeckClock.minutes("13:05"), 13 * 60 + 5)
        for bad in ["25:00", "9:00", "12:60", "noon", ""] { XCTAssertNil(DeckClock.minutes(bad), bad) }
        XCTAssertEqual(DeckClock.text(minutes: 9 * 60 + 30), "09:30")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let noonish = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12, minute: 10)))
        XCTAssertEqual(DeckClock.nextHour(after: noonish, avoiding: ["09:00"], calendar: calendar), "13:00")
        XCTAssertEqual(DeckClock.nextHour(after: noonish, avoiding: ["13:00", "13:30"], calendar: calendar), "14:00")
    }

    func testHabitRemindersPlanTodaysStartTheFixedOnesAndTheHardHour() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 7, minute: 40)))
        let card = try XCTUnwrap(try habitsV2Deck().cards.first)
        var answer = DeckAnswer(card: "habits")
        answer.time = "13:00"
        answer.text = " Draft the block "
        let planned = HabitReminders.plan(card: card, answer: answer, deckDate: "2026-12-17", now: morning, calendar: calendar)
        let start = try XCTUnwrap(planned.first { $0.kind == "start" })
        XCTAssertEqual(start.id, "habits.start.2026-12-17")
        XCTAssertEqual(start.title, "One focused hour")
        XCTAssertEqual(start.body, "Draft the block On a hard day, 15 minutes on the one task counts.")
        XCTAssertEqual(start.components.hour, 13)
        XCTAssertFalse(start.repeats)
        let fixed = planned.filter { $0.kind == "remind" }
        XCTAssertEqual(fixed.map(\.id), (2...6).map { "habits.remind.move.\($0)" }, "weekdays only")
        XCTAssertEqual(fixed.first?.body, "A stretch at lunch. Or just: a 2-minute stretch.")
        XCTAssertTrue(fixed.allSatisfy { $0.repeats && $0.components.hour == 12 && $0.components.minute == 30 })
        let hard = try XCTUnwrap(planned.first { $0.kind == "hardHour" })
        XCTAssertEqual(hard.components.hour, 20)
        XCTAssertEqual(hard.body, "When it is 9, I plug my phone in.")

        let afternoon = try XCTUnwrap(calendar.date(byAdding: .hour, value: 7, to: morning))
        XCTAssertNil(HabitReminders.plan(card: card, answer: answer, deckDate: "2026-12-17", now: afternoon, calendar: calendar)
            .first { $0.kind == "start" }, "a start time already past schedules nothing")
        XCTAssertTrue(HabitReminders.plan(card: card, answer: answer, deckDate: "2026-12-16", now: morning, calendar: calendar).isEmpty,
                      "an old deck from the journal never replaces today's reminders")
    }

    func testAStartReminderStartsSixtyOnATapFifteenOnJustFifteenAndNothingElse() {
        XCTAssertEqual(HabitReminders.minutes(kind: "start", action: UNNotificationDefaultActionIdentifier), 60)
        XCTAssertEqual(HabitReminders.minutes(kind: "start", action: HabitReminders.start60Action), 60)
        XCTAssertEqual(HabitReminders.minutes(kind: "start", action: HabitReminders.start15Action), 15)
        XCTAssertNil(HabitReminders.minutes(kind: "start", action: HabitReminders.laterAction))
        XCTAssertNil(HabitReminders.minutes(kind: "start", action: UNNotificationDismissActionIdentifier))
        XCTAssertNil(HabitReminders.minutes(kind: "remind", action: UNNotificationDefaultActionIdentifier),
                     "a fixed reminder's tap only opens the app")
        XCTAssertTrue(HabitReminders.isHabit(["habits": "start"]))
        XCTAssertFalse(HabitReminders.isHabit(["dailyBrief": true]))
    }

    func testTheTimerWearsTheHabitsOwnPaperNeverTheOpener() throws {
        let card = try XCTUnwrap(try habitsV2Deck().cards.first)
        XCTAssertEqual(HabitReminders.paperName(card.habits[0]), "plain", "no paper named is plain, as on the card")
        let named = try DailyDeck.decode(#"""
        {"date":"2026-12-17","kind":"morning","cards":[{"id":"habits","type":"habits","habits":[
          {"id":"a","label":"A","paper":"opener","days":[]},{"id":"b","label":"B","paper":"mandarin","days":[]}]}]}
        """#).cards[0].habits
        XCTAssertEqual(HabitReminders.paperName(named[0]), "plain")
        XCTAssertEqual(HabitReminders.paperName(named[1]), "mandarin")
    }

    func testAStartTimeAloneAnswersTheHabitCardAndFiles() throws {
        let deck = try habitsV2Deck()
        let card = try XCTUnwrap(deck.cards.first)
        var answer = DeckAnswer(card: "habits")
        XCTAssertFalse(answer.isAnswer(for: card))
        answer.time = "13:00"
        XCTAssertFalse(answer.isEmpty)
        XCTAssertTrue(answer.isAnswer(for: card))
        let payload = DeckAnswersPayload(deck: deck, answers: ["habits": answer], completedAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(payload.answers.first?.time, "13:00")
    }
}

/// A swipe that turns a deck card swallows the press it began on (33f4cfb60a64).
final class DeckSwipeGuardTests: XCTestCase {
    func testSwallowsTapsDuringASwipeAndJustAfter() {
        let swipe = DeckSwipeGuard()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertFalse(swipe.swallowsTap(at: start), "a plain tap opens")

        swipe.began()
        XCTAssertTrue(swipe.swallowsTap(at: start), "a press that fires mid-swipe is dropped")

        swipe.ended(at: start)
        XCTAssertTrue(swipe.swallowsTap(at: start.addingTimeInterval(0.1)), "the lift that turned the card is dropped")
        XCTAssertFalse(swipe.swallowsTap(at: start.addingTimeInterval(DeckSwipeGuard.settle + 0.05)),
                       "a deliberate tap on the next card lands")
    }

    func testAVerticalDragNeverStartsTheGuard() {
        let swipe = DeckSwipeGuard()
        let now = Date(timeIntervalSinceReferenceDate: 0)
        swipe.ended(at: now)
        XCTAssertFalse(swipe.swallowsTap(at: now), "ending without a horizontal swipe leaves taps alone")
    }

    func testTheSettleWindowCoversTheLiftNotTheNextTap() {
        let swipe: DeckSwipeGuard? = DeckSwipeGuard()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        swipe?.began()
        swipe?.ended(at: start)
        XCTAssertFalse(swipe.allowsTap(at: start.addingTimeInterval(0.2)), "the turning touch's release is dropped")
        XCTAssertTrue(swipe.allowsTap(at: start.addingTimeInterval(0.5)), "a tap on the next card lands")
    }

    func testEachSwipeRestartsTheWindow() {
        let swipe: DeckSwipeGuard? = DeckSwipeGuard()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        swipe?.began()
        swipe?.ended(at: start)
        swipe?.began()
        XCTAssertFalse(swipe.allowsTap(at: start.addingTimeInterval(5)), "a second swipe under way swallows its press")
        swipe?.ended(at: start.addingTimeInterval(5))
        XCTAssertFalse(swipe.allowsTap(at: start.addingTimeInterval(5.2)))
        XCTAssertTrue(swipe.allowsTap(at: start.addingTimeInterval(5.5)))
    }

    func testOutsideACardStackEveryTapLands() {
        // Brain's memory page shows the same photo and answer boxes with no stack above them.
        XCTAssertNil(EnvironmentValues().deckSwipeGuard)
        XCTAssertTrue(EnvironmentValues().deckSwipeGuard.allowsTap())
    }
}
