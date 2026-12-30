import Foundation
@testable import HermesMobile

/// The Mac's side of saving, as the real one does it: it refuses to write over words the phone hasn't seen, stores
/// a day, then files it, and can fail at any point between. It fails as told.
@MainActor
final class FakeServer: BookServing {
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
    /// What came to the follow-up route, and what it answers: an error, or nothing until `letFollowUpGo()`.
    var followUpRequests: [(date: String, question: String, answer: String)] = []
    var followUp: Result<BookFollowUp, Error>? = .success(BookFollowUp(question: ""))
    var onFollowUp: (() -> Void)?
    private var heldFollowUp: CheckedContinuation<BookFollowUp, Error>?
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

    func letFollowUpGo(_ reply: BookFollowUp) {
        heldFollowUp?.resume(returning: reply)
        heldFollowUp = nil
    }

    func bookFollowUp(date: String, question: String, answer: String) async throws -> BookFollowUp {
        followUpRequests.append((date, question, answer))
        if let followUp {
            onFollowUp?()
            return try followUp.get()
        }
        return try await withCheckedThrowingContinuation {
            heldFollowUp = $0
            onFollowUp?()
        }
    }

    func setBookOn(_ isOn: Bool) async throws {
        if let failure { throw failure }
        switches.append(isOn)
        book.on = isOn
    }
}
