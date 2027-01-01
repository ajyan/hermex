#if DEBUG
import Foundation

/// A made-up day for looking at the book, from launch arguments (DEVELOPMENT.md § Launch arguments):
/// `--book-day <season>:<sky>` with `--book-now <hour>` and `--book-hour <hour>`. It asks for no location,
/// calls no weather service and saves nothing. Its words and lanterns are made up too (`--book-page`,
/// `--book-state`), unless `--book-live` leaves those to the server signed in to.
@MainActor
struct BookSample {
    let weather: BookWeatherModel
    /// Nil with `--book-live`.
    let model: BookModel?
    let time: () -> Date
    /// An hour other than now to hold the page on.
    let startingHour: Double?
    /// How many pages to turn once the book is open (`--book-turn`), as a finger would. Below zero turns back.
    let turns: Int
    /// How often to do so, there and back by turns (`--book-rounds`).
    let rounds: Int
    /// Holds the first of those turns on its way (`--book-hold`), 0 to 1.
    let heldTurn: Double?
    /// Holds each page's entrance at a share of its time (`--book-entrance`), 0 to 1.
    let entrance: Double?
    /// The page to open on, where the day itself wouldn't (`question`, `us` and `letter`).
    let page: BookPageKind?
    /// Her room is open (`--book-room`), with one of its letters, by its place in the list, or the box (`--book-read`).
    let opensRoom: Bool
    private let read: String?

    func shown(in room: BookRoom) -> BookRoomView.Shown? {
        if read == "box" { return .box }
        let letters = room.placed.map(\.letter) + room.box
        return read.flatMap(Int.init).flatMap { letters.indices.contains($0) ? letters[$0].date : nil }.map { .letter($0) }
    }

    static let launch = BookSample(arguments: ProcessInfo.processInfo.arguments)

    init?(arguments: [String]) {
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        guard let day = value("--book-day")?.split(separator: ":").map(String.init), day.count == 2,
              let season = Season(rawValue: day[0]) else { return nil }
        let sky = day[1]
        let hour = value("--book-now").flatMap(Double.init) ?? 7.4
        let calendar = Calendar(identifier: .gregorian)
        var date = DateComponents(year: 2030, hour: Int(hour), minute: Int((hour * 60).rounded()) % 60)
        (date.month, date.day) = season.date
        guard let now = calendar.date(from: date) else { return nil }

        let source = Source(season: season, sky: sky, now: now)
        time = { now }
        startingHour = value("--book-hour").flatMap(Double.init)
        turns = value("--book-turn").flatMap(Int.init) ?? 0
        rounds = max(1, value("--book-rounds").flatMap(Int.init) ?? 1)
        heldTurn = value("--book-hold").flatMap(Double.init)
        entrance = value("--book-entrance").flatMap(Double.init)
        page = value("--book-page").flatMap(BookPageKind.init).flatMap {
            [.question, .us, .letter].contains($0) || ["morning", "hard"].contains(value("--book-state")) ? $0 : nil
        }
        opensRoom = arguments.contains("--book-room")
        read = value("--book-read")
        let suite = "book-sample", defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        weather = BookWeatherModel(
            server: URL(filePath: "/sample"), forecaster: source, location: source, defaults: defaults, now: { now }
        )
        model = arguments.contains("--book-live") ? nil : Self.model(
            page: value("--book-page").flatMap(BookPageKind.init) ?? .opening, state: value("--book-state") ?? "",
            letters: value("--book-letters").flatMap(Int.init) ?? 0, quotes: value("--book-quotes").flatMap(Int.init) ?? 0,
            settings: BookSettings(defaults: defaults), now: now
        )
    }

    /// The days before this one, a lantern each (`--book-lanterns <count>`).
    private static let lanterns = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--book-lanterns").flatMap { arguments.dropFirst($0 + 1).first }.flatMap(Int.init) ?? 29
    }()

    /// The one subject of all the letters (`--book-topic <topic>`).
    private static let topic = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--book-topic").flatMap { arguments.dropFirst($0 + 1).first }
    }()

    /// A book with some days before this one, open on `page`. State: `waiting` or `lit` has words saved, `writing`
    /// a line half said, `yesterday` one half said the night before. Otherwise nothing is saved yet. On `question`
    /// also `asking` (a follow-up is on its way), `follow` (it is there), `rest` (answered), `else` (at rest, with
    /// another theme chosen), `plain` (at rest, with no theme) and `another` (the other question, asked for).
    /// `morning` has every page answered, and `hard` is that on a hard morning.
    private static func model(page: BookPageKind, state: String, letters: Int, quotes: Int, settings: BookSettings, now: Date) -> BookModel {
        let server = URL(filePath: "/sample")
        let store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: "book-sample"))
        try? FileManager.default.removeItem(at: store.root)
        settings.setOneLine(page == .oneLine, for: server)
        let model = BookModel(server: server, client: Server(isAway: state == "waiting"), store: store, settings: settings, now: { now })
        if [.question, .us, .letter].contains(page) || ["morning", "hard"].contains(state) {
            openMorning(model, page: page, state: state, letters: letters, quotes: quotes, store: store, server: server)
            return model
        }
        store.save(BookToday(date: "2030-01-01", lanterns: lanterns), for: server)
        if state == "waiting" || state == "lit" || page == .close && ["writing", "yesterday"].contains(state) {
            let kept = try? store.change(model.date, for: server) {
                $0.change("line") {
                    if page == .oneLine { $0.text = "We walked to the pond before anyone else was up." }
                    if page == .close { $0.lines = [BookLine(at: "12:40", text: "The bakery had one loaf left and gave it to us.")] }
                }
            }
            if state != "waiting", let kept { store.confirm(kept.answers, as: BookRevision(), isFiled: true, for: server) }
        }
        if page == .close { store.markReachedClose(model.date, for: server) }
        if state == "yesterday" {
            let yesterday = BookStore.dayBefore(model.date)
            try? store.save(
                BookStore.Draft(text: "The bakery had one loaf left and", date: yesterday, at: "23:50", original: page == .close ? nil : ""),
                on: page, for: server
            )
        }
        model.open()
        if state == "writing" {
            if page == .close { model.write(on: .close) }
            model.draft(on: page)?.text = "The bakery had one loaf left and"
        }
        return model
    }

    /// The question's page and the one about the two of them, on a day whose book has both.
    private static func openMorning(
        _ model: BookModel, page: BookPageKind, state: String, letters: Int, quotes: Int, store: BookStore, server: URL
    ) {
        var book = BookToday(date: model.date, lanterns: lanterns)
        // Some days in, staying with it is offered too.
        if state != "plain" { book.theme = .init(title: "Room to try", day: state == "else" ? 5 : 2) }
        var question = BookToday.Card(id: "question"), us = BookToday.Card(id: "us")
        question.lead = "Yesterday you wrote, “I gave the new cook the whole kitchen and went for a walk.”"
        question.said = [.init(date: nil, quote: "I gave the new cook the whole kitchen and went for a walk.")]
        (question.question, question.altQuestions) = ("When did someone give you room?", ["What did the walk feel like?"])
        if quotes > 0 { Self.quote(quotes, in: &question) }
        question.followUp = "What will you hand over this week, and to whom?"
        (us.title, us.question) = ("Small things", "What did you two laugh about yesterday?")
        var letter = BookToday.Card(id: "letter")
        (letter.question, letter.ref) = ("What do you want her to know about being trusted?", .init(topic: "advice"))
        if state == "hard" { (question.why, letter.offerRest) = ("hard", true) }
        book.cards = [question, us, letter]
        book.room = (0..<letters).map { Self.letter($0, topic: topic) }
        store.save(book, for: server)
        let words = page == .letter ? "Someone once handed me his keys and trusted me. I want to hand you yours, a little before you feel ready."
            : page == .us ? "We built the shelf from the worst instructions ever printed, and it stands."
            : "My uncle, the summer I was sixteen. He gave me the keys to his shop and never once checked on me."
        if state == "yesterday" {
            try? store.save(
                BookStore.Draft(text: "The bakery had one loaf left and", date: BookStore.dayBefore(model.date), at: "23:50", original: "", question: "What was worth waiting for?"),
                on: page, for: server
            )
        } else if ["morning", "hard"].contains(state) {
            // Everything is answered, so each page has what its entrance is about.
            let kept = try? store.change(model.date, for: server) {
                $0.change("question") { $0.text = "My uncle, the summer I was sixteen. He gave me the keys to his shop." }
                $0.change("us") { $0.text = "We built the shelf from the worst instructions ever printed, and it stands." }
                $0.change("letter") { $0.text = "Someone once handed me his keys and trusted me. I want to hand you yours." }
            }
            if let kept { store.confirm(kept.answers, as: BookRevision(), isFiled: true, for: server) }
        } else if !["", "another", "writing", "asking", "arriving"].contains(state) {
            let isResting = page == .question && ["rest", "else", "plain", "waiting"].contains(state)
            let kept = try? store.change(model.date, for: server) {
                $0.change(page.card ?? "") {
                    $0.text = words
                    if isResting { $0.followUp = .init(question: question.followUp, text: "The Friday bread, to the new cook. I’ll be out of the kitchen by six.") }
                    if state == "chosen" { $0.opens = .age(18) }
                    if state == "else" { $0.steer = .somethingElse }
                }
            }
            if page == .question { _ = try? store.setFollowUp(question.followUp, on: model.date, for: server) }
            if state != "waiting", let kept { store.confirm(kept.answers, as: BookRevision(), isFiled: true, for: server) }
        }
        model.open()
        if state == "another" { model.askAnother() }
        guard ["writing", "asking", "arriving"].contains(state), let draft = model.draft(on: page) else { return }
        draft.text = state != "writing" ? words : String(words.prefix(48))
        if state != "writing" { Task { await model.finish(draft) } }
    }

    /// Has the question start from up to three of his lines (`--book-quotes`). Three are as long as they come.
    private static func quote(_ count: Int, in card: inout BookToday.Card) {
        let lines = [
            ("October 22, 2029", false, "The new cook burned the first two trays and I said nothing, and by Friday the bread was better than anything I ever made in that kitchen."),
            ("December 3", true, "When you learn to ride the green bicycle I will want to hold the seat the whole way, and I hope somebody tells me to let go."),
            ("January 9", false, "I gave the new cook the whole kitchen and went for a long walk, and not one person called to ask me where anything was kept."),
        ].suffix(count)
        card.lead = lines.map { "\($0.0)\($0.1 ? ", to your daughter" : ""), you wrote, “\($0.2)”" }.joined(separator: " ")
        card.said = lines.map { .init(date: nil, quote: $0.2) }
        card.quotes = .init(lines.map { .init(when: $0.0, toHer: $0.1 ? true : nil, text: $0.2) })
        let other = "What did you learn from someone who let you get it wrong?", line = "My uncle watched me cut the shelf too short and only handed me another board."
        let whole = "November 6, you wrote, “\(line)” \(other)"
        card.altQuestions = [whole]
        card.alts = .init([.init(text: whole, question: other, quotes: .init([.init(when: "November 6", text: line)]))])
        card.question = count == 1 ? "What do you do with your hands when someone else is in charge?"
            : "The next time someone slower than you is learning something you love, what will you do with your hands while you wait for them to finish it?"
    }

    /// The invented letters, newest first: a day, a topic, and when it opens.
    private static func letter(_ index: Int, topic only: String?) -> BookToday.Kept {
        let topics = [
            ("mom", "Your mother"), ("world", "The world"), ("story", "A story"), ("love", "Love"), ("thinking", "Thinking"),
            ("advice", "Advice"), ("parenting", "Being your dad"), ("story", "A story"),
        ]
        let opens: [BookOpening?] = [.age(12), nil, .moment(.leavesHome), .moment(.marries)]
        let topic = topics.first { $0.0 == only } ?? topics[index % topics.count], start = Date(timeIntervalSince1970: 1_890_000_000)
        let day = start.addingTimeInterval(-Double(index) * 3 * 86400).formatted(.iso8601.year().month().day())
        return .init(date: day, topic: topic.0, title: topic.1, opens: opens[index % opens.count])
    }

    /// Says the words, then turns the pages, each once the one before has arrived.
    static func play(model: BookModel, turner: BookTurner) async {
        await speak(into: model)
        guard let launch, launch.turns != 0 else { return }
        let count = abs(launch.turns)
        for turn in 0..<count * launch.rounds {
            guard (try? await Task.sleep(for: .seconds(launch.heldTurn == nil ? 3 : 2))) != nil else { return }
            let step = (turn / count).isMultiple(of: 2) ? launch.turns.signum() : -launch.turns.signum()
            guard let progress = launch.heldTurn else {
                turner.turn(step)
                continue
            }
            turner.dragBegan(0, toward: step)
            turner.pager.follow(progress)
            return
        }
    }

    /// Says words on launch, as Done would save them: `--book-line <words>` is the one line, `--book-quick <words>`
    /// a quick line, and `--book-draft <words>` a quick line not finished. `--book-rest` lets her letter be, as Not today does,
    /// and `--book-write` opens it, as Write to her does.
    static func speak(into model: BookModel, arguments: [String] = ProcessInfo.processInfo.arguments) async {
        guard !hasSpoken else { return }
        hasSpoken = true
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if arguments.contains("--book-rest") { model.restLetter() }
        if arguments.contains("--book-write") { model.openLetter() }
        if let words = value("--book-draft") {
            model.write(on: .close)
            model.draft(on: .close)?.text = words
        }
        if let words = value("--book-line") { await model.finish(.oneLine, text: words) }
        if let words = value("--book-quick") { await model.addLine(words) }
    }

    private static var hasSpoken = false

    /// A server that has every day, or can't be reached.
    private struct Server: BookServing {
        let isAway: Bool

        func bookToday(date: String) async throws -> BookToday { throw APIError.network(underlying: URLError(.cannotConnectToHost)) }
        func fileBook(_ answers: BookAnswers, base: String?) async throws -> BookRevision {
            if isAway { throw APIError.network(underlying: URLError(.cannotConnectToHost)) }
            return BookRevision()
        }
        func setBookOn(_ isOn: Bool) async throws {}
        func bookLetter(date: String) async throws -> BookLetter {
            if isAway { throw APIError.network(underlying: URLError(.cannotConnectToHost)) }
            return BookLetter(
                date: date, question: "What is a small thing you'd like her to notice?",
                text: "Look at the kitchen light around five in winter. It comes in low and turns the kettle gold.\n\nIt lasts about ten minutes. Put down whatever you're holding."
            )
        }
        func setLetterOpening(date: String, opens: BookOpening?) async throws -> BookRevision { BookRevision() }
        func setHerPaused(_ isPaused: Bool) async throws {}
        func bookFollowUp(date: String, question: String, answer: String) async throws -> BookFollowUp {
            // It never comes, so the page waits its whole 12 seconds.
            try await Task.sleep(for: .seconds(60))
            throw APIError.network(underlying: URLError(.timedOut))
        }
    }

    private enum Season: String {
        case winter, spring, summer, autumn

        var date: (Int, Int) {
            switch self {
            case .winter: (1, 14)
            case .spring: (4, 14)
            case .summer: (7, 21)
            case .autumn: (10, 20)
            }
        }

        var sun: (rise: Double, set: Double) {
            switch self {
            case .winter: (7.3, 16.6)
            case .spring: (6.3, 19.6)
            case .summer: (5.6, 20.4)
            case .autumn: (7.1, 18.1)
            }
        }

        /// Hour, °F, then the sky. The same days as the approved pages.
        var day: [(hour: Double, fahrenheit: Double, air: BookAir)] {
            switch self {
            case .winter:
                [(0, 27, BookAir(cloud: 0.25)), (6, 29, BookAir(cloud: 0.25)), (10, 33, BookAir(cloud: 0.45)),
                 (14, 34, BookAir(cloud: 0.9)), (15, 32, BookAir(cloud: 1, snow: 0.5)),
                 (19, 30, BookAir(cloud: 1, snow: 1)), (23, 28, BookAir(cloud: 0.7, snow: 0.3))]
            case .spring:
                [(0, 46, BookAir(cloud: 0.4)), (6, 48, BookAir(cloud: 0.4, fog: 0.5)), (9, 54, BookAir(cloud: 0.15)),
                 (13, 63, BookAir(cloud: 0.4)), (15, 60, BookAir(cloud: 0.95, rain: 0.75)),
                 (17, 58, BookAir(cloud: 0.6)), (19, 57, BookAir(cloud: 0.25)), (23, 51, BookAir(cloud: 0.1))]
            case .summer:
                [(0, 70, BookAir()), (6, 71, BookAir(cloud: 0.1)), (12, 86, BookAir(cloud: 0.15)),
                 (16, 91, BookAir(cloud: 0.55)), (17, 82, BookAir(cloud: 1, rain: 0.95, wind: 0.5, storm: 1)),
                 (18, 78, BookAir(cloud: 0.7, rain: 0.2)), (20, 76, BookAir(cloud: 0.25)), (23, 73, BookAir())]
            case .autumn:
                [(0, 45, BookAir(cloud: 0.5)), (6, 46, BookAir(cloud: 0.6, fog: 0.9)),
                 (9, 51, BookAir(cloud: 0.4, fog: 0.3)), (13, 60, BookAir(cloud: 0.2, wind: 0.4)),
                 (16, 58, BookAir(cloud: 0.35, wind: 0.95)), (20, 52, BookAir(cloud: 0.2, wind: 0.4)),
                 (23, 48, BookAir(cloud: 0.1))]
            }
        }
    }

    private static func air(named sky: String) -> BookAir? {
        switch sky {
        case "clear", "bare": BookAir(cloud: 0.05)
        case "cloudy": BookAir(cloud: 0.85)
        case "rain": BookAir(cloud: 0.95, rain: 0.75)
        case "storm": BookAir(cloud: 1, rain: 1, wind: 0.5, storm: 1)
        case "snow": BookAir(cloud: 0.95, snow: 0.9)
        case "fog": BookAir(cloud: 0.5, fog: 1)
        case "windy": BookAir(cloud: 0.3, wind: 1)
        default: nil
        }
    }

    /// The place and the forecast at once. `ask` was never asked for the location, `none` was refused it, and
    /// `old` has a forecast from three hours ago.
    private final class Source: BookForecasting, PhoneLocating {
        let season: Season
        let sky: String
        let now: Date

        init(season: Season, sky: String, now: Date) {
            (self.season, self.sky, self.now) = (season, sky, now)
        }

        var permission: PhonePermission {
            switch sky {
            case "ask": .notAsked
            case "none": .denied
            default: .allowed
            }
        }

        func requestAccess() async throws {}

        func current() async throws -> PhonePlace {
            PhonePlace(name: nil, latitude: 40, longitude: -100, accuracyMeters: 100, timeZoneID: TimeZone.current.identifier)
        }

        func attribution() async throws -> BookAttribution { .appleWeather }

        func today(at place: PhonePlace) async throws -> BookForecast {
            let start = Calendar.current.startOfDay(for: now), day = season.day
            let air = BookSample.air(named: sky)
            let isWetWinter = season == .winter && (sky == "rain" || sky == "storm")
            return BookForecast(
                hours: (0..<36).compactMap { hour in
                    let clock = Double(hour % 24)
                    guard let after = day.firstIndex(where: { $0.hour > clock }) ?? Optional(day.count - 1) else { return nil }
                    let a = day[max(0, after - 1)], b = day[after]
                    let share = b.hour > a.hour ? min(1, (clock - a.hour) / (b.hour - a.hour)) : 0
                    let fahrenheit = a.fahrenheit + (b.fahrenheit - a.fahrenheit) * share
                    return BookHour(
                        date: start + Double(hour) * 3600,
                        celsius: ((isWetWinter ? max(38, fahrenheit) : fahrenheit) - 32) / 1.8,
                        air: air ?? (clock >= b.hour ? b : a).air
                    )
                },
                sunrise: start + season.sun.rise * 3600,
                sunset: start + season.sun.set * 3600,
                fetchedAt: sky == "old" ? now - 3 * 3600 : now,
                timeZoneID: TimeZone.current.identifier,
                snowOnGround: season == .winter && !isWetWinter && sky != "bare"
            )
        }
    }
}
#endif
