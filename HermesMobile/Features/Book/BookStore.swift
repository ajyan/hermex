import CryptoKit
import Foundation

/// The book on this phone, a folder for each server: every day's answers until the server has them, words still
/// being written, and the last book the server sent. His words are written here before anything is sent.
struct BookStore {
    /// One day's book as the phone keeps it.
    struct Day: Codable, Equatable {
        var answers: BookAnswers
        /// The server has exactly these answers.
        var isSent = false
        /// The server has confirmed something he wrote this day, so its lantern is lit. An edit doesn't put it out.
        var isLit = false
        /// He reached the last page.
        var reachedClose = false
    }

    /// Words not finished yet, and the quick line they would replace.
    struct Draft: Codable, Equatable {
        var text: String
        var replacing: BookLine?
    }

    var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Book", directoryHint: .isDirectory)

    // MARK: Days

    func day(_ date: String, for server: URL) -> Day? { read(dayFile(date, server)) }

    func answers(for server: URL, date: String) -> BookAnswers? { day(date, for: server)?.answers }

    /// Keeps a day's answers, to be sent. Throws when the phone couldn't write them.
    func save(_ answers: BookAnswers, for server: URL) throws {
        var day = day(answers.date, for: server) ?? Day(answers: answers)
        day.answers = answers
        day.isSent = false
        try write(day, to: dayFile(answers.date, server))
    }

    /// The days the server doesn't have as they stand, oldest first.
    func unsent(for server: URL) -> [BookAnswers] {
        days(of: server).filter { !$0.isSent && ($0.answers.hasWords || $0.isLit) }.map(\.answers)
    }

    /// The server has `answers`. If he changed the day meanwhile, it stays to be sent.
    func markSent(_ answers: BookAnswers, for server: URL) {
        guard var day = day(answers.date, for: server) else { return }
        day.isLit = day.isLit || answers.hasWords
        day.isSent = day.answers == answers
        try? write(day, to: dayFile(answers.date, server))
    }

    func markReachedClose(_ date: String, for server: URL) {
        var day = day(date, for: server) ?? Day(answers: BookAnswers(date: date))
        guard !day.reachedClose else { return }
        day.reachedClose = true
        try? write(day, to: dayFile(date, server))
    }

    /// Drops the days before `date` that have nothing left to send.
    func clean(before date: String, for server: URL) {
        let unsent = Set(unsent(for: server).map(\.date))
        for day in days(of: server) where day.answers.date < date && !unsent.contains(day.answers.date) {
            try? FileManager.default.removeItem(at: dayFile(day.answers.date, server))
        }
    }

    // MARK: Drafts

    /// The words he hasn't finished, by the page they are on.
    func drafts(for server: URL) -> [String: Draft] { read(draftsFile(server)) ?? [:] }

    func save(_ draft: Draft?, on page: BookPageKind, for server: URL) {
        var drafts = drafts(for: server)
        guard drafts[page.rawValue] != draft else { return }
        drafts[page.rawValue] = draft
        try? write(drafts, to: draftsFile(server))
    }

    // MARK: The last book

    func book(for server: URL) -> BookToday? { read(bookFile(server)) }

    func save(_ book: BookToday?, for server: URL) {
        guard let book else { return remove(bookFile(server)) }
        try? write(book, to: bookFile(server))
    }

    /// Signing out or removing the server drops what the server has or gave. Words it never got stay, and go out
    /// if he signs in to that address again.
    func forget(for server: URL) {
        remove(bookFile(server))
        for day in days(of: server) where day.isSent || !day.answers.hasWords {
            remove(dayFile(day.answers.date, server))
        }
    }

    // MARK: Files

    private func folder(_ server: URL) -> URL {
        let name = SHA256.hash(data: Data(server.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appending(path: name, directoryHint: .isDirectory)
    }

    private func dayFile(_ date: String, _ server: URL) -> URL {
        folder(server).appending(path: "days/\(date).json")
    }

    private func draftsFile(_ server: URL) -> URL { folder(server).appending(path: "drafts.json") }
    private func bookFile(_ server: URL) -> URL { folder(server).appending(path: "book.json") }

    private func days(of server: URL) -> [Day] {
        let folder = folder(server).appending(path: "days", directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { read($0) }.sorted { $0.answers.date < $1.answers.date }
    }

    private func read<Value: Decodable>(_ file: URL) -> Value? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write(_ value: some Encodable, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }
}
