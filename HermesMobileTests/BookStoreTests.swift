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

    func testADayWaitsUntilExactlyThoseWordsAreSent() throws {
        let first = day("2030-01-14", "Snow."), edited = day("2030-01-14", "Snow, then sun.")
        try store.save(first, for: home)
        try store.save(edited, for: home)
        store.markSent(first, for: home)
        XCTAssertEqual(store.unsent(for: home), [edited], "the edit came after what was sent")
        XCTAssertEqual(store.day("2030-01-14", for: home)?.isLit, true)

        store.markSent(edited, for: home)
        XCTAssertEqual(store.unsent(for: home), [])
        XCTAssertEqual(store.answers(for: home, date: "2030-01-14"), edited)
    }

    func testServersNeverShare() throws {
        try store.save(day("2030-01-14", "Snow."), for: home)
        store.save(BookStore.Draft(text: "And then"), on: .close, for: home)
        store.save(BookToday(date: "2030-01-14", lanterns: 4), for: home)

        XCTAssertNil(store.answers(for: other, date: "2030-01-14"))
        XCTAssertEqual(store.unsent(for: other), [])
        XCTAssertTrue(store.drafts(for: other).isEmpty)
        XCTAssertNil(store.book(for: other))

        store.forget(for: other)
        XCTAssertNotNil(store.answers(for: home, date: "2030-01-14"))
        XCTAssertNotNil(store.book(for: home))
    }

    func testForgettingAServerKeepsOnlyWordsItNeverGot() throws {
        let sent = day("2030-01-13", "Fog."), waiting = day("2030-01-14", "Snow.")
        try store.save(sent, for: home)
        store.markSent(sent, for: home)
        try store.save(waiting, for: home)
        store.save(BookToday(lanterns: 4), for: home)

        store.forget(for: home)

        XCTAssertNil(store.day("2030-01-13", for: home))
        XCTAssertNil(store.book(for: home))
        XCTAssertEqual(store.unsent(for: home), [waiting])
    }

    func testOldDaysGoOnlyOnceSent() throws {
        let sent = day("2030-01-12", "Fog."), waiting = day("2030-01-13", "Snow.")
        try store.save(sent, for: home)
        store.markSent(sent, for: home)
        try store.save(waiting, for: home)
        store.clean(before: "2030-01-14", for: home)
        XCTAssertNil(store.day("2030-01-12", for: home))
        XCTAssertEqual(store.unsent(for: home), [waiting])
    }

    // MARK: The wire

    func testABookWithUnknownAndBrokenPartsStillReads() throws {
        let json = """
        {"version": 2, "date": "2030-01-14", "kind": "book", "lanterns": 12, "lit": true, "on": "yes", "new": {"a": 1},
         "theme": {"slug": "patience", "title": "Patience", "day": 3, "done": false},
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

        store.save(book, for: home)
        XCTAssertEqual(store.book(for: home), book, "the kept copy reads back whole")
        XCTAssertThrowsError(try decoder.decode(BookToday.self, from: Data(#"{"ok": true}"#.utf8)), "not a book")
    }

    func testTheWholeDayGoesInTheServersShape() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = APIClient(baseURL: home, session: URLSession(configuration: configuration))
        var answers = day("2030-01-14", "Snow.")
        answers.change("line") { $0.lines = [BookLine(at: "21:14", text: "More snow.")] }
        answers.change("question") { ($0.text, $0.question) = ("The bus.", "What waited?") }
        nonisolated(unsafe) var sent: [String: Any] = [:]
        nonisolated(unsafe) var reply = (200, #"{"ok": true, "summary": "Saved."}"#)
        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.url?.path, "/api/brief/file")
            let body = request.httpBody ?? request.httpBodyStream.map(Self.data) ?? Data()
            sent = try JSONSerialization.jsonObject(with: body) as? [String: Any] ?? [:]
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.0, httpVersion: nil, headerFields: nil)!
            return (response, Data(reply.1.utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }

        try await client.fileBook(answers)

        let expected: [String: Any] = ["date": "2030-01-14", "kind": "book", "answers": [
            "version": 1, "date": "2030-01-14", "kind": "book", "answers": [
                ["card": "line", "text": "Snow.", "lines": [["at": "21:14", "text": "More snow."]]],
                ["card": "question", "text": "The bus.", "question": "What waited?"],
            ],
        ]]
        XCTAssertEqual(sent as NSDictionary, expected as NSDictionary)

        // Neither of these is saved.
        for refusal in [(409, #"{"error": "no such page", "unfiled": ["question"]}"#), (200, "<html>Sign in</html>")] {
            reply = refusal
            do {
                try await client.fileBook(answers)
                XCTFail("\(refusal.0) \(refusal.1) counted as saved")
            } catch {}
        }
    }

    private nonisolated static func data(from stream: InputStream) -> Data {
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
