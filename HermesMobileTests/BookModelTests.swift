import XCTest
@testable import HermesMobile

@MainActor
final class BookModelTests: XCTestCase {
    private let home = URL(string: "https://home.test")!
    private let other = URL(string: "https://other.test")!
    private let suite = "BookModelTests"
    private var store: BookStore!
    private var settings: BookSettings!
    private var server: FakeServer!
    private var now = Date()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    override func setUp() async throws {
        store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        settings = BookSettings(defaults: defaults)
        server = FakeServer()
        now = at(14, 7, 20)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: store.root)
        settings.defaults.removePersistentDomain(forName: suite)
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2030, month: 1, day: day, hour: hour, minute: minute))!
    }

    /// The book as a launch finds it.
    private func launch(on url: URL? = nil) async -> BookModel {
        let model = closedBook(on: url)
        model.open()
        await model.sync()
        return model
    }

    private func closedBook(on url: URL? = nil) -> BookModel {
        BookModel(server: url ?? home, client: server, store: store, settings: settings, calendar: calendar, now: { self.now })
    }

    // MARK: Saving and sending

    func testWordsAreOnThePhoneBeforeTheyAreSent() async {
        let model = await launch()
        var onPhone: BookAnswers?
        server.onFile = { [store, home] _ in onPhone = store!.unsent(for: home).first }
        await model.finish(.oneLine, text: "Snow all day.")
        XCTAssertEqual(onPhone?["line"]?.text, "Snow all day.")
        XCTAssertEqual(server.filed.count, 1)
        XCTAssertEqual(model.saving, .saved)
    }

    func testUnsentAnswersGoOnceWhenBack() async {
        let model = await launch()
        server.failure = Self.offline
        await model.finish(.oneLine, text: "Snow all day.")
        await model.sendWaiting()
        XCTAssertEqual(model.saving, .waiting)
        XCTAssertFalse(model.isLit)

        server.failure = nil
        server.filed = []
        await model.sync()
        await model.sync()
        XCTAssertEqual(server.filed.map { $0["line"]?.text }, ["Snow all day."])
        XCTAssertEqual(model.saving, .saved)
        XCTAssertTrue(model.isLit)
    }

    func testARefusedDayWaitsWhileTheOthersGo() async throws {
        try store.save(BookAnswers(date: "2030-01-12", answers: [BookAnswer(card: "us", text: "Tea.")]), for: home)
        server.refusals["2030-01-12"] = APIError.http(statusCode: 409, body: #"{"unfiled": ["us"]}"#)
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(store.unsent(for: home).map(\.date), ["2030-01-12"], "kept for the next try, whatever its age")
        XCTAssertEqual(model.saving, .saved)

        server.refusals = [:]
        await model.sync()
        XCTAssertEqual(store.unsent(for: home), [])
    }

    func testAnEditDuringASendIsSentAfterIt() async {
        let model = await launch()
        let arrived = expectation(description: "the first send is on its way")
        server.hold = { arrived.fulfill() }
        let first = Task { await model.finish(.oneLine, text: "Snow.") }
        await fulfillment(of: [arrived])
        XCTAssertEqual(model.saving, .sending)

        let second = Task { await model.finish(.oneLine, text: "Snow, then sun.") }
        // The edit is kept at once, before the first send is back.
        while model.line != "Snow, then sun." { await Task.yield() }
        server.hold = nil
        server.letGo()
        await first.value
        await second.value

        XCTAssertEqual(server.filed.map { $0["line"]?.text }, ["Snow.", "Snow, then sun."])
        XCTAssertEqual(server.mostAtOnce, 1)
        XCTAssertEqual(store.unsent(for: home), [])
    }

    func testEachSendCarriesTheWholeDayWithItsQuestions() async {
        server.book.cards = [try! JSONDecoder().decode(BookToday.Card.self, from: Data(#"{"id": "question", "question": "What waited?"}"#.utf8))]
        let model = await launch()
        await model.finish(.question, text: "The bus.")
        await model.finish(.oneLine, text: "Snow.")
        await model.addLine("Then sun.")
        XCTAssertEqual(server.filed.last?.answers, [
            BookAnswer(card: "question", text: "The bus.", question: "What waited?"),
            BookAnswer(card: "line", text: "Snow.", lines: [BookLine(at: "07:20", text: "Then sun.")]),
        ])
    }

    func testWordsThePhoneCannotKeepStayInTheField() async throws {
        let model = await launch()
        model.draft(on: .oneLine)?.text = "Snow."
        // A file where the days go, so nothing can be written there.
        let folder = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil).first)
        try? FileManager.default.removeItem(at: folder.appending(path: "days"))
        try Data().write(to: folder.appending(path: "days"))
        await model.finish(try XCTUnwrap(model.draft(on: .oneLine)))
        XCTAssertTrue(model.couldNotKeep)
        XCTAssertEqual(model.draft(on: .oneLine)?.text, "Snow.")
        XCTAssertEqual(model.saving, .nothing)
        XCTAssertEqual(server.filed, [])
    }

    // MARK: The day

    func testPageOpenedBeforeMidnightFilesToThatDay() async {
        now = at(14, 23, 58)
        let model = await launch()
        model.draft(on: .oneLine)?.text = "A late one."
        now = at(15, 0, 3)
        XCTAssertTrue(model.isUpLate)
        await model.finish(model.draft(on: .oneLine)!)
        XCTAssertEqual(server.filed.map(\.date), ["2030-01-14"])
        XCTAssertEqual(model.date, "2030-01-14")

        model.open()
        XCTAssertEqual(model.date, "2030-01-15", "opening it again is a new day")
        XCTAssertEqual(model.line, "")
    }

    func testAQuickLineBelongsToTheMinuteItWasAdded() async {
        now = at(14, 23, 58)
        let model = await launch()
        await model.addLine("Before.")
        now = at(15, 0, 3)
        await model.addLine("After.")
        XCTAssertEqual(server.filed.map(\.date), ["2030-01-14", "2030-01-15"])
        XCTAssertEqual(server.filed.last?["line"]?.lines, [BookLine(at: "00:03", text: "After.")])
        XCTAssertEqual(model.quickLines, [BookLine(at: "00:03", text: "After.")], "the page is the new day's")
    }

    func testTheBookOpensOnItsLastPageOnceTheMorningIsDone() async {
        var model = await launch()
        XCTAssertEqual(model.startPage, .opening)
        model.reachedClose()
        XCTAssertEqual(model.startPage, .opening, "nothing saved yet")
        await model.addLine("Snow.")
        model = await launch()
        XCTAssertEqual(model.startPage, .close)
        now = at(15, 7, 0)
        model.open()
        XCTAssertEqual(model.startPage, .opening)
    }

    // MARK: Drafts

    func testDictatedWordsSurviveRelaunch() async throws {
        let model = await launch()
        model.write(on: .close)
        model.draft(on: .oneLine)?.text = "The bakery had one"
        model.draft(on: .close)?.text = "Also the"
        let written = expectation(description: "written down without being asked")
        Task {
            while store.drafts(for: home).count < 2 { try await Task.sleep(for: .milliseconds(20)) }
            written.fulfill()
        }
        await fulfillment(of: [written], timeout: 5)

        let next = await launch()
        XCTAssertEqual(next.draft(on: .oneLine)?.text, "The bakery had one")
        XCTAssertEqual(next.draft(on: .close)?.text, "Also the")
        XCTAssertEqual(server.filed, [], "only Done saves them")

        await next.finish(try XCTUnwrap(next.draft(on: .close)))
        XCTAssertNil(store.drafts(for: home)["close"])
    }

    func testAChangedQuickLineComesBackAsAChange() async throws {
        var model = await launch()
        await model.addLine("Snow.")
        model.write(on: .close, replacing: model.quickLines[0])
        model.draft(on: .close)?.text = "Snow, then sun."
        model.keepDrafts()
        model = await launch()
        await model.finish(try XCTUnwrap(model.draft(on: .close)))
        XCTAssertEqual(model.quickLines.map(\.text), ["Snow, then sun."])
    }

    func testLinesCanBeChangedAndTakenOutTheSameDay() async {
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        await model.addLine("One.")
        await model.addLine("Two.")
        await model.change(model.quickLines[0], to: "First.")
        await model.change(model.quickLines[1], to: "")
        await model.finish(.oneLine, text: "")
        XCTAssertEqual(server.filed.last?.answers, [
            BookAnswer(card: "line", text: "", lines: [BookLine(at: "07:20", text: "First.")]),
        ])
        XCTAssertNotNil(model.draft(on: .oneLine), "the page is ready to be spoken to again")
        XCTAssertTrue(model.isLit, "nothing goes out")
    }

    // MARK: Lanterns

    func testLanternLightsOnlyAfterTheServerSaves() async {
        server.book.lanterns = 12
        let model = await launch()
        XCTAssertEqual(model.lanterns, 12)
        server.failure = Self.offline
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(model.lanterns, 12)
        XCTAssertFalse(model.isLit)
        server.failure = nil
        await model.sync()
        XCTAssertEqual(model.lanterns, 13)
        XCTAssertTrue(model.isLit)
        await model.addLine("Then sun.")
        XCTAssertEqual(model.lanterns, 13, "one a day")
    }

    func testTheFirstMorningHasOneLantern() async {
        let model = await launch()
        XCTAssertEqual(model.lanterns, 0)
        await model.addLine("Snow.")
        XCTAssertEqual(model.lanterns, 1)
    }

    func testTheLastBookCountsYesterdayWhenOffline() async {
        server.book.lanterns = 12
        server.book.lit = true
        _ = await launch()
        server.failure = Self.offline
        now = at(15, 7, 0)
        let model = await launch()
        XCTAssertEqual(model.pages, [.opening, .close])
        XCTAssertEqual(model.lanterns, 13)
        XCTAssertFalse(model.isLit)
    }

    func testTheTreeIsSpokenWithoutACount() {
        XCTAssertEqual(BookWorldView.spoken(isTodayLit: true), "The tree, with today's lantern lit")
        XCTAssertEqual(BookWorldView.spoken(isTodayLit: false), "The tree")
        XCTAssertEqual(BookWorldView.lanternGlowRadius(count: 90, isTodays: true), 34)
    }

    // MARK: Pages

    func testOneLineModeShowsOnlyTheMicrophone() async {
        let model = await launch()
        model.oneLineMode = true
        XCTAssertEqual(model.pages, [.oneLine, .close])
        XCTAssertEqual(model.startPage, .oneLine)
        func controls(words: Bool = false, listening: Bool = false) -> [BookWriting.Control] {
            BookWriting.controls(startsAsMicrophone: true, hasWords: words, isTyping: false, isListening: listening, canCancel: false)
        }
        XCTAssertEqual(controls(), [.microphone, .typeInstead])
        XCTAssertEqual(controls(listening: true), [.microphone])
        XCTAssertEqual(controls(words: true), [.field, .microphone, .done])
    }

    func testOneLineModeIsPerServer() async {
        let model = await launch()
        model.oneLineMode = true
        let elsewhere = await launch(on: other)
        XCTAssertFalse(elsewhere.oneLineMode)
        XCTAssertEqual(elsewhere.pages, [.opening, .close])
        let relaunched = await launch()
        XCTAssertTrue(relaunched.oneLineMode)
        settings.remove(for: home)
        XCTAssertFalse(settings.isOneLine(for: home))
    }

    func testNoBookStillAllowsOneLine() async {
        server.book = BookToday(lanterns: 3)
        let model = await launch()
        model.oneLineMode = true
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(server.filed.map(\.date), ["2030-01-14"])
        XCTAssertEqual(model.lanterns, 4)
    }

    func testAServerWithoutTheBookKeepsTheOpeningPage() async throws {
        try store.save(BookAnswers(date: "2030-01-13", answers: [BookAnswer(card: "line", text: "Fog.")]), for: home)
        server.failure = APIError.http(statusCode: 404, body: nil)
        var model = await launch()
        await model.sync()
        XCTAssertEqual(model.pages, [.opening])
        XCTAssertFalse(model.hasPages)
        XCTAssertEqual(server.asked, 1, "asked again only at the next launch")
        XCTAssertEqual(server.filed, [])
        XCTAssertEqual(server.switches, [])

        server.failure = nil
        model = await launch()
        XCTAssertEqual(model.pages, [.opening, .close])
        XCTAssertEqual(server.filed.map(\.date), ["2030-01-13"], "the words waited")
    }

    func testAStoppedBookAsksForNothingMore() async {
        let model = await launch()
        let asked = server.asked
        model.stop()
        await model.finish(.oneLine, text: "Snow.")
        await model.refresh()
        XCTAssertEqual(server.asked, asked)
        XCTAssertEqual(server.filed, [])
        XCTAssertEqual(store.unsent(for: home).count, 1)
    }

    // MARK: The Mac's switch

    func testTheMacHearsTheSwitchOnceAndAfterEachChange() async {
        var model = await launch()
        XCTAssertEqual(server.switches, [true], "once, when the app first has the book")
        model = await launch()
        XCTAssertEqual(server.switches, [true])

        server.failure = Self.offline
        settings.defaults.set(false, forKey: BookSettings.opensOnBookKey(for: home))
        await model.sendSwitch()
        XCTAssertEqual(server.switches, [true])
        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.switches, [true, false])
    }

    // MARK: Turning

    func testADragTurnsOnePageAndTheEdgeIsTheMenus() {
        func step(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat = 0) -> Int? {
            BookPager.step(from: CGPoint(x: x, y: 300), moved: CGSize(width: width, height: height))
        }
        XCTAssertEqual(step(200, -120), 1)
        XCTAssertEqual(step(25, 120), -1)
        XCTAssertNil(step(24, 120))
        XCTAssertNil(step(200, -20))
        XCTAssertNil(step(200, -60, 60), "a scroll")
    }

    func testAPageTurnsAndSettlesWhenPagesChange() {
        let pager = BookPager(on: .opening), pages: [BookPageKind] = [.opening, .close]
        XCTAssertFalse(pager.turn(by: -1, in: pages, reduceMotion: false))
        XCTAssertTrue(pager.turn(by: 1, in: pages, reduceMotion: false))
        // With no view on screen the turn lands at once.
        XCTAssertEqual(pager.current, .close)
        XCTAssertNil(pager.arriving)
        XCTAssertFalse(pager.turn(by: 1, in: pages, reduceMotion: false))
        pager.show(.opening)
        pager.settle(in: [.oneLine, .close])
        XCTAssertEqual(pager.current, .oneLine)
        pager.show(.close)
        pager.settle(in: pages)
        XCTAssertEqual(pager.current, .close)
    }

    private static let offline = APIError.network(underlying: URLError(.notConnectedToInternet))
}

/// A server that files what it is sent, or fails as told.
private final class FakeServer: BookServing, @unchecked Sendable {
    var book = BookToday(date: "2030-01-14", lanterns: 0)
    /// Every request fails with this.
    var failure: Error?
    /// Filing these days fails with this.
    var refusals: [String: Error] = [:]
    /// Called while a filing waits for `letGo()`.
    var hold: (() -> Void)?
    var onFile: ((BookAnswers) -> Void)?
    var filed: [BookAnswers] = []
    var switches: [Bool] = []
    var asked = 0
    var mostAtOnce = 0
    private var atOnce = 0
    private var held: CheckedContinuation<Void, Never>?

    func letGo() {
        held?.resume()
        held = nil
    }

    @MainActor func bookToday(date: String) async throws -> BookToday {
        asked += 1
        if let failure { throw failure }
        return book
    }

    @MainActor func fileBook(_ answers: BookAnswers) async throws {
        atOnce += 1
        defer { atOnce -= 1 }
        mostAtOnce = max(mostAtOnce, atOnce)
        if let failure = failure ?? refusals[answers.date] { throw failure }
        onFile?(answers)
        if let hold {
            await withCheckedContinuation {
                held = $0
                hold()
            }
        }
        filed.append(answers)
    }

    @MainActor func setBookOn(_ isOn: Bool) async throws {
        if let failure { throw failure }
        switches.append(isOn)
    }
}
