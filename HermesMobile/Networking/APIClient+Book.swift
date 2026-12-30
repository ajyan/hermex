import Foundation

/// The book's server: this user's `hermes-webui` fork (`api/book.py`, `api/brief_file.py`).
protocol BookServing: Sendable {
    /// The book for a day, `yyyy-MM-dd`. A server without the route answers 404.
    func bookToday(date: String) async throws -> BookToday
    /// Files a day's whole answers. It returns only once the server says they are saved: a 409, when a page isn't
    /// in that day's book, throws like any other failure.
    func fileBook(_ answers: BookAnswers) async throws
    /// Turns the book on or off for the Mac's morning deck.
    func setBookOn(_ isOn: Bool) async throws
}

/// The body of `POST /api/brief/file` for a book.
struct BookFileRequest: Encodable {
    let date: String
    let kind = "book"
    let answers: Payload

    struct Payload: Encodable {
        let version = 1
        let date: String
        let kind = "book"
        let answers: [BookAnswer]
    }

    init(_ day: BookAnswers) {
        date = day.date
        answers = Payload(date: day.date, answers: day.answers)
    }
}

private struct BookSwitchBody: Codable {
    let on: Bool
}

extension APIClient: BookServing {
    func bookToday(date: String) async throws -> BookToday {
        try await send(endpoint: .bookToday(date: date), method: "GET")
    }

    func fileBook(_ answers: BookAnswers) async throws {
        // The Mac gives a filing 90 seconds.
        let data = try await sendData(endpoint: .briefFile, method: "POST", body: BookFileRequest(answers), timeout: 100)
        let reply = try decode(BriefFileResponse.self, from: data)
        guard reply.ok == true else { throw BriefFileError(message: reply.error ?? "The book wasn't saved.") }
    }

    func setBookOn(_ isOn: Bool) async throws {
        let _: BookSwitchBody = try await send(endpoint: .bookSettings, method: "POST", body: BookSwitchBody(on: isOn))
    }
}
