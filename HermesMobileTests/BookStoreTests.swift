import XCTest
@testable import HermesMobile

@MainActor
final class BookStoreTests: XCTestCase {
    private let home = URL(string: "https://home.test")!
    private let other = URL(string: "https://other.test")!
    private var store: BookStore!

    override func setUp() {
        store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: store.root) }

    private func day(_ date: String, _ line: String) -> BookAnswers {
        BookAnswers(date: date, answers: [BookAnswer(card: "line", text: line)])
    }

    private func keep(_ day: BookAnswers) throws { _ = try store.change(day.date, for: home) { $0 = day } }

    func testADayWaitsUntilExactlyThoseWordsAreSent() throws {
        let first = day("2030-01-14", "Snow."), edited = day("2030-01-14", "Snow, then sun.")
        try keep(first)
        try keep(edited)
        store.confirm(first, as: BookRevision(rev: "r1"), isFiled: true, for: home)
        XCTAssertEqual(store.unsent(for: home), [edited], "the edit came after what was sent")
        XCTAssertEqual(store.day("2030-01-14", for: home)?.isLit, true)

        store.confirm(edited, as: BookRevision(rev: "r2"), isFiled: true, for: home)
        XCTAssertEqual(store.unsent(for: home), [])
        XCTAssertEqual(store.day("2030-01-14", for: home)?.rev, "r2")
    }

    func testServersNeverShare() throws {
        try keep(day("2030-01-14", "Snow."))
        try store.save(BookStore.Draft(text: "And then"), on: .close, for: home)
        store.save(BookToday(date: "2030-01-14", lanterns: 4), for: home)

        XCTAssertNil(store.answers(for: other, date: "2030-01-14"))
        XCTAssertEqual(store.unsent(for: other), [])
        XCTAssertTrue(store.drafts(for: other).isEmpty)
        XCTAssertNil(store.book(for: other))

        store.forget(for: other, keepingSince: nil)
        XCTAssertNotNil(store.answers(for: home, date: "2030-01-14"))
        XCTAssertNotNil(store.book(for: home))
    }

    private func fillTwoWeeks() throws {
        for (date, isSent) in [("2030-01-02", false), ("2030-01-06", true), ("2030-01-07", true), ("2030-01-13", true), ("2030-01-14", false)] {
            let day = day(date, "Snow.")
            try keep(day)
            if isSent { store.confirm(day, as: BookRevision(rev: "r"), isFiled: true, for: home) }
        }
        store.save(BookToday(lanterns: 4), for: home)
    }

    private var kept: [String] {
        ["2030-01-02", "2030-01-06", "2030-01-07", "2030-01-13", "2030-01-14"].filter { store.day($0, for: home) != nil }
    }

    func testSigningOutKeepsTheWeekAndWordsNeverSent() throws {
        try fillTwoWeeks()
        store.forget(for: home, keepingSince: BookStore.weekBefore("2030-01-14"))
        XCTAssertEqual(kept, ["2030-01-02", "2030-01-07", "2030-01-13", "2030-01-14"])
        XCTAssertNil(store.book(for: home))
    }

    func testRemovingTheServerKeepsOnlyWordsNeverSent() throws {
        try fillTwoWeeks()
        store.forget(for: home, keepingSince: nil)
        XCTAssertEqual(kept, ["2030-01-02", "2030-01-14"])
    }

    func testAWeekOfSentDaysStays() throws {
        try fillTwoWeeks()
        store.clean(before: BookStore.weekBefore("2030-01-14"), for: home)
        XCTAssertEqual(kept, ["2030-01-02", "2030-01-07", "2030-01-13", "2030-01-14"])
    }

    // MARK: Joining

    private func join(_ mine: String, _ saved: String, _ confirmed: String) throws -> BookAnswer {
        func read(_ fields: String) throws -> BookAnswers {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let answer = try decoder.decode(BookAnswer.self, from: Data(#"{"card": "letter", "text": "Dear you."\#(fields)}"#.utf8))
            return BookAnswers(date: "2030-01-14", answers: [answer])
        }
        let joined = BookMerge.answers(
            mine: try read(mine), saved: try read(saved).answers, confirmed: try read(confirmed), sent: [], at: "07:20"
        )
        return try XCTUnwrap(joined["letter"])
    }

    func testAFollowUpIsJoinedLikeAnyWords() throws {
        func said(_ text: String) -> String { #", "follow_up": {"question": "Why?", "text": "\#(text)"}"# }
        XCTAssertEqual(try join(said("Rain."), said("Wind."), "").followUp, .init(question: "Why?", text: "Wind.\n\nRain."))
        XCTAssertEqual(try join(said("Rain."), "", "").followUp?.text, "Rain.")
        XCTAssertEqual(try join("", said("Wind."), "").followUp?.text, "Wind.")
        XCTAssertEqual(try join(said("Rain."), said("Wind."), said("Wind.")).followUp?.text, "Rain.")
        XCTAssertNil(try join("", "", "").followUp)
    }

    // Two phones answered two questions of one morning.

    private func answered(_ card: String, _ question: String, _ text: String) -> BookAnswers {
        var answer = BookAnswer(card: card, text: text, question: question)
        if card == "followUp" { answer = BookAnswer(card: "question", text: "Snow.", question: "What waited?"); answer.followUp = .init(question: question, text: text) }
        return BookAnswers(date: "2030-01-14", answers: [answer])
    }

    func testAnAnswerToAnotherQuestionBecomesALineOfItsOwn() throws {
        for card in ["question", "followUp"] {
            let mine = answered(card, "Who waited?", "Rain."), theirs = answered(card, "Why?", "Wind.")
            let joined = BookMerge.answers(mine: mine, saved: theirs.answers, confirmed: nil, sent: [], at: "07:20")
            XCTAssertEqual(joined["question"], theirs["question"], "the other phone's, with its question")
            let line = try XCTUnwrap(joined["line"]?.lines?.first)
            XCTAssertEqual([line.at, line.text], ["07:20", "Rain."])
            XCTAssertEqual(line.question, "Who waited?")
            XCTAssertEqual(joined["line"]?.lines?.count, 1)

            let again = BookMerge.answers(mine: mine, saved: theirs.answers, confirmed: nil, sent: [], at: "07:21")
            XCTAssertEqual(again["line"]?.lines?.map(\.id), [line.id], "the same line however often they are joined")
            let settled = BookMerge.answers(mine: joined, saved: theirs.answers, confirmed: theirs, sent: [joined], at: "07:22")
            XCTAssertTrue(settled.isSame(as: joined))
            let twice = BookMerge.answers(mine: mine, saved: joined.answers, confirmed: nil, sent: [], at: "07:23")
            XCTAssertTrue(twice.isSame(as: joined), "nor doubled once the Mac has it")
        }
    }

    func testAPrivateAnswerToAnotherQuestionStaysInItsOwnFile() throws {
        for card in ["us", "letter"] {
            let mine = answered(card, "Who waited?", "Rain."), theirs = answered(card, "Why?", "Wind.")
            let joined = BookMerge.answers(mine: mine, saved: theirs.answers, confirmed: nil, sent: [], at: "07:20")
            XCTAssertEqual(joined[card]?.text, "Wind.\n\nWho waited?\nRain.")
            XCTAssertEqual(joined[card]?.question, "Why?")
            XCTAssertNil(joined["line"], "never the journal")
            let twice = BookMerge.answers(mine: mine, saved: joined.answers, confirmed: nil, sent: [], at: "07:20")
            XCTAssertTrue(twice.isSame(as: joined))
        }
    }

    func testAnswersToOneQuestionAreJoinedAsBefore() {
        let joined = BookMerge.answers(
            mine: answered("question", "Why?", "Rain."), saved: answered("question", "Why?", "Wind.").answers, confirmed: nil, sent: [], at: "07:20"
        )
        XCTAssertEqual(joined["question"]?.text, "Wind.\n\nRain.")
        XCTAssertNil(joined["line"])
    }

    func testAChoiceMadeInThisEditWinsAndOnlyThen() throws {
        let stay = #", "steer": "stay""#, other = #", "steer": "else""#
        XCTAssertEqual(try join(stay, other, "").extra["steer"], .string("stay"), "he chose it just now")
        XCTAssertEqual(try join(stay, other, stay).extra["steer"], .string("else"), "he didn't")
        XCTAssertEqual(try join(stay, "", "").extra["steer"], .string("stay"))
        XCTAssertNil(try join("", stay, stay).extra["steer"], "he took it back")
        let grown = #", "opens": {"kind": "age", "value": 18}"#, wed = #", "opens": {"kind": "moment", "value": "marries"}"#
        XCTAssertEqual(try join(wed, grown, grown).extra["opens"], .object(["kind": .string("moment"), "value": .string("marries")]))
    }

    // MARK: Files as they were found

    private func dayFile(_ date: String = "2030-01-14") throws -> URL {
        try keep(day("2030-01-01", "Fog."))
        let folder = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil).first)
        return folder.appending(path: "days/\(date).json")
    }

    func testAnUnreadableDayIsSetAsideNotWrittenOver() throws {
        let file = try dayFile(), broken = Data(#"{"answers": {"date": "2030-01-14", "answers": [{"te"#.utf8)
        try broken.write(to: file)
        XCTAssertNil(store.day("2030-01-14", for: home))
        try keep(day("2030-01-14", "Snow."))
        XCTAssertEqual(store.answers(for: home, date: "2030-01-14")?["line"]?.text, "Snow.")
        let aside = try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("2030-01-14") && $0 .lastPathComponent != file.lastPathComponent }
        XCTAssertEqual(try aside.map { try Data(contentsOf: $0) }, [broken])

        // A second one doesn't replace the first.
        try broken.write(to: file)
        XCTAssertEqual(store.unsent(for: home).map(\.date), ["2030-01-01"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).count, 3)
    }

    func testADayThatCannotBeOpenedIsNeitherMovedNorWrittenOver() throws {
        // A folder where the file should be: something is there, and it can't be read.
        let file = try dayFile()
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        XCTAssertNil(store.day("2030-01-14", for: home))
        XCTAssertThrowsError(try keep(day("2030-01-14", "Snow.")))
        var isFolder: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) && isFolder.boolValue)
    }

    func testADayFromANewerVersionKeepsWhatThisOneDoesNotKnow() throws {
        let file = try dayFile()
        try Data("""
        {"answers": {"date": "2030-01-14", "answers": [{"card": "question", "text": "The bus.", "mood": {"a": [1, null]}}]},
         "isFiled": true, "ribbon": "red"}
        """.utf8).write(to: file)
        _ = try store.change("2030-01-14", for: home) { $0.change("line") { $0.text = "Snow." } }
        let written = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(written["ribbon"] as? String, "red")
        let answers = (written["answers"] as? [String: Any])?["answers"] as? [[String: Any]]
        XCTAssertEqual(answers?.first?["mood"] as? NSDictionary, ["a": [1, NSNull()]])
        XCTAssertEqual(answers?.count, 2)
    }

    func testOldLinesGetAnIdOnceAndKeepIt() throws {
        let file = try dayFile()
        try Data("""
        {"answers": {"date": "2030-01-14", "answers": [{"card": "line", "text": "", "lines":
         [{"at": "21:14", "text": "Snow."}, {"at": "21:14", "text": "Snow."}]}]}, "isSent": false, "isLit": false, "reachedClose": true}
        """.utf8).write(to: file)
        let ids = store.day("2030-01-14", for: home)?.answers["line"]?.lines?.map(\.id) ?? []
        XCTAssertEqual(Set(ids).count, 2)
        XCTAssertTrue(ids.allSatisfy { UUID(uuidString: $0) != nil })
        let written = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        XCTAssertTrue(ids.allSatisfy(written.contains), "written back at once")
        XCTAssertEqual(store.day("2030-01-14", for: home)?.answers["line"]?.lines?.map(\.id), ids)
        XCTAssertEqual(store.day("2030-01-14", for: home)?.reachedClose, true)
    }

    // MARK: The wire

    func testABookWithUnknownAndBrokenPartsStillReads() throws {
        let json = """
        {"version": 2, "date": "2030-01-14", "kind": "book", "lanterns": 12, "lit": true, "on": "yes", "new": {"a": 1},
         "saved": {"rev": "a1", "answers": [{"card": "line", "text": "Snow."}]}, "theme": {"slug": "patience", "title": "Patience", "day": 3, "done": false},
         "room": [{"date": "2030-01-10", "topic": "advice"}, 7],
         "cards": [{"id": "line", "files_to": "thoughts"}, "?",
                   {"id": "question", "question": "What waited?", "alt_questions": ["What didn't?"], "follow_up": "Why?"}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let book = try decoder.decode(BookToday.self, from: Data(json.utf8))
        XCTAssertEqual(book.lanterns, 12)
        XCTAssertEqual(book.lit, true)
        XCTAssertNil(book.on)
        XCTAssertEqual(book.theme?.title, "Patience")
        XCTAssertEqual(book.room?.map(\.topic), ["advice"])
        XCTAssertEqual(book.cards?.map(\.id), ["line", "question"])
        XCTAssertEqual(book.cards?.last?.followUp, "Why?")

        XCTAssertEqual(book.saved, .known(BookToday.Saved(rev: "a1", answers: [BookAnswer(card: "line", text: "Snow.")])))

        store.save(book, for: home)
        var kept = book
        kept.saved = .unknown
        XCTAssertEqual(store.book(for: home), kept, "the kept copy reads back, without his words")
        let none = try decoder.decode(BookToday.self, from: Data(#"{"lanterns": 1, "saved": null}"#.utf8))
        XCTAssertEqual(none.saved, .known(nil))
        let odd = try decoder.decode(BookToday.self, from: Data(#"{"lanterns": 1, "saved": {"rev": "b", "answers": [{"text": 3}]}}"#.utf8))
        XCTAssertEqual(odd.saved, .unknown, "never taken for nothing")
        XCTAssertThrowsError(try decoder.decode(BookToday.self, from: Data(#"{"ok": true}"#.utf8)), "not a book")
    }

    func testTheFollowUpCarriesOnlyTheQuestionAndItsAnswer() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = APIClient(baseURL: home, session: URLSession(configuration: configuration))
        nonisolated(unsafe) var sent: NSDictionary = [:]
        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/book/follow-up")
            let body = request.httpBody ?? request.httpBodyStream.map(Self.data) ?? Data()
            sent = try JSONSerialization.jsonObject(with: body) as? NSDictionary ?? [:]
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"question": "And then?", "hard": false, "prepared": true, "new": 1}"#.utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }
        let reply = try await client.bookFollowUp(date: "2030-01-14", question: "What waited?", answer: "The bus.")
        XCTAssertEqual(sent, ["date": "2030-01-14", "question": "What waited?", "answer": "The bus."])
        XCTAssertEqual(reply.question, "And then?")
        XCTAssertEqual(reply.hard, false)
    }

    func testTheWholeDayGoesInTheServersShape() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = APIClient(baseURL: home, session: URLSession(configuration: configuration))
        var answers = day("2030-01-14", "Snow.")
        answers.change("line") { $0.lines = [BookLine(id: "L1", at: "21:14", text: "More snow.")] }
        answers.change("question") { ($0.text, $0.question, $0.followUp, $0.extra) = ("The bus.", "What waited?", .init(question: "Why?", text: "Rain."), ["steer": .string("stay")]) }
        nonisolated(unsafe) var sent: [String: Any] = [:]
        nonisolated(unsafe) var reply = (200, #"{"ok": true, "summary": "Saved.", "rev": "r8", "epoch": "e1"}"#)
        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.url?.path, "/api/brief/file")
            let body = request.httpBody ?? request.httpBodyStream.map(Self.data) ?? Data()
            sent = try JSONSerialization.jsonObject(with: body) as? [String: Any] ?? [:]
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.0, httpVersion: nil, headerFields: nil)!
            return (response, Data(reply.1.utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }

        let rev = try await client.fileBook(answers, base: "r7")
        XCTAssertEqual(rev, BookRevision(rev: "r8", epoch: "e1"))

        let expected: [String: Any] = ["date": "2030-01-14", "kind": "book", "answers": [
            "version": 1, "date": "2030-01-14", "kind": "book", "answers": [
                ["card": "line", "text": "Snow.", "lines": [["id": "L1", "at": "21:14", "text": "More snow."]]],
                ["card": "question", "text": "The bus.", "question": "What waited?", "follow_up": ["question": "Why?", "text": "Rain."], "steer": "stay"],
            ],
        ], "base": "r7"]
        XCTAssertEqual(sent as NSDictionary, expected as NSDictionary)

        // Neither of these is saved.
        for refusal in [(409, #"{"error": "no such page", "unfiled": ["question"]}"#), (200, "<html>Sign in</html>")] {
            reply = refusal
            do {
                _ = try await client.fileBook(answers, base: nil)
                XCTFail("\(refusal.0) \(refusal.1) counted as saved")
            } catch {}
        }
        reply = (409, #"{"error": "changed", "saved": {"rev": "r9", "epoch": "e1", "answers": [{"card": "us", "text": "Tea.", "follow_up": {"asked_at": "9"}}]}}"#)
        do {
            _ = try await client.fileBook(answers, base: "r7")
            XCTFail("a refusal")
        } catch BookFileError.changed(let saved) {
            XCTAssertEqual(saved?.rev, "r9")
            XCTAssertEqual(saved?.epoch, "e1")
            XCTAssertEqual(saved?.answers.first?.followUp?.extra, ["askedAt": .string("9")])
            XCTAssertNil(saved?.filed)
        }
        reply = (409, #"{"error": "no such page", "unfiled": ["us"], "rev": "r10", "epoch": "e1"}"#)
        do {
            _ = try await client.fileBook(answers, base: "r9")
            XCTFail("not all of it was saved")
        } catch BookFileError.unfiled(let revision) {
            XCTAssertEqual(revision, BookRevision(rev: "r10", epoch: "e1"))
        }
    }

    nonisolated static func data(from stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }

    func testAQuickLineReadsItsTimeAsThePhoneWritesIt() {
        XCTAssertEqual(BookLine(at: "21:14", text: "").time(locale: Locale(identifier: "en_US")), "9:14\u{202F}PM")
        XCTAssertEqual(BookLine(at: "21:14", text: "").time(locale: Locale(identifier: "de_DE")), "21:14")
    }
}
