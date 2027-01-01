import XCTest
@testable import HermesMobile

/// How the book behaves on a hard day, and what the pause and the Mac's own changes leave to say.
@MainActor
final class BookHardDayTests: XCTestCase {
    private let home = URL(string: "https://home.test")!
    private let suite = "BookHardDayTests"
    private let today = "2030-01-14"
    private var store: BookStore!
    private var settings: BookSettings!
    private var server: FakeServer!
    private var now = Date()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    private let usual = #"{"id": "question", "lead": "You wrote, “The bus never came.”", "question": "What waited?", "alt_questions": ["Who waited?"], "why": "thread"}"#
    private let held = #"{"id": "question", "lead": "", "question": "What is here today?", "why": "hard"}"#
    private let letter = #"{"id": "letter", "question": "What do you hope for?"}"#
    private let restful = #"{"id": "letter", "question": "What do you hope for?", "offer_rest": true}"#

    override func setUp() async throws {
        store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        settings = BookSettings(defaults: defaults)
        server = FakeServer()
        now = calendar.date(from: DateComponents(year: 2030, month: 1, day: 14, hour: 7, minute: 20))!
        try serve(usual, letter)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: store.root)
        settings.defaults.removePersistentDomain(forName: suite)
    }

    private func serve(_ cards: String..., theme: String = #"{"title": "Patience", "day": 5}"#) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let paused = server.book.herPaused
        server.book = try decoder.decode(BookToday.self, from: Data(
            #"{"date": "\#(today)", "lanterns": 0, "theme": \#(theme), "cards": [\#(cards.joined(separator: ","))]}"#.utf8
        ))
        server.book.herPaused = paused
    }

    private func open() -> BookModel {
        let model = BookModel(
            server: home, client: server, store: store, settings: settings, calendar: calendar, now: { self.now },
            // The follow-up's 12 seconds never pass.
            wait: { if $0 > .seconds(1) { try await Task.sleep(for: .seconds(3600)) } }
        )
        model.open()
        return model
    }

    private func launch() async -> BookModel {
        let model = open()
        await model.sync()
        return model
    }

    private func answer(_ page: BookPageKind, _ words: String, in model: BookModel) async throws {
        if model.draft(on: page) == nil { model.write(on: page) }
        let draft = try XCTUnwrap(model.draft(on: page))
        draft.text = words
        await model.finish(draft)
    }

    // MARK: The question

    func testAHeldMorningOffersNoThemeEvenWhenOneIsServed() async throws {
        let before = await launch()
        XCTAssertTrue(before.hasTheme && before.canStay)
        try serve(held, letter)
        let model = await launch()
        XCTAssertEqual(model.draft(on: .question)?.question, "What is here today?")
        XCTAssertFalse(model.hasTheme)
        XCTAssertFalse(model.canStay)
        try serve(held, letter, theme: "null")
        let other = await launch()
        XCTAssertFalse(other.hasTheme)
    }

    /// His line was a hard one: the Mac serves another question once it has filed it, and the page has it at once.
    func testAHardLineChangesTheQuestionHeHasNotAnswered() async throws {
        let model = await launch()
        XCTAssertEqual(model.draft(on: .question)?.question, "What waited?")
        server.onFile = { _ in try? self.serve(self.held, self.restful) }
        await model.addLine("The call came at six.")
        XCTAssertEqual(model.draft(on: .question)?.question, "What is here today?")
        XCTAssertTrue(model.isHardDay)
        XCTAssertEqual(model.letterRest, .offered)
        XCTAssertTrue(open().isHardDay, "after a relaunch with no Mac too")
    }

    /// A read from before the line was filed says the old question. The day is read again after it.
    func testAReadFromBeforeTheHardLineIsNotTheLastWord() async throws {
        let model = await launch()
        let reading = expectation(description: "reading")
        server.holdRead = { reading.fulfill() }
        let early = Task { await model.refresh() }
        await fulfillment(of: [reading], timeout: 5)
        server.holdRead = nil
        server.onFile = { _ in
            try? self.serve(self.held, self.letter)
            self.server.letGoOfReads()
        }
        await model.addLine("The call came at six.")
        await early.value
        XCTAssertEqual(model.draft(on: .question)?.question, "What is here today?")
    }

    func testAHardAnswerIsReadAgainWhenTheMacSaysSo() async throws {
        server.followUp = nil
        let asked = expectation(description: "asked")
        server.onFollowUp = { asked.fulfill() }
        let model = await launch()
        try await answer(.question, "He died on Sunday.", in: model)
        await fulfillment(of: [asked], timeout: 5)
        XCTAssertEqual(model.letterRest, .none)
        try serve(usual, restful)
        let reading = expectation(description: "reading")
        server.holdRead = { reading.fulfill() }
        server.letFollowUpGo(BookFollowUp(question: "Who is with you?", hard: true))
        await fulfillment(of: [reading], timeout: 5)
        server.holdRead = nil
        server.letGoOfReads()
        await model.refresh()
        XCTAssertEqual(model.letterRest, .offered)
        XCTAssertEqual(model.words(on: .question), "He died on Sunday.")
        XCTAssertEqual(model.draft(on: .followUp)?.question, "Who is with you?")
    }

    /// With nothing gentle to ask, nothing is asked.
    func testAHardAnswerNeverGetsTheMorningsOwnFollowUp() async throws {
        try serve(#"{"id": "question", "question": "What waited?", "follow_up": "Was it fun?", "why": "thread"}"#)
        server.followUp = .success(BookFollowUp(question: "", hard: true))
        let model = await launch()
        try await answer(.question, "He died on Sunday.", in: model)
        await until { model.followUpWait == nil }
        XCTAssertNil(model.day.followUp)
        XCTAssertEqual(model.questionStage, .resting)
    }

    func testAQuestionUnderHisHandsOrAnsweredNeverChanges() async throws {
        let writing = await launch()
        let draft = try XCTUnwrap(writing.draft(on: .question))
        draft.isInHand = true
        try serve(held)
        await writing.refresh()
        XCTAssertEqual(draft.question, "What waited?", "the field is in his hands")
        draft.isInHand = false
        draft.text = "The kett"
        await writing.refresh()
        XCTAssertEqual(draft.question, "What waited?", "words are on it")
        await writing.finish(draft)
        await writing.refresh()
        XCTAssertEqual(writing.day.answers["question"]?.question, "What waited?")
        let later = await launch()
        later.write(on: .question)
        XCTAssertEqual(later.draft(on: .question)?.question, "What waited?", "his answer keeps what it answered")
    }

    /// He turned the page before the reply came. Nothing more is asked, and the day is read again.
    func testAHardReplyAfterHeLeftStillCounts() async throws {
        server.followUp = nil
        let asked = expectation(description: "asked")
        server.onFollowUp = { asked.fulfill() }
        let model = await launch()
        try await answer(.question, "He died on Sunday.", in: model)
        await fulfillment(of: [asked], timeout: 5)
        model.leaveQuestion()
        try serve(usual, restful)
        let reading = expectation(description: "read again")
        server.holdRead = { reading.fulfill() }
        server.letFollowUpGo(BookFollowUp(question: "Who is with you?", hard: true))
        await fulfillment(of: [reading], timeout: 5)
        server.holdRead = nil
        server.letGoOfReads()
        await model.refresh()
        XCTAssertTrue(model.isHardDay)
        XCTAssertEqual(model.letterRest, .offered)
        XCTAssertNil(model.day.followUp)
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertTrue(open().isHardDay)
    }

    /// The day can't be read again, so the reply alone lets the letter wait.
    func testAHardReplyIsEnoughForNotToday() async throws {
        server.followUp = .success(BookFollowUp(question: "", hard: true))
        let model = await launch()
        server.onFollowUp = { self.server.failure = FakeServer.offline }
        try await answer(.question, "He died on Sunday.", in: model)
        await until { model.followUpWait == nil }
        XCTAssertEqual(model.letterRest, .offered)
        XCTAssertEqual(open().letterRest, .offered)
    }

    /// The Mac serves another question and no lead while he types. What he answers keeps what led to it.
    func testTheLeadStaysWithTheQuestionHeIsAnswering() async throws {
        var model = await launch()
        let draft = try XCTUnwrap(model.draft(on: .question))
        XCTAssertEqual(model.lead(over: draft)?.text, "You wrote, “The bus never came.”")
        draft.text = "The kett"
        try serve(held)
        await model.refresh()
        XCTAssertEqual(model.lead(over: draft)?.text, "You wrote, “The bus never came.”")
        try serve(#"{"id": "question", "lead": "Another start.", "question": "What else?"}"#)
        await model.refresh()
        XCTAssertEqual(model.lead(over: draft)?.text, "You wrote, “The bus never came.”")
        model.keepDrafts()
        model = await launch()
        XCTAssertEqual(try model.lead(over: XCTUnwrap(model.draft(on: .question)))?.text, "You wrote, “The bus never came.”")
        model.stopWriting(on: .question)
        XCTAssertEqual(try model.lead(over: XCTUnwrap(model.draft(on: .question)))?.text, "Another start.")
    }

    // MARK: Not today

    func testNotTodayIsRememberedForTheDayAndTellsNobody() async throws {
        try serve(held, restful)
        var model = await launch()
        XCTAssertEqual(model.letterRest, .offered)
        XCTAssertNil(model.letterQuestion, "nothing is asked until he wants to write")
        let filed = server.filed.count
        model.restLetter()
        XCTAssertEqual(model.letterRest, .offered, "the page stays as it is until it has turned")
        model.turned(from: .letter)
        XCTAssertEqual(model.letterRest, .taken)
        await model.sync()
        XCTAssertEqual(server.filed.count, filed)
        XCTAssertFalse(model.day.needsSending)
        model = await launch()
        XCTAssertEqual(model.letterRest, .taken)
        XCTAssertTrue(model.pages.contains(.letter), "he can still change his mind")

        XCTAssertNil(model.letterQuestion)
        model.openLetter()
        XCTAssertEqual(model.letterRest, .none)
        XCTAssertEqual(model.letterQuestion, "What do you hope for?")
        model.turned(from: .letter)
        XCTAssertEqual(model.letterRest, .taken, "he opened it and wrote nothing")
        model.openLetter()
        try await answer(.letter, "Be kind to today.", in: model)
        XCTAssertEqual(model.words(on: .letter), "Be kind to today.")
        XCTAssertEqual(model.saving, .saved)

        now += 86400
        server.book.date = "2030-01-15"
        model = await launch()
        XCTAssertEqual(model.letterRest, .offered, "another day asks for itself")
    }

    func testWordsBegunKeepTheLetterOpen() async throws {
        var model = await launch()
        try XCTUnwrap(model.draft(on: .letter)).text = "Dear"
        try serve(held, restful)
        await model.refresh()
        XCTAssertEqual(model.letterRest, .none)
        model.keepDrafts()
        model = await launch()
        XCTAssertEqual(model.letterRest, .none)
        XCTAssertEqual(model.draft(on: .letter)?.text, "Dear")
    }

    func testAnUsualDayAsksForTheLetterAsBefore() async throws {
        let model = await launch()
        XCTAssertEqual(model.letterRest, .none)
        XCTAssertEqual(model.letterQuestion, "What do you hope for?")
    }

    func testNotTodayBelongsToOneServer() async throws {
        try serve(held, restful)
        let model = await launch()
        model.restLetter()
        let other = BookModel(
            server: URL(string: "https://other.test")!, client: server, store: store, settings: settings, calendar: calendar, now: { self.now }
        )
        other.open()
        await other.sync()
        XCTAssertEqual(other.letterRest, .offered)
    }

    // MARK: Saving

    /// He took his words back, then the Mac lost the day: nothing waits, however lit the day was.
    func testAnEmptiedDayTheMacLostWaitsForNothing() async throws {
        let model = await launch()
        await model.addLine("Snow.")
        await model.change(try XCTUnwrap(model.quickLines.first), to: "")
        XCTAssertEqual(model.saving, .saved)
        server.loses(today)
        await model.sync()
        XCTAssertFalse(model.day.needsSending)
        XCTAssertTrue(model.isLit)
        XCTAssertEqual(model.saving, .nothing)
        XCTAssertEqual(open().saving, .nothing)

        server.failure = FakeServer.offline
        await model.addLine("Rain.")
        XCTAssertEqual(model.saving, .waiting, "something waits again")
    }

    /// Taking words back is something to send, so it still says it waits.
    func testWordsTakenBackOfflineStillWait() async throws {
        let model = await launch()
        await model.addLine("Snow.")
        server.failure = FakeServer.offline
        await model.change(try XCTUnwrap(model.quickLines.first), to: "")
        XCTAssertEqual(model.saving, .waiting)
    }

    // MARK: Changed on the Mac

    func testTheMacsSummarySaysWhatItLeft() {
        XCTAssertNil(BookByHand(summary: nil))
        XCTAssertNil(BookByHand(summary: "Saved in journal/a.md."))
        XCTAssertEqual(BookByHand(summary: "Saved in journal/a.md. Changed by hand, so left as it is: 1 journal line."), .init(lines: 1))
        XCTAssertEqual(
            BookByHand(summary: "Saved in a. Changed by hand, so left as it is: 12 journal lines, the letter, the Us page. Not saved, this book has no such page: gap."),
            .init(lines: 12, pages: ["letter", "us"])
        )
    }

    func testALineChangedOnTheMacIsSaidWhereHeEditsIt() async throws {
        let model = await launch()
        await model.addLine("Snow.")
        await model.addLine("Tea.")
        let snow = try XCTUnwrap(model.quickLines.first), tea = try XCTUnwrap(model.quickLines.last)
        server.byHand = [.init(lines: 1), nil]
        await model.change(snow, to: "Sleet.")
        XCTAssertNotNil(model.leftAsItIs(snow.id))
        XCTAssertNil(model.leftAsItIs(tea.id))
        XCTAssertEqual(model.saving, .saved)
        model.turned(from: .question)
        XCTAssertNotNil(model.leftAsItIs(snow.id), "another page")
        model.turned(from: .close)
        XCTAssertNil(model.leftAsItIs(snow.id))
        XCTAssertNil(open().leftAsItIs(snow.id))
    }

    /// The Mac counts every line changed there, each time. One he isn't editing is never blamed on the one he is.
    func testAnotherLinesChangeIsNotThisOnes() async throws {
        let model = await launch()
        await model.addLine("Snow.")
        await model.addLine("Tea.")
        let tea = try XCTUnwrap(model.quickLines.last)
        server.byHand = [.init(lines: 1), .init(lines: 1)]
        await model.change(tea, to: "Green tea.")
        XCTAssertNil(model.leftAsItIs(tea.id))
        server.byHand = [.init(lines: 1)]
        await model.addLine("Bread.")
        XCTAssertTrue(server.byHand.isEmpty, "nothing was edited, so nothing more is asked")
    }

    func testALetterChangedOnTheMacIsSaidOnItsPage() async throws {
        let model = await launch()
        try await answer(.letter, "Go slowly.", in: model)
        server.byHand = [.init(pages: ["letter"])]
        await model.addLine("Tea.")
        XCTAssertNil(model.leftAsItIs("letter"), "he isn't editing it")
        server.byHand = [.init(pages: ["letter"])]
        try await answer(.letter, "Go very slowly.", in: model)
        XCTAssertNotNil(model.leftAsItIs("letter"))
        model.turned(from: .letter)
        XCTAssertNil(model.leftAsItIs("letter"))
    }

    /// It says only what is true: his new words are there beside the line, or nothing new was added.
    func testTheNoteSaysWhatIsThereNow() async throws {
        let model = await launch()
        await model.addLine("Snow.")
        await model.addLine("Tea.")
        let snow = try XCTUnwrap(model.quickLines.first), tea = try XCTUnwrap(model.quickLines.last)
        server.byHand = [.init(lines: 1), nil]
        await model.change(snow, to: "Sleet.")
        XCTAssertEqual(model.leftAsItIs(snow.id), "You’d changed this line on your Mac. Both are in your journal.")
        server.byHand = [.init(lines: 1), nil]
        await model.change(tea, to: "Tea. ")
        XCTAssertEqual(model.leftAsItIs(tea.id), "You changed this line on your Mac, so it was left as it is.")
        try await answer(.letter, "Go slowly.", in: model)
        server.byHand = [.init(pages: ["letter"])]
        try await answer(.letter, "Go very slowly.", in: model)
        XCTAssertEqual(model.leftAsItIs("letter"), "You’d changed this line on your Mac. Both are there.")
    }

    func testTheNoteGoesWithTheNextCleanEditOrADelete() async throws {
        let model = await launch()
        await model.addLine("Snow.")
        await model.addLine("Tea.")
        for line in model.quickLines {
            server.byHand = [.init(lines: 1), nil]
            await model.change(line, to: "Sleet.")
            XCTAssertNotNil(model.leftAsItIs(line.id))
        }
        let first = try XCTUnwrap(model.quickLines.first), last = try XCTUnwrap(model.quickLines.last)
        await model.change(first, to: "Rain.")
        XCTAssertNil(model.leftAsItIs(first.id))
        XCTAssertNotNil(model.leftAsItIs(last.id), "the other one's stays")
        server.byHand = [.init(lines: 1), nil]
        await model.change(last, to: "")
        XCTAssertNil(model.leftAsItIs(last.id))
    }
}
