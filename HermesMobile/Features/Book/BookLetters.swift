import Foundation

/// When she may open a letter. Nil anywhere means he decides later.
enum BookOpening: Codable, Hashable {
    case age(Int)
    case moment(Moment)

    enum Moment: String, CaseIterable {
        case leavesHome = "leaves_home", marries, hasAChild = "has_a_child"
    }

    static let ages = 1...30
    /// The age offered first.
    static let firstAge = 18

    /// Nil for no choice, and for one this build can't read.
    init?(_ value: JSONValue?) {
        guard case .object(let fields)? = value, case .string(let kind)? = fields["kind"] else { return nil }
        switch (kind, fields["value"]) {
        case ("age", .number(let age)?):
            guard let age = Int(exactly: age), Self.ages.contains(age) else { return nil }
            self = .age(age)
        case ("moment", .string(let name)?):
            guard let moment = Moment(rawValue: name) else { return nil }
            self = .moment(moment)
        default: return nil
        }
    }

    var value: JSONValue {
        switch self {
        case .age(let age): .object(["kind": .string("age"), "value": .number(Double(age))])
        case .moment(let moment): .object(["kind": .string("moment"), "value": .string(moment.rawValue)])
        }
    }

    init(from decoder: Decoder) throws {
        guard let opening = Self(try JSONValue(from: decoder)) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No opening this build knows"))
        }
        self = opening
    }

    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }

    var words: String {
        switch self {
        case .age(let age): "When she turns \(age)"
        case .moment(.leavesHome): "When she leaves home"
        case .moment(.marries): "When she marries"
        case .moment(.hasAChild): "When she has a child"
        }
    }

    static func words(_ opening: BookOpening?) -> String { opening?.words ?? "You’ll decide later" }
}

extension BookAnswer {
    /// When she may open this letter.
    var opens: BookOpening? {
        get { BookOpening(extra["opens"]) }
        set { extra["opens"] = newValue?.value }
    }
}

/// `GET /api/book/letter`: one letter, whole. It is never written to the phone. Printing one leaves its words out.
struct BookLetter: Decodable, Equatable, CustomStringConvertible {
    var date, topic, title, question, text: String?
    var opens: BookOpening?

    var description: String { "BookLetter(\(date ?? "no date"))" }

    private enum CodingKeys: String, CodingKey { case date, topic, title, question, text, opens }

    init(
        date: String?, topic: String? = nil, title: String? = nil, question: String? = nil, text: String? = nil, opens: BookOpening? = nil
    ) {
        (self.date, self.topic, self.title) = (date, topic, title)
        (self.question, self.text, self.opens) = (question, text, opens)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        topic = try? c.decodeIfPresent(String.self, forKey: .topic)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        question = try? c.decodeIfPresent(String.self, forKey: .question)
        text = try c.decode(String.self, forKey: .text)
        opens = try? c.decodeIfPresent(BookOpening.self, forKey: .opens)
    }
}

/// What a letter leaves in her room, by its topic.
enum BookKeepsake: String, CaseIterable {
    case star, book, flower, globe, heart, moon

    /// A topic this build doesn't know leaves a book.
    init(topic: String?) {
        self = switch topic {
        case "advice", "parenting": .star
        case "mom": .flower
        case "world": .globe
        case "love": .heart
        case "thinking": .moon
        default: .book
        }
    }

    init(of letter: BookToday.Kept) { self.init(topic: letter.topic) }
}

extension BookToday.Kept {
    var name: String { title?.isBlank == false ? title! : "A letter" }

    /// "Your mother, November 5, 2029", for VoiceOver.
    func spoken(locale: Locale = .current) -> String { "\(name), \(BookLetterDay.words(date, locale: locale))" }
}

/// A letter's day in words: "November 5, 2029".
enum BookLetterDay {
    static func words(_ date: String?, locale: Locale = .current) -> String {
        guard let date, let day = try? Date(date, strategy: .iso8601.year().month().day()) else { return date ?? "" }
        var style = Date.FormatStyle.dateTime.month(.wide).day().year()
        style.timeZone = .gmt
        return day.formatted(style.locale(locale))
    }
}

/// Where the letters are in her room: the newest eight each in a place of its own, the older ones in the box.
struct BookRoom: Equatable {
    static let size = 8
    /// The most letters the Mac names. Any older are in Brain only.
    static let most = 60

    struct Placed: Equatable, Identifiable {
        /// Into `BookArt.RoomSpots.places`.
        let place: Int
        let letter: BookToday.Kept
        var id: String { letter.date ?? "" }
    }

    /// The places next to each one: along the window sill, the shelf and the board under it, and from one to the other.
    static let beside: [[Int]] = [[2, 5], [2, 3], [0, 1], [1], [5, 7], [4, 6, 0], [5, 7], [4, 6]]

    /// The newest first.
    let placed: [Placed]
    let box: [BookToday.Kept]
    /// Whether each letter's object is in its second color, by its day, for the room and the box. It is settled when the
    /// object comes and never changes.
    let colors: [String: Bool]
    /// The place of each letter that has one, by its day.
    var places: [String: Int] { Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0.place) }) }

    /// - Parameters:
    ///   - letters: newest first, one a day.
    ///   - places: where they were. An object stays there, and a new one takes the first free place that isn't beside another
    ///     of its kind, or the first free one if they all are.
    ///   - colors: which were in their second color. An object that comes with none of its kind in the room wears its
    ///     natural one. A later one wears the second only beside a twin in the natural color.
    init(letters: [BookToday.Kept], places: [String: Int], colors: [String: Bool] = [:]) {
        let shown = letters.prefix(Self.size)
        var taken: [String: Int] = [:], free = Set(0..<Self.size)
        for letter in shown {
            if let date = letter.date, let place = places[date], free.remove(place) != nil { taken[date] = place }
        }
        for letter in shown.reversed() {
            let kinds = Dictionary(uniqueKeysWithValues: shown.compactMap { other in other.date.flatMap { taken[$0] }.map { ($0, BookKeepsake(of: other)) } })
            let apart = free.filter { place in !Self.beside[place].contains { kinds[$0] == BookKeepsake(of: letter) } }
            guard let date = letter.date, taken[date] == nil, let place = apart.min() ?? free.min() else { continue }
            taken[date] = place
            free.remove(place)
        }
        let days = Set(letters.compactMap(\.date))
        var settled = colors.filter { days.contains($0.key) }
        for letter in shown.reversed() {
            guard let date = letter.date, settled[date] == nil, let place = taken[date] else { continue }
            let twins = shown.compactMap { other -> Bool? in
                guard let day = other.date, BookKeepsake(of: other) == BookKeepsake(of: letter), let near = taken[day], Self.beside[place].contains(near) else { return nil }
                return settled[day]
            }
            settled[date] = twins.filter { !$0 }.count > twins.filter { $0 }.count
        }
        self.colors = settled
        placed = shown.compactMap { letter in letter.date.flatMap { taken[$0] }.map { Placed(place: $0, letter: letter) } }
        box = Array(letters.dropFirst(Self.size))
    }

    /// The letter's object is in its second color, here and wherever else it is shown.
    func isSecond(_ letter: BookToday.Kept) -> Bool { letter.date.flatMap { colors[$0] } ?? false }
}

/// Her letters, and what he may do with them. Writing one is the same as on any other page.
extension BookModel {
    /// The letters in her room, newest first. A day's letters are one thing, as they are one file on the Mac. One he
    /// just wrote is there before the Mac has it, and one he took back is gone.
    var letters: [BookToday.Kept] {
        guard !isHerPaused else { return [] }
        let isTakenBack = day.confirmed?["letter"]?.hasWords == true && day.answers["letter"]?.hasWords != true
        var seen: Set<String> = [], letters: [BookToday.Kept] = []
        for letter in (book?.room ?? []) + ownLetters {
            guard let letterDate = letter.date, !(isTakenBack && letterDate == date), seen.insert(letterDate).inserted else { continue }
            var letter = letter
            letter.opens = opening(ofLetterOf: letterDate)
            letters.append(letter)
        }
        return letters.sorted { ($0.date ?? "") > ($1.date ?? "") }
    }

    var room: BookRoom { BookRoom(letters: letters, places: places, colors: colors) }

    /// Finds the letters only this phone has, and keeps each object's place and color.
    func settleRoom() {
        if !hasReadPlaces {
            hasReadPlaces = true
            places = store.places(for: server)
            colors = store.colors(for: server)
        }
        let today = isOpen ? day.answers : store.answers(for: server, date: date) ?? day.answers
        let days = store.unsent(for: server).filter { $0.date != date } + [today]
        let own = days.compactMap { answers -> BookToday.Kept? in
            guard let letter = answers["letter"], !letter.text.isBlank else { return nil }
            let card = book?.date == answers.date ? book?.cards?.first { $0.id == "letter" } : nil
            return .init(date: answers.date, topic: card?.ref?.topic, title: card?.title, opens: letter.opens)
        }
        if own != ownLetters { ownLetters = own }
        guard !isHerPaused, hasPages else { return }
        let settled = room
        if settled.places != places {
            places = settled.places
            store.save(places: places, for: server)
        }
        if settled.colors != colors {
            colors = settled.colors
            store.save(colors: colors, for: server)
        }
    }

    /// She may have letters older than the room and its box know. The Mac names no more than these, and doesn't say.
    var mayHaveOlderLetters: Bool { (book?.room?.count ?? 0) >= BookRoom.most }

    /// There is a room to open: the Mac has one, and nothing is paused.
    var hasRoom: Bool { !isHerPaused && book?.room != nil }

    /// A new object comes into her room, or did while this page was up. The mobile rests.
    var hasNewObject: Bool { arrivingLetter != nil || hasLandedObject }

    /// The new object has made its entrance.
    func letterArrived() {
        arrivingLetter = nil
        hasLandedObject = true
        // That was the page's entrance for the day.
        entered(.letter)
    }

    // MARK: When it opens

    /// When she may open the letter of `date`, the latest he chose first.
    /// - Parameter read: the letter as the Mac just gave it, for one too old to be in her room.
    func opening(ofLetterOf date: String, read: BookLetter? = nil) -> BookOpening? {
        if let choice = exchange.choice(for: date) { return choice.opens }
        if let own = ownLetters.first(where: { $0.date == date }) { return own.opens }
        if let there = book?.room?.first(where: { $0.date == date }) { return there.opens }
        return read?.opens
    }

    /// Chooses when she may open a letter, or nil to decide later. A letter still on its way to the Mac, and today's,
    /// take the choice along. For any other the choice goes alone.
    func choose(_ opening: BookOpening?, forLetterOf date: String) async {
        guard ownLetters.contains(where: { $0.date == date }) else {
            couldNotKeep = !exchange.keep(opening, for: date)
            if !couldNotKeep { await exchange.sendChoices() }
            return
        }
        if keep(on: date, { $0.change("letter") { $0.opens = opening } }) { await send() }
    }

    // MARK: Reading

    /// The words this phone has of a letter.
    func ownLetter(of date: String) -> BookLetter? {
        let answers = date == self.date && isOpen ? day.answers : store.answers(for: server, date: date)
        guard let letter = answers?["letter"], !letter.text.isBlank else { return nil }
        let kept = letters.first { $0.date == date }
        return BookLetter(
            date: date, topic: kept?.topic, title: kept?.title, question: letter.question, text: letter.text, opens: letter.opens
        )
    }

    /// One letter whole, from the Mac, or this phone's own words where the Mac can't give it or has older ones.
    func readLetter(of date: String) async throws -> BookLetter {
        let own = ownLetter(of: date)
        if let own, store.day(date, for: server)?.needsSending == true { return own }
        do {
            return try await client.bookLetter(date: date)
        } catch {
            guard let own else { throw error }
            return own
        }
    }

    // MARK: The pause

    /// Nothing in the app asks or shows anything about her.
    var isHerPaused: Bool { exchange.isHerPaused }

    /// The Mac has the same choice, so what it makes from here on follows it.
    var isHerPauseHeard: Bool { book?.herPaused == isHerPaused }

    /// Works on this phone at once, and reaches the Mac when it can. Nothing he wrote is touched.
    func pauseHer(_ isPaused: Bool) async {
        exchange.pauseHer(isPaused)
        settleRoom()
        offerFields()
        await exchange.sendHerPause()
    }
}
