import CryptoKit
import Foundation
import OSLog

/// The book on this phone, a folder for each server: every day's answers until the server has them, words still
/// being written, and the last book the server sent. His words are written here before anything is sent.
struct BookStore {
    /// One day's book as the phone keeps it. Fields this build doesn't know are kept.
    struct Day: Equatable {
        var answers: BookAnswers
        /// The answers the server and this phone last agreed on, and the server's name for them.
        var confirmed: BookAnswers?
        var rev: String?
        /// What was sent since then. The server may have it: an answer can be lost on its way back.
        var sent: [BookAnswers] = []
        /// The server stored all of `confirmed` where it belongs.
        var isFiled = false
        /// The server has confirmed something he wrote this day, so its lantern is lit. An edit doesn't put it out.
        var isLit = false
        /// He reached the last page.
        var reachedClose = false
        fileprivate var extra: [String: JSONValue] = [:]

        init(answers: BookAnswers) { self.answers = answers }

        /// The server has exactly these answers.
        var isSent: Bool { isFiled && answers.isSame(as: confirmed) }
        /// He wrote something the server doesn't have, or took back something it may have.
        var needsSending: Bool { !isSent && (answers.hasContent || confirmed != nil || !sent.isEmpty) }
    }

    /// Words not finished yet, with the day and the line they belong to.
    struct Draft: Codable, Equatable {
        var text: String
        var date: String?
        /// The minute he began them.
        var at: String?
        /// The quick line they are, or would change.
        var line: String?
        /// The words they change. Nil for a new quick line.
        var original: String?
        var question: String?
    }

    /// Something is there and can't be read now, so it must not be written over.
    struct Unreadable: Error {}

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HermesMobile", category: "Book")

    var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Book", directoryHint: .isDirectory)

    // MARK: Days

    func day(_ date: String, for server: URL) -> Day? { try? load(date, server) }

    func answers(for server: URL, date: String) -> BookAnswers? { day(date, for: server)?.answers }

    /// Changes a day's answers as they are on disk, to be sent. Throws when the phone couldn't write them.
    @discardableResult
    func change(_ date: String, for server: URL, _ change: (inout BookAnswers) -> Void) throws -> Day {
        try update(date, server) { change(&$0.answers) }
    }

    /// The days the server doesn't have as they stand, oldest first.
    func unsent(for server: URL) -> [BookAnswers] { days(of: server).filter(\.needsSending).map(\.answers) }

    /// `answers` are about to leave the phone. If no answer comes, this is how a later one knows his own words.
    func willSend(_ answers: BookAnswers, for server: URL) {
        _ = try? update(answers.date, server) {
            guard !answers.isSame(as: $0.sent.last) else { return }
            $0.sent = ($0.sent + [answers]).suffix(8)
        }
    }

    /// The server stored `answers`. If he changed the day meanwhile, it stays to be sent.
    /// - Parameter isFiled: false when some of them have no page there yet, so they are sent again.
    func confirm(_ answers: BookAnswers, rev: String?, isFiled: Bool, for server: URL) {
        _ = try? update(answers.date, server) {
            ($0.confirmed, $0.rev, $0.sent, $0.isFiled) = (answers, rev, [], isFiled)
            if isFiled { $0.isLit = $0.isLit || answers.hasWords }
        }
    }

    /// Brings a day together with what the server has of it, nil when it has nothing.
    func adopt(_ saved: BookToday.Saved?, on date: String, for server: URL) throws {
        guard let saved else {
            // It had them once. They are his, so they go again.
            guard let day = try load(date, server), let confirmed = day.confirmed else { return }
            try update(date, server) {
                ($0.confirmed, $0.rev, $0.isFiled) = (nil, nil, false)
                $0.sent = ([confirmed] + $0.sent).suffix(8)
            }
            return
        }
        try update(date, server) { day in
            guard day.rev != saved.rev || day.confirmed == nil else { return }
            day.answers = BookMerge.answers(mine: day.answers, saved: saved.answers, confirmed: day.confirmed, sent: day.sent)
            day.confirmed = BookAnswers(date: date, answers: saved.answers)
            (day.rev, day.isFiled) = (saved.rev, true)
            day.isLit = day.isLit || day.confirmed?.hasWords == true
        }
    }

    func markReachedClose(_ date: String, for server: URL) {
        guard day(date, for: server)?.reachedClose != true else { return }
        _ = try? update(date, server) { $0.reachedClose = true }
    }

    /// Drops the days before `date` that have nothing left to send.
    func clean(before date: String, for server: URL) {
        for day in days(of: server) where day.answers.date < date && !day.needsSending {
            remove(dayFile(day.answers.date, server))
        }
    }

    /// Sent days stay on the phone from this one on.
    static func weekBefore(_ date: String) -> String { day(date, minus: 7) }
    static func dayBefore(_ date: String) -> String { day(date, minus: 1) }

    private static func day(_ date: String, minus days: Double) -> String {
        let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
        guard let day = try? Date(date, strategy: style) else { return date }
        return day.addingTimeInterval(-days * 86400).formatted(style)
    }

    // MARK: Drafts

    /// The words he hasn't finished, by the page they are on.
    func drafts(for server: URL) -> [String: Draft] { (try? read(draftsFile(server))) ?? [:] }

    func save(_ draft: Draft?, on page: BookPageKind, for server: URL) throws {
        var drafts: [String: Draft] = try read(draftsFile(server)) ?? [:]
        guard drafts[page.rawValue] != draft else { return }
        drafts[page.rawValue] = draft
        try write(drafts, to: draftsFile(server))
    }

    // MARK: The last book

    func book(for server: URL) -> BookToday? { try? read(bookFile(server)) }

    func save(_ book: BookToday?, for server: URL) {
        guard let book else { return remove(bookFile(server)) }
        try? write(book, to: bookFile(server))
    }

    /// Drops what the server gave, and the days it has before `date`, or all of those with no date. Words it never
    /// got stay, and go out if he signs in to that address again.
    func forget(for server: URL, keepingSince date: String?) {
        remove(bookFile(server))
        clean(before: date ?? "9999", for: server)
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
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? load($0.deletingPathExtension().lastPathComponent, server) }
            .sorted { $0.answers.date < $1.answers.date }
    }

    private func load(_ date: String, _ server: URL) throws -> Day? {
        let file = dayFile(date, server), made = BookMadeIDs()
        let day: Day? = try read(file, made: made)
        // Lines from before they had ids keep the ones they were just given.
        if let day, made.any { try? write(day, to: file) }
        return day
    }

    /// Reads, changes and writes a day. Nothing is written when it can't be read, or didn't change.
    @discardableResult
    private func update(_ date: String, _ server: URL, _ change: (inout Day) -> Void) throws -> Day {
        let old = try load(date, server)
        var day = old ?? Day(answers: BookAnswers(date: date))
        change(&day)
        if day != old { try write(day, to: dayFile(date, server)) }
        return day
    }

    /// Nil when there is no file. One that makes no sense is moved aside, and then there is none. One that can't be
    /// opened, as before the phone is first unlocked, throws and stays where it is.
    private func read<Value: Decodable>(_ file: URL, made: BookMadeIDs? = nil) throws -> Value? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let kind = file.deletingLastPathComponent().lastPathComponent == "days" ? "day" : file.lastPathComponent
        guard let data = try? Data(contentsOf: file) else {
            Self.logger.error("Couldn't open a book file: \(kind, privacy: .public)")
            throw Unreadable()
        }
        let decoder = JSONDecoder()
        decoder.userInfo[.bookMadeIDs] = made
        if let value = try? decoder.decode(Value.self, from: data) { return value }
        try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(UUID().uuidString)"))
        Self.logger.error("Set an unreadable book file aside: \(kind, privacy: .public), \(data.count) bytes")
        return nil
    }

    private func write(_ value: some Encodable, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }
}

extension BookStore.Day: Codable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BookKey.self)
        self.init(answers: try c.decode(BookAnswers.self, forKey: "answers"))
        confirmed = try c.decodeIfPresent(BookAnswers.self, forKey: "confirmed")
        rev = try c.decodeIfPresent(String.self, forKey: "rev")
        sent = try c.decodeIfPresent([BookAnswers].self, forKey: "sent") ?? []
        isFiled = try c.decodeIfPresent(Bool.self, forKey: "isFiled") ?? false
        isLit = try c.decodeIfPresent(Bool.self, forKey: "isLit") ?? false
        reachedClose = try c.decodeIfPresent(Bool.self, forKey: "reachedClose") ?? false
        extra = try c.unknown(besides: ["answers", "confirmed", "rev", "sent", "isFiled", "isLit", "reachedClose"])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: BookKey.self)
        try c.encode(answers, forKey: "answers")
        try c.encodeIfPresent(confirmed, forKey: "confirmed")
        try c.encodeIfPresent(rev, forKey: "rev")
        try c.encode(sent, forKey: "sent")
        try c.encode(isFiled, forKey: "isFiled")
        try c.encode(isLit, forKey: "isLit")
        try c.encode(reachedClose, forKey: "reachedClose")
        for (key, value) in extra { try c.encode(value, forKey: BookKey(key)) }
    }
}
