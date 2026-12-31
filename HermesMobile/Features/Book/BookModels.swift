import CryptoKit
import Foundation

/// `GET /api/book/today`: the day's book. Only `lanterns` has to be there; a page or a field this build doesn't
/// know never costs the rest.
struct BookToday: Codable, Equatable {
    /// The day this is about. The server leaves it out on a day with no book built.
    var date: String?
    /// Whether that day's book was built. The opening, the one line and the close need none.
    var ready: Bool?
    /// The Mac's own switch: whether its pages leave the morning deck. Nil until it has been set.
    var on: Bool?
    /// Days before `date` with something saved in the book.
    var lanterns: Int
    /// Whether `date` itself has something saved.
    var lit: Bool?
    var theme: Theme?
    /// The letters in her room, newest first. Empty while pages about her are paused.
    var room: [Kept]?
    /// The Mac leaves out everything about her. An older one doesn't say.
    var herPaused: Bool?
    var cards: [Card]?
    /// What the server has of his words for `date`. Kept with the day's own file, never with this.
    var saved = ServerCopy.unknown

    /// A day's answers as the server last stored them.
    struct Saved: Decodable, Equatable {
        /// Changes whenever they do.
        let rev: String
        /// Another one means the server lost the day and it began again. An older server has none.
        var epoch: String?
        let answers: [BookAnswer]
        /// All of them reached the journal. The server stores before it files, so stored alone is not saved. An
        /// older server doesn't say.
        var filed: Bool?
    }

    enum ServerCopy: Equatable {
        /// An older server doesn't say, or said something this build can't read.
        case unknown
        /// Nothing, or these words.
        case known(Saved?)
    }

    private enum CodingKeys: String, CodingKey { case date, ready, on, lanterns, lit, theme, room, herPaused, cards }
    private enum SavedKey: String, CodingKey { case saved }

    struct Theme: Codable, Equatable {
        var slug, title: String?
        var day: Int?
        var done: Bool?
        /// The theme before it, on the first day of this one.
        var ended: String?
    }

    struct Kept: Codable, Equatable {
        var date, topic, title: String?
        var opens: BookOpening?

        init(date: String?, topic: String? = nil, title: String? = nil, opens: BookOpening? = nil) {
            (self.date, self.topic, self.title, self.opens) = (date, topic, title, opens)
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            date = try c.decodeIfPresent(String.self, forKey: .date)
            topic = try? c.decodeIfPresent(String.self, forKey: .topic)
            title = try? c.decodeIfPresent(String.self, forKey: .title)
            opens = try? c.decodeIfPresent(BookOpening.self, forKey: .opens)
        }
    }

    struct Card: Codable, Equatable {
        var id, type, kind, filesTo: String?
        /// The heading over the page's question.
        var title: String?
        var lead, question, followUp, why: String?
        var altQuestions: [String]?
        /// On a hard morning the page may be left for another day.
        var offerRest: Bool?
        var said: [Said]?
        /// The lines of his the question starts from, oldest first. The page shows them instead of `lead`, which says the
        /// same in prose.
        var quotes: Quotes?
        /// Some of `altQuestions` again, taken apart.
        var alts: Alternates?
        var ref: Ref?

        struct Said: Codable, Equatable {
            var date, quote: String?
        }

        struct Ref: Codable, Equatable {
            var topic, stage: String?
        }

        /// One line of his, with its day as the page says it.
        struct Quote: Codable, Equatable {
            var when: String?
            /// He wrote it to his daughter.
            var toHer: Bool?
            var text: String

            init(when: String?, toHer: Bool? = nil, text: String) {
                (self.when, self.toHer, self.text) = (when, toHer, text)
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                when = try? c.decodeIfPresent(String.self, forKey: .when)
                toHer = try? c.decodeIfPresent(Bool.self, forKey: .toHer)
                text = try c.decode(String.self, forKey: .text)
                guard !text.isBlank else {
                    throw DecodingError.dataCorruptedError(forKey: .text, in: c, debugDescription: "No words")
                }
            }

            /// "October 17, to your daughter"
            var label: String? {
                let day = when.flatMap { $0.isBlank ? nil : $0 }
                guard toHer == true else { return day }
                return day.map { "\($0), to your daughter" } ?? "To your daughter"
            }
        }

        /// All of the lines, or none where one can't be read: the question may lean on the one that is missing, and the
        /// prose has them all.
        struct Quotes: Codable, Equatable {
            var all: [Quote]

            init(_ all: [Quote]) { self.all = all }
            init(from decoder: Decoder) throws { all = (try? [Quote](from: decoder)) ?? [] }
            func encode(to encoder: Encoder) throws { try all.encode(to: encoder) }
        }

        /// Another question: `text` is the whole of it, as it is in `altQuestions` and in his answer.
        struct Alternate: Codable, Equatable {
            var text, question: String
            var quotes: Quotes
        }

        struct Alternates: Codable, Equatable {
            var all: [Alternate]

            init(_ all: [Alternate]) { self.all = all }
            init(from decoder: Decoder) throws {
                all = ((try? [Readable<Alternate>](from: decoder)) ?? []).compactMap(\.value)
            }
            func encode(to encoder: Encoder) throws { try all.encode(to: encoder) }
        }

        /// That question's own lines and what it asks, when the page can show them apart.
        func alternate(_ text: String?) -> Alternate? {
            alts?.all.first { $0.text == text && !$0.question.isBlank && !$0.quotes.all.isEmpty }
        }
    }

    init(date: String? = nil, lanterns: Int, lit: Bool? = nil, cards: [Card]? = nil) {
        (self.date, self.lanterns, self.lit, self.cards) = (date, lanterns, lit, cards)
    }

    // `APIClient`'s decoder converts snake_case, so `files_to` arrives as `filesTo`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lanterns = try c.decode(Int.self, forKey: .lanterns)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        ready = try? c.decodeIfPresent(Bool.self, forKey: .ready)
        on = try? c.decodeIfPresent(Bool.self, forKey: .on)
        lit = try? c.decodeIfPresent(Bool.self, forKey: .lit)
        theme = try? c.decodeIfPresent(Theme.self, forKey: .theme)
        room = (try? c.decodeIfPresent([Readable<Kept>].self, forKey: .room))?.compactMap(\.value)
        herPaused = try? c.decodeIfPresent(Bool.self, forKey: .herPaused)
        cards = (try? c.decodeIfPresent([Readable<Card>].self, forKey: .cards))?.compactMap(\.value)
        let copy = try decoder.container(keyedBy: SavedKey.self)
        if copy.contains(.saved), let known = try? copy.decodeIfPresent(Saved.self, forKey: .saved) {
            saved = .known(known)
        } else if copy.contains(.saved), (try? copy.decodeNil(forKey: .saved)) == true {
            saved = .known(nil)
        }
    }

    /// One item of a list, or nothing where it couldn't be read.
    private struct Readable<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }
}

/// Everything he wrote in one day's book, whole: each send carries all of it, so sending twice is safe.
struct BookAnswers: Codable, Equatable {
    let date: String
    var answers: [BookAnswer] = []

    var hasWords: Bool { answers.contains(where: \.hasWords) }

    /// Anything the server should have, his words or a choice he made on a page.
    var hasContent: Bool { answers.contains { $0.hasWords || !$0.extra.isEmpty } }

    subscript(card: String) -> BookAnswer? { answers.first { $0.card == card } }

    /// Changes a card's answer, adding it when there is none yet.
    mutating func change(_ card: String, _ change: (inout BookAnswer) -> Void) {
        let index = answers.firstIndex { $0.card == card } ?? {
            answers.append(BookAnswer(card: card))
            return answers.count - 1
        }()
        change(&answers[index])
    }

    /// The same words, whatever order the cards and lines are in.
    func isSame(as other: BookAnswers?) -> Bool {
        guard let other else { return false }
        func plain(_ day: BookAnswers) -> [BookAnswer] {
            day.answers.filter { $0.hasWords || !$0.extra.isEmpty }.map {
                var answer = $0
                answer.lines = (answer.lines ?? []).sorted { $0.id < $1.id }
                return answer
            }.sorted { $0.card < $1.card }
        }
        return plain(self) == plain(other)
    }
}

/// What he wrote on one page. Fields this build doesn't know are kept and sent back as they were.
struct BookAnswer: Codable, Equatable {
    let card: String
    var text = ""
    /// The question as he answered it: a day with no book built files by it.
    var question: String?
    /// The day's quick lines, on the `line` card.
    var lines: [BookLine]?
    var followUp: FollowUp?
    var extra: [String: JSONValue] = [:]

    /// What he said to the question that came after his answer.
    struct FollowUp: Codable, Equatable {
        var question: String?
        var text = ""
        var extra: [String: JSONValue] = [:]

        init(question: String? = nil, text: String = "") { (self.question, self.text) = (question, text) }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: BookKey.self)
            question = try c.decodeIfPresent(String.self, forKey: "question")
            text = try c.decodeIfPresent(String.self, forKey: "text") ?? ""
            extra = try c.unknown(besides: ["question", "text"])
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: BookKey.self)
            try c.encodeIfPresent(question, forKey: "question")
            try c.encode(text, forKey: "text")
            for (key, value) in extra { try c.encode(value, forKey: BookKey(key)) }
        }
    }

    var hasWords: Bool { !text.isBlank || followUp?.text.isBlank == false || lines?.contains { !$0.text.isBlank } == true }

    init(card: String, text: String = "", question: String? = nil, lines: [BookLine]? = nil) {
        (self.card, self.text, self.question, self.lines) = (card, text, question, lines)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BookKey.self)
        card = try c.decode(String.self, forKey: "card")
        text = try c.decodeIfPresent(String.self, forKey: "text") ?? ""
        question = try c.decodeIfPresent(String.self, forKey: "question")
        followUp = try c.decodeIfPresent(FollowUp.self, forKey: "followUp")
        extra = try c.unknown(besides: ["card", "text", "question", "lines", "followUp"])
        lines = try c.decodeIfPresent([BookLine].self, forKey: "lines").map { lines in
            if lines.contains(where: \.id.isEmpty) { (decoder.userInfo[.bookMadeIDs] as? BookMadeIDs)?.any = true }
            return BookLine.identified(lines)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: BookKey.self)
        try c.encode(card, forKey: "card")
        try c.encode(text, forKey: "text")
        try c.encodeIfPresent(question, forKey: "question")
        try c.encodeIfPresent(lines, forKey: "lines")
        try c.encodeIfPresent(followUp, forKey: "followUp")
        for (key, value) in extra { try c.encode(value, forKey: BookKey(key)) }
    }
}

/// What he wants of the theme his question is on, from the next morning. The Mac applies it as it files the day.
enum BookSteer: String {
    case stay
    case somethingElse = "else"
}

extension BookAnswer {
    var steer: BookSteer? {
        get { if case .string(let value)? = extra["steer"] { BookSteer(rawValue: value) } else { nil } }
        set { extra["steer"] = newValue.map { .string($0.rawValue) } }
    }
}

/// A quick line, with the minute he began it as `21:14`. Its id stays with it through every change.
struct BookLine: Codable, Equatable, Identifiable {
    private(set) var id: String
    let at: String
    var text: String
    var extra: [String: JSONValue] = [:]

    /// The question it answers, when it was an answer before another took its place.
    var question: String? {
        get { if case .string(let question)? = extra["question"] { question } else { nil } }
        set { extra["question"] = newValue.map(JSONValue.string) }
    }

    /// An answer that has to leave its place to another. It is the same line every time it is made.
    init(answer text: String, to question: String?, on card: String, of date: String, at: String) {
        self.init(id: Self.id(of: "\(date)|\(card)|\(question ?? "")|\(text)"), at: at, text: text)
        self.question = question
    }

    private static func id(of words: String) -> String {
        let b = Array(SHA256.hash(data: Data(words.utf8)))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])).uuidString
    }

    init(id: String = UUID().uuidString, at: String, text: String) { (self.id, self.at, self.text) = (id, at, text) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: BookKey.self)
        id = try c.decodeIfPresent(String.self, forKey: "id") ?? ""
        at = try c.decode(String.self, forKey: "at")
        text = try c.decode(String.self, forKey: "text")
        extra = try c.unknown(besides: ["id", "at", "text"])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: BookKey.self)
        try c.encode(id, forKey: "id")
        try c.encode(at, forKey: "at")
        try c.encode(text, forKey: "text")
        for (key, value) in extra { try c.encode(value, forKey: BookKey(key)) }
    }

    /// Gives lines written before they had ids one each, the same one every time they are read.
    static func identified(_ lines: [BookLine]) -> [BookLine] {
        var seen: [String: Int] = [:]
        return lines.map { line in
            guard line.id.isEmpty else { return line }
            var line = line
            let words = "\(line.at)|\(line.text)"
            seen[words, default: 0] += 1
            line.id = id(of: "\(words)|\(seen[words] ?? 1)")
            return line
        }
    }

    /// "9:14 PM", or as the phone writes the time.
    func time(locale: Locale = .current) -> String {
        let parts = at.split(separator: ":").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard parts.count == 2,
              let date = calendar.date(from: DateComponents(year: 2030, hour: parts[0], minute: parts[1])) else { return at }
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = .gmt
        return date.formatted(style.locale(locale))
    }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

/// Any field's name, so that ones this build doesn't know can be kept.
struct BookKey: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ name: String) { stringValue = name }
    init(stringValue: String) { self.stringValue = stringValue }
    init(stringLiteral value: String) { stringValue = value }
    init?(intValue: Int) { nil }
}

extension KeyedDecodingContainer where Key == BookKey {
    func unknown(besides known: Set<String>) throws -> [String: JSONValue] {
        try allKeys.filter { !known.contains($0.stringValue) }
            .reduce(into: [:]) { $0[$1.stringValue] = try decode(JSONValue.self, forKey: $1) }
    }
}

/// Says that reading gave a line its id, so the file is written again with it.
final class BookMadeIDs { var any = false }

extension CodingUserInfoKey { static let bookMadeIDs = CodingUserInfoKey(rawValue: "bookMadeIDs")! }
