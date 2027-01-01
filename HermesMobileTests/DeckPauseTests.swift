import UserNotifications
import XCTest
@testable import HermesMobile

/// What he typed on a deck's cards about her while those pages are paused: nothing he wrote goes until the server
/// has taken exactly those words (`DailyDeckViewModel.file`).
final class DeckPauseTests: XCTestCase {
    private let server = URL(string: "https://brain.example.test")!
    private let otherServer = URL(string: "https://other.example.test")!
    private let day = "2026-10-04"
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "DeckPauseTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        for server in [server, otherServer] { store.setWorkspace("/vault", for: server) }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private var store: DailyDeckStore { DailyDeckStore(defaults: defaults) }

    /// The deck as the server serves it: without the card about her while the Mac has the pause.
    private func deck(_ day: String, _ kind: String = "morning", paused: Bool) -> String {
        let hers = #"{"id":"her","type":"prompt","kind":"letter","question":"What waits for her?"},"#
        return #"{"version":1,"date":"\#(day)","kind":"\#(kind)","cards":[\#(paused ? "" : hers)"#
            + #"{"id":"a","type":"reflect","question":"What held?"},{"id":"b","type":"reflect","question":"What else?"}]}"#
    }

    /// The Mac with one deck, and the answers filed for it when there are some.
    private func mac(_ day: String? = nil, _ kind: String = "morning", paused: Bool, filed: [String: String] = [:]) -> ScriptedDailyDeckClient {
        let day = day ?? self.day
        let client = ScriptedDailyDeckClient(
            workspaces: [], names: ["\(day).\(kind).json"] + (filed.isEmpty ? [] : ["\(day).\(kind).answers.json"]),
            deck: deck(day, kind, paused: paused)
        )
        if !filed.isEmpty { client.files[DailyDeckPaths.answers(date: day, kind: kind)] = answers(filed) }
        client.filer = .success(BriefFileResponse(ok: true, summary: "Filed."))
        return client
    }

    private func answers(_ words: [String: String]) -> String {
        let rows = words.sorted { $0.key < $1.key }.map { #"{"card":"\#($0.key)","text":"\#($0.value)"}"# }
        return #"{"version":1,"answers":[\#(rows.joined(separator: ","))]}"#
    }

    @MainActor
    private func open(_ client: ScriptedDailyDeckClient, on server: URL? = nil, day: String? = nil, kind: String = "morning",
                      paused: Bool = false) async -> DailyDeckViewModel {
        let parts = (day ?? self.day).split(separator: "-").compactMap { Int($0) }
        let now = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 9))!
        let model = DailyDeckViewModel(server: server ?? self.server, client: client, store: store, now: { now })
        model.pauseHer(paused)
        if kind == "morning" { await model.load() } else { await model.show(date: day ?? self.day, kind: kind) }
        XCTAssertEqual(model.state, .ready)
        return model
    }

    @MainActor
    private func write(_ words: String, on id: String, in model: DailyDeckViewModel, line: UInt = #line) {
        guard let card = model.cards.first(where: { $0.id == id }) else { return XCTFail("no card \(id)", line: line) }
        model.setText(words, for: card)
    }

    private func sent(_ client: ScriptedDailyDeckClient) -> [String: String] {
        Dictionary((client.fileRequests.last?.answers.answers ?? []).map { ($0.card, $0.text ?? "") }) { $1 }
    }

    /// Typed, paused, filed, relaunched, resumed: on every kind of deck.
    @MainActor
    func testWordsTypedBeforeThePauseComeBackWhenHeResumes() async {
        for kind in ["morning", "evening", "weekly", "monthly"] {
            let first = await open(mac(nil, kind, paused: false), kind: kind)
            write("The first snow.", on: "her", in: first)
            first.pauseHer(true)
            first.saveDraft()

            let paused = mac(nil, kind, paused: true)
            let second = await open(paused, kind: kind, paused: true)
            write("The walk held.", on: "a", in: second)
            _ = await second.file()
            XCTAssertEqual(sent(paused), ["a": "The walk held."], kind)
            XCTAssertEqual(second.filing, .idle, kind)
            XCTAssertFalse(second.hasChanges, "\(kind): nothing he can see is unsent")

            let resumed = mac(nil, kind, paused: false, filed: ["a": "The walk held."])
            let third = await open(resumed, kind: kind)
            XCTAssertEqual(third.answers["her"]?.text, "The first snow.", kind)
            XCTAssertEqual(third.answers["a"]?.text, "The walk held.", "\(kind): what was filed is there too")
            XCTAssertTrue(third.hasChanges, "\(kind): hers was never filed")
            _ = await third.file()
            XCTAssertEqual(sent(resumed), ["her": "The first snow.", "a": "The walk held."], kind)
            XCTAssertEqual(store.answers(for: server, date: day, kind: kind), [:], "\(kind): now the Mac has them")
        }
    }

    // MARK: Habit reminders

    private func habitDeck(_ habits: [String]?, _ day: String? = nil) -> String {
        let rows = (habits ?? []).map { #"{"id":"\#($0)","label":"\#($0)","remind":"19:00"}"# }.joined(separator: ",")
        let ask = habits.flatMap(\.first).map { #","ask_habit":"\#($0)""# } ?? ""
        let card = habits == nil ? "" : #"{"id":"habits","type":"habits","habits":[\#(rows)]\#(ask)},"#
        return #"{"version":1,"date":"\#(day ?? self.day)","kind":"morning","cards":[\#(card){"id":"a","type":"reflect","question":"What held?"}]}"#
    }

    private var nineAM: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 4, hour: 9))! }

    /// Pausing takes every habit reminder at once, wherever he is; the ones that aren't about her come back once the Mac
    /// serves a card without her, and all of them when he resumes.
    @MainActor
    func testHabitRemindersFollowThePause() async {
        let center = FakeReminderCenter(["habits.remind.read", "habits.remind.walk", "habits.start.later", "dailyBrief"])
        let client = mac(paused: false), path = DailyDeckPaths.deck(date: day, kind: "morning")
        client.files[path] = habitDeck(["read", "walk"])
        store.setSession("s1", for: server, date: day)
        var answer = DeckAnswer(card: "habits")
        answer.time = "18:00"
        store.setAnswers(["habits": answer], for: server, date: day, kind: "morning")
        let keeper = HabitHerPause(server: server, client: client, store: store, defaults: defaults, center: center, now: { self.nineAM })

        await keeper.follow(isPaused: false, isHeard: true)
        XCTAssertEqual(center.ids.count, 4, "not paused, nothing changes")
        XCTAssertTrue(client.readPaths.isEmpty)

        await keeper.follow(isPaused: true, isHeard: false)
        XCTAssertEqual(center.ids, ["dailyBrief"], "at once, before the Mac has heard")
        client.files[path] = habitDeck(["walk"])
        await keeper.follow(isPaused: true, isHeard: true)
        XCTAssertEqual(center.ids, ["dailyBrief", "habits.remind.walk", "habits.start.\(day)"])
        let reads = client.readPaths.count
        await keeper.follow(isPaused: true, isHeard: true)
        XCTAssertEqual(client.readPaths.count, reads, "once")

        client.files[path] = habitDeck(["read", "walk"])
        await keeper.follow(isPaused: false, isHeard: false)
        XCTAssertEqual(client.readPaths.count, reads, "the Mac still serves the card without her")
        await keeper.follow(isPaused: false, isHeard: true)
        XCTAssertEqual(center.ids, ["dailyBrief", "habits.remind.read", "habits.remind.walk", "habits.start.\(day)"])

        await keeper.follow(isPaused: true, isHeard: false)
        XCTAssertEqual(center.ids, ["dailyBrief"], "and again")
        for habits in [[], nil] as [[String]?] {
            client.files[path] = habitDeck(habits)
            await center.schedule(UNNotificationRequest(identifier: "habits.remind.read", content: .init(), trigger: nil))
            await keeper.follow(isPaused: true, isHeard: true)
            XCTAssertEqual(center.ids, ["dailyBrief"], "no habits, or no card")
            await keeper.follow(isPaused: false, isHeard: false)
            await keeper.follow(isPaused: true, isHeard: false)
        }
    }

    /// What has fired and still lies in Notification Center goes with what waits. One that fires later isn't about her.
    @MainActor
    func testPausingTakesDeliveredHabitRemindersToo() async {
        let center = FakeReminderCenter(["habits.remind.walk"], delivered: ["habits.start.\(day)", "habits.remind.read", "dailyBrief"])
        let client = mac(paused: true)
        client.files[DailyDeckPaths.deck(date: day, kind: "morning")] = habitDeck(["walk"])
        store.setSession("s1", for: server, date: day)
        let keeper = HabitHerPause(server: server, client: client, store: store, defaults: defaults, center: center, now: { self.nineAM })
        await keeper.follow(isPaused: false, isHeard: true)
        XCTAssertEqual(center.delivered.count, 3, "not paused, nothing changes")
        await keeper.follow(isPaused: true, isHeard: false)
        XCTAssertEqual(center.delivered, ["dailyBrief"], "at once")
        await keeper.follow(isPaused: true, isHeard: true)
        center.delivered.append("habits.remind.walk")
        await keeper.follow(isPaused: true, isHeard: true)
        XCTAssertEqual(center.delivered, ["dailyBrief", "habits.remind.walk"])
    }

    @MainActor
    func testAReminderDeliveredBeforeThePauseStartsNothing() async {
        let content = UNMutableNotificationContent()
        content.userInfo = [HabitReminders.userInfoKey: "start", "title": "Read"]
        for isPaused in [true, false] {
            let center = FakeReminderCenter([])
            var started: [Int] = []
            for action in [UNNotificationDefaultActionIdentifier, HabitReminders.start15Action, HabitReminders.laterAction] {
                await HabitReminders.respond(to: action, content: content, isHerPaused: isPaused, center: center) { minutes, _, _, _ in started.append(minutes) }
            }
            XCTAssertEqual(started, isPaused ? [] : [60, 15])
            XCTAssertEqual(center.ids, isPaused ? [] : ["habits.start.later"])
        }
    }

    /// He pauses while a card's reminders are being set: no more of them are, and the pause sets its own later.
    @MainActor
    func testAStoppedRefreshAddsNoMoreReminders() async throws {
        let deck = try DailyDeck.decode(XCTUnwrap(habitDeck(["read", "walk"])))
        let card = try XCTUnwrap(deck.cards.first { $0.type == .habits })
        let center = FakeReminderCenter([])
        var refresh: Task<Void, Never>?
        center.onSchedule = { refresh?.cancel() }
        refresh = Task { await HabitReminders.refresh(card: card, answer: nil, deckDate: day, now: nineAM, center: center) }
        await refresh?.value
        XCTAssertEqual(center.ids, ["habits.remind.read"])
    }

    /// Out of reach, they stay away until the card can be read. Another server's choice is its own.
    @MainActor
    func testHabitRemindersWaitForTheCard() async {
        let center = FakeReminderCenter(["habits.remind.read"])
        let client = mac(paused: true)
        store.setSession("s1", for: server, date: day)
        client.vanished = ["s1"]
        client.files[DailyDeckPaths.deck(date: day, kind: "morning")] = habitDeck(["walk"])
        func keeper(_ server: URL) -> HabitHerPause {
            HabitHerPause(server: server, client: client, store: store, defaults: defaults, center: center, now: { self.nineAM })
        }
        await keeper(server).follow(isPaused: true, isHeard: true)
        XCTAssertEqual(center.ids, [])
        client.vanished = []
        await keeper(server).follow(isPaused: true, isHeard: true)
        XCTAssertEqual(center.ids, ["habits.remind.walk"])

        await keeper(otherServer).follow(isPaused: false, isHeard: true)
        await center.schedule(UNNotificationRequest(identifier: "habits.remind.read", content: .init(), trigger: nil))
        await keeper(server).follow(isPaused: true, isHeard: true)
        XCTAssertEqual(center.ids, ["habits.remind.walk"], "set on the other server, where nothing is paused")
    }

    /// The deck on screen sets them only from a card the Mac served without her, also when that card is empty or gone.
    @MainActor
    func testTheDeckOnScreenSetsNoneAboutHer() async throws {
        let path = DailyDeckPaths.deck(date: day, kind: "morning")
        let client = mac(paused: false)
        client.files[path] = habitDeck(["read", "walk"])
        let model = await open(client)
        XCTAssertTrue(model.setsHabitReminders)
        let center = FakeReminderCenter(["habits.remind.read"])
        await model.setPausedReminders(center: center)
        XCTAssertEqual(center.ids, ["habits.remind.read"], "not paused, only the card sets them")

        model.pauseHer(true)
        XCTAssertFalse(model.setsHabitReminders, "this card may have hers")
        await model.reload()
        XCTAssertFalse(model.setsHabitReminders, "and so may one from before the Mac had heard")
        model.isHerPauseServed = true
        client.files[path] = habitDeck([])
        await model.reload()
        XCTAssertTrue(model.setsHabitReminders)
        XCTAssertFalse(model.visiblePages.contains { $0.id.contains("habits") }, "nothing on it to show")
        await model.setPausedReminders(center: center)
        XCTAssertEqual(center.ids, [])

        client.files[path] = habitDeck(["walk"])
        await model.reload()
        XCTAssertTrue(model.visiblePages.contains { $0.id.contains("habits") })
        await model.setPausedReminders(center: center)
        XCTAssertEqual(center.ids, ["habits.remind.walk"])
        client.files[path] = habitDeck(nil)
        await model.reload()
        await model.setPausedReminders(center: center)
        XCTAssertEqual(center.ids, [], "no card at all")
        model.pauseHer(false)
        XCTAssertTrue(model.setsHabitReminders)
    }

    /// The same in one sitting: the deck is read again once the Mac has the pause, and again when he resumes.
    @MainActor
    func testWordsStayThroughAPauseWithTheDeckOpen() async {
        let client = mac(paused: false), path = DailyDeckPaths.deck(date: day, kind: "morning")
        let model = await open(client)
        write("The first snow.", on: "her", in: model)
        write("The walk held.", on: "a", in: model)
        model.pauseHer(true)
        client.files[path] = deck(day, paused: true)
        await model.reload()
        _ = await model.file()
        XCTAssertEqual(sent(client), ["a": "The walk held."])
        XCTAssertNil(model.filedAnswers?["her"], "never said to be filed")

        model.pauseHer(false)
        client.files[path] = deck(day, paused: false)
        await model.reload()
        XCTAssertEqual(model.answers["her"]?.text, "The first snow.")
    }

    /// An answer the Mac has, changed and then hidden: the change waits, and the old words are never taken for it.
    @MainActor
    func testAnEditToAFiledAnswerOutlivesThePause() async {
        let filed = ["her": "The first snow.", "a": "The walk held."]
        let first = await open(mac(paused: false, filed: filed))
        write("The first snow, and the quiet.", on: "her", in: first)
        first.saveDraft()

        let paused = mac(paused: true, filed: filed)
        let second = await open(paused, paused: true)
        write("The long walk held.", on: "a", in: second)
        _ = await second.file()
        XCTAssertEqual(sent(paused), ["a": "The long walk held."])
        XCTAssertEqual(second.filedAnswers?["her"]?.text, "The first snow.", "the Mac still has the old words")

        let resumed = mac(paused: false, filed: ["her": "The first snow.", "a": "The long walk held."])
        let third = await open(resumed)
        XCTAssertEqual(third.answers["her"]?.text, "The first snow, and the quiet.")
        XCTAssertTrue(third.hasChanges)
        _ = await third.file()
        XCTAssertEqual(sent(resumed)["her"], "The first snow, and the quiet.")
    }

    /// He took an answer out, then paused: the Mac still has it, so taking it out waits too.
    @MainActor
    func testAnAnswerHeTookOutBeforeThePauseStaysOut() async {
        let filed = ["her": "The first snow.", "a": "The walk held."]
        let first = await open(mac(paused: false, filed: filed))
        write("", on: "her", in: first)
        first.saveDraft()
        let second = await open(mac(paused: true, filed: filed), paused: true)
        _ = await second.file()
        let third = await open(mac(paused: false, filed: filed))
        XCTAssertNil(third.answers["her"])
        XCTAssertTrue(third.hasChanges)
    }

    /// Yesterday's words, resumed the next day; and a pause longer than the drafts kept otherwise.
    @MainActor
    func testWordsAreThereHoweverLongThePauseLasts() async {
        let first = await open(mac(paused: false))
        write("The first snow.", on: "her", in: first)
        first.pauseHer(true)
        first.saveDraft()
        for later in 5...20 {
            let day = String(format: "2026-10-%02d", later)
            let model = await open(mac(day, paused: true), day: day, paused: true)
            write("Day \(later).", on: "a", in: model)
            model.saveDraft()
        }
        let resumed = await open(mac("2026-10-21", paused: false), day: "2026-10-21")
        write("Back.", on: "a", in: resumed)
        resumed.saveDraft()
        let old = mac(paused: false)
        let again = await open(old)
        XCTAssertEqual(again.answers["her"]?.text, "The first snow.")
        _ = await again.file()
        XCTAssertEqual(sent(old), ["her": "The first snow."])
        XCTAssertEqual(store.answers(for: server, date: day, kind: "morning"), [:])
    }

    /// Two servers with a deck for the same day: each keeps its own words.
    @MainActor
    func testHiddenWordsStayWithTheirServer() async {
        let first = await open(mac(paused: false))
        write("The first snow.", on: "her", in: first)
        first.saveDraft()
        let other = mac(paused: false)
        let elsewhere = await open(other, on: otherServer)
        XCTAssertNil(elsewhere.answers["her"])
        write("Theirs.", on: "her", in: elsewhere)
        _ = await elsewhere.file()
        XCTAssertEqual(sent(other), ["her": "Theirs."])

        let second = await open(mac(paused: true), paused: true)
        write("Mine.", on: "a", in: second)
        _ = await second.file()
        let third = await open(mac(paused: false, filed: ["a": "Mine."]))
        XCTAssertEqual(third.answers["her"]?.text, "The first snow.")
        let fourth = await open(mac(paused: false, filed: ["her": "Theirs."]), on: otherServer)
        XCTAssertEqual(fourth.answers["her"]?.text, "Theirs.")
    }

    /// Resumed, with the deck still the one without her card: it is read again before anything is filed, since the
    /// Mac would take a filing without her answer as one he took out.
    @MainActor
    func testADeckFromBeforeHeResumedIsReadAgainBeforeFiling() async {
        let filed = ["her": "The first snow.", "a": "The walk held."]
        let client = mac(paused: true, filed: filed)
        let model = await open(client, paused: true)
        write("The long walk held.", on: "a", in: model)
        client.files[DailyDeckPaths.deck(date: day, kind: "morning")] = deck(day, paused: false)
        model.pauseHer(false)
        _ = await model.file()
        XCTAssertEqual(sent(client), ["her": "The first snow.", "a": "The long walk held."])
    }

    /// And when it can't be read again nothing is filed, here or after a relaunch onto the phone's own copy.
    @MainActor
    func testADeckFromBeforeHeResumedIsNotFiledUnread() async {
        let client = mac(paused: true, filed: ["her": "The first snow.", "a": "The walk held."])
        let first = await open(client, paused: true)
        write("The long walk held.", on: "a", in: first)
        first.pauseHer(false)
        client.listingErrors["briefs"] = URLError(.notConnectedToInternet)
        _ = await first.file()
        XCTAssertTrue(client.fileRequests.isEmpty)
        let relaunched = await open(client)
        _ = await relaunched.file()
        XCTAssertTrue(client.fileRequests.isEmpty)
        XCTAssertEqual(relaunched.answers["a"]?.text, "The long walk held.")
    }

    /// This phone's copy of a deck filed while paused still knows the answer the Mac kept.
    @MainActor
    func testTheKeptCopyRemembersTheHiddenAnswer() async {
        let client = mac(paused: true, filed: ["her": "The first snow.", "a": "The walk held."])
        let first = await open(client, paused: true)
        write("The long walk held.", on: "a", in: first)
        _ = await first.file()
        XCTAssertEqual(store.answers(for: server, date: day, kind: "morning"), [:], "nothing is unsent")
        let copy = store.deckCopy(for: server, date: day, kind: "morning")?.answers.map(DeckAnswersFile.decodeAnswers)
        XCTAssertEqual(copy?.mapValues(\.text), ["her": "The first snow.", "a": "The long walk held."])
    }

    /// A filing the server refused, or that never arrived, keeps everything.
    @MainActor
    func testARefusedFilingKeepsEverything() async {
        let first = await open(mac(paused: false))
        write("The first snow.", on: "her", in: first)
        first.saveDraft()
        let client = mac(paused: true)
        client.filer = .success(BriefFileResponse(ok: false, error: "journal locked"))
        let model = await open(client, paused: true)
        write("The walk held.", on: "a", in: model)
        _ = await model.file()
        XCTAssertEqual(store.answers(for: server, date: day, kind: "morning").mapValues(\.text),
                       ["her": "The first snow.", "a": "The walk held."])
    }

    /// Paused with the deck still up, her card and all: what he typed on it stays here, unsent, however it is filed.
    @MainActor
    func testUnsentWordsAboutHerStayWhenTheDeckStillHasTheCard() async {
        let client = mac(paused: false)
        let model = await open(client)
        write("The first snow.", on: "her", in: model)
        write("The walk held.", on: "a", in: model)
        XCTAssertEqual(model.answeredCount, 2)
        model.pauseHer(true)
        XCTAssertEqual(model.answeredCount, 1, "nothing counts what he can't see")
        _ = await model.file()
        XCTAssertEqual(sent(client), ["a": "The walk held."])
        XCTAssertFalse(model.hasChanges, "nothing he can see is unsent")
        XCTAssertEqual(store.answers(for: server, date: day, kind: "morning")["her"]?.text, "The first snow.")
        model.pauseHer(false)
        XCTAssertEqual(model.answers["her"]?.text, "The first snow.")
        XCTAssertTrue(model.hasChanges)
    }

    /// An answer the Mac has goes along as it was filed, or the Mac would take it for one he took out.
    @MainActor
    func testAFiledAnswerAboutHerGoesAsItWasFiled() async {
        for edit in ["The first snow, and the quiet.", ""] {
            let client = mac(paused: false, filed: ["her": "The first snow.", "a": "The walk held."])
            let model = await open(client)
            write(edit, on: "her", in: model)
            write("The long walk held.", on: "a", in: model)
            model.pauseHer(true)
            _ = await model.file()
            XCTAssertEqual(sent(client), ["her": "The first snow.", "a": "The long walk held."])
            model.pauseHer(false)
            XCTAssertEqual(model.answers["her"]?.text ?? "", edit)
            XCTAssertTrue(model.hasChanges)
            store.setAnswers([:], for: server, date: day, kind: "morning")
        }
    }

    /// He resumed, and the Mac hasn't heard yet: the deck it still serves lacks her card, however often it is read.
    @MainActor
    func testADeckReadBeforeTheMacHeardHeResumedIsNotFiled() async {
        let client = mac(paused: true, filed: ["her": "The first snow.", "a": "The walk held."])
        let model = await open(client, paused: true)
        write("The long walk held.", on: "a", in: model)
        model.pauseHer(false)
        model.isHerPauseHeard = false
        await model.reload()
        _ = await model.file()
        XCTAssertTrue(client.fileRequests.isEmpty)
        model.isHerPauseHeard = true
        client.files[DailyDeckPaths.deck(date: day, kind: "morning")] = deck(day, paused: false)
        _ = await model.file()
        XCTAssertEqual(sent(client), ["her": "The first snow.", "a": "The long walk held."])
    }
}

/// Holds what is pending, by id.
private final class FakeReminderCenter: HabitReminderCenter {
    private var pending: Set<String>
    var ids: [String] { pending.sorted() }

    var delivered: [String]
    private(set) var requests: [UNNotificationRequest] = []
    var onSchedule: (() -> Void)?

    init(_ ids: [String], delivered: [String] = []) { (pending, self.delivered) = (Set(ids), delivered) }

    func pendingIDs() async -> [String] { ids }
    func remove(_ ids: [String]) { pending.subtract(ids) }
    func deliveredIDs() async -> [String] { delivered }
    func removeDelivered(_ ids: [String]) { delivered.removeAll(where: ids.contains) }
    func schedule(_ request: UNNotificationRequest) async {
        pending.insert(request.identifier)
        requests.append(request)
        onSchedule?()
    }
}
