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

    /// A day the Mac refused is due again.
    private func anHourPasses() { now += 3600 }

    /// The book as a launch finds it.
    private func launch(on url: URL? = nil) async -> BookModel {
        let model = closedBook(on: url)
        model.open()
        await model.sync()
        return model
    }

    private func closedBook(on url: URL? = nil) -> BookModel {
        BookModel(server: url ?? home, client: server, store: store, settings: settings, calendar: calendar, now: { self.now }, wait: { _ in })
    }

    private func keep(_ answer: BookAnswer, on date: String, for url: URL? = nil) throws {
        _ = try store.change(date, for: url ?? home) { $0.answers.append(answer) }
    }

    private func signOut() {
        BookModel.forget(server: home, keepsRecentDays: true, store: store, now: now, calendar: calendar)
    }

    // MARK: Two copies of a day

    func testALineAfterSigningBackInKeepsTheMorning() async {
        var model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        signOut()
        XCTAssertNotNil(store.answers(for: home, date: "2030-01-14"), "his own phone keeps the week")
        model = await launch()
        await model.addLine("Then sun.")
        XCTAssertEqual(server.words(), ["Snow.", "Then sun."])
        XCTAssertEqual(model.line, "Snow.")
    }

    func testAClockSetBackKeepsWhatThatDayHad() async {
        var model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        now = at(30, 7, 0)
        model = await launch()
        XCTAssertNil(store.answers(for: home, date: "2030-01-14"), "cleaned by then")
        now = at(14, 9, 0)
        server.failure = FakeServer.offline
        model = await launch()
        await model.addLine("Then sun.")
        server.failure = nil
        await model.sendWaiting()
        XCTAssertEqual(server.words(), ["Snow.", "Then sun."])
        XCTAssertEqual(model.line, "Snow.")
        XCTAssertEqual(model.saving, .saved)
    }

    func testAPhoneReinstalledOfflineJoinsItsWordsToTheServers() async {
        let earlier = BookLine(at: "06:50", text: "The kettle.")
        server.has([BookAnswer(card: "line", text: "Snow.", lines: [earlier]), BookAnswer(card: "us", text: "Tea.")], on: "2030-01-14")
        server.failure = FakeServer.offline
        let model = await launch()
        await model.finish(.oneLine, text: "Sun.")
        await model.addLine("Bread.")
        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.stored["2030-01-14"]?.answers.first { $0.card == "line" }?.text, "Snow.\n\nSun.")
        XCTAssertEqual(Set(server.words()), ["Snow.\n\nSun.", "The kettle.", "Bread.", "Tea."])
        XCTAssertEqual(model.quickLines.map(\.text), ["The kettle.", "Bread."])
        XCTAssertEqual(store.unsent(for: home), [])
    }

    func testASecondDevicesLinesAreShownAndKept() async {
        let model = await launch()
        await model.addLine("Mine.")
        var there = server.stored["2030-01-14"]!.answers
        there[0].lines?.append(BookLine(at: "08:00", text: "Theirs."))
        server.has(there, on: "2030-01-14")
        await model.sync()
        XCTAssertEqual(model.quickLines.map(\.text), ["Mine.", "Theirs."])

        there[0].lines?.append(BookLine(at: "08:30", text: "Theirs too."))
        server.has(there, on: "2030-01-14")
        await model.addLine("Mine too.")
        XCTAssertEqual(Set(server.words()), ["Mine.", "Theirs.", "Theirs too.", "Mine too."])
    }

    func testAnAnswerThatNeverCameBackIsNotADouble() async {
        let model = await launch()
        server.fates = [.lost]
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(model.saving, .waiting)
        await model.sync()
        XCTAssertEqual(server.words(), ["Snow."])
        XCTAssertEqual(model.saving, .saved)
    }

    func testAnEditAfterALostAnswerReplacesIt() async {
        var model = await launch()
        server.fates = [.lost]
        await model.finish(.oneLine, text: "Snow.")
        server.failure = FakeServer.offline
        await model.finish(.oneLine, text: "Snow, then sun.")
        server.failure = nil
        model = await launch()
        XCTAssertEqual(server.words(), ["Snow, then sun."], "his own older words, not someone else's")
        XCTAssertEqual(model.line, "Snow, then sun.")
    }

    func testTheSameLineChangedOnBothSidesKeepsBoth() async {
        let model = await launch()
        await model.addLine("Soup.")
        await model.addLine("Bread.")
        var there = server.stored["2030-01-14"]!.answers
        there[0].lines?[0].text = "Soup with leeks."
        server.has(there, on: "2030-01-14")
        await model.change(model.quickLines[0], to: "Soup and rice.")
        XCTAssertEqual(server.words(), ["Soup with leeks.\n\nSoup and rice.", "Bread."])
        XCTAssertEqual(model.quickLines[0].text, "Soup with leeks.\n\nSoup and rice.")
    }

    func testDeletesHoldOnBothSidesButNeverTakeNewerWords() async {
        let model = await launch()
        for text in ["One.", "Two.", "Three."] { await model.addLine(text) }
        var there = server.stored["2030-01-14"]!.answers
        there[0].lines?.remove(at: 0)
        there[0].lines?[1].text = "Three, changed there."
        server.has(there, on: "2030-01-14")
        await model.change(model.quickLines[1], to: "")
        XCTAssertEqual(server.words(), ["Three, changed there."], "each side's delete holds")

        there = server.stored["2030-01-14"]!.answers
        there[0].lines?[0].text = "Three, changed again."
        server.has(there, on: "2030-01-14")
        await model.change(model.quickLines[0], to: "")
        XCTAssertEqual(server.words(), ["Three, changed again."], "words he hasn't seen here are not deleted")
    }

    func testAServerThatLostADayGetsItAgain() async {
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        server.stored = [:]
        await model.sync()
        XCTAssertEqual(server.words(), ["Snow."])
    }

    func testADayTheMacBeganAgainKeepsBothSides() async {
        let phone = await launch()
        await phone.addLine("Mine.")
        await phone.addLine("Changed there.")
        let mine = phone.quickLines
        // The Mac lost the day, and another phone, which had only part of it, sent it first.
        server.loses("2030-01-14")
        server.has([BookAnswer(card: "line", lines: [BookLine(id: mine[1].id, at: mine[1].at, text: "Theirs.")])], on: "2030-01-14")
        await phone.sync()
        XCTAssertEqual(Set(server.words()), ["Mine.", "Theirs.\n\nChanged there."], "a line missing there was lost, not deleted")
        XCTAssertEqual(Set(phone.quickLines.map(\.text)), ["Mine.", "Theirs.\n\nChanged there."])

        await phone.change(phone.quickLines[0], to: "")
        XCTAssertEqual(server.words().count, 1, "from here on a delete holds again")
        await phone.sync()
        XCTAssertEqual(phone.quickLines.count, 1)
    }

    func testAKeptCopyWithNoBeginningKeepsBothSides() async throws {
        let phone = await launch()
        await phone.addLine("Mine.")
        let file = try XCTUnwrap(FileManager.default.subpathsOfDirectory(atPath: store.root.path).first { $0.hasSuffix("2030-01-14.json") })
        let url = store.root.appending(path: file)
        var day = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertNotNil(day.removeValue(forKey: "epoch"), "written by this build, and missing from an older one's")
        try JSONSerialization.data(withJSONObject: day).write(to: url)
        server.has([BookAnswer(card: "line", lines: [BookLine(at: "08:00", text: "Theirs.")])], on: "2030-01-14")
        _ = await launch()
        XCTAssertEqual(Set(server.words()), ["Mine.", "Theirs."])
        XCTAssertNotNil(store.day("2030-01-14", for: home)?.epoch)
    }

    func testChoicesThisBuildDoesNotKnowAreSentBackWhole() async throws {
        let answer = try JSONDecoder().decode(BookAnswer.self, from: Data(#"{"card": "letter", "text": "Dear you.", "opens": {"kind": "age", "value": 18}}"#.utf8))
        server.has([answer], on: "2030-01-14")
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(server.stored["2030-01-14"]?.answers.first { $0.card == "letter" }, answer)
    }

    func testNothingIsWrittenAfterSigningOut() async {
        let model = await launch()
        let arrived = expectation(description: "the send is on its way")
        server.hold = { arrived.fulfill() }
        let send = Task { await model.finish(.oneLine, text: "Snow.") }
        await fulfillment(of: [arrived])
        signOut()
        let kept = store.day("2030-01-14", for: home)
        server.letGo()
        await send.value
        XCTAssertEqual(store.day("2030-01-14", for: home), kept)
        XCTAssertNil(store.book(for: home))
        await model.sync()
        XCTAssertNil(store.book(for: home), "nor asked for")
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
        server.failure = FakeServer.offline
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
        try keep(BookAnswer(card: "us", text: "Tea."), on: "2030-01-12")
        server.refusals["2030-01-12"] = APIError.http(statusCode: 409, body: #"{"unfiled": ["us"]}"#)
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(store.unsent(for: home).map(\.date), ["2030-01-12"], "kept for the next try, whatever its age")
        XCTAssertEqual(model.saving, .saved)

        server.refusals = [:]
        anHourPasses()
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
        await until { model.line == "Snow, then sun." }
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
            BookAnswer(card: "line", text: "Snow.", lines: model.quickLines),
        ])
        XCTAssertEqual(model.quickLines.map(\.text), ["Then sun."])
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

    func testTheLineSaysTheLanternIsLitOnlyWhereTheTreeShowsIt() async {
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(model.saving, .saved)
        XCTAssertFalse(model.hangsTodaysLantern)
        XCTAssertEqual(BookSavingWords.line(model.saving, showsLantern: model.hangsTodaysLantern), "Saved.")
        model.entered(.close)
        XCTAssertEqual(BookSavingWords.line(model.saving, showsLantern: model.hangsTodaysLantern), "Your lantern is lit.")
    }

    func testWaitingSaysWhy() async {
        let model = await launch()
        server.failure = FakeServer.offline
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(BookSavingWords.line(model.saving), "Saved on your phone. It will reach your Mac when it’s back.")
        server.failure = APIError.http(statusCode: 500, body: nil)
        await model.sync()
        XCTAssertEqual(BookSavingWords.line(model.saving), "Saved on your phone. Your Mac couldn’t file it yet; it will try again.")
        server.failure = APIError.http(statusCode: 530, body: nil)
        anHourPasses()
        await model.sync()
        XCTAssertEqual(model.saving, .waiting, "a tunnel with no Mac behind it")
        server.failure = nil
        await model.sync()
        XCTAssertEqual(model.saving, .saved)
    }

    func testAnUnfiledDayIsSentAgain() async {
        let model = await launch()
        server.fates = [.unfiled]
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(server.words(), ["Snow."], "stored")
        XCTAssertEqual(model.saving, .refused)
        XCTAssertFalse(model.isLit)
        anHourPasses()
        await model.sync()
        XCTAssertEqual(server.filed.count, 1)
        XCTAssertEqual(model.saving, .saved)
        XCTAssertTrue(model.isLit)
    }

    // MARK: Stored is not saved

    /// Saves a line that is stored and never filed, syncs once with the Mac still failing, then with it well.
    private func assertItIsFiledInTheEnd(after fate: FakeServer.Fate, line: UInt = #line) async {
        let model = await launch()
        server.fates = [fate, .failsFiling]
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertFalse(model.isLit, line: line)
        anHourPasses()
        await model.sync()
        XCTAssertEqual(server.stored["2030-01-14"]?.filed, false, line: line)
        XCTAssertNotEqual(model.saving, .saved, line: line)
        XCTAssertFalse(model.isLit, line: line)
        anHourPasses()
        await model.sync()
        XCTAssertEqual(server.filed.count, 1, line: line)
        XCTAssertEqual(model.saving, .saved, line: line)
        XCTAssertTrue(model.isLit, line: line)
    }

    func testADayStoredBeforeAnErrorIsSentAgain() async { await assertItIsFiledInTheEnd(after: .failsFiling) }

    func testADayWhoseRefusalWasLostIsSentAgain() async { await assertItIsFiledInTheEnd(after: .unfiledAndLost) }

    func testAPhoneThatFindsAnUnfiledDaySendsIt() async {
        for filed in [false, nil] {
            server.filed = []
            server.has([BookAnswer(card: "line", text: "Snow.")], on: "2030-01-14", filed: filed)
            server.failure = nil
            let model = closedBook()
            model.open()
            server.fates = [.unreachable]
            await model.sync()
            XCTAssertEqual(model.line, "Snow.")
            XCTAssertFalse(model.isLit)
            XCTAssertEqual(model.saving, .waiting)
            await model.sync()
            XCTAssertEqual(server.filed.count, 1)
            XCTAssertTrue(model.isLit)
            XCTAssertEqual(model.saving, .saved)
            try? FileManager.default.removeItem(at: store.root)
        }
    }

    func testAnOlderMacGetsADayOnceNotAtEveryReturn() async {
        server.saysFiled = false
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        await model.sync()
        await model.sync()
        XCTAssertEqual(server.filed.count, 1, "its own 200 is enough")
        XCTAssertEqual(model.saving, .saved)
    }

    // MARK: Late answers

    func testALateReadNeverTakesAnotherPhonesLine() async throws {
        let model = await launch()
        await model.addLine("Mine.")
        let asked = expectation(description: "a read left, and has its answer")
        server.holdRead = { asked.fulfill() }
        let read = Task { await model.sync() }
        await fulfillment(of: [asked])
        server.holdRead = nil

        var there = server.stored["2030-01-14"]!.answers
        there[0].lines?.append(BookLine(at: "08:00", text: "Theirs."))
        server.has(there, on: "2030-01-14")
        server.fates = [.answered, .unreachable]
        await model.addLine("Mine too.")
        XCTAssertEqual(Set(model.quickLines.map(\.text)), ["Mine.", "Theirs.", "Mine too."])

        server.fates = [.unreachable]
        server.letGoOfReads()
        await read.value
        XCTAssertEqual(Set(model.quickLines.map(\.text)), ["Mine.", "Theirs.", "Mine too."])
        await model.sync()
        XCTAssertEqual(Set(server.words()), ["Mine.", "Theirs.", "Mine too."])
        XCTAssertEqual(Set(model.quickLines.map(\.text)), ["Mine.", "Theirs.", "Mine too."])
    }

    func testAReadFromBeforeALostSendDoesNotBringBackADeletedLine() async {
        let model = await launch()
        await model.addLine("Stays.")
        let asked = expectation(description: "a read left, and has its answer")
        server.holdRead = { asked.fulfill() }
        let read = Task { await model.sync() }
        await fulfillment(of: [asked])
        server.holdRead = nil
        server.fates = [.lost, .unreachable, .unreachable]
        await model.addLine("Goes.")
        await model.change(model.quickLines[1], to: "")
        XCTAssertNotEqual(model.saving, .saved, "the Mac may have the line he took out")
        server.letGoOfReads()
        await read.value
        await model.sync()
        XCTAssertEqual(server.words(), ["Stays."])
        XCTAssertEqual(model.quickLines.map(\.text), ["Stays."])
    }

    func testAReadThatLeftDuringALostSendIsNotBelieved() async {
        let model = await launch()
        await model.addLine("Stays.")
        let arrived = expectation(description: "a filing is under way")
        var answer: (() -> Void)?
        server.delay = {
            await withCheckedContinuation { waiting in
                answer = { waiting.resume() }
                arrived.fulfill()
            }
        }
        server.fates = [.lost, .unreachable]
        let add = Task { await model.addLine("Goes.") }
        await fulfillment(of: [arrived])
        server.delay = nil
        let asked = expectation(description: "a read left, and has its answer")
        server.holdRead = { asked.fulfill() }
        let read = Task { await model.refresh() }
        await fulfillment(of: [asked])
        server.holdRead = nil
        answer?()
        await add.value
        await model.change(model.quickLines[1], to: "")
        server.letGoOfReads()
        await read.value
        XCTAssertNotEqual(model.saving, .saved, "the Mac has the line he took out")
        await model.sync()
        XCTAssertEqual(server.words(), ["Stays."])
        XCTAssertEqual(model.quickLines.map(\.text), ["Stays."])
    }

    func testTwoReadsAnsweredOutOfOrderLeaveTheNewer() async {
        now = at(14, 23, 0)
        let model = await launch()
        var answers: [() -> Void] = []
        let left = [expectation(description: "the first left"), expectation(description: "the second left")]
        server.delay = {
            await withCheckedContinuation { answer in
                answers.append { answer.resume() }
                left[answers.count - 1].fulfill()
            }
        }
        // The day turns and turns back, as when a clock is corrected, so two reads of one day are under way.
        let first = Task { await model.refresh() }
        await fulfillment(of: [left[0]])
        server.has([BookAnswer(card: "line", text: "Newer.")], on: "2030-01-14")
        now = at(15, 0, 0)
        model.open()
        now = at(14, 23, 1)
        model.open()
        model.stop()
        let second = Task { await model.sync() }
        await fulfillment(of: [left[1]])
        server.delay = nil
        answers[1]()
        await second.value
        answers[0]()
        await first.value
        XCTAssertEqual(model.line, "Newer.")
        XCTAssertEqual(server.words(), ["Newer."])
    }

    // MARK: Anything at all

    func testTwoPhonesSettleOnEveryWordNobodyDeleted() async throws {
        for seed in 1...80 { try await settle(seed: UInt64(seed)) }
    }

    /// Two phones write, change and delete on one day over a bad line. Every text typed is a word of its own, so it
    /// can be followed. A person takes a word out by deleting or rewriting text that shows it.
    private func settle(seed: UInt64) async throws {
        var dice = Dice(state: seed)
        let server = FakeServer()
        let folder = store.root.appending(path: "seed-\(seed)")
        let stores = [BookStore(root: folder.appending(path: "a")), BookStore(root: folder.appending(path: "b"))]
        func phone(_ index: Int) -> BookModel {
            let model = BookModel(
                server: home, client: server, store: stores[index], settings: settings, calendar: calendar, now: { self.now },
                wait: { _ in }
            )
            model.open()
            return model
        }
        var phones = [phone(0), phone(1)], typed = 0, alive: Set<String> = [], running: [Task<Void, Never>] = []
        func words(_ text: String) -> [String] { text.components(separatedBy: "\n\n").filter { !$0.isEmpty } }
        func type(over old: String) -> String {
            typed += 1
            alive.subtract(words(old))
            alive.insert("word\(typed)")
            return "word\(typed)"
        }
        server.delay = { for _ in 0..<dice.roll(12) { await Task.yield() } }

        for _ in 0..<40 {
            // The Mac loses or can't read the day now and then.
            if dice.roll(12) == 0 { server.loses("2030-01-14") }
            server.fates = (0..<8).map { _ in dice.roll(2) == 0 ? .answered : FakeServer.Fate.allCases[dice.roll(6)] }
            let index = dice.roll(2), action = dice.roll(8), pick = dice.roll(100)
            if action == 7 {
                phones[index].stop()
                phones[index] = phone(index)
            }
            running.append(Task {
                // What he sees and what he does to it happen together, on the phone as it is then: nobody can touch
                // the pages of an app that has been closed.
                let model = phones[index]
                let line = model.quickLines.isEmpty ? nil : model.quickLines[pick % model.quickLines.count]
                switch (action, line) {
                case (0, _), (1, _): await model.addLine(type(over: ""))
                case (2, let line?): await model.change(line, to: type(over: line.text))
                case (3, let line?):
                    alive.subtract(words(line.text))
                    await model.change(line, to: "")
                case (4, _): await model.finish(.oneLine, text: type(over: model.line))
                case (5, _) where pick < 30:
                    alive.subtract(words(model.line))
                    await model.finish(.oneLine, text: "")
                default: await model.sync()
                }
            })
            if dice.roll(3) == 0 { await running.removeLast().value }
            for _ in 0..<dice.roll(6) { await Task.yield() }
        }
        for task in running { await task.value }
        server.fates = []
        server.delay = nil
        anHourPasses()
        defer { now -= 3600 }
        for _ in 0..<3 { for model in phones { await model.sync() } }

        let there = BookAnswers(date: "2030-01-14", answers: server.stored["2030-01-14"]?.answers ?? [])
        let onServer = Set(server.words().flatMap(words))
        XCTAssertEqual(alive.subtracting(onServer), [], "lost, seed \(seed)")
        XCTAssertEqual(server.stored["2030-01-14"]?.filed ?? true, true, "not filed, seed \(seed)")
        for (model, store) in zip(phones, stores) {
            let here = store.answers(for: home, date: "2030-01-14") ?? BookAnswers(date: "2030-01-14")
            XCTAssertTrue(here.isSame(as: there), "a phone differs, seed \(seed)")
            XCTAssertEqual(store.unsent(for: home), [], "seed \(seed)")
            XCTAssertTrue([.saved, .nothing].contains(model.saving), "seed \(seed)")
            model.stop()
        }
    }

    // MARK: The day

    func testPageOpenedBeforeMidnightFilesToThatDay() async throws {
        now = at(14, 23, 50)
        let model = await launch()
        model.draft(on: .oneLine)?.text = "A late one."
        now = at(15, 0, 3)
        XCTAssertTrue(model.isUpLate)
        model.open()
        XCTAssertEqual(model.date, "2030-01-15", "opened again from the menu")
        let draft = try XCTUnwrap(model.draft(on: .oneLine))
        XCTAssertEqual(draft.text, "A late one.")
        XCTAssertEqual(draft.label(on: model.date, locale: Locale(identifier: "en_US")), "You began this yesterday")
        await model.finish(draft)
        XCTAssertEqual(server.words(on: "2030-01-14"), ["A late one."])
        XCTAssertEqual(server.words(on: "2030-01-15"), [])
        XCTAssertEqual(model.line, "")
        XCTAssertEqual(model.draft(on: .oneLine)?.text, "", "and today's line has its field")
        XCTAssertNil(model.draft(on: .oneLine)?.label(on: model.date))
    }

    func testAnEmptyFieldInHandBelongsToTheMorningItIsUsed() async throws {
        now = at(14, 23, 50)
        let model = await launch()
        model.write(on: .close)
        model.draft(on: .oneLine)?.isInHand = true
        model.draft(on: .close)?.isInHand = true
        now = at(15, 7, 0)
        model.open()
        model.draft(on: .oneLine)?.text = "Morning."
        XCTAssertNil(model.draft(on: .oneLine)?.label(on: model.date))
        await model.finish(try XCTUnwrap(model.draft(on: .oneLine)))
        XCTAssertEqual(server.words(on: "2030-01-14"), [])
        XCTAssertEqual(server.words(on: "2030-01-15"), ["Morning."])
    }

    func testFirstWordsInTheMorningOnLastNightsPageAreTheMornings() async throws {
        now = at(14, 23, 50)
        let model = await launch()
        now = at(15, 7, 0)
        model.draft(on: .oneLine)?.text = "Morning."
        await model.finish(try XCTUnwrap(model.draft(on: .oneLine)))
        XCTAssertEqual(server.words(on: "2030-01-14"), [])
        XCTAssertEqual(server.words(on: "2030-01-15"), ["Morning."])
        XCTAssertEqual(model.date, "2030-01-15")
        XCTAssertEqual(model.line, "Morning.")
    }

    func testAQuickLineBelongsToWhenHeBeganIt() async throws {
        now = at(14, 23, 40)
        let model = await launch()
        model.write(on: .close)
        now = at(14, 23, 50)
        model.draft(on: .close)?.text = "Before"
        now = at(15, 0, 3)
        model.draft(on: .close)?.text = "Before midnight."
        XCTAssertEqual(model.date, "2030-01-14")
        await model.finish(try XCTUnwrap(model.draft(on: .close)))
        XCTAssertEqual(server.stored["2030-01-14"]?.answers[0].lines?.map(\.at), ["23:50"])
        XCTAssertEqual(model.date, "2030-01-14")

        model.write(on: .close)
        model.draft(on: .close)?.text = "After."
        model.draft(on: .oneLine)?.text = "Still going"
        await model.finish(try XCTUnwrap(model.draft(on: .close)))
        XCTAssertEqual(server.stored["2030-01-15"]?.answers[0].lines?.map(\.at), ["00:03"])
        XCTAssertEqual(model.date, "2030-01-14", "the page stays while he writes")
    }

    func testAnUnfinishedChangeToAnOlderLineChangesThatLine() async throws {
        var model = await launch()
        await model.addLine("Snow.")
        model.write(on: .close, replacing: model.quickLines[0])
        model.draft(on: .close)?.text = "Snow, then sun."
        model.keepDrafts()
        now = at(15, 7, 0)
        model = await launch()
        await model.finish(try XCTUnwrap(model.draft(on: .close)))
        XCTAssertEqual(server.words(on: "2030-01-14"), ["Snow, then sun."])
        XCTAssertEqual(server.words(on: "2030-01-15"), [])
    }

    func testWordsSavedElsewhereWhileHeWroteAreJoined() async throws {
        let model = await launch()
        model.draft(on: .oneLine)?.text = "Sun."
        server.has([BookAnswer(card: "line", text: "Snow.")], on: "2030-01-14")
        await model.sync()
        await model.finish(try XCTUnwrap(model.draft(on: .oneLine)))
        XCTAssertEqual(server.words(), ["Snow.\n\nSun."])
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
        // Written down without being asked, once the second is over.
        await model.draftSave?.value

        let next = await launch()
        XCTAssertEqual(next.draft(on: .oneLine)?.text, "The bakery had one")
        XCTAssertEqual(next.draft(on: .close)?.text, "Also the")
        XCTAssertEqual(server.filed, [], "only Done saves them")

        await next.finish(try XCTUnwrap(next.draft(on: .close)))
        XCTAssertNil(store.drafts(for: home)["close"])
    }

    func testADraftThePhoneCannotKeepSaysSo() async throws {
        let model = await launch()
        let folder = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil).first)
        try FileManager.default.createDirectory(at: folder.appending(path: "drafts.json/in-the-way"), withIntermediateDirectories: true)
        model.draft(on: .oneLine)?.text = "Snow."
        model.keepDrafts()
        XCTAssertTrue(model.couldNotKeep)
        XCTAssertEqual(model.draft(on: .oneLine)?.text, "Snow.")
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
        XCTAssertEqual(server.words(), ["First."])
        XCTAssertNotNil(model.draft(on: .oneLine), "the page is ready to be spoken to again")
        XCTAssertTrue(model.isLit, "nothing goes out")
    }

    // MARK: Lanterns

    func testLanternLightsOnlyAfterTheServerSaves() async {
        server.book.lanterns = 12
        let model = await launch()
        XCTAssertEqual(model.lanterns, 12)
        server.failure = FakeServer.offline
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
        server.failure = FakeServer.offline
        now = at(15, 7, 0)
        let model = await launch()
        XCTAssertEqual(model.pages, [.opening, .close])
        XCTAssertEqual(model.lanterns, 13)
        XCTAssertFalse(model.isLit)
    }

    func testTheTreeIsSpokenWithoutACount() {
        var day = BookDay(now: at(14, 16, 0), forecast: nil, phoneZone: calendar.timeZone, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(day.picture(at: 16, isTodayLit: false), "The house and the tree at 4\u{202F}PM.")
        let hour = BookHour(date: at(14, 16, 0), celsius: -1, air: BookAir(cloud: 1, snow: 1))
        day = BookDay(
            now: day.now, forecast: BookForecast(hours: [hour], sunrise: at(14, 7, 0), sunset: at(14, 17, 0), fetchedAt: day.now, timeZoneID: "Asia/Tokyo", snowOnGround: true),
            locale: day.locale
        )
        XCTAssertEqual(day.picture(at: 16, isTodayLit: true), "Snow over the house and the tree at 4\u{202F}PM, with today's lantern lit.")
    }

    // MARK: Pages

    func testOneLineModeShowsOnlyTheMicrophone() async {
        let model = await launch()
        model.oneLineMode = true
        XCTAssertEqual(model.pages, [.oneLine, .close])
        XCTAssertEqual(model.startPage, .oneLine)
        func controls(words: Bool = false, listening: Bool = false) -> [BookWriting.Control] {
            BookWriting.controls(startsAsMicrophone: true, hasWords: words, isTyping: false, isListening: listening)
        }
        XCTAssertEqual(controls(), [.microphone, .typeInstead])
        XCTAssertEqual(controls(listening: true), [.microphone])
        XCTAssertEqual(controls(words: true), [.field, .microphone])
    }

    /// One capsule in one place: the way on until there are words, and Done from then.
    func testTheCapsuleIsTheWayOnUntilThereAreWords() {
        XCTAssertEqual(BookWritingMain.slot(hasWords: false, canTurn: true), .turn)
        XCTAssertEqual(BookWritingMain.slot(hasWords: true, canTurn: true), .done)
        XCTAssertEqual(BookWritingMain.slot(hasWords: false, canTurn: false), .waiting, "the last page leads nowhere")
        XCTAssertEqual(BookWritingMain.slot(hasWords: true, canTurn: false), .done)
    }

    func testAPenStaysWithItsDraft() {
        let pens = BookPens(), draft = BookModel.Draft(page: .oneLine, date: "2030-01-14"), other = BookModel.Draft(page: .oneLine, date: "2030-01-14")
        let pen = pens.pen(for: draft)
        XCTAssertTrue(pens.pen(for: draft) === pen)
        XCTAssertFalse(pens.pen(for: other) === pen)
    }

    func testADraftSaysTheDayItWasBegun() {
        let draft = BookModel.Draft(page: .oneLine, date: "2030-01-04"), locale = Locale(identifier: "en_US")
        XCTAssertEqual(draft.label(on: "2030-01-14", locale: locale), "You began this on January 4")
        XCTAssertEqual(draft.label(on: "2030-01-05", locale: locale), "You began this yesterday")
        XCTAssertNil(draft.label(on: "2030-01-04", locale: locale))
    }

    func testHalfSaidWordsFollowHimOutOfOneLineMode() async {
        let model = await launch()
        model.oneLineMode = true
        XCTAssertNil(model.closeDraft)
        model.draft(on: .oneLine)?.text = "The kettle"
        XCTAssertNil(model.closeDraft, "they are on their own page")
        model.oneLineMode = false
        XCTAssertEqual(model.closeDraft?.text, "The kettle")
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
        try keep(BookAnswer(card: "line", text: "Fog."), on: "2030-01-13")
        server.failure = APIError.http(statusCode: 404, body: nil)
        let model = await launch()
        XCTAssertEqual(model.pages, [.opening])
        XCTAssertFalse(model.hasPages)
        XCTAssertEqual(server.filed, [])

        server.failure = nil
        await model.sync()
        XCTAssertEqual(model.pages, [.opening, .close], "asked again each time he comes back")
        XCTAssertEqual(server.words(on: "2030-01-13"), ["Fog."], "the words waited")
    }

    /// The Mac is running something older for a while.
    func testAMissingRouteKeepsTheBookAndHisWords() async {
        var model = await launch()
        server.failure = APIError.http(statusCode: 404, body: nil)
        await model.sync()
        XCTAssertEqual(model.pages, [.opening, .close], "nothing waits, and it still had a book")
        await model.addLine("Snow.")
        XCTAssertEqual(model.saving, .waiting)
        await model.sync()
        XCTAssertEqual(model.saving, .waiting)
        model = await launch()
        XCTAssertEqual(model.pages, [.opening, .close])
        XCTAssertEqual(model.quickLines.map(\.text), ["Snow."])
        XCTAssertEqual(model.saving, .waiting, "after a relaunch too")

        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.words(), ["Snow."])
        XCTAssertEqual(model.saving, .saved)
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


    /// He opens it from the menu, turns every page and writes, never having touched the switch, or with it off.
    func testUsingTheBookNeverTurnsItOn() async throws {
        for choice in [nil, false] as [Bool?] {
            server = FakeServer()
            server.book.cards = [try question()]
            if let choice { settings.choose(choice, for: home) }
            var model = await launch()
            let told = server.switches
            XCTAssertEqual(told, choice.map { [$0] } ?? [])
            for page in model.pages { model.turned(from: page) }
            await model.sync()
            XCTAssertEqual(server.switches, told, "looking")
            XCTAssertEqual(server.filed.count + server.openings.count + server.herPauses.count + server.followUpRequests.count, 0)

            await model.addLine("Snow.")
            XCTAssertEqual(server.words(), ["Snow."], "his words are filed all the same")
            model = await launch()
            await model.finish(.oneLine, text: "Then sun.")
            await model.sync()
            XCTAssertEqual(server.switches, told, "writing")
            store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        }
    }

    private func question() throws -> BookToday.Card {
        try JSONDecoder().decode(BookToday.Card.self, from: Data(#"{"id": "question", "question": "What waited?"}"#.utf8))
    }

    /// A build from before he had to choose may have left its own "on" to be sent.
    func testAnOnHeNeverChoseIsNotSent() async {
        settings.defaults.set(true, forKey: BookSettings.toSendKey(for: home))
        let model = await launch()
        await model.sendSwitch()
        XCTAssertEqual(server.switches, [])
        XCTAssertFalse(settings.opensOnBook(for: home))
    }

    /// He turns it on in Settings, where the book may never have been read.
    func testOnlyTheSwitchTellsTheMac() async {
        let model = closedBook()
        await model.returned()
        settings.choose(true, for: home)
        await model.returned()
        XCTAssertEqual(server.switches, [true])
        await model.returned()
        XCTAssertEqual(server.switches, [true], "once")
    }

    // MARK: Off, it asks for nothing

    func testABookThatIsOffIsReadOnlyWhenItMatters() async throws {
        let model = closedBook()
        await model.returned()
        XCTAssertEqual(server.asked, 0, "off, and nothing waits")

        model.isUp = true
        model.open()
        await model.returned()
        XCTAssertEqual(server.asked, 1, "it is on screen")
        model.isUp = false
        await model.returned()
        XCTAssertEqual(server.asked, 1)

        try keep(BookAnswer(card: "line", text: "Fog."), on: "2030-01-13")
        await model.returned()
        XCTAssertEqual(server.words(on: "2030-01-13"), ["Fog."], "words that wait go out")
        let asked = server.asked
        await model.returned()
        XCTAssertEqual(server.asked, asked)

        settings.choose(true, for: home)
        await model.returned()
        await model.returned()
        XCTAssertGreaterThan(server.asked, asked + 1, "on, every time")
    }

    /// Screens that went away and came back still send, though coming back read nothing.
    func testABookThatIsOffStillSendsAfterItsScreensReturn() async {
        let model = closedBook()
        await model.returned()
        model.stop()
        await model.returned()
        await model.addLine("Snow.")
        XCTAssertEqual(server.words(), ["Snow."])
    }

    /// The pause must be heard with the book off: for as long as it lasts, and when another phone set it.
    func testThePauseIsHeardWithTheBookOff() async {
        let model = closedBook()
        await model.returned()
        server.book.herPaused = true
        await model.goalsSaidHerPaused(on: other)
        XCTAssertFalse(model.isHerPaused, "another server's")
        await model.goalsSaidHerPaused(on: home)
        XCTAssertTrue(model.isHerPaused && model.isHerPauseHeard)
        let asked = server.asked
        await model.goalsSaidHerPaused(on: home)
        XCTAssertEqual(server.asked, asked, "it knows")

        server.book.herPaused = false
        await model.returned()
        XCTAssertFalse(model.isHerPaused, "he resumed there")
        let after = server.asked
        await model.returned()
        XCTAssertEqual(server.asked, after)

        server.failure = FakeServer.offline
        await model.pauseHer(true)
        server.failure = nil
        await model.returned()
        XCTAssertEqual(server.herPauses, [true], "a pause made here goes out")
    }

    /// The Daily Brief may show this phone's copy, so opening it asks.
    func testOpeningTheBriefHearsThePauseWithTheBookOff() async {
        let model = closedBook()
        await model.returned()
        server.book.herPaused = true
        await model.syncIfOff()
        XCTAssertTrue(model.isHerPaused)
        settings.choose(true, for: home)
        await model.returned()
        let asked = server.asked
        await model.syncIfOff()
        XCTAssertEqual(server.asked, asked, "on, it was read when he came back")
    }

    func testHisOwnChoiceIsAlwaysSent() async {
        let model = await launch()
        server.book.on = false
        settings.choose(true, for: home)
        await model.sendSwitch()
        XCTAssertEqual(server.switches, [true], "even when the Mac last heard the same")
        await model.sync()
        XCTAssertEqual(server.switches, [true])

        server.failure = FakeServer.offline
        settings.choose(false, for: home)
        await model.sendSwitch()
        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.switches, [true, false])
    }
}

/// The same numbers every run.
private struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func roll(_ sides: Int) -> Int { Int.random(in: 0..<sides, using: &self) }
}
