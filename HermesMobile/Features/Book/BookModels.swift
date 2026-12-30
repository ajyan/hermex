import Foundation

/// `GET /api/book/today`: the day's book. Only `lanterns` has to be there; a page or a field this build doesn't
/// know never costs the rest.
struct BookToday: Codable, Equatable {
    /// The day this is about. The server leaves it out on a day with no book built.
    var date: String?
    /// Whether that day's book was built. The opening, the one line and the close need none.
    var ready: Bool?
    /// The Mac's own switch: whether its pages leave the morning deck.
    var on: Bool?
    /// Days before `date` with something saved in the book.
    var lanterns: Int
    /// Whether `date` itself has something saved.
    var lit: Bool?
    var theme: Theme?
    /// The letters in her room, newest first.
    var room: [Kept]?
    var cards: [Card]?

    struct Theme: Codable, Equatable {
        var slug, title: String?
        var day: Int?
        var done: Bool?
        /// The theme before it, on the first day of this one.
        var ended: String?
    }

    struct Kept: Codable, Equatable {
        var date, topic: String?
    }

    struct Card: Codable, Equatable {
        var id, type, kind, filesTo: String?
        var lead, question, followUp, why: String?
        var altQuestions: [String]?
        var said: [Said]?
        var ref: Ref?

        struct Said: Codable, Equatable {
            var date, quote: String?
        }

        struct Ref: Codable, Equatable {
            var topic, stage: String?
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
        cards = (try? c.decodeIfPresent([Readable<Card>].self, forKey: .cards))?.compactMap(\.value)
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

    subscript(card: String) -> BookAnswer? { answers.first { $0.card == card } }

    /// Changes a card's answer, adding it when there is none yet.
    mutating func change(_ card: String, _ change: (inout BookAnswer) -> Void) {
        let index = answers.firstIndex { $0.card == card } ?? {
            answers.append(BookAnswer(card: card))
            return answers.count - 1
        }()
        change(&answers[index])
    }
}

/// What he wrote on one page.
struct BookAnswer: Codable, Equatable {
    let card: String
    var text = ""
    /// The question as he answered it: a day with no book built files by it.
    var question: String?
    /// The day's quick lines, on the `line` card.
    var lines: [BookLine]?

    var hasWords: Bool { !text.isBlank || lines?.contains { !$0.text.isBlank } == true }
}

/// A quick line, with the minute he added it as `21:14`.
struct BookLine: Codable, Equatable, Identifiable {
    let id: UUID
    let at: String
    var text: String

    init(at: String, text: String) { (id, self.at, self.text) = (UUID(), at, text) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID()
        at = try c.decode(String.self, forKey: .at)
        text = try c.decode(String.self, forKey: .text)
    }

    /// `id` tells two alike apart on screen. It is never written down or sent.
    private enum CodingKeys: String, CodingKey { case at, text }

    static func == (a: Self, b: Self) -> Bool { a.at == b.at && a.text == b.text }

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
