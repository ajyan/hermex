import Foundation
import Observation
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
    /// What each of the next filings says it left as he changed it on the Mac.
    var byHand: [BookByHand?] = []
    /// The filings that reached the journal.
    var filed: [BookAnswers] = []
    var switches: [Bool] = []
    /// What came to the follow-up route, and what it answers: an error, or nothing until `letFollowUpGo()`.
    var followUpRequests: [(date: String, question: String, answer: String)] = []
    var followUp: Result<BookFollowUp, Error>? = .success(BookFollowUp(question: ""))
    var onFollowUp: (() -> Void)?
    private var heldFollowUp: CheckedContinuation<BookFollowUp, Error>?
    /// The letters it can be asked for, and the choices it was told, in order.
    var letters: [String: BookLetter] = [:]
    var openings: [(date: String, opens: BookOpening?)] = []
    var openingFailures: [String: Error] = [:]
    /// Called after a choice is taken, before its answer.
    var onOpening: (() async -> Void)?
    var herPauses: [Bool] = []
    var pauseFailure: Error?
    var onPause: (() -> Void)?
    var asked = 0
    var mostAtOnce = 0
    private var atOnce = 0
    private var beginnings = 0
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
        if stored[date] == nil { beginnings += 1 }
        stored[date] = BookToday.Saved(
            rev: Self.rev(of: answers), epoch: stored[date]?.epoch ?? "e\(beginnings)", answers: answers, filed: filed
        )
    }

    /// It lost a day, or can't read it any more, which is the same to a phone. The next answers begin it again.
    func loses(_ date: String) { stored[date] = nil }

    /// The same words always have the same name, as on the Mac, also when the day began again.
    private static func rev(of answers: [BookAnswer]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try! encoder.encode(answers.sorted { $0.card < $1.card }), as: UTF8.self)
    }

    func words(on date: String = "2030-01-14") -> [String] {
        (stored[date]?.answers ?? []).flatMap { [$0.text] + ($0.lines ?? []).map(\.text) }.filter { !$0.isEmpty }
    }

    func bookToday(date: String) async throws -> BookToday {
        asked += 1
        if let failure { throw failure }
        var book = book
        if book.herPaused == true {
            book.room = []
            book.cards?.removeAll { $0.id == "letter" }
        }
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

    func fileBook(_ answers: BookAnswers, base: String?) async throws -> BookRevision {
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
        let left = byHand.isEmpty ? nil : byHand.removeFirst()
        let revision = BookRevision(rev: stored[date]!.rev, epoch: stored[date]!.epoch, byHand: left)
        if fate == .failsFiling { throw APIError.http(statusCode: 500, body: nil) }
        if let refusal = refusals[date] { throw refusal }
        if fate == .unfiled { throw BookFileError.unfiled(revision) }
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
        return revision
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

    func bookLetter(date: String) async throws -> BookLetter {
        if let failure { throw failure }
        guard let letter = letters[date] else { throw APIError.http(statusCode: 404, body: nil) }
        return letter
    }

    func setLetterOpening(date: String, opens: BookOpening?) async throws -> BookRevision {
        if let failure = failure ?? openingFailures[date] { throw failure }
        openings.append((date, opens))
        if let index = book.room?.firstIndex(where: { $0.date == date }) { book.room?[index].opens = opens }
        var revision = BookRevision()
        if var answers = stored[date]?.answers, let index = answers.firstIndex(where: { $0.card == "letter" }) {
            answers[index].opens = opens
            has(answers, on: date)
            revision = BookRevision(rev: stored[date]?.rev, epoch: stored[date]?.epoch)
        }
        await onOpening?()
        return revision
    }

    func setHerPaused(_ isPaused: Bool) async throws {
        if let failure = failure ?? pauseFailure { throw failure }
        herPauses.append(isPaused)
        book.herPaused = isPaused
        onPause?()
    }

    func setBookOn(_ isOn: Bool) async throws {
        if let failure { throw failure }
        switches.append(isOn)
        book.on = isOn
    }
}

/// Waits, without polling, until something the app observes makes `condition` true.
@MainActor
func until(_ condition: @escaping @MainActor () -> Bool) async {
    while !condition() {
        await withCheckedContinuation { changed in
            withObservationTracking { _ = condition() } onChange: { changed.resume() }
        }
    }
}
