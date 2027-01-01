import SwiftUI
import XCTest
@testable import HermesMobile

/// The question's page and the page about the two of them, over the same saving as the rest of the book.
@MainActor
final class BookQuestionTests: XCTestCase {
    private let home = URL(string: "https://home.test")!
    private let suite = "BookQuestionTests"
    private let today = "2030-01-14"
    private var store: BookStore!
    private var settings: BookSettings!
    private var server: FakeServer!
    private var now = Date()
    /// The follow-up's 12 seconds, which pass only when a test says so.
    private var clocks: [CheckedContinuation<Void, Never>] = []
    private var waited: [Duration] = []
    private var onClock: (() -> Void)?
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
        try open(cards: """
            [{"id": "question", "lead": "Yesterday you wrote, “The bus never came.”", "question": "What waited?",
              "alt_questions": ["Who waited?", " "], "follow_up": "And then?", "why": "anything",
              "said": [{"date": "2030-01-13", "quote": "The bus never came. I walked."}]},
             {"id": "us", "kind": "us", "title": "Small things", "question": "What made you both laugh?"}]
            """)
        now = calendar.date(from: DateComponents(year: 2030, month: 1, day: 14, hour: 7, minute: 20))!
    }

    override func tearDown() async throws {
        runOut()
        try? FileManager.default.removeItem(at: store.root)
        settings.defaults.removePersistentDomain(forName: suite)
    }

    private func open(cards: String, theme: String = #"{"title": "Patience", "day": 2}"#) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        server.book = try decoder.decode(BookToday.self, from: Data(#"{"date": "\#(today)", "lanterns": 0, "theme": \#(theme), "cards": \#(cards)}"#.utf8))
    }

    private func launch() async -> BookModel {
        let model = BookModel(
            server: home, client: server, store: store, settings: settings, calendar: calendar, now: { self.now },
            wait: { [weak self] duration in
                guard duration > .seconds(1) else { return }
                self?.waited.append(duration)
                await withCheckedContinuation {
                    self?.clocks.append($0)
                    self?.onClock?()
                }
            }
        )
        model.open()
        await model.sync()
        return model
    }

    // MARK: A hard morning

    func testAHeldMorningIsHardFromItsBookAlsoAfterARelaunch() async throws {
        var model = await launch()
        XCTAssertFalse(model.isHardDay, "why is something else")
        try open(cards: #"[{"id": "question", "question": "What is here today?", "why": "hard"}]"#)
        model = await launch()
        XCTAssertTrue(model.isHardDay)
        server.failure = URLError(.notConnectedToInternet)
        model = await launch()
        XCTAssertTrue(model.isHardDay, "the kept book says so")
        server.failure = nil
        try open(cards: #"[{"id": "letter", "question": "What waits?", "offer_rest": true}]"#)
        model = await launch()
        XCTAssertTrue(model.isHardDay, "the letter offers rest")
        try open(cards: #"[{"id": "letter", "question": "What waits?", "offer_rest": false}]"#)
        model = await launch()
        XCTAssertFalse(model.isHardDay)
        try open(cards: #"[{"id": "question", "question": "What is here today?", "why": "hard"}]"#)
        model = await launch()
        XCTAssertTrue(model.isHardDay)
        server.failure = URLError(.notConnectedToInternet)
        now += 86400
        model = await launch()
        XCTAssertFalse(model.isHardDay, "yesterday's book")
    }

    func testAHardAnswerKeepsItsDayHardAfterARelaunch() async throws {
        server.followUp = .success(BookFollowUp(question: "Who is with you?", hard: true))
        var model = await launch()
        try await answer(of: model)
        XCTAssertTrue(model.isHardDay)
        model = await launch()
        XCTAssertTrue(model.isHardDay, "also after a relaunch")
        now += 86400
        model = await launch()
        XCTAssertFalse(model.isHardDay)
    }

    private func runOut() {
        clocks.forEach { $0.resume() }
        clocks = []
    }

    private func write(_ text: String, on page: BookPageKind, of model: BookModel, line: UInt = #line) async throws {
        if model.draft(on: page) == nil { model.write(on: page) }
        let draft = try XCTUnwrap(model.draft(on: page), line: line)
        draft.text = text
        await model.finish(draft)
    }

    /// Answers the question and waits until the page stops waiting.
    private func answer(_ text: String = "The bus.", of model: BookModel) async throws {
        try await write(text, on: .question, of: model)
        await until { model.questionStage != .waiting }
    }

    /// Answers the question, and gives the wait for the follow-up once it is asked for and its 12 seconds run.
    private func answerAndWait(_ model: BookModel) async throws -> BookFollowUpWait {
        server.followUp = nil
        let asked = expectation(description: "asked"), started = expectation(description: "the clock runs")
        server.onFollowUp = { asked.fulfill() }
        onClock = { started.fulfill() }
        try await write("The bus.", on: .question, of: model)
        await fulfillment(of: [asked, started])
        return try XCTUnwrap(model.followUpWait)
    }

    private var filed: BookAnswer? { server.stored[today]?.answers.first { $0.card == "question" } }

    // MARK: What VoiceOver says

    func testOnlyAFollowUpOnScreenIsSaid() async throws {
        let model = await launch()
        XCTAssertNil(model.followUpToSay)
        try await answer(of: model)
        XCTAssertEqual(model.followUpToSay, "And then?")
        model.write(on: .question)
        XCTAssertNil(model.followUpToSay, "his answer's own field is up")
    }

    // MARK: Pages

    func testAPageShowsOnlyWithItsCard() async throws {
        var model = await launch()
        XCTAssertEqual(model.pages, [.opening, .question, .us, .close])
        model.oneLineMode = true
        XCTAssertEqual(model.pages, [.oneLine, .close])
        model.oneLineMode = false

        try open(cards: #"[{"id": "us", "question": "What made you both laugh?"}, {"id": "question", "question": " "}]"#)
        model = await launch()
        XCTAssertEqual(model.pages, [.opening, .us, .close], "a card with no question has nothing to show")
        server.book.cards = nil
        model = await launch()
        XCTAssertEqual(model.pages, [.opening, .close])
    }

    func testYesterdaysBookHasNoPagesForToday() async {
        _ = await launch()
        now += 86400
        server.failure = FakeServer.offline
        let model = await launch()
        XCTAssertEqual(model.pages, [.opening, .close])
    }

    func testAPageHeAnsweredStaysWithoutItsCard() async throws {
        let model = await launch()
        try await write("Tea.", on: .us, of: model)
        try await answer(of: model)
        server.book.cards = nil
        await model.sync()
        XCTAssertEqual(model.pages, [.opening, .question, .us, .close])
    }

    func testAPageKeptByLastNightsWordsStaysUntilHeTurnsIt() async throws {
        var model = await launch()
        model.draft(on: .us)?.text = "Tea on"
        model.keepDrafts()
        now += 86400
        server.book.date = "2030-01-15"
        server.book.cards = nil
        model = await launch()
        XCTAssertEqual(model.pages, [.opening, .us, .close])
        model.turned(from: .us)
        XCTAssertEqual(model.pages, [.opening, .us, .close], "his words still wait there")
        await model.finish(try XCTUnwrap(model.draft(on: .us)))
        XCTAssertEqual(server.words(on: today), ["Tea on"])
        XCTAssertEqual(model.pages, [.opening, .us, .close], "he is still looking at it")
        model.turned(from: .us)
        XCTAssertEqual(model.pages, [.opening, .close])
    }

    // MARK: The question

    func testTheAlternatesQuestionIsStored() async throws {
        let model = await launch()
        XCTAssertTrue(model.hasAnotherQuestion)
        XCTAssertEqual(model.questionDraft?.question, "What waited?")
        model.askAnother()
        XCTAssertEqual(model.questionDraft?.question, "Who waited?")
        model.askAnother()
        XCTAssertEqual(model.questionDraft?.question, "What waited?", "and back")
        model.askAnother()
        await model.sync()
        XCTAssertEqual(model.questionDraft?.question, "Who waited?", "reading the book again doesn't swap it")
        try await answer("My sister.", of: model)
        XCTAssertEqual(filed?.question, "Who waited?")
        XCTAssertEqual(server.followUpRequests.map(\.question), ["Who waited?"])

        model.write(on: .question)
        XCTAssertFalse(model.hasAnotherQuestion, "he has answered this one")
        XCTAssertEqual(model.questionDraft?.question, "Who waited?")
        try await write("My sister and I.", on: .question, of: model)
        XCTAssertEqual(filed?.question, "Who waited?")
    }

    func testTheQuestionStaysUnderWordsBegun() async throws {
        let model = await launch()
        model.questionDraft?.text = "The"
        XCTAssertFalse(model.hasAnotherQuestion)
        model.askAnother()
        XCTAssertEqual(model.questionDraft?.question, "What waited?")
    }

    func testOneFollowUpThenRest() async throws {
        server.followUp = .success(BookFollowUp(question: "What did you do then?", hard: false))
        let model = await launch()
        var onPhone: String?
        server.onFollowUp = { [store, home, today] in onPhone = store!.answers(for: home, date: today)?["question"]?.text }
        try await answer(of: model)
        XCTAssertEqual(onPhone, "The bus.", "kept before anything is asked")
        XCTAssertEqual(server.followUpRequests.map(\.answer), ["The bus."])
        XCTAssertEqual(server.followUpRequests.map(\.date), [today])
        XCTAssertEqual(model.questionStage, .followUp)
        XCTAssertEqual(model.questionDraft?.question, "What did you do then?")

        try await write("I walked.", on: .followUp, of: model)
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertNil(model.questionDraft)
        XCTAssertEqual(filed, {
            var answer = BookAnswer(card: "question", text: "The bus.", question: "What waited?")
            answer.followUp = .init(question: "What did you do then?", text: "I walked.")
            return answer
        }())
        XCTAssertEqual(server.followUpRequests.count, 1)
    }

    func testAnEditKeepsTheFollowUpAndAsksNothing() async throws {
        server.followUp = .success(BookFollowUp(question: "What did you do then?"))
        let model = await launch()
        try await answer(of: model)
        try await write("The late bus.", on: .question, of: model)
        XCTAssertEqual(model.questionStage, .followUp)
        XCTAssertEqual(model.questionDraft?.question, "What did you do then?")
        XCTAssertEqual(server.followUpRequests.count, 1)

        let next = await launch()
        XCTAssertEqual(next.questionStage, .followUp, "still there after the app was closed")
        XCTAssertEqual(next.questionDraft?.question, "What did you do then?")
    }

    func testAFailedOrEmptyFollowUpGivesThePreparedOne() async throws {
        for reply in [.failure(FakeServer.offline), .success(BookFollowUp(question: " "))] as [Result<BookFollowUp, Error>] {
            server.followUp = reply
            let model = await launch()
            try await answer(of: model)
            XCTAssertEqual(model.questionDraft?.question, "And then?")
            await model.takeBack(.question)
        }
    }

    func testWithNoFollowUpAtAllThePageRests() async throws {
        server.book.cards?[0].followUp = nil
        let model = await launch()
        try await answer(of: model)
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertNil(model.questionDraft)
    }

    func testTwelveSecondsAreTheLimit() async throws {
        let model = await launch()
        let wait = try await answerAndWait(model)
        XCTAssertEqual(model.questionStage, .waiting)
        XCTAssertNil(model.questionDraft)
        XCTAssertEqual(waited, [.seconds(12)])
        runOut()
        await until { model.questionStage != .waiting }
        XCTAssertEqual(model.questionDraft?.question, "And then?")
        server.letFollowUpGo(BookFollowUp(question: "Too late?"))
        await wait.finished()
        XCTAssertEqual(model.questionDraft?.question, "And then?")
    }

    func testALateFollowUpIsDroppedOnceHeHasLeft() async throws {
        let model = await launch()
        let wait = try await answerAndWait(model)
        model.leaveQuestion()
        XCTAssertEqual(model.questionStage, .resting)
        server.letFollowUpGo(BookFollowUp(question: "Too late?"))
        runOut()
        await wait.finished()
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertNil(model.questionDraft)
    }

    /// Once the page no longer waits, a reply counts only for something hard he said, on the day he said it.
    func testALateHardReplyCountsForItsDay() async throws {
        let model = await launch()
        let wait = try await answerAndWait(model)
        runOut()
        await until { model.questionStage != .waiting }
        server.letFollowUpGo(BookFollowUp(question: "Too late?", hard: true))
        await wait.finished()
        XCTAssertTrue(model.isHardDay)
        XCTAssertEqual(model.questionDraft?.question, "And then?")
        await model.refresh()

        now += 86400
        server.book.date = "2030-01-15"
        model.open()
        await model.sync()
        let next = try await answerAndWait(model), asked = model.date
        now += 86400
        model.open()
        server.letFollowUpGo(BookFollowUp(question: "", hard: true))
        runOut()
        await next.finished()
        XCTAssertFalse(model.isHardDay)
        XCTAssertEqual(store.day(asked, for: home)?.isHard, true)
    }

    func testAHardReplyAfterSignOutCountsForNothing() async throws {
        let model = await launch()
        let wait = try await answerAndWait(model)
        model.leaveQuestion()
        model.stop()
        server.letFollowUpGo(BookFollowUp(question: "", hard: true))
        runOut()
        await wait.finished()
        XCTAssertFalse(model.isHardDay)
        XCTAssertNotEqual(store.day(today, for: home)?.isHard, true)
    }

    func testSkippingFollowUpKeepsTheAnswer() async throws {
        let model = await launch()
        try await answer(of: model)
        model.letFollowUpBe(true)
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertEqual(model.words(on: .question), "The bus.")
        XCTAssertEqual(server.words(), ["The bus."])
        XCTAssertNil(filed?.followUp)
        XCTAssertEqual(model.leftFollowUp, "And then?")
        let next = await launch()
        XCTAssertEqual(next.questionStage, .resting)
        next.letFollowUpBe(false)
        XCTAssertEqual(next.questionDraft?.question, "And then?", "he can still come back to it")
    }

    func testAnsweringOfflineKeepsBothAnswersForLater() async throws {
        let model = await launch()
        server.failure = FakeServer.offline
        server.followUp = .failure(FakeServer.offline)
        try await answer(of: model)
        try await write("I walked.", on: .followUp, of: model)
        XCTAssertEqual(model.saving, .waiting)
        server.failure = nil
        await model.sync()
        XCTAssertEqual(filed?.text, "The bus.")
        XCTAssertEqual(filed?.followUp, .init(question: "And then?", text: "I walked."))
    }

    func testKeepGoingOpensChatWithBothAnswers() async throws {
        let model = await launch()
        try await write("Tea on the stairs.", on: .us, of: model)
        try await answer(of: model)
        XCTAssertEqual(model.keepGoing, "You asked: “What waited?”\nI said: The bus.")
        try await write("I walked.", on: .followUp, of: model)
        XCTAssertEqual(
            model.keepGoing, "You asked: “What waited?”\nI said: The bus.\n\nThen you asked: “And then?”\nI said: I walked."
        )
    }

    func testAnswersCanBeTakenBack() async throws {
        let model = await launch()
        try await answer(of: model)
        try await write("I walked.", on: .followUp, of: model)
        await model.takeBack(.followUp)
        XCTAssertEqual(server.words(), ["The bus."])
        XCTAssertEqual(filed?.followUp?.text, "")
        XCTAssertEqual(model.questionStage, .followUp)
        try await write("I ran.", on: .followUp, of: model)
        await model.takeBack(.question)
        XCTAssertEqual(server.words(), [])
        XCTAssertEqual(filed?.followUp?.text, "")
        XCTAssertEqual(model.questionStage, .asking)
        XCTAssertEqual(model.questionDraft?.question, "What waited?")
        try await answer("The train.", of: model)
        XCTAssertEqual(server.followUpRequests.map(\.answer), ["The bus.", "The train."])
    }

    func testDeletingHisAnswerDropsWhatHeBeganAfterIt() async throws {
        for text in ["I walk", ""] {
            var model = await launch()
            try await answer(of: model)
            let begun = try XCTUnwrap(model.draft(on: .followUp))
            begun.isInHand = true
            begun.text = text
            model.keepDrafts()
            XCTAssertEqual(model.hasBegunFollowUp, !text.isEmpty)
            await model.takeBack(.question)
            XCTAssertNil(model.draft(on: .followUp))
            XCTAssertNil(store.drafts(for: home)["followUp"])
            XCTAssertEqual(model.questionDraft?.question, "What waited?")
            // The microphone may still be writing into the field that went away.
            begun.text += " on"
            model.keepDrafts()
            XCTAssertNil(store.drafts(for: home)["followUp"])

            model = await launch()
            try await answer("The train.", of: model)
            XCTAssertEqual(model.questionDraft?.text, "")
            XCTAssertEqual(filed?.followUp?.text ?? "", "")
            await model.takeBack(.question)
        }
    }

    func testLastNightsFollowUpIsNotTodaysToDrop() async throws {
        var model = await launch()
        try await answer(of: model)
        model.draft(on: .followUp)?.text = "I walk"
        model.keepDrafts()
        now += 86400
        server.book.date = "2030-01-15"
        model = await launch()
        await model.finish(.question, text: "The train.")
        await model.takeBack(.question)
        XCTAssertEqual(model.draft(on: .followUp)?.text, "I walk")
    }

    func testStayingIsOfferedFromTheFourthDay() async throws {
        for (day, canStay) in [("1", false), ("3", false), ("4", true), ("9", true), ("null", false)] {
            try open(cards: #"[{"id": "question", "question": "What waited?"}]"#, theme: #"{"title": "Patience", "day": \#(day)}"#)
            let model = await launch()
            XCTAssertEqual(model.canStay, canStay, "day \(day)")
            XCTAssertTrue(model.hasTheme, "something else can always be asked for")
        }
    }

    func testAFollowUpThePhoneCannotSetAsideSaysSo() async throws {
        let model = await launch()
        try await answer(of: model)
        let path = try XCTUnwrap(FileManager.default.subpathsOfDirectory(atPath: store.root.path).first { $0.hasSuffix("\(today).json") })
        let file = store.root.appending(path: path)
        // A folder where the day should be: it can't be read, so nothing is written.
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        model.letFollowUpBe(true)
        XCTAssertTrue(model.couldNotKeep)
        XCTAssertEqual(model.questionStage, .followUp, "nothing he sees changes")
        XCTAssertEqual(model.words(on: .question), "The bus.")
    }

    func testSteeringNeedsNoWords() async throws {
        let model = await launch()
        XCTAssertTrue(model.hasTheme)
        await model.steer(.somethingElse)
        XCTAssertEqual(filed?.extra, ["steer": .string("else")])
        XCTAssertEqual(filed?.question, "What waited?")
        XCTAssertEqual(model.questionStage, .asking)
        XCTAssertFalse(model.isLit, "a choice is not something he wrote")
        await model.steer(.stay)
        XCTAssertEqual(filed?.extra, ["steer": .string("stay")])
        try await answer(of: model)
        XCTAssertEqual(filed?.steer, .stay)
        let next = await launch()
        XCTAssertEqual(next.steer, .stay)
        try open(cards: #"[{"id": "question", "question": "What waited?"}]"#, theme: "null")
        await next.sync()
        XCTAssertFalse(next.hasTheme)
    }

    // MARK: Drafts

    func testWordsHeardOnTheseTwoPagesSurvive() async throws {
        var model = await launch()
        model.askAnother()
        model.draft(on: .question)?.text = "The bus never"
        model.draft(on: .us)?.text = "Tea on"
        await model.draftSave?.value
        model.leaveQuestion()
        XCTAssertEqual(model.questionDraft?.text, "The bus never", "a page turn keeps them")

        model = await launch()
        XCTAssertEqual(model.questionDraft?.text, "The bus never")
        XCTAssertEqual(model.questionDraft?.question, "Who waited?")
        XCTAssertEqual(model.draft(on: .us)?.text, "Tea on")
        XCTAssertEqual(server.filed, [], "only Done saves them")
        try await answer("The bus never came.", of: model)
        model.draft(on: .followUp)?.text = "I walk"
        model.keepDrafts()
        model = await launch()
        XCTAssertEqual(model.questionDraft?.text, "I walk")
    }

    func testLastNightsWordsKeepTheirQuestionAndTheirDay() async throws {
        var model = await launch()
        model.draft(on: .question)?.text = "The bus never"
        model.keepDrafts()
        now += 86400
        server.book.date = "2030-01-15"
        server.book.cards?[0].question = "What moved?"
        model = await launch()
        let draft = try XCTUnwrap(model.questionDraft)
        XCTAssertEqual(draft.question, "What waited?")
        XCTAssertNotNil(draft.label(on: model.date))
        await model.steer(.stay)
        XCTAssertEqual(store.answers(for: home, date: "2030-01-15")?["question"]?.question, "What moved?", "this day's, not that one's")
        await model.finish(draft)
        XCTAssertEqual(server.words(on: today), ["The bus never"])
        XCTAssertEqual(server.followUpRequests.count, 0, "that evening is over")
        XCTAssertEqual(model.questionDraft?.question, "What moved?")
        XCTAssertEqual(model.questionStage, .asking)
    }

    // MARK: The two of them

    func testUsWordsGoOnlyThroughTheirCard() async throws {
        let model = await launch()
        try await write("Tea on the stairs.", on: .us, of: model)
        XCTAssertEqual(server.stored[today]?.answers, [
            BookAnswer(card: "us", text: "Tea on the stairs.", question: "What made you both laugh?"),
        ])
        XCTAssertEqual(server.followUpRequests.count, 0)
        try await answer(of: model)
        XCTAssertFalse(server.followUpRequests.contains { "\($0)".contains("Tea") })
        XCTAssertFalse(model.keepGoing.contains("Tea"))
        XCTAssertFalse((model.quickLines.map(\.text) + [model.line]).contains { $0.contains("Tea") })
        await model.takeBack(.us)
        XCTAssertEqual(server.words(), ["The bus."])
        XCTAssertNotNil(model.draft(on: .us))
    }

    func testTheirPageAndHerLetterArePrivate() {
        let pages: [BookPageKind] = [.opening, .question, .followUp, .us, .letter, .close, .oneLine]
        XCTAssertEqual(pages.filter(\.isPrivate), [.us, .letter])
    }

    /// Every print lies on the trodden path and clear of the others, and they get smaller toward the house.
    func testFootprintsKeepToThePathAndOffEachOther() throws {
        let prints = BookTraces.prints
        XCTAssertGreaterThan(prints.count, 20)
        for (index, print) in prints.enumerated() {
            XCTAssertTrue(BookTraces.isOnPath(print), "\(index)")
            for other in prints[(index + 1)...] { XCTAssertFalse(BookTraces.meets(print, other), "\(index)") }
        }
        let sizes = prints.sorted { $0.place.ty > $1.place.ty }.map(\.near)
        XCTAssertLessThan(try XCTUnwrap(sizes.last), 0.7 * sizes[sizes.count / 2])
    }

    func testFootprintsInSnowAndShoesWithoutIt() {
        XCTAssertEqual(BookTraces(on: .winterSnow), .footprints)
        for land in BookLand.allCases where land != .winterSnow { XCTAssertEqual(BookTraces(on: land), .shoes) }
    }

    func testOnlyHisQuotedWordsAreSetAsHis() {
        let lead = "We’ve finished “Patience”, so something new: yesterday you wrote, “The bus never came.”"
        XCTAssertEqual(BookLead.hisWords(in: lead, said: ["The bus never came. I walked."]).map { String(lead[$0]) }, ["“The bus never came.”"])
        XCTAssertEqual(BookLead.hisWords(in: lead, said: []), [])
    }

    // MARK: His lines above the question

    private let lead = "October 17, you wrote, “The kettle sang.” December 3, you told your daughter, “Hold the seat.”"
    private let lines = #"[{"when": "October 17", "text": "The kettle sang."}, {"when": "December 3", "to_her": true, "text": "Hold the seat."}]"#

    private func question(_ more: String) -> String {
        #"[{"id": "question", "lead": "\#(lead)", "question": "What waited?"\#(more)}]"#
    }

    private func leadShown() async throws -> BookModel.Lead? {
        let model = await launch()
        return try model.lead(over: XCTUnwrap(model.draft(on: .question)))
    }

    func testHisLinesAreShownInsteadOfTheLead() async throws {
        try open(cards: question(#", "quotes": \#(lines)"#))
        for away in [false, true] {
            // The second time from the book this phone kept.
            server.failure = away ? FakeServer.offline : nil
            let shown = try await leadShown()
            XCTAssertEqual(shown?.quotes?.all.map(\.text), ["The kettle sang.", "Hold the seat."])
            XCTAssertEqual(shown?.quotes?.all.map(\.label), ["October 17", "December 3, to your daughter"])
            XCTAssertEqual(shown?.text, lead)
        }
    }

    func testTheLeadIsShownWithoutLinesOrWithAnyThatCantBeRead() async throws {
        let first = #"{"when": "October 17", "text": "The kettle sang."}"#
        for quotes in ["", "null", "[]", "7", #""words""#, "{}", "[\(first), 7]", #"[\#(first), {"when": "December 3"}]"#, #"[{"text": " "}]"#] {
            try open(cards: question(quotes.isEmpty ? "" : #", "quotes": \#(quotes)"#))
            let shown = try await leadShown()
            XCTAssertEqual(shown?.text, lead, quotes)
            XCTAssertNil(shown?.quotes, quotes)
        }
    }

    func testALineKeepsItsWordsWhenItsDayCantBeRead() async throws {
        try open(cards: question(#", "quotes": [{"when": 7, "to_her": "yes", "text": "The kettle sang."}, {"to_her": true, "text": "Hold the seat."}]"#))
        let shown = try await leadShown()
        XCTAssertEqual(shown?.quotes?.all.map(\.label), [nil, "To your daughter"])
    }

    func testLinesNeedNoLead() async throws {
        try open(cards: #"[{"id": "question", "question": "What waited?", "quotes": \#(lines)}]"#)
        let shown = try await leadShown()
        XCTAssertEqual(shown?.quotes?.all.count, 2)
    }

    /// The other question holds its prose, and goes out whole with his answer.
    func testAnotherQuestionHasItsOwnLines() async throws {
        let whole = "May 2, you wrote, “It rained.” Who waited?"
        try open(cards: question(#"""
            , "quotes": \#(lines), "alt_questions": ["\#(whole)", "Who left?"],
            "alts": [7, {"text": "Who left?", "question": "Left?", "quotes": [7]},
                     {"text": "\#(whole)", "question": "Who waited?", "quotes": [{"when": "May 2", "text": "It rained."}]}]
            """#))
        var model = await launch()
        var draft = try XCTUnwrap(model.draft(on: .question))
        XCTAssertEqual(model.asks(draft), "What waited?")
        model.askAnother()
        XCTAssertEqual(draft.question, whole)
        XCTAssertEqual(model.asks(draft), "Who waited?")
        XCTAssertEqual(model.lead(over: draft)?.quotes?.all.map(\.text), ["It rained."])
        draft.text = "The kett"
        model.keepDrafts()
        try open(cards: #"[{"id": "question", "question": "What else?"}]"#)
        model = await launch()
        draft = try XCTUnwrap(model.draft(on: .question))
        XCTAssertEqual(model.asks(draft), "Who waited?", "also once the book has turned to another")
        XCTAssertEqual(model.lead(over: draft)?.quotes?.all.map(\.text), ["It rained."])
        draft.text = "The kettle."
        await model.finish(draft)
        XCTAssertEqual(store.answers(for: home, date: today)?.answers.first { $0.card == "question" }?.question, whole)
    }

    func testAnotherQuestionWithNoLinesOfItsOwnIsAskedWhole() async throws {
        try open(cards: question(#", "alt_questions": ["Who left?"], "alts": [{"text": "Who left?", "question": "Left?", "quotes": [7]}]"#))
        let model = await launch(), draft = try XCTUnwrap(model.draft(on: .question))
        model.askAnother()
        XCTAssertEqual(model.asks(draft), "Who left?")
        XCTAssertEqual(model.lead(over: draft)?.text, lead)
    }

    /// The first question's lines say nothing about it, and its own text has what it starts from.
    func testAnotherQuestionNeverStandsUnderTheFirstOnesLines() async throws {
        let whole = "May 2, you wrote, “It rained.” Who waited?"
        for alts in ["", #", "alts": [{"text": "Who left?", "question": "Left?", "quotes": \#(lines)}]"#,
                     #", "alts": [{"text": "\#(whole)", "question": "Who waited?", "quotes": [7]}]"#] {
            try open(cards: question(#", "quotes": \#(lines), "alt_questions": ["\#(whole)"]\#(alts)"#))
            let model = await launch(), draft = try XCTUnwrap(model.draft(on: .question))
            XCTAssertNotNil(model.lead(over: draft)?.quotes, alts)
            model.askAnother()
            XCTAssertEqual(model.asks(draft), whole, alts)
            XCTAssertNil(model.lead(over: draft), alts)
            model.askAnother()
            XCTAssertNotNil(model.lead(over: draft)?.quotes, "back on the first, \(alts)")
        }
    }

    /// The page keeps its foot in place from here on, and opens at its first line before.
    func testAFieldHasBegunWhileItHasWords() {
        let draft = BookModel.Draft(page: .question, date: today)
        XCTAssertFalse(draft.hasBegun)
        for (text, hasBegun) in [("The", true), ("The kettle", true), (" ", false), ("", false), ("A", true)] {
            draft.text = text
            XCTAssertEqual(draft.hasBegun, hasBegun, text)
        }
        XCTAssertTrue(BookModel.Draft(page: .question, date: today, text: "The kett").hasBegun)
    }

    /// The picture's size goes by all of them, so it is the same whatever he does on the page.
    func testThePageKnowsEveryQuestionItMayAskFromTheStart() async throws {
        let whole = "May 2, you wrote, “It rained.” Who waited?"
        try open(cards: question(#"""
            , "quotes": \#(lines), "alt_questions": ["\#(whole)", "Who left?"],
            "alts": [{"text": "\#(whole)", "question": "Who waited?", "quotes": [{"when": "May 2", "text": "It rained."}]}]
            """#))
        let model = await launch(), asked = model.askings
        XCTAssertEqual(asked.map(\.question), ["What waited?", "Who waited?", "Who left?"])
        XCTAssertEqual(asked.map { $0.lead?.quotes?.all.count }, [2, 1, nil])
        model.askAnother()
        XCTAssertEqual(model.askings, asked)
        try XCTUnwrap(model.draft(on: .question)).text = "The kettle."
        XCTAssertEqual(model.askings, asked)
        try await answer(of: model)
        XCTAssertEqual(model.askings, asked, "also with the answer and the follow-up")
    }

    /// The picture leaves room for what is under the question by a number. If this fails, measure it again: too little, and
    /// the words cover the tree's foot.
    func testThePictureLeavesRoomForEverythingUnderTheQuestion() async throws {
        try open(cards: question(#", "alt_questions": ["Who left?"]"#), theme: #"{"title": "Patience", "day": 4}"#)
        let model = await launch(), draft = try XCTUnwrap(model.draft(on: .question))
        XCTAssertTrue(model.hasAnotherQuestion && model.canStay, "all the choices there can be")
        let pen = BookPen(draft), palette = BookPalette.day(.spring)
        // As `BookPageLayout` stacks them, from the question down.
        let controls = UIHostingController(rootView: VStack(spacing: 0) {
            BookUnderQuestion(model: model, pen: pen, palette: palette).padding(.bottom, HXSpace.md)
            BookMicrophone(pen: pen, palette: palette)
            BookWritingMain(pen: pen, turn: {}, done: {})
            BookQuietButton(name: "Ask me another", palette: palette) {}
        }.dynamicTypeSize(.large))
        controls.safeAreaRegions = []
        let height = controls.sizeThatFits(in: CGSize(width: 350, height: CGFloat.greatestFiniteMagnitude)).height
        let homeIndicator: CGFloat = 34
        XCTAssertEqual(HXSpace.md + height + homeIndicator, BookTreePicture.underQuestion, accuracy: 6)
    }

    /// Words begun before this version were kept with the lead alone.
    func testAnOlderKeptLeadStillOpens() throws {
        let old = #"{"text": "The kett", "date": "2030-01-14", "question": "What waited?", "lead": {"text": "You wrote.", "said": ["The bus."]}}"#
        let draft = try JSONDecoder().decode(BookStore.Draft.self, from: Data(old.utf8))
        XCTAssertEqual(draft.lead, .init(text: "You wrote.", said: ["The bus."]))
    }

    // MARK: Sending

    func testTodayGoesBeforeOlderDays() async throws {
        for date in ["2030-01-11", "2030-01-12"] {
            try store.change(date, for: home) { $0.change("line") { $0.text = "Old." } }
        }
        server.failure = FakeServer.offline
        let model = await launch()
        await model.finish(.oneLine, text: "New.")
        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.filed.map(\.date), [today, "2030-01-12", "2030-01-11"])
    }

    func testAnOlderDayWithNoMacLeavesTodaysRefusal() async throws {
        server.refusals[today] = APIError.http(statusCode: 409, body: "{}")
        let model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(model.saving, .refused)
        try store.change("2030-01-12", for: home) { $0.change("line") { $0.text = "Old." } }
        server.fates = [.unreachable]
        await model.sync()
        XCTAssertEqual(model.saving, .refused, "the Mac did answer for today")
    }

    func testARefusedDayIsTriedOnceAnHourAtLaunchOrWhenEdited() async throws {
        var tries = 0
        server.onFile = { _ in tries += 1 }
        server.refusals[today] = APIError.http(statusCode: 409, body: "{}")
        var model = await launch()
        await model.finish(.oneLine, text: "Snow.")
        XCTAssertEqual(tries, 1)
        now += 3599
        await model.sync()
        XCTAssertEqual(tries, 1)
        XCTAssertEqual(model.saving, .refused, "and the page still says so")
        now += 1
        await model.sync()
        XCTAssertEqual(tries, 2)
        await model.finish(.oneLine, text: "Snow, then sun.")
        XCTAssertEqual(tries, 3)
        model = await launch()
        XCTAssertEqual(tries, 4)

        // No connection is not a refusal.
        server.refusals = [:]
        server.failure = FakeServer.offline
        now += 3600
        await model.sync()
        XCTAssertEqual(model.saving, .waiting)
        server.failure = nil
        await model.sync()
        XCTAssertEqual(tries, 5)
        XCTAssertEqual(model.saving, .saved)
    }
}
