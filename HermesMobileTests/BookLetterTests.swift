import XCTest
@testable import HermesMobile

/// The letter page, her room, when each letter opens, and the pause. Every letter here is made up.
@MainActor
final class BookLetterTests: XCTestCase {
    private let home = URL(string: "https://home.test")!
    private let away = URL(string: "https://away.test")!
    private let suite = "BookLetterTests"
    private let today = "2030-01-14"
    private var store: BookStore!
    private var settings: BookSettings!
    private var server: FakeServer!
    private var now = Date()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }()

    override func setUp() async throws {
        store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        settings = BookSettings(defaults: defaults)
        server = FakeServer()
        server.book = try book()
        now = calendar.date(from: DateComponents(year: 2030, month: 1, day: 14, hour: 7, minute: 20))!
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: store.root)
        settings.defaults.removePersistentDomain(forName: suite)
    }

    private func book(room: String = "[]", more: String = "") throws -> BookToday {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(BookToday.self, from: Data(#"""
            {"date": "\#(today)", "lanterns": 0, "room": \#(room), "her_paused": false,
             "cards": [{"id": "question", "question": "What waited?"}, {"id": "us", "question": "What made you laugh?"},
                       {"id": "letter", "title": "A letter", "question": "What is worth waiting for?", "why": "theme",
                        "ref": {"topic": "world"}}]\#(more)}
            """#.utf8))
    }

    private func launch(at url: URL? = nil) async -> BookModel {
        let model = open(at: url)
        await model.sync()
        return model
    }

    private func open(at url: URL? = nil) -> BookModel {
        let model = BookModel(
            server: url ?? home, client: server, store: store, settings: settings, calendar: calendar, now: { self.now },
            wait: { _ in throw CancellationError() }
        )
        model.open()
        return model
    }

    private func write(_ text: String, of model: BookModel, line: UInt = #line) async throws {
        if model.draft(on: .letter) == nil { model.write(on: .letter) }
        let draft = try XCTUnwrap(model.draft(on: .letter), line: line)
        draft.text = text
        await model.finish(draft)
    }

    private var filed: BookAnswer? { server.stored[today]?.answers.first { $0.card == "letter" } }

    private func letters(_ count: Int, from first: Int = 1) -> [BookToday.Kept] {
        (0..<count).reversed().map { .init(date: String(format: "2029-11-%02d", first + $0), topic: "story", title: "A story") }
    }

    // MARK: The page

    func testTheLetterComesAfterTheTwoOfThem() async throws {
        let model = await launch()
        XCTAssertEqual(model.pages, [.opening, .question, .us, .letter, .close])
        XCTAssertEqual(model.draft(on: .letter)?.question, "What is worth waiting for?")

        try await write("The first snow.", of: model)
        server.book.cards = nil
        await model.sync()
        XCTAssertTrue(model.pages.contains(.letter), "his words keep the page")
        XCTAssertEqual(filed?.question, "What is worth waiting for?")
        XCTAssertTrue(BookPageKind.letter.isPrivate, "covered in the app switcher, and never tidied by the Mac")
    }

    func testANewLetterIsInTheRoomAtOnceAndArrivesOnce() async throws {
        server.failure = nil
        let model = await launch()
        server.failure = FakeServer.offline
        try await write("The first snow.", of: model)
        XCTAssertEqual(model.letters.map(\.date), [today])
        XCTAssertEqual(model.letters.first.map(BookKeepsake.init(of:)), .globe)
        XCTAssertEqual(model.arrivingLetter, today)
        model.letterArrived()
        XCTAssertNil(model.arrivingLetter)

        model.write(on: .letter)
        try await write("The first snow, at night.", of: model)
        XCTAssertNil(model.arrivingLetter, "an edit is not a new letter")
        XCTAssertEqual(model.letters.count, 1)
    }

    func testASecondLetterOfADayLeavesItsObjectWhereItIs() async throws {
        server.book.room = [.init(date: today, topic: "mom", title: "Your mother")]
        let model = await launch()
        try await write("The first snow.", of: model)
        XCTAssertNil(model.arrivingLetter, "the day's object is already there")
        XCTAssertEqual(model.room.placed.map(\.id), [today])
    }

    func testTodaysLetterIsOneThingOnceTheMacHasIt() async throws {
        server.book.room = letters(2)
        let model = await launch()
        try await write("The first snow.", of: model)
        server.book.room = [.init(date: today, topic: "world", title: "The world")] + letters(2)
        await model.sync()
        XCTAssertEqual(model.letters.map(\.date), [today, "2029-11-02", "2029-11-01"])
    }

    func testTakingTheLetterBackTakesItsObjectAndItsChoice() async throws {
        let model = await launch()
        try await write("The first snow.", of: model)
        await model.choose(.moment(.marries), forLetterOf: today)
        await model.takeBack(.letter)
        XCTAssertTrue(model.letters.isEmpty)
        XCTAssertEqual(filed?.text, "")
        XCTAssertNil(filed?.opens)
    }

    func testTwoLettersOfOneDayAreOneThing() async throws {
        // The Mac keeps a day's letters in one file, so the room has one entry for both.
        server.book.room = [.init(date: today, topic: "mom", title: "Your mother")]
        let model = await launch()
        try await write("The first snow.", of: model)
        XCTAssertEqual(model.letters.map(\.date), [today])
        XCTAssertEqual(model.room.placed.count, 1)

        server.letters[today] = BookLetter(date: today, topic: "mom", title: "Your mother", question: "Who?", text: "Both letters.")
        let read = try await model.readLetter(of: today)
        XCTAssertEqual(read.text, "Both letters.", "the Mac's copy has both")
    }

    // MARK: When it opens

    func testAnOpeningReadsAndWritesTheServersShape() throws {
        let cases: [(String, BookOpening?)] = [
            (#"{"kind":"age","value":18}"#, .age(18)), (#"{"kind":"moment","value":"leaves_home"}"#, .moment(.leavesHome)),
            (#"{"kind":"moment","value":"marries"}"#, .moment(.marries)),
            (#"{"kind":"moment","value":"has_a_child"}"#, .moment(.hasAChild)),
            (#"{"kind":"age","value":31}"#, nil), (#"{"kind":"age","value":0}"#, nil), (#"{"kind":"age","value":1.5}"#, nil),
            (#"{"kind":"season","value":"spring"}"#, nil), ("null", nil),
        ]
        for (json, opening) in cases {
            let value = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
            XCTAssertEqual(BookOpening(value), opening, json)
            let room = try JSONDecoder().decode(BookToday.Kept.self, from: Data(#"{"date": "2029-11-01", "opens": \#(json)}"#.utf8))
            XCTAssertEqual(room, BookToday.Kept(date: "2029-11-01", opens: opening), "a choice this build can't read costs nothing else")
            guard let opening else { continue }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            XCTAssertEqual(String(decoding: try encoder.encode(opening), as: UTF8.self), json)
        }
        XCTAssertEqual(BookOpening.age(18).words, "When she turns 18")
        XCTAssertEqual(BookOpening.words(nil), "You'll decide later")
    }

    func testTodaysChoiceTravelsWithTheDayAndSurvivesAnEdit() async throws {
        let model = await launch()
        try await write("The first snow.", of: model)
        XCTAssertNil(model.opening(ofLetterOf: today), "he never has to choose")
        await model.choose(.age(18), forLetterOf: today)
        XCTAssertEqual(filed?.opens, .age(18))
        XCTAssertTrue(server.openings.isEmpty, "today's goes with the day itself")

        model.write(on: .letter)
        try await write("The first snow, at night.", of: model)
        XCTAssertEqual(filed?.text, "The first snow, at night.")
        XCTAssertEqual(filed?.opens, .age(18))
        await model.choose(nil, forLetterOf: today)
        XCTAssertNil(filed?.opens)
        XCTAssertEqual(filed?.text, "The first snow, at night.")
    }

    func testTodaysChoiceMadeOfflineGoesLater() async throws {
        let model = await launch()
        try await write("The first snow.", of: model)
        server.failure = FakeServer.offline
        await model.choose(.moment(.leavesHome), forLetterOf: today)
        XCTAssertEqual(model.opening(ofLetterOf: today), .moment(.leavesHome))
        server.failure = nil
        _ = await launch()
        XCTAssertEqual(filed?.opens, .moment(.leavesHome))
    }

    func testAnOlderLettersChoiceWaitsAcrossARelaunch() async throws {
        server.book.room = letters(2)
        var model = await launch()
        XCTAssertNil(model.opening(ofLetterOf: "2029-11-01"), "an old letter is undecided")
        server.failure = FakeServer.offline
        await model.choose(.age(21), forLetterOf: "2029-11-01")
        await model.choose(.age(22), forLetterOf: "2029-11-01")
        XCTAssertEqual(model.opening(ofLetterOf: "2029-11-01"), .age(22))
        XCTAssertNil(store.day("2029-11-01", for: home), "no day is made up for it")

        model = open()
        XCTAssertEqual(model.opening(ofLetterOf: "2029-11-01"), .age(22))
        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.openings.map(\.date), ["2029-11-01"])
        XCTAssertEqual(server.openings.map(\.opens), [.age(22)])
        XCTAssertEqual(model.opening(ofLetterOf: "2029-11-01"), .age(22))
        await model.sync()
        XCTAssertEqual(server.openings.count, 1, "sent once")
    }

    func testAChoiceThePhoneCannotKeepSaysSoAndChangesNothing() async throws {
        server.book.room = letters(1)
        let model = await launch()
        await model.choose(.age(9), forLetterOf: "2029-11-01")
        XCTAssertFalse(model.couldNotKeep)
        let folder = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil).first)
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        await model.choose(.age(30), forLetterOf: "2029-11-01")
        XCTAssertTrue(model.couldNotKeep)
        XCTAssertEqual(model.opening(ofLetterOf: "2029-11-01"), .age(9))
        XCTAssertEqual(server.openings.map(\.opens), [.age(9)])
    }

    /// The note about the disk is the disk's alone: a send that ends later has no say in it.
    func testASlowSendNeverHidesANewerFailedWrite() async throws {
        server.book.room = letters(1)
        let model = await launch()
        let folder = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil).first)
        server.onOpening = {
            try? FileManager.default.removeItem(at: folder)
            try? Data().write(to: folder)
            XCTAssertFalse(model.keep(on: self.today) { $0.change("us") { $0.text = "Tea." } })
        }
        await model.choose(.age(9), forLetterOf: "2029-11-01")
        XCTAssertEqual(server.openings.count, 1)
        XCTAssertTrue(model.couldNotKeep)
    }

    func testAChoiceChangedWhileItIsSentGoesAgain() async throws {
        server.book.room = letters(1)
        let model = await launch()
        server.onOpening = { [server] in
            server?.onOpening = nil
            await model.choose(nil, forLetterOf: "2029-11-01")
        }
        await model.choose(.age(9), forLetterOf: "2029-11-01")
        XCTAssertEqual(server.openings.map(\.opens), [.age(9), nil])
        XCTAssertNil(model.opening(ofLetterOf: "2029-11-01"))
    }

    func testARefusedChoiceStaysAndOneForNoLetterGoes() async throws {
        server.book.room = letters(2)
        let model = await launch()
        server.openingFailures = ["2029-11-01": APIError.http(statusCode: 500, body: nil), "2029-11-02": APIError.http(statusCode: 404, body: nil)]
        await model.choose(.age(9), forLetterOf: "2029-11-01")
        await model.choose(.age(9), forLetterOf: "2029-11-02")
        XCTAssertEqual(store.openings(for: home).keys.sorted(), ["2029-11-01"])
        server.openingFailures = [:]
        await model.sync()
        XCTAssertEqual(server.openings.map(\.date), ["2029-11-01"])
        XCTAssertTrue(store.openings(for: home).isEmpty)
    }

    /// The Mac renames a held day when its letter's choice changes. The day's words come with the new name, so one
    /// another phone wrote is neither hidden nor a reason to refuse the next filing.
    func testAChoiceOnAHeldDayTakesItsNewRevisionWithItsWords() async throws {
        var model = await launch()
        try await write("The first snow.", of: model)
        now += 86400
        server.book.date = "2030-01-15"
        server.book.room = [.init(date: today, topic: "world", title: "The world")]
        model = await launch()
        let before = try XCTUnwrap(store.day(today, for: home)?.rev)
        server.has(server.stored[today]!.answers + [BookAnswer(card: "us", text: "Tea.")], on: today)
        await model.choose(.moment(.marries), forLetterOf: today)

        let day = try XCTUnwrap(store.day(today, for: home))
        XCTAssertNotEqual(day.rev, before)
        XCTAssertEqual(day.rev, server.stored[today]?.rev)
        XCTAssertEqual(day.epoch, server.stored[today]?.epoch)
        XCTAssertEqual(day.answers["letter"]?.opens, .moment(.marries))
        XCTAssertEqual(day.answers["us"]?.text, "Tea.")
        XCTAssertFalse(day.needsSending)
        XCTAssertEqual(server.filed.count, 1, "nothing is filed again")
    }

    /// The day read back after a choice may be from before words sent meanwhile. Taking it would undo them.
    func testAnOldReadBackNeverUndoesNewerWords() async throws {
        var model = await launch()
        try await write("The first snow.", of: model)
        now += 86400
        server.book.date = "2030-01-15"
        server.book.room = [.init(date: today, topic: "world", title: "The world")]
        model = await launch()
        let reading = expectation(description: "the read back has its answer")
        server.holdRead = { reading.fulfill() }
        let choosing = Task { await model.choose(.moment(.marries), forLetterOf: today) }
        await fulfillment(of: [reading])
        server.holdRead = nil
        XCTAssertTrue(model.keep(on: today) { $0.change("us") { $0.text = "Tea, then." } })
        await model.send()
        server.letGoOfReads()
        await choosing.value

        let day = try XCTUnwrap(store.day(today, for: home))
        XCTAssertEqual(day.answers["us"]?.text, "Tea, then.")
        XCTAssertEqual(day.answers["letter"]?.opens, .moment(.marries))
        XCTAssertEqual(day.rev, server.stored[today]?.rev)
        XCTAssertFalse(day.needsSending)
        await model.sync()
        XCTAssertEqual(server.words(on: today).sorted(), ["Tea, then.", "The first snow."])
    }

    func testAChoiceOnAnOlderLetterNotYetSentGoesWithItsDay() async throws {
        var model = await launch()
        server.failure = FakeServer.offline
        try await write("The first snow.", of: model)
        now += 86400
        model = await launch()
        XCTAssertEqual(model.letters.map(\.date), [today], "it is still in the room")
        await model.choose(.age(12), forLetterOf: today)
        XCTAssertEqual(model.opening(ofLetterOf: today), .age(12))
        server.failure = nil
        await model.sync()
        XCTAssertEqual(filed?.opens, .age(12))
        XCTAssertTrue(server.openings.isEmpty)
    }

    func testTheLetterRoutesCarryOnlyWhatTheyNeed() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = APIClient(baseURL: home, session: URLSession(configuration: configuration))
        nonisolated(unsafe) var sent: [(String, String, NSDictionary)] = []
        nonisolated(unsafe) var reply = ""
        MockURLProtocol.requestHandler = { request in
            let body = request.httpBody ?? request.httpBodyStream.map(BookStoreTests.data) ?? Data("{}".utf8)
            let path = request.url!.path + (request.url!.query.map { "?\($0)" } ?? "")
            sent.append((request.httpMethod ?? "", path, try JSONSerialization.jsonObject(with: body) as? NSDictionary ?? [:]))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(reply.utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }

        reply = #"{"date": "2029-11-01", "topic": "mom", "title": "Your mother", "question": "Who?", "text": "She sings.", "opens": {"kind": "age", "value": 7}, "new": 1}"#
        let letter = try await client.bookLetter(date: "2029-11-01")
        XCTAssertEqual(letter, BookLetter(date: "2029-11-01", topic: "mom", title: "Your mother", question: "Who?", text: "She sings.", opens: .age(7)))
        reply = #"{"ok": true, "rev": "r2", "epoch": "e1"}"#
        let revision = try await client.setLetterOpening(date: "2029-11-01", opens: .age(18))
        XCTAssertEqual(revision, BookRevision(rev: "r2", epoch: "e1"))
        _ = try await client.setLetterOpening(date: "2029-11-01", opens: nil)
        reply = #"{"her_paused": true}"#
        try await client.setHerPaused(true)

        XCTAssertEqual(sent.map(\.0), ["GET", "POST", "POST", "POST"])
        XCTAssertEqual(sent.map(\.1), [
            "/api/book/letter?date=2029-11-01", "/api/book/letter-opening", "/api/book/letter-opening", "/api/book/settings",
        ])
        XCTAssertEqual(sent[1].2, ["date": "2029-11-01", "opens": ["kind": "age", "value": 18]])
        XCTAssertEqual(sent[2].2, ["date": "2029-11-01", "opens": NSNull()])
        XCTAssertEqual(sent[3].2, ["her_paused": true])
    }

    // MARK: Her room

    func testTheNinthObjectGoesInTheBox() {
        let nine = letters(9), room = BookRoom(letters: nine, places: [:])
        XCTAssertEqual(room.placed.map(\.letter.date).sorted { $0! < $1! }, nine.prefix(8).map(\.date).reversed())
        XCTAssertEqual(room.box.map(\.date), ["2029-11-01"])
        XCTAssertEqual(Set(room.placed.map(\.place)), Set(0..<8))
        XCTAssertTrue(BookRoom(letters: letters(8), places: [:]).box.isEmpty)
        XCTAssertEqual(BookRoom(letters: letters(1), places: [:]).placed.map(\.place), [0])
    }

    func testAnObjectStaysWhereItWasPut() {
        let first = BookRoom(letters: letters(8), places: [:])
        let next = BookRoom(letters: letters(9), places: first.places)
        for date in letters(8).compactMap(\.date) where date != "2029-11-01" {
            XCTAssertEqual(next.places[date], first.places[date], date)
        }
        XCTAssertEqual(next.places["2029-11-09"], first.places["2029-11-01"], "the new one takes the place that came free")
        let bad = BookRoom(letters: letters(2), places: ["2029-11-01": 3, "2029-11-02": 3])
        XCTAssertEqual(Set(bad.placed.map(\.place)).count, 2, "never two in one place")
        XCTAssertTrue(BookRoom(letters: letters(1), places: ["2029-11-01": 40]).placed.allSatisfy { $0.place < 8 })
    }

    private func kept(_ day: Int, _ topic: String) -> BookToday.Kept {
        try! JSONDecoder().decode(BookToday.Kept.self, from: Data(String(format: #"{"date": "2029-11-%02d", "topic": "%@"}"#, day, topic).utf8))
    }

    /// The first of a kind is natural, a twin beside it is not, and no color changes as letters come and go.
    func testTheFirstOfAKindIsNaturalAndColorsStay() {
        let kinds = ["advice", "mom", "world", "love", "thinking", "story"]
        let mixed = BookRoom(letters: kinds.enumerated().map { kept(9 - $0.offset, $0.element) }, places: [:])
        XCTAssertTrue(mixed.placed.allSatisfy { !mixed.isSecond($0.letter) }, "one of each")

        for topics in [["advice"], ["advice", "love"], ["advice", "advice", "story"]] {
            var letters: [BookToday.Kept] = [], room = BookRoom(letters: [], places: [:])
            for day in 1...28 {
                let letter = kept(day, topics[day % topics.count]), before = room
                let isFirst = !letters.prefix(7).contains { BookKeepsake(of: $0) == BookKeepsake(of: letter) }
                letters.insert(letter, at: 0)
                room = BookRoom(letters: letters, places: before.places, colors: before.colors)
                if isFirst { XCTAssertFalse(room.isSecond(letter), "\(topics) \(day)") }
                for old in letters.dropFirst() { XCTAssertEqual(room.isSecond(old), before.isSecond(old), "\(topics) \(day)") }
                let twins = room.placed.filter { other in
                    BookRoom.beside[room.places[letter.date!]!].contains(other.place) && BookKeepsake(of: other.letter) == BookKeepsake(of: letter)
                }
                if Set(twins.map { room.isSecond($0.letter) }).count == 1 {
                    XCTAssertNotEqual(room.isSecond(letter), room.isSecond(twins[0].letter), "\(topics) \(day)")
                }
            }
        }
    }

    func testTwinsStandApartWhereThereIsRoom() {
        let letters = [kept(4, "advice"), kept(3, "advice"), kept(2, "mom"), kept(1, "advice")]
        let room = BookRoom(letters: letters, places: [:])
        let stars = room.placed.filter { $0.letter.topic == "advice" }.map(\.place)
        for star in stars { XCTAssertTrue(Set(BookRoom.beside[star]).isDisjoint(with: stars), "\(stars)") }
        let next = BookRoom(letters: [kept(5, "advice")] + letters, places: room.places)
        for placed in room.placed { XCTAssertEqual(next.places[placed.id], placed.place, "nothing that stands there moves") }
    }

    func testPlacesAreKeptAcrossARelaunch() async {
        server.book.room = letters(8)
        let first = await launch().room.places
        server.book.room = letters(9)
        let model = await launch(), next = model.room.places
        XCTAssertEqual(store.colors(for: home), model.room.colors)
        XCTAssertEqual(next["2029-11-05"], first["2029-11-05"])
        XCTAssertEqual(next["2029-11-09"], first["2029-11-01"])
    }

    func testEveryTopicHasAThing() {
        let things: [String?: BookKeepsake] = [
            "advice": .star, "parenting": .star, "story": .book, "mom": .flower, "world": .globe, "love": .heart, "thinking": .moon,
        ]
        for (topic, thing) in things { XCTAssertEqual(BookKeepsake(topic: topic), thing, topic ?? "") }
        XCTAssertEqual(BookKeepsake(topic: "sailing"), .book)
        XCTAssertEqual(BookKeepsake(topic: nil), .book)
    }

    func testTargetsNeverOverlapOnTheNarrowestPhone() throws {
        let spots = try XCTUnwrap(BookArt.roomSpots)
        XCTAssertEqual(spots.places.count, BookRoom.size)
        // An iPhone SE is 375 points wide. Zoomed, at 320, the sill is too short for four full targets.
        for width in [320.0, 375, 393, 440] {
            let targets = BookRoomTargets(spots: spots, scale: width / BookArt.size.width).all
            for (index, target) in targets.enumerated() {
                XCTAssertGreaterThanOrEqual(target.width, width < 375 ? 37 : 44, "\(width)")
                XCTAssertGreaterThanOrEqual(target.height, width < 375 ? 37 : 44, "\(width)")
                XCTAssertTrue(target.minX >= -0.01 && target.maxX <= width + 0.01, "\(width)")
                for other in targets.dropFirst(index + 1) {
                    let shared = target.intersection(other)
                    XCTAssertTrue(shared.isNull || shared.width < 0.01 || shared.height < 0.01, "\(width): \(target) \(other)")
                }
            }
        }
    }

    func testTheLampReachesLessOfWhatIsFarFromIt() throws {
        let spots = try XCTUnwrap(BookArt.roomSpots)
        XCTAssertEqual(spots.lamplight(at: spots.lamp.center), 1)
        let sill = spots.places.prefix(4).sorted { $0.x < $1.x }.map(spots.lamplight)
        XCTAssertEqual(sill, sill.sorted())
    }

    func testAFingerThatMovesIsNoTap() {
        let tap = BookTap()
        tap.moved(.zero)
        XCTAssertTrue(tap.ended(CGSize(width: 3, height: 2)))
        tap.moved(.zero)
        tap.moved(CGSize(width: -60, height: 4))
        XCTAssertFalse(tap.ended(.zero), "it came back")
        tap.moved(CGSize(width: -60, height: 4))
        tap.moved(.zero)
        XCTAssertTrue(tap.ended(.zero), "the system took the last one away")
    }

    func testALetterThatIsGoneIsNotOneToTryAgain() {
        XCTAssertEqual(BookLetterFailure(APIError.http(statusCode: 404, body: nil)), .gone)
        XCTAssertEqual(BookLetterFailure(APIError.http(statusCode: 502, body: nil)), .away)
        XCTAssertEqual(BookLetterFailure(FakeServer.offline), .away)
    }

    func testTheBoxSaysWhereTheRestAreOnceThereMayBeMore() async {
        server.book.room = letters(59)
        let model = await launch()
        XCTAssertFalse(model.mayHaveOlderLetters)
        server.book.room = letters(60)
        await model.sync()
        XCTAssertTrue(model.mayHaveOlderLetters)
    }

    func testVoiceOverNamesAnObjectByItsTopicAndDate() {
        let letter = BookToday.Kept(date: "2029-11-05", topic: "mom", title: "Your mother")
        XCTAssertEqual(letter.spoken(locale: Locale(identifier: "en_US")), "Your mother, November 5, 2029")
        XCTAssertEqual(BookToday.Kept(date: "2029-11-05").spoken(locale: Locale(identifier: "en_US")), "A letter, November 5, 2029")
    }

    func testReadingUsesThePhonesWordsUntilTheMacHasThem() async throws {
        let model = await launch()
        server.failure = FakeServer.offline
        try await write("The first snow.", of: model)
        let letter = try await model.readLetter(of: today)
        XCTAssertEqual(letter.text, "The first snow.")
        XCTAssertEqual(letter.question, "What is worth waiting for?")
        do {
            _ = try await model.readLetter(of: "2029-11-01")
            XCTFail("there is nothing to show")
        } catch {}
    }

    // MARK: The pause

    func testThePauseWorksAtOnceOfflineAndGoesLater() async throws {
        server.book.room = letters(3)
        var model = await launch()
        server.failure = FakeServer.offline
        await model.pauseHer(true)
        XCTAssertTrue(model.isHerPaused)
        XCTAssertEqual(model.pages, [.opening, .close], "the phone can't tell whether a question is about her")
        XCTAssertFalse(model.isHerPauseHeard)
        XCTAssertTrue(model.letters.isEmpty)
        XCTAssertNil(model.draft(on: .question))
        XCTAssertNil(model.draft(on: .us))

        model = open()
        XCTAssertTrue(model.isHerPaused, "it holds across a relaunch")
        XCTAssertFalse(model.pages.contains(.letter))
        server.failure = nil
        await model.sync()
        XCTAssertEqual(server.herPauses, [true])
        XCTAssertEqual(model.pages, [.opening, .question, .us, .close], "the Mac left questions that aren't about her")
        XCTAssertTrue(model.isHerPauseHeard)
        await model.sync()
        XCTAssertEqual(server.herPauses, [true])
    }

    func testThePreparedFollowUpWaitsForTheMacToHearThePause() async throws {
        server.book.cards?[0].followUp = "What will you tell her about it?"
        server.followUp = nil
        let model = await launch()
        let answer = try XCTUnwrap(model.draft(on: .question))
        answer.text = "The kettle."
        await model.finish(answer)
        XCTAssertEqual(model.questionStage, .waiting)
        server.failure = FakeServer.offline
        await model.pauseHer(true)
        server.letFollowUpGo(BookFollowUp(question: ""))
        await until { model.questionStage != .waiting }
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertNil(model.draft(on: .followUp))
    }

    func testAFollowUpAlreadyAskedIsPutAwayUntilTheMacHasHeard() async throws {
        server.book.cards?[0].followUp = "What will you tell her about it?"
        let model = await launch()
        let answer = try XCTUnwrap(model.draft(on: .question))
        answer.text = "The kettle."
        await model.finish(answer)
        await until { model.questionStage == .followUp }
        server.failure = FakeServer.offline
        await model.pauseHer(true)
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertNil(model.draft(on: .followUp))
        XCTAssertNil(model.leftFollowUp)
        server.failure = nil
        await model.sync()
        XCTAssertTrue(model.isHerPauseHeard)
        XCTAssertEqual(model.questionStage, .resting, "it was asked before the Mac heard")
        XCTAssertNil(model.draft(on: .followUp))
        await model.pauseHer(false)
        XCTAssertEqual(model.draft(on: .followUp)?.question, "What will you tell her about it?")
        model.letFollowUpBe(true)
        await model.pauseHer(true)
        XCTAssertNil(model.leftFollowUp, "nor is one he let be offered again")
    }

    func testALiveFollowUpFromBeforeTheMacHeardStaysAwayWhilePaused() async throws {
        server.followUp = nil
        var model = await launch()
        let answer = try XCTUnwrap(model.draft(on: .question))
        answer.text = "The kettle."
        await model.finish(answer)
        server.failure = FakeServer.offline
        await model.pauseHer(true)
        server.letFollowUpGo(BookFollowUp(question: "Would she like that?"))
        await until { model.questionStage != .waiting }
        XCTAssertEqual(model.questionStage, .resting)
        server.failure = nil
        await model.sync()
        XCTAssertEqual(model.questionStage, .resting)
        model = await launch()
        XCTAssertEqual(model.questionStage, .resting, "it holds across a relaunch")
        XCTAssertNil(model.draft(on: .followUp))
        await model.pauseHer(false)
        XCTAssertEqual(model.draft(on: .followUp)?.question, "Would she like that?")
    }

    func testAFollowUpAskedOnceTheMacHasHeardShowsWhilePaused() async throws {
        server.followUp = .success(BookFollowUp(question: "What did it sound like?"))
        var model = await launch()
        await model.pauseHer(true)
        let answer = try XCTUnwrap(model.draft(on: .question))
        answer.text = "The kettle."
        await model.finish(answer)
        await until { model.questionStage == .followUp }
        XCTAssertEqual(model.draft(on: .followUp)?.question, "What did it sound like?")
        model = await launch()
        XCTAssertEqual(model.questionStage, .followUp)
        model.letFollowUpBe(true)
        XCTAssertEqual(model.leftFollowUp, "What did it sound like?")
        model.letFollowUpBe(false)
        XCTAssertEqual(model.questionStage, .followUp)
    }

    func testWordsBegunOnAFollowUpOutliveThePause() async throws {
        server.followUp = .success(BookFollowUp(question: "Would she like that?"))
        var model = await launch()
        let answer = try XCTUnwrap(model.draft(on: .question))
        answer.text = "The kettle."
        await model.finish(answer)
        await until { model.questionStage == .followUp }
        try XCTUnwrap(model.draft(on: .followUp)).text = "She would"
        await model.pauseHer(true)
        XCTAssertNil(model.questionDraft, "put away")
        XCTAssertEqual(model.questionStage, .resting)
        XCTAssertFalse(model.isWriting, "it holds nothing up")
        model.keepDrafts()
        model = await launch()
        XCTAssertNil(model.questionDraft, "after a relaunch too")
        await model.pauseHer(false)
        XCTAssertEqual(model.questionDraft?.text, "She would")
        XCTAssertEqual(model.questionStage, .followUp)

        // Paused the night before, on the next day's page.
        model.keepDrafts()
        await model.pauseHer(true)
        now += 86400
        server.book.date = "2030-01-15"
        model = await launch()
        XCTAssertNotEqual(model.questionDraft?.page, .followUp)
        await model.pauseHer(false)
        XCTAssertEqual(model.questionDraft?.text, "She would")
    }

    /// Last night's follow-up is put away. Today's has a field of its own, and both keep their words.
    func testAPutAwayFollowUpLeavesRoomForTheNext() async throws {
        server.followUp = .success(BookFollowUp(question: "Would she like that?"))
        var model = await launch()
        let first = try XCTUnwrap(model.draft(on: .question))
        first.text = "The kettle."
        await model.finish(first)
        await until { model.questionStage == .followUp }
        try XCTUnwrap(model.draft(on: .followUp)).text = "She would"
        await model.pauseHer(true)

        now += 86400
        server.book.date = "2030-01-15"
        model = await launch()
        server.followUp = .success(BookFollowUp(question: "What did it sound like?"))
        let second = try XCTUnwrap(model.questionDraft)
        XCTAssertEqual(second.page, .question)
        second.text = "The rain."
        await model.finish(second)
        await until { model.questionStage == .followUp }
        XCTAssertEqual(model.questionDraft?.question, "What did it sound like?")
        try XCTUnwrap(model.questionDraft).text = "Like a drum"
        model.keepDrafts()

        model = await launch()
        XCTAssertEqual(model.questionDraft?.text, "Like a drum")
        await model.pauseHer(false)
        XCTAssertEqual(model.questionDraft?.text, "Like a drum", "it stays while he writes on it")
        await model.finish(try XCTUnwrap(model.questionDraft))
        XCTAssertEqual(model.questionDraft?.text, "She would", "and then the older one is back")
        XCTAssertEqual(model.questionDraft?.date, today)
        await model.finish(try XCTUnwrap(model.questionDraft))
        XCTAssertEqual(server.stored[today]?.answers.first { $0.card == "question" }?.followUp?.text, "She would")
        XCTAssertEqual(server.stored["2030-01-15"]?.answers.first { $0.card == "question" }?.followUp?.text, "Like a drum")
    }

    /// Words on a question are put away until the Mac says it isn't about her, and for good when it takes it out.
    func testWordsOnAQuestionThatMayBeAboutHerArePutAway() async throws {
        let cards = server.book.cards
        var model = await launch()
        try XCTUnwrap(model.draft(on: .question)).text = "I told"
        try XCTUnwrap(model.draft(on: .us)).text = "On the"
        server.failure = FakeServer.offline
        await model.pauseHer(true)
        XCTAssertEqual(model.pages, [.opening, .close])
        XCTAssertNil(model.questionDraft)
        XCTAssertNil(model.draft(on: .us))
        XCTAssertFalse(model.isWriting)
        model.keepDrafts()

        model = open()
        XCTAssertNil(model.questionDraft, "after a relaunch too")
        XCTAssertEqual(model.putAway.count, 2)
        XCTAssertTrue(open(at: away).putAway.isEmpty, "another server has none")
        // The Mac keeps the Us question, and asks another in place of the first.
        server.failure = nil
        server.book.cards?[0].question = "What waited outside?"
        server.book.cards?[0].altQuestions = nil
        await model.sync()
        XCTAssertEqual(model.draft(on: .us)?.text, "On the")
        XCTAssertEqual(model.questionDraft?.question, "What waited outside?")
        XCTAssertEqual(model.questionDraft?.text, "")

        server.book.cards = cards
        await model.pauseHer(false)
        XCTAssertEqual(model.questionDraft?.text, "I told")
        XCTAssertEqual(model.draft(on: .us)?.text, "On the")
    }

    /// Put away under one question, and finished once another has his answer: each keeps its own.
    func testAnAnswerFinishedAfterAnotherKeepsItsOwnQuestion() async throws {
        let cards = server.book.cards
        let model = await launch()
        try XCTUnwrap(model.draft(on: .question)).text = "I told"
        try XCTUnwrap(model.draft(on: .us)).text = "On the stairs"
        server.book.cards?[0].question = "What waited outside?"
        server.book.cards?[1].question = "What did you cook?"
        await model.pauseHer(true)
        for (page, words) in [(BookPageKind.question, "Snow"), (.us, "Soup")] {
            let draft = try XCTUnwrap(model.draft(on: page))
            draft.text = words
            await model.finish(draft)
        }
        server.book.cards = cards
        await model.pauseHer(false)
        let late = try XCTUnwrap(model.draft(on: .question))
        XCTAssertEqual(late.text, "I told")
        late.text = "I told her"
        await model.finish(late)
        await model.finish(try XCTUnwrap(model.draft(on: .us)))

        let answers = try XCTUnwrap(server.stored[today]).answers
        let question = answers.first { $0.card == "question" }
        XCTAssertEqual(question?.text, "Snow")
        XCTAssertEqual(question?.question, "What waited outside?")
        XCTAssertEqual(answers.first { $0.card == "line" }?.lines?.map(\.text), ["I told her"], "a line of its own, and never one of the Us page")
        let us = answers.first { $0.card == "us" }
        XCTAssertEqual(us?.question, "What did you cook?")
        XCTAssertEqual(us?.text, "Soup\n\nWhat made you laugh?\nOn the stairs", "a private page keeps it to itself, with its question")
        XCTAssertFalse(model.isWriting)
        XCTAssertTrue(store.drafts(for: home).isEmpty)
    }

    /// The same for the letter, put away as he paused: another phone's has gone to the Mac meanwhile.
    func testALetterFinishedAfterAnotherKeepsItsOwnQuestion() async throws {
        let model = await launch()
        try XCTUnwrap(model.draft(on: .letter)).text = "The first snow"
        await model.pauseHer(true)
        server.has([BookAnswer(card: "letter", text: "Bread.", question: "What did you bake?")], on: today)
        await model.pauseHer(false)
        await model.sync()
        let late = try XCTUnwrap(model.draft(on: .letter))
        XCTAssertEqual(late.text, "The first snow")
        await model.finish(late)
        let letter = try XCTUnwrap(filed)
        XCTAssertEqual(letter.question, "What did you bake?")
        XCTAssertEqual(letter.text, "Bread.\n\nWhat is worth waiting for?\nThe first snow", "one file, each under its own question")
        XCTAssertNil(server.stored[today]?.answers.first { $0.card == "line" }?.lines, "never the journal")
        XCTAssertTrue(store.drafts(for: home).isEmpty && store.putAway(for: home).isEmpty)
    }

    /// Two phones, each with an answer of its own before it has heard of the other.
    func testTwoPhonesAnswersToTwoQuestionsEachKeepTheirs() async throws {
        let model = await launch()
        server.has([
            BookAnswer(card: "question", text: "Snow.", question: "What waited outside?"),
            BookAnswer(card: "us", text: "Soup.", question: "What did you cook?"),
        ], on: today)
        let mine = try [XCTUnwrap(model.draft(on: .question)), XCTUnwrap(model.draft(on: .us))]
        (mine[0].text, mine[1].text) = ("The bus.", "On the stairs.")
        // Both saved here while the Mac is away, so that they meet the others in one joining.
        server.failure = FakeServer.offline
        for draft in mine { await model.finish(draft) }
        server.failure = nil
        await model.sync()
        let answers = try XCTUnwrap(server.stored[today]).answers
        XCTAssertEqual(answers.first { $0.card == "question" }?.text, "Snow.")
        XCTAssertEqual(answers.first { $0.card == "question" }?.question, "What waited outside?")
        XCTAssertEqual(answers.first { $0.card == "us" }?.text, "Soup.\n\nWhat made you laugh?\nOn the stairs.")
        let lines = answers.first { $0.card == "line" }?.lines
        XCTAssertEqual(lines?.map(\.text), ["The bus."])
        XCTAssertEqual(lines?.first?.question, "What waited?")
        XCTAssertEqual(lines?.first?.at, "07:20")

        // He looks at his answer again there, where the field still held it, and changes it.
        await model.finish(BookModel.Draft(page: .question, date: today, original: "The bus.", question: "What waited?", text: "The late bus."))
        XCTAssertEqual(model.quickLines.map(\.text), ["The late bus."], "in its place, not beside it")
        await model.finish(BookModel.Draft(page: .us, date: today, original: "On the stairs.", question: "What made you laugh?", text: "On the landing."))
        XCTAssertEqual(model.words(on: .us), "Soup.\n\nWhat made you laugh?\nOn the landing.")
    }

    /// The same for a follow-up.
    func testAFollowUpFinishedAfterAnotherKeepsItsOwnQuestion() async throws {
        let model = await launch()
        XCTAssertTrue(model.keep(on: today) {
            $0.change("question") { $0.text = "Snow"; $0.followUp = .init(question: "Was it deep?", text: "Knee deep") }
        })
        await model.finish(BookModel.Draft(page: .followUp, date: today, question: "Would she like that?", text: "She would"))
        XCTAssertEqual(model.day.answers["question"]?.followUp, .init(question: "Was it deep?", text: "Knee deep"))
        XCTAssertEqual(model.quickLines.map(\.text), ["She would"])
        let line = try XCTUnwrap(model.quickLines.first)
        XCTAssertEqual(line.at, "07:20")
    }

    /// The app stopped, or a write failed, between the two files: the copy left in one never comes back once he is done.
    func testACopyLeftBehindDoesNotReturn() async throws {
        var model = await launch()
        try XCTUnwrap(model.draft(on: .question)).text = "I told"
        server.book.cards?[0].question = "What waited outside?"
        await model.pauseHer(true)
        let kept = store.putAway(for: home)
        XCTAssertEqual(kept.count, 1)
        await model.pauseHer(false)
        model.keepDrafts()
        XCTAssertTrue(store.putAway(for: home).isEmpty)
        // As if that last removal had failed.
        try store.changePutAway(for: home) { $0 = kept }
        model = await launch()
        XCTAssertEqual(model.questionDraft?.text, "I told")
        XCTAssertTrue(store.putAway(for: home).isEmpty, "skipped, so removed")

        // And it fails while the app is open, and he goes on writing.
        try store.changePutAway(for: home) { $0 = kept }
        let draft = try XCTUnwrap(model.questionDraft)
        draft.text = "I told her"
        await model.finish(draft)
        model = await launch()
        XCTAssertFalse(model.isWriting)
        XCTAssertTrue(model.putAway.isEmpty)
    }

    func testFinishedWordsNeverReturnAsUnfinished() async throws {
        var model = await launch()
        XCTAssertTrue(model.keep(on: today) {
            $0.change("question") { $0.text = "Snow\n\nI told her"; $0.question = "What waited?" }
            $0.change("line") { $0.lines = [BookLine(id: "l1", at: "07:20", text: "On the stairs")] }
        })
        func copy(_ page: BookPageKind, _ text: String, line: String) -> BookStore.PutAway {
            .init(page: page.rawValue, draft: BookModel.Draft(page: page, date: today, line: line, question: "What waited?", text: text).saved)
        }
        try store.changePutAway(for: home) {
            $0 = [copy(.question, "I told her", line: "a"), copy(.us, "On the stairs", line: "l1"), copy(.us, "Not done", line: "b")]
        }
        try store.save(BookModel.Draft(page: .question, date: today, line: "l1", question: "Old?", text: "On the stairs ").saved, on: .question, for: home)
        model = await launch()
        XCTAssertEqual(model.draft(on: .us)?.text, "Not done")
        XCTAssertTrue(model.putAway.isEmpty)
        XCTAssertTrue(store.putAway(for: home).isEmpty)
        XCTAssertNil(model.draft(on: .question))
        XCTAssertNil(store.drafts(for: home)["question"])
    }

    /// Paused on the Mac while the field is in his hands: it is never taken from under them.
    func testAFieldInHisHandsStaysThroughThePause() async throws {
        let model = await launch()
        let draft = try XCTUnwrap(model.draft(on: .question))
        draft.isInHand = true
        draft.text = "The kett"
        server.book.herPaused = true
        server.book.cards?[0].question = "What waited outside?"
        await model.sync()
        XCTAssertTrue(model.isHerPaused)
        XCTAssertTrue(model.questionDraft === draft)
    }

    /// Deleting his answer while paused doesn't take along words he can't see.
    func testDeletingWhilePausedKeepsWhatIsPutAway() async throws {
        server.followUp = .success(BookFollowUp(question: "Would she like that?"))
        let model = await launch()
        let first = try XCTUnwrap(model.draft(on: .question))
        first.text = "The kettle."
        await model.finish(first)
        await until { model.questionStage == .followUp }
        try XCTUnwrap(model.draft(on: .followUp)).text = "She would"
        await model.pauseHer(true)
        XCTAssertFalse(model.hasBegunFollowUp)
        await model.takeBack(.question)
        await model.pauseHer(false)
        XCTAssertEqual(model.draft(on: .followUp)?.text, "She would")
        XCTAssertEqual(model.questionDraft?.text, "She would")
    }

    func testKeepGoingLeavesOutAHiddenFollowUp() async throws {
        server.followUp = .success(BookFollowUp(question: "Would she like that?"))
        let model = await launch()
        let first = try XCTUnwrap(model.draft(on: .question))
        first.text = "The kettle."
        await model.finish(first)
        await until { model.questionStage == .followUp }
        let second = try XCTUnwrap(model.draft(on: .followUp))
        second.text = "She would."
        await model.finish(second)
        XCTAssertTrue(model.keepGoing.contains("She would."))
        await model.pauseHer(true)
        XCTAssertTrue(model.keepGoing.contains("The kettle."))
        XCTAssertFalse(model.keepGoing.contains("She would.") || model.keepGoing.contains("Would she"))
    }

    func testResumingBringsItAllBack() async throws {
        server.book.room = letters(3)
        let model = await launch()
        let places = model.room.places
        model.draft(on: .letter)?.text = "The first"
        await model.pauseHer(true)
        XCTAssertFalse(model.isWriting, "words on a page that isn't there hold nothing up")
        model.keepDrafts()
        server.failure = FakeServer.offline
        await model.pauseHer(false)
        XCTAssertEqual(model.letters.count, 3, "also with no Mac")
        XCTAssertEqual(model.draft(on: .letter)?.text, "The first")
        XCTAssertTrue(model.pages.contains(.letter))
        XCTAssertEqual(model.room.places, places)
    }

    func testThePhoneFollowsTheMacsPause() async throws {
        let model = await launch()
        server.book.herPaused = true
        await model.sync()
        XCTAssertTrue(model.isHerPaused)
        XCTAssertFalse(model.pages.contains(.letter))
        XCTAssertTrue(open().isHerPaused)
        server.book.herPaused = false
        await model.sync()
        XCTAssertFalse(model.isHerPaused)
        XCTAssertTrue(server.herPauses.isEmpty)
    }

    func testHisOwnChoiceWinsUntilItIsSent() async throws {
        let model = await launch()
        server.pauseFailure = APIError.http(statusCode: 500, body: nil)
        await model.pauseHer(true)
        await model.sync()
        XCTAssertTrue(model.isHerPaused, "the Mac still says it isn't")
        server.pauseFailure = nil
        await model.sync()
        XCTAssertEqual(server.herPauses, [true])
        server.book.herPaused = false
        await model.sync()
        XCTAssertFalse(model.isHerPaused, "sent, so the Mac's word counts again")
    }

    func testAReadFromBeforeThePauseChangesNothing() async throws {
        let model = await launch()
        let reading = expectation(description: "a read has its answer")
        server.holdRead = { reading.fulfill() }
        let read = Task { await model.refresh() }
        await fulfillment(of: [reading])
        server.holdRead = nil
        let heard = expectation(description: "the Mac has heard")
        server.onPause = { heard.fulfill() }
        let pausing = Task { await model.pauseHer(true) }
        await fulfillment(of: [heard])
        server.letGoOfReads()
        await read.value
        await pausing.value
        await model.sync()
        XCTAssertTrue(model.isHerPaused)
    }

    func testAnOlderMacKeepsItsQuestion() async throws {
        server.book.herPaused = nil
        let model = await launch()
        server.pauseFailure = APIError.http(statusCode: 400, body: nil)
        await model.pauseHer(true)
        XCTAssertEqual(model.pages, [.opening, .question, .us, .close])
    }

    func testThePauseBelongsToOneServer() async {
        let model = await launch()
        await model.pauseHer(true)
        XCTAssertFalse(settings.isHerPaused(for: away))
        let other = await launch(at: away)
        server.book.herPaused = false
        await other.sync()
        XCTAssertFalse(other.isHerPaused)
        settings.remove(for: home)
        XCTAssertFalse(settings.isHerPaused(for: home))
        XCTAssertNil(settings.herPausedToSend(for: home))
    }

    func testAPausedLetterStillReachesTheMac() async throws {
        let model = await launch()
        server.failure = FakeServer.offline
        try await write("The first snow.", of: model)
        await model.pauseHer(true)
        XCTAssertFalse(model.pages.contains(.letter))
        server.failure = nil
        await model.sync()
        XCTAssertEqual(filed?.text, "The first snow.", "everything he has written stays")
    }

    func testTheDeckLeavesOutWhatIsAboutHer() throws {
        func card(_ json: String) throws -> DeckCard { try JSONDecoder().decode(DeckCard.self, from: Data(json.utf8)) }
        XCTAssertTrue(try card(#"{"id": "dad", "type": "prompt", "kind": "letter", "question": "What waits?"}"#).isAboutHer)
        XCTAssertTrue(try card(#"{"id": "f", "type": "front", "front": "fatherhood", "title": "Becoming a dad"}"#).isAboutHer)
        XCTAssertTrue(try card(#"{"id": "m", "type": "prompt", "kind": "mandarin", "speaker": "baby", "question": "?"}"#).isAboutHer)
        XCTAssertFalse(try card(#"{"id": "m", "type": "prompt", "kind": "mandarin", "speaker": "mom", "question": "?"}"#).isAboutHer)
        XCTAssertTrue(try card(#"{"id": "g", "type": "goal", "front": "fatherhood", "title": "Read to her"}"#).isAboutHer)
        XCTAssertFalse(
            try card(#"{"id": "n", "type": "decision", "front": "fatherhood", "fronts": [{"id": "ai", "label": "Work"}]}"#).isAboutHer,
            "next week's choice stays, without her part"
        )
        XCTAssertFalse(try card(#"{"id": "b", "type": "front", "front": "living-well", "title": "Body"}"#).isAboutHer)
        XCTAssertFalse(try card(#"{"id": "q", "type": "prompt", "question": "What waits?"}"#).isAboutHer)
    }

    func testACardThatStaysLeavesHerPartOut() throws {
        let card = try XCTUnwrap(DailyDeck.decode(#"""
            {"date": "2030-01-14", "kind": "morning", "cards": [{"id": "x", "type": "headline", "lines": ["80 days to go", "A walk at noon"],
             "tags": [{"icon": "due", "text": "80 days to go"}, {"icon": "race", "text": "A walk at noon"}],
             "options": [{"id": "a", "label": "Write to her", "front": "fatherhood"}, {"id": "b", "label": "Lift", "front": "living-well"}],
             "fronts": [{"id": "fatherhood", "label": "Dad"}, {"id": "ai", "label": "Work"}],
             "week_rows": [{"label": "Letter", "front": "fatherhood"}, {"label": "Lift", "front": "living-well"}],
             "yesterday_one": {"label": "Write to her", "front": "fatherhood"}}]}
            """#).cards.first)
        XCTAssertEqual(card.shownTags(herPaused: true).map(\.text), ["A walk at noon"])
        XCTAssertEqual(card.shownLines(herPaused: true), ["A walk at noon"])
        XCTAssertEqual(card.shownOptions(herPaused: true).map(\.id), ["b"])
        XCTAssertEqual(card.shownFronts(herPaused: true).map(\.id), ["ai"])
        XCTAssertFalse(card.shownWeekRows(herPaused: true).contains { $0.front == "fatherhood" })
        XCTAssertNil(card.shownYesterdayOne(herPaused: true))
        XCTAssertEqual(card.shownTags(herPaused: false).count, 2)
        XCTAssertEqual(card.shownOptions(herPaused: false).count, 2)
        XCTAssertEqual(card.shownFronts(herPaused: false).count, 2)
    }

    // MARK: Privacy

    func testLetterWordsReachNoChatAndNoOtherPage() async throws {
        let model = await launch()
        model.draft(on: .question)?.text = "The bus."
        await model.finish(try XCTUnwrap(model.draft(on: .question)))
        try await write("The first snow.", of: model)
        XCTAssertFalse(model.keepGoing.contains("snow"))
        XCTAssertFalse(server.followUpRequests.contains { $0.answer.contains("snow") || $0.question.contains("worth waiting") })
        XCTAssertNil(filed.flatMap { $0.followUp })
        XCTAssertFalse(String(describing: BookLetter(date: today, question: "Who?", text: "The first snow.")).contains("snow"), "nothing that prints a letter prints its words")
    }
}
