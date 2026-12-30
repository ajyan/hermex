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

    func testWaitingSaysWhy() async {
        let model = await launch()
        server.failure = FakeServer.offline
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(BookSavingWords.line(model.saving), "Saved on your phone. It will reach your Mac when it's back.")
        server.failure = APIError.http(statusCode: 500, body: nil)
        await model.sync()
        XCTAssertEqual(BookSavingWords.line(model.saving), "Saved on your phone. Your Mac couldn't file it yet; it will try again.")
        server.failure = APIError.http(statusCode: 530, body: nil)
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
        await model.sync()
        XCTAssertEqual(server.stored["2030-01-14"]?.filed, false, line: line)
        XCTAssertNotEqual(model.saving, .saved, line: line)
        XCTAssertFalse(model.isLit, line: line)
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
        let left = expectation(description: "both left")
        left.expectedFulfillmentCount = 2
        server.delay = {
            await withCheckedContinuation { answer in
                answers.append { answer.resume() }
                left.fulfill()
            }
        }
        // The day turns and turns back, as when a clock is corrected, so two reads of one day are under way.
        let first = Task { await model.refresh() }
        while answers.isEmpty { await Task.yield() }
        server.has([BookAnswer(card: "line", text: "Newer.")], on: "2030-01-14")
        now = at(15, 0, 0)
        model.open()
        now = at(14, 23, 1)
        model.open()
        model.stop()
        let second = Task { await model.sync() }
        await fulfillment(of: [left])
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
        XCTAssertEqual(draft.label(on: model.date, locale: Locale(identifier: "en_US")), "From yesterday, 11:50\u{202F}PM")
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

    func testAMissingRouteNeverTakesThePageHeIsWritingOn() async {
        let model = await launch()
        model.write(on: .close)
        model.draft(on: .close)?.text = "Half a"
        server.failure = APIError.http(statusCode: 404, body: nil)
        await model.sync()
        XCTAssertEqual(model.pages, [.opening, .close])
        model.stopWriting(on: .close)
        await model.sync()
        XCTAssertEqual(model.pages, [.opening])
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


    func testLookingAtTheBookTellsTheMacNothing() async {
        let model = await launch()
        await model.sync()
        XCTAssertEqual(server.switches, [])
        await model.usedPages()
        await model.finish(.oneLine, text: "Snow.")
        await model.usedPages()
        XCTAssertEqual(server.switches, [true], "once, when he turned past the first page")
    }

    func testSavingTellsTheMacOnce() async {
        var model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(server.switches, [true])
        model = await launch()
        await model.addLine("Then sun.")
        XCTAssertEqual(server.switches, [true])
    }

    func testAnUntouchedDefaultNeverOverridesTheServersOff() async {
        server.book.on = true
        let model = await launch()
        server.book.on = false
        await model.sync()
        await model.finish(.oneLine, text: "Snow.")
        await model.usedPages()
        XCTAssertEqual(server.switches, [])
    }

    func testAnOffSetOnTheMacCancelsAWaitingDefault() async {
        var model = await launch()
        server.failure = FakeServer.offline
        await model.finish(.oneLine, text: "Snow.")
        server.failure = nil
        server.book.on = false
        await model.sync()
        XCTAssertEqual(server.switches, [])
        await model.usedPages()
        model = await launch()
        await model.usedPages()
        XCTAssertEqual(server.switches, [], "nor later")
    }

    func testADefaultWaitsToHearTheMacFirst() async {
        _ = await launch()
        server.book.on = false
        let model = closedBook()
        model.open()
        XCTAssertTrue(model.hasPages, "from the kept book")
        await model.usedPages()
        XCTAssertEqual(server.switches, [])
        await model.sync()
        XCTAssertEqual(server.switches, [])
    }

    func testHisOwnChoiceIsAlwaysSent() async {
        let model = await launch()
        await model.usedPages()
        server.switches = []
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
        await model.usedPages()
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

}

/// The Mac's side of saving, as the real one does it: it refuses to write over words the phone hasn't seen, stores
/// a day, then files it, and can fail at any point between. It fails as told.
@MainActor
private final class FakeServer: BookServing {
    /// What becomes of a request.
    enum Fate: CaseIterable {
        case answered
        /// It never arrives.
        case unreachable
        /// Stored, then an error before the journal.
        case failsFiling
        /// Stored, but a page isn't in that day's book.
        case unfiled
        case unfiledAndLost
        /// Done, but the answer never arrives.
        case lost
    }

    var book = BookToday(date: "2030-01-14", lanterns: 0)
    /// What it has of each day.
    var stored: [String: BookToday.Saved] = [:]
    /// Every request fails with this, before anything is stored.
    var failure: Error?
    /// Filing these days fails with this, after they are stored.
    var refusals: [String: Error] = [:]
    /// The next filings, in order.
    var fates: [Fate] = []
    /// An older Mac, that doesn't say what is filed.
    var saysFiled = true
    /// Called while a filing waits for `letGo()`, after it is stored.
    var hold: (() -> Void)?
    /// Called as a read has its answer, which then waits for `letGoOfReads()`.
    var holdRead: (() -> Void)?
    /// Holds every reply for a while, to change their order.
    var delay: (() async -> Void)?
    var onFile: ((BookAnswers) -> Void)?
    /// The filings that reached the journal.
    var filed: [BookAnswers] = []
    var switches: [Bool] = []
    var asked = 0
    var mostAtOnce = 0
    private var atOnce = 0
    private var revisions = 0
    private var held: CheckedContinuation<Void, Never>?
    private var heldReads: [CheckedContinuation<Void, Never>] = []

    static let offline = APIError.network(underlying: URLError(.notConnectedToInternet))

    func letGo() {
        held?.resume()
        held = nil
    }

    func letGoOfReads() {
        heldReads.forEach { $0.resume() }
        heldReads = []
    }

    /// Another phone, or this one before it forgot.
    func has(_ answers: [BookAnswer], on date: String, filed: Bool? = true) {
        revisions += 1
        stored[date] = BookToday.Saved(rev: "r\(revisions)", answers: answers, filed: filed)
    }

    func words(on date: String = "2030-01-14") -> [String] {
        (stored[date]?.answers ?? []).flatMap { [$0.text] + ($0.lines ?? []).map(\.text) }.filter { !$0.isEmpty }
    }

    func bookToday(date: String) async throws -> BookToday {
        asked += 1
        if let failure { throw failure }
        var book = book
        book.saved = .known(stored[date])
        await delay?()
        if let holdRead {
            await withCheckedContinuation {
                heldReads.append($0)
                holdRead()
            }
        }
        return book
    }

    func fileBook(_ answers: BookAnswers, base: String?) async throws -> String? {
        atOnce += 1
        defer { atOnce -= 1 }
        mostAtOnce = max(mostAtOnce, atOnce)
        let fate = fates.isEmpty ? .answered : fates.removeFirst()
        if let failure { throw failure }
        if fate == .unreachable { throw Self.offline }
        await delay?()
        onFile?(answers)
        let date = answers.date, old = stored[date]
        let isSame = old.map { answers.isSame(as: BookAnswers(date: date, answers: $0.answers)) } ?? false
        if !isSame, base != old?.rev {
            await delay?()
            throw BookFileError.changed(old)
        }
        if !isSame { has(answers.answers, on: date, filed: saysFiled ? false : nil) }
        let rev = stored[date]!.rev
        if fate == .failsFiling { throw APIError.http(statusCode: 500, body: nil) }
        if let refusal = refusals[date] { throw refusal }
        if fate == .unfiled { throw BookFileError.unfiled(rev: rev) }
        if fate == .unfiledAndLost { throw Self.offline }
        filed.append(answers)
        if saysFiled { stored[date]?.filed = true }
        if let hold {
            await withCheckedContinuation {
                held = $0
                hold()
            }
        }
        await delay?()
        if fate == .lost { throw Self.offline }
        return rev
    }

    func setBookOn(_ isOn: Bool) async throws {
        if let failure { throw failure }
        switches.append(isOn)
        book.on = isOn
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
