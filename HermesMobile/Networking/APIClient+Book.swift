import Foundation

/// The book's server: this user's `hermes-webui` fork (`api/book.py`, `api/brief_file.py`).
protocol BookServing: Sendable {
    /// The book for a day, `yyyy-MM-dd`. A server without the route answers 404.
    func bookToday(date: String) async throws -> BookToday
    /// Files a day's whole answers over the revision this phone last saw, and gives the new one. It returns only once
    /// the server says they are saved.
    func fileBook(_ answers: BookAnswers, base: String?) async throws -> BookRevision
    /// Turns the book on or off for the Mac's morning deck.
    func setBookOn(_ isOn: Bool) async throws
    /// One question that follows from his answer. Nothing is stored for it.
    func bookFollowUp(date: String, question: String, answer: String) async throws -> BookFollowUp
    /// One of his letters to her, whole. 404 when that day has none.
    func bookLetter(date: String) async throws -> BookLetter
    /// Changes when a letter opens and nothing else. The revision is empty unless that day's answers changed with it.
    func setLetterOpening(date: String, opens: BookOpening?) async throws -> BookRevision
    /// Leaves everything about her out of the book and the morning deck, or brings it back.
    func setHerPaused(_ isPaused: Bool) async throws
}

/// What the server calls a day's answers as it stored them. An older server leaves out what it doesn't have.
struct BookRevision: Equatable {
    /// Changes whenever they do.
    var rev: String?
    /// Made when the day's answers began from nothing there, and again if they were lost.
    var epoch: String?
    /// What it left as he had changed it on the Mac.
    var byHand: BookByHand?
}

/// The reply of `POST /api/book/follow-up`.
struct BookFollowUp: Decodable {
    /// Empty when the Mac has none.
    var question: String?
    /// He wrote about something hard. What comes next is gentle, and today's book may have changed.
    var hard: Bool?
}

private struct BookFollowUpBody: Encodable {
    let date, question, answer: String
}

/// The two refusals (409) that say what to do next.
enum BookFileError: Error {
    /// The server has words this phone hasn't seen, and changed nothing.
    case changed(BookToday.Saved?)
    /// Stored, but a page isn't in that day's book, so its words wait.
    case unfiled(BookRevision)
}

/// The body of `POST /api/brief/file` for a book.
struct BookFileRequest: Encodable {
    let date: String
    let kind = "book"
    let base: String?
    let answers: Payload

    struct Payload: Encodable {
        let version = 1
        let date: String
        let kind = "book"
        let answers: [BookAnswer]
    }

    init(_ day: BookAnswers, base: String?) {
        (date, self.base) = (day.date, base)
        answers = Payload(date: day.date, answers: day.answers)
    }
}

private struct BookFileReply: Decodable {
    let ok: Bool?
    let error, summary: String?
    let rev, epoch: String?
    let unfiled: [String]?
    let saved: BookToday.Saved?

    var revision: BookRevision { BookRevision(rev: rev, epoch: epoch, byHand: BookByHand(summary: summary)) }
}

private struct BookPauseBody: Encodable {
    let herPaused: Bool
}

private struct BookOpeningBody: Encodable {
    let date: String
    /// Sent as null for "decide later".
    let opens: JSONValue
}

private struct BookSwitchBody: Codable {
    let on: Bool
}

extension APIClient: BookServing {
    func bookToday(date: String) async throws -> BookToday {
        try await send(endpoint: .bookToday(date: date), method: "GET")
    }

    func fileBook(_ answers: BookAnswers, base: String?) async throws -> BookRevision {
        do {
            // The Mac gives a filing 90 seconds.
            let data = try await sendData(
                endpoint: .briefFile, method: "POST", body: BookFileRequest(answers, base: base), timeout: 100
            )
            let reply = try decode(BookFileReply.self, from: data)
            guard reply.ok == true else { throw BriefFileError(message: reply.error ?? "The book wasn't saved.") }
            return reply.revision
        } catch APIError.http(statusCode: 409, let body?) {
            // Words that can't be read here must not be written over: then this stays a plain failure.
            let reply = try decode(BookFileReply.self, from: Data(body.utf8))
            if reply.error == "changed" { throw BookFileError.changed(reply.saved) }
            if reply.unfiled != nil, reply.rev != nil { throw BookFileError.unfiled(reply.revision) }
            throw APIError.http(statusCode: 409, body: body)
        }
    }

    func setBookOn(_ isOn: Bool) async throws {
        let _: BookSwitchBody = try await send(endpoint: .bookSettings, method: "POST", body: BookSwitchBody(on: isOn))
    }

    func bookLetter(date: String) async throws -> BookLetter {
        try await send(endpoint: .bookLetter(date: date), method: "GET")
    }

    func setLetterOpening(date: String, opens: BookOpening?) async throws -> BookRevision {
        let body = BookOpeningBody(date: date, opens: opens?.value ?? .null)
        let data = try await sendData(endpoint: .bookLetterOpening, method: "POST", body: body)
        let reply = try decode(BookFileReply.self, from: data)
        guard reply.ok != false else { throw BriefFileError(message: reply.error ?? "The choice wasn't saved.") }
        return reply.revision
    }

    func setHerPaused(_ isPaused: Bool) async throws {
        _ = try await sendData(endpoint: .bookSettings, method: "POST", body: BookPauseBody(herPaused: isPaused))
    }

    func bookFollowUp(date: String, question: String, answer: String) async throws -> BookFollowUp {
        let body = BookFollowUpBody(date: date, question: question, answer: answer)
        return try await decode(
            BookFollowUp.self, from: sendData(endpoint: .bookFollowUp, method: "POST", body: body, timeout: 13)
        )
    }
}
