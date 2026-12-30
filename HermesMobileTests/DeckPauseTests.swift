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
