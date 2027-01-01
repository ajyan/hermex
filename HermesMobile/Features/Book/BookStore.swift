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
        /// The beginning of the server's copy they agreed on. Files from before it was kept have none.
        var epoch: String?
        /// What was sent over `rev`. The server may have it, or get it yet: an answer can be lost on its way back.
        var sent: [BookAnswers] = []
        /// Something was sent, and nothing has been heard of the day since.
        var isUnheard = false
        /// All of `confirmed` reached the journal. The server stores before it files, so stored alone isn't enough.
        var isFiled = false
        /// The server has confirmed something he wrote this day, so its lantern is lit. An edit doesn't put it out.
        var isLit = false
        /// He reached the last page.
        var reachedClose = false
        /// The question that came after his answer. Only this phone knows of it until he answers.
        var followUp: String?
        /// He let that question be.
        var leavesFollowUp = false
        /// It was asked for once the Mac had heard that pages about her are paused, so it isn't about her.
        var followUpHeedsPause = false
        /// The Mac heard something hard in his answer.
        var isHard = false
        /// He let her letter be today, on a hard day.
        var restsLetter = false
        /// The pages that have made their entrance this day.
        var entered: [String] = []
        fileprivate var extra: [String: JSONValue] = [:]

        init(answers: BookAnswers) { self.answers = answers }

        /// The server has exactly these answers.
        var isSent: Bool { isFiled && !isUnheard && answers.isSame(as: confirmed) }
        /// He wrote something the server doesn't have, or took back something it may have.
        var needsSending: Bool { !isSent && (answers.hasContent || confirmed != nil || !sent.isEmpty) }

        /// Sends over an older revision are refused from now on. Over the same one, a slow one may still land.
        fileprivate mutating func serverIs(at rev: String?) {
            if rev == nil || rev != self.rev { sent = [] }
            self.rev = rev
        }

        /// What both had, and what was sent since, says nothing any more.
        fileprivate mutating func forgetServerCopy() { (confirmed, rev, epoch, sent) = (nil, nil, nil, []) }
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
        /// Files from before they were kept have neither.
        var lead: BookModel.Lead?
        var heedsPause: Bool?
    }

    /// Words that wait out of sight while pages about her are paused (`BookPutAway.swift`).
    struct PutAway: Codable, Equatable {
        var page: String
        var draft: Draft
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
            $0.isUnheard = true
            guard !answers.isSame(as: $0.sent.last) else { return }
            $0.sent = ($0.sent + [answers]).suffix(8)
        }
    }

    /// The server answered for `answers`. If he changed the day meanwhile, it stays to be sent.
    /// - Parameter isFiled: false when some of them have no page there yet, so they are sent again.
    func confirm(_ answers: BookAnswers, as revision: BookRevision, isFiled: Bool, for server: URL) {
        _ = try? update(answers.date, server) {
            $0.serverIs(at: revision.rev)
            ($0.confirmed, $0.epoch, $0.isFiled, $0.isUnheard) = (answers, revision.epoch, isFiled, false)
            if isFiled { $0.isLit = $0.isLit || answers.hasWords }
        }
    }

    /// Brings a day together with what the server has of it, nil when it has nothing. The day is done only when the
    /// server filed exactly what is here.
    /// - Parameter minute: the time of a line that joining the two makes (`BookMerge.answers`).
    func adopt(_ saved: BookToday.Saved?, on date: String, at minute: String = "", for server: URL) throws {
        guard let saved else {
            // It had them once. They are his, so they go again.
            guard try load(date, server)?.confirmed != nil else { return }
            try update(date, server) {
                $0.forgetServerCopy()
                $0.isFiled = false
            }
            return
        }
        try update(date, server) { day in
            let isKnown = day.rev == saved.rev && day.epoch == saved.epoch && day.confirmed != nil
            if !isKnown {
                // A day that began again there may lack what it had, and that is not his deleting it.
                if day.confirmed != nil, day.epoch == nil || day.epoch != saved.epoch { day.forgetServerCopy() }
                day.answers = BookMerge.answers(
                    mine: day.answers, saved: saved.answers, confirmed: day.confirmed, sent: day.sent, at: minute
                )
                day.confirmed = BookAnswers(date: date, answers: saved.answers)
                day.serverIs(at: saved.rev)
                (day.epoch, day.isUnheard) = (saved.epoch, false)
            }
            // A server that doesn't say never undoes the answer this phone had for the same words.
            day.isFiled = saved.filed ?? (isKnown && day.isFiled)
            if day.isFiled {
                day.isLit = day.isLit || day.confirmed?.hasWords == true
                if day.answers.isSame(as: day.confirmed) { day.isUnheard = false }
            }
        }
    }

    func markReachedClose(_ date: String, for server: URL) {
        guard day(date, for: server)?.reachedClose != true else { return }
        _ = try? update(date, server) { $0.reachedClose = true }
    }

    func markHard(_ date: String, for server: URL) { _ = try? update(date, server) { $0.isHard = true } }

    func markLetterRests(_ date: String, for server: URL) { _ = try? update(date, server) { $0.restsLetter = true } }

    /// A page has made its entrance, which plays once a day.
    func markEntered(_ page: BookPageKind, on date: String, for server: URL) {
        _ = try? update(date, server) { if !$0.entered.contains(page.rawValue) { $0.entered.append(page.rawValue) } }
    }

    /// Keeps the question that came after his answer, or nil, whether he let it be, and `Day.followUpHeedsPause`.
    @discardableResult
    func setFollowUp(_ question: String?, isLeft: Bool = false, heedsPause: Bool = false, on date: String, for server: URL) throws -> Day {
        try update(date, server) { ($0.followUp, $0.leavesFollowUp, $0.followUpHeedsPause) = (question, isLeft, heedsPause) }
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

    func putAway(for server: URL) -> [PutAway] { (try? read(putAwayFile(server))) ?? [] }

    func changePutAway(for server: URL, _ change: (inout [PutAway]) -> Void) throws {
        let old: [PutAway] = try read(putAwayFile(server)) ?? []
        var all = old
        change(&all)
        if all != old { try write(all, to: putAwayFile(server)) }
    }

    // MARK: Her room

    /// A choice of when a letter opens, on its way to the Mac.
    struct Choice: Codable, Equatable { var opens: BookOpening? }

    /// The choices for letters that aren't waiting themselves, by their day.
    func openings(for server: URL) -> [String: Choice] { (try? read(openingsFile(server))) ?? [:] }
    func save(openings: [String: Choice], for server: URL) throws { try write(openings, to: openingsFile(server)) }

    /// Where each object stands, by its letter's day.
    func places(for server: URL) -> [String: Int] { (try? read(placesFile(server))) ?? [:] }
    func save(places: [String: Int], for server: URL) { try? write(places, to: placesFile(server)) }

    /// Whether each object is in its second color, by its letter's day.
    func colors(for server: URL) -> [String: Bool] { (try? read(colorsFile(server))) ?? [:] }
    func save(colors: [String: Bool], for server: URL) { try? write(colors, to: colorsFile(server)) }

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
        remove(placesFile(server))
        remove(colorsFile(server))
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
    private func putAwayFile(_ server: URL) -> URL { folder(server).appending(path: "putaway.json") }
    private func bookFile(_ server: URL) -> URL { folder(server).appending(path: "book.json") }
    private func openingsFile(_ server: URL) -> URL { folder(server).appending(path: "openings.json") }
    private func placesFile(_ server: URL) -> URL { folder(server).appending(path: "room.json") }
    private func colorsFile(_ server: URL) -> URL { folder(server).appending(path: "colors.json") }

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
        epoch = try c.decodeIfPresent(String.self, forKey: "epoch")
        sent = try c.decodeIfPresent([BookAnswers].self, forKey: "sent") ?? []
        isUnheard = try c.decodeIfPresent(Bool.self, forKey: "isUnheard") ?? false
        isFiled = try c.decodeIfPresent(Bool.self, forKey: "isFiled") ?? false
        isLit = try c.decodeIfPresent(Bool.self, forKey: "isLit") ?? false
        reachedClose = try c.decodeIfPresent(Bool.self, forKey: "reachedClose") ?? false
        followUp = try c.decodeIfPresent(String.self, forKey: "followUp")
        leavesFollowUp = try c.decodeIfPresent(Bool.self, forKey: "leavesFollowUp") ?? false
        followUpHeedsPause = try c.decodeIfPresent(Bool.self, forKey: "followUpHeedsPause") ?? false
        isHard = try c.decodeIfPresent(Bool.self, forKey: "isHard") ?? false
        restsLetter = try c.decodeIfPresent(Bool.self, forKey: "restsLetter") ?? false
        entered = try c.decodeIfPresent([String].self, forKey: "entered") ?? []
        extra = try c.unknown(besides: [
            "answers", "confirmed", "rev", "epoch", "sent", "isUnheard", "isFiled", "isLit", "reachedClose", "followUp", "leavesFollowUp",
            "followUpHeedsPause", "isHard", "restsLetter", "entered",
        ])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: BookKey.self)
        try c.encode(answers, forKey: "answers")
        try c.encodeIfPresent(confirmed, forKey: "confirmed")
        try c.encodeIfPresent(rev, forKey: "rev")
        try c.encodeIfPresent(epoch, forKey: "epoch")
        try c.encode(sent, forKey: "sent")
        try c.encode(isUnheard, forKey: "isUnheard")
        try c.encode(isFiled, forKey: "isFiled")
        try c.encode(isLit, forKey: "isLit")
        try c.encode(reachedClose, forKey: "reachedClose")
        try c.encodeIfPresent(followUp, forKey: "followUp")
        if leavesFollowUp { try c.encode(true, forKey: "leavesFollowUp") }
        if followUpHeedsPause { try c.encode(true, forKey: "followUpHeedsPause") }
        if isHard { try c.encode(true, forKey: "isHard") }
        if restsLetter { try c.encode(true, forKey: "restsLetter") }
        if !entered.isEmpty { try c.encode(entered, forKey: "entered") }
        for (key, value) in extra { try c.encode(value, forKey: BookKey(key)) }
    }
}
