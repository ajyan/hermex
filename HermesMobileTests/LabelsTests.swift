import XCTest
@testable import HermesMobile

final class LabelsModelsTests: XCTestCase {
    func testRecordDecodesTolerantlyAndClearHasNoVerdict() throws {
        let data = Data(#"""
        {"labels": [
          {"ts": "2026-10-13T08:00:00", "feature": "daily_deck", "item": "2026-10-12|morning|quote-3",
           "part": "card", "verdict": "bad", "note": "Too long", "title": "Seneca", "source": "feedback", "extra": 1},
          {"feature": "daily_deck", "item": "2026-10-12|morning|quote-3", "part": "question", "verdict": "good"},
          {"feature": "brain", "item": "wiki/stoicism", "part": "page", "verdict": "clear"},
          {"feature": "brain", "item": "wiki/x", "part": "page", "verdict": "meh"},
          {"feature": 7},
          "junk"
        ]}
        """#.utf8)

        let records = try FeedbackDecoding.decode(LabelList.self, from: data).labels

        XCTAssertEqual(records.count, 4, "a record without its key is dropped, never the list")
        XCTAssertEqual(records[0].verdict, .bad)
        XCTAssertEqual(records[0].note, "Too long")
        XCTAssertEqual(records[0].title, "Seneca")
        XCTAssertEqual(records[0].source, "feedback")
        XCTAssertNil(records[1].source, "a tapped label has no source")
        XCTAssertEqual(records[0].key, LabelKey(feature: "daily_deck", item: "2026-10-12|morning|quote-3", part: "card"))
        XCTAssertEqual(records[1].verdict, .good)
        XCTAssertNil(records[1].ts)
        XCTAssertEqual(records[2].verdict, .clear)
        XCTAssertNil(records[2].currentVerdict, "a cleared label means unlabeled")
        XCTAssertNil(records[3].verdict, "an unknown verdict reads as none")
    }

    func testRecordDecodesAnOptionalReason() throws {
        let data = Data(#"""
        {"labels": [
          {"feature": "daily_deck", "item": "d|morning|c", "part": "question", "verdict": "bad", "reason": "on_idea"},
          {"feature": "daily_deck", "item": "d|morning|c", "part": "card", "verdict": "bad", "reason": 7},
          {"feature": "daily_deck", "item": "d|morning|e", "part": "card", "verdict": "bad"}
        ]}
        """#.utf8)
        let records = try FeedbackDecoding.decode(LabelList.self, from: data).labels
        XCTAssertEqual(records.map(\.reason), ["on_idea", nil, nil], "a wrong-typed reason reads as none, never drops the label")
    }

    func testReasonChipsArePerPartOnDailyDeckLabelsOnly() {
        let question = LabelReason.options(for: .deckQuestion(date: "d", kind: "morning", cardID: "c"))
        let card = LabelReason.options(for: .deckCard(date: "d", kind: "morning", cardID: "c"))
        XCTAssertEqual(question.map(\.key), ["on_idea", "on_card", "thought_provoking", "answerable", "no_repeat"])
        XCTAssertEqual(question.map(\.label), ["Argues with the card", "Not about this card", "Doesn't make me think",
                                               "Confusing", "Repeats the card"])
        XCTAssertEqual(card.map(\.key), ["substantive", "clean", "no_repeat", "grounded", "readable", "selection"])
        XCTAssertEqual(card.map(\.label), ["Too thin", "Messy text", "Repeats the title", "Gets facts wrong",
                                           "Hard to read", "Doesn't belong in the deck"])
        XCTAssertEqual(LabelReason.options(for: .brainPage(module: .wiki, id: "a")), [], "Brain pages get no chips")
        XCTAssertEqual(LabelReason.options(for: LabelKey(feature: "daily_deck", item: "d|morning|c", part: "other")), [])
    }

    func testMissingLabelsKeyIsAnEmptyList() throws {
        XCTAssertEqual(try FeedbackDecoding.decode(LabelList.self, from: Data("{}".utf8)).labels, [])
    }

    func testDeckItemKeyIsDateKindCardID() {
        let card = LabelKey.deckCard(date: "2026-10-12", kind: "morning", cardID: "quote-3")
        let question = LabelKey.deckQuestion(date: "2026-10-12", kind: "morning", cardID: "quote-3")

        XCTAssertEqual(card.feature, "daily_deck")
        XCTAssertEqual(card.item, "2026-10-12|morning|quote-3")
        XCTAssertEqual(card.part, "card")
        XCTAssertEqual(question.item, "2026-10-12|morning|quote-3")
        XCTAssertEqual(question.part, "question")
    }

    func testDeckRatingsAreCardThenOwnQuestionOnReflectCardsOnly() throws {
        let deck = try DailyDeck.decode(#"{"date":"2026-10-13","kind":"morning","cards":[{"id":"q1","type":"reflect","kind":"quote","body":"A","question":"Why?"},{"id":"w1","type":"reflect","kind":"wiki","body":"C"},{"id":"p1","type":"prompt","question":"Plan?"}]}"#)
        let reflect = deck.cards[0], noQuestion = deck.cards[1], prompt = deck.cards[2]
        func keys(_ card: DeckCard, showsQuestion: Bool = true) -> [LabelKey] {
            FeedbackRating.deck(card: card, date: "2026-10-13", kind: "morning", showsQuestion: showsQuestion).map(\.key)
        }

        XCTAssertEqual(keys(reflect), [.deckCard(date: "2026-10-13", kind: "morning", cardID: "q1"),
                                       .deckQuestion(date: "2026-10-13", kind: "morning", cardID: "q1")])
        XCTAssertEqual(keys(reflect, showsQuestion: false), [.deckCard(date: "2026-10-13", kind: "morning", cardID: "q1")],
                       "a regenerated or typed question isn't the generator's, so it isn't rated")
        XCTAssertEqual(keys(noQuestion), [.deckCard(date: "2026-10-13", kind: "morning", cardID: "w1")])
        XCTAssertEqual(keys(prompt), [], "only reflect cards are rated")
    }

    func testBrainPageKeyIsModuleSlashID() {
        let key = LabelKey.brainPage(module: .wiki, id: "stoicism")
        XCTAssertEqual(key, LabelKey(feature: "brain", item: "wiki/stoicism", part: "page"))
    }

    func testCreateBodyOmitsMissingNoteAndTitle() throws {
        let key = LabelKey.brainPage(module: .wiki, id: "stoicism")
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = .sortedKeys

        let bare = String(decoding: try encoder.encode(LabelCreate(key: key, verdict: .good)), as: UTF8.self)
        let full = String(decoding: try encoder.encode(LabelCreate(key: key, verdict: .bad, note: "Thin", title: "Stoicism")), as: UTF8.self)

        XCTAssertEqual(bare, #"{"feature":"brain","item":"wiki\/stoicism","part":"page","verdict":"good"}"#)
        XCTAssertEqual(full, #"{"feature":"brain","item":"wiki\/stoicism","note":"Thin","part":"page","title":"Stoicism","verdict":"bad"}"#)
        let reasoned = String(decoding: try encoder.encode(LabelCreate(key: key, verdict: .bad, reason: "clean")), as: UTF8.self)
        XCTAssertEqual(reasoned, #"{"feature":"brain","item":"wiki\/stoicism","part":"page","reason":"clean","verdict":"bad"}"#)
    }

    func testLabelsQueryEncodesPlusPipeSlashAndSpaces() throws {
        let item = "2026-10-12|morning|c++ notes/one two"
        let url = Endpoint.labels(feature: "daily_deck", item: item).url(relativeTo: URL(string: "https://brain.example.test")!)
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery)

        XCTAssertEqual(url.path, "/api/labels")
        XCTAssertFalse(query.contains("+"), "a raw + reads as a space on the server")
        XCTAssertFalse(query.contains(" "))
        // Decode the way the server's form parser does: `+` is a space, then percent-decoding.
        let pairs = query.split(separator: "&").map { pair -> (String, String) in
            let parts = pair.split(separator: "=", maxSplits: 1).map {
                String($0).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
            }
            return (parts[0], parts.count > 1 ? parts[1] : "")
        }
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: pairs), ["feature": "daily_deck", "item": item])
    }

    func testFeatureOnlyQueryHasNoItem() {
        let url = Endpoint.labels(feature: "brain", item: nil).url(relativeTo: URL(string: "https://brain.example.test")!)
        XCTAssertEqual(url.query, "feature=brain")
    }
}

/// The adapter against `URLProtocol` mocks.
final class LabelsDataClientHTTPTests: APIClientTestCase {
    func testNotFoundMeansUnavailable() async {
        let client = makeClient { request in
            XCTAssertEqual(request.url?.path, "/api/labels")
            return apiTestJSONResponse(#"{"error":"not found"}"#, for: request, status: 404)
        }
        let isAvailable = await APIClientLabelsAdapter(apiClient: client).isAvailable()
        XCTAssertFalse(isAvailable)
    }

    func testServerErrorStillCountsAsAvailable() async {
        let client = makeClient { request in
            apiTestJSONResponse(#"{"error":"boom"}"#, for: request, status: 500)
        }
        let isAvailable = await APIClientLabelsAdapter(apiClient: client).isAvailable()
        XCTAssertTrue(isAvailable)
    }

    func testSavePostsTheBodyAndDecodesTheFoldedLabel() async throws {
        let client = makeClient { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/labels")
            XCTAssertNil(request.url?.query)
            return apiTestJSONResponse(
                #"{"ts":"t","feature":"brain","item":"wiki/a","part":"page","verdict":"bad","note":"Thin"}"#,
                for: request)
        }
        let record = try await APIClientLabelsAdapter(apiClient: client)
            .save(LabelCreate(key: .brainPage(module: .wiki, id: "a"), verdict: .bad, note: "Thin"))
        XCTAssertEqual(record.verdict, .bad)
        XCTAssertEqual(record.note, "Thin")
    }

    func testSaveSendsTheReasonAndReadsItBack() async throws {
        let client = makeClient { request in
            let body = try XCTUnwrap(apiTestBodyData(from: request))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(json["reason"] as? String, "on_idea")
            XCTAssertEqual(json["verdict"] as? String, "bad")
            XCTAssertEqual(json["note"] as? String, "Off")
            return apiTestJSONResponse(
                #"{"ts":"t","feature":"daily_deck","item":"d|morning|c","part":"question","verdict":"bad","note":"Off","reason":"on_idea"}"#,
                for: request)
        }
        let record = try await APIClientLabelsAdapter(apiClient: client)
            .save(LabelCreate(key: .deckQuestion(date: "d", kind: "morning", cardID: "c"), verdict: .bad, note: "Off", reason: "on_idea"))
        XCTAssertEqual(record.reason, "on_idea")
    }

    func testListReadsTheLabelsEnvelope() async throws {
        let client = makeClient { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.query, "feature=daily_deck")
            return apiTestJSONResponse(
                #"{"labels":[{"feature":"daily_deck","item":"d|morning|c","part":"card","verdict":"good"}]}"#,
                for: request)
        }
        let records = try await APIClientLabelsAdapter(apiClient: client).labels(feature: "daily_deck", item: nil)
        XCTAssertEqual(records.map(\.key), [.deckCard(date: "d", kind: "morning", cardID: "c")])
    }
}

@MainActor
final class LabelsViewModelTests: XCTestCase {
    private let key = LabelKey.deckCard(date: "2026-10-12", kind: "morning", cardID: "quote-3")

    func testGoodSavesAndShowsOnlyAfterTheServerAnswers() async {
        let client = StubLabelsClient()
        await client.holdSaves()
        let labels = LabelsViewModel(client: client)

        let save = Task { await labels.tap(.good, for: key, title: "Seneca") }
        await client.waitForSave()

        XCTAssertNil(labels.verdict(for: key), "non-optimistic: nothing shows before the server answers")
        XCTAssertTrue(labels.isPending(key))
        XCTAssertEqual(labels.pending[key], .good)

        await client.releaseSaves()
        await save.value

        XCTAssertEqual(labels.verdict(for: key), .good)
        XCTAssertFalse(labels.isPending(key))
        let saved = await client.saved
        XCTAssertEqual(saved, [LabelCreate(key: key, verdict: .good, title: "Seneca")])
    }

    func testBadCarriesATrimmedNoteAndABlankNoteIsLeftOut() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)

        await labels.tap(.bad, for: key, note: "  Misses the point \n", title: "Seneca")

        XCTAssertEqual(labels.verdict(for: key), .bad)
        await labels.tap(.bad, for: key) // clears
        await labels.tap(.bad, for: key, note: "   ")
        let saved = await client.saved
        XCTAssertEqual(saved.map(\.note), ["Misses the point", nil, nil])
    }

    func testTappingTheSelectedVerdictClearsIt() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)
        await labels.tap(.good, for: key)

        await labels.tap(.good, for: key)

        XCTAssertNil(labels.verdict(for: key))
        let saved = await client.saved
        XCTAssertEqual(saved.map(\.verdict), [.good, .clear])
    }

    func testFailureKeepsThePreviousVerdictAndShowsAnInlineError() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)
        await labels.tap(.good, for: key)
        await client.fail(with: APIError.http(statusCode: 500, body: nil))

        await labels.tap(.bad, for: key, note: "Nope")

        XCTAssertEqual(labels.verdict(for: key), .good, "reverts to what the server last confirmed")
        XCTAssertNotNil(labels.error(for: key))
        XCTAssertFalse(labels.isPending(key))

        await client.fail(with: nil)
        await labels.tap(.bad, for: key)
        XCTAssertNil(labels.error(for: key), "a later save clears the error")
        XCTAssertEqual(labels.verdict(for: key), .bad)
    }

    func testATapWhileSavingIsIgnored() async {
        let client = StubLabelsClient()
        await client.holdSaves()
        let labels = LabelsViewModel(client: client)

        let first = Task { await labels.tap(.good, for: key) }
        await client.waitForSave()
        await labels.tap(.bad, for: key)
        await client.releaseSaves()
        await first.value

        let saved = await client.saved
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(labels.verdict(for: key), .good)
    }

    func testAReasonSavesAgainAsBadWithItsNoteAndShowsOnlyAfterTheServerAnswers() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)
        await labels.tap(.bad, for: key, note: "Misses the point", title: "Seneca")
        await client.holdSaves()

        let save = Task { await labels.tapReason("grounded", for: key, title: "Seneca") }
        await client.waitForSave(count: 2)

        XCTAssertNil(labels.reason(for: key), "non-optimistic: the chip isn't chosen before the server answers")
        XCTAssertEqual(labels.pendingReasons[key], "grounded")
        XCTAssertTrue(labels.isPending(key))
        await labels.tap(.good, for: key)
        await labels.tapReason("clean", for: key)

        await client.releaseSaves()
        await save.value

        XCTAssertEqual(labels.reason(for: key), "grounded")
        XCTAssertEqual(labels.verdict(for: key), .bad)
        XCTAssertFalse(labels.isPending(key))
        let saved = await client.saved
        XCTAssertEqual(saved, [
            LabelCreate(key: key, verdict: .bad, note: "Misses the point", title: "Seneca"),
            LabelCreate(key: key, verdict: .bad, note: "Misses the point", title: "Seneca", reason: "grounded")
        ], "taps while a reason saves are ignored")
    }

    func testTappingTheChosenReasonClearsItAndKeepsTheBadLabel() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)
        await labels.tap(.bad, for: key)
        await labels.tapReason("clean", for: key)
        await labels.tapReason("readable", for: key)
        XCTAssertEqual(labels.reason(for: key), "readable", "another chip replaces the reason")

        await labels.tapReason("readable", for: key)

        XCTAssertNil(labels.reason(for: key))
        XCTAssertEqual(labels.verdict(for: key), .bad)
        let saved = await client.saved
        XCTAssertEqual(saved.map(\.verdict), [.bad, .bad, .bad, .bad])
        XCTAssertEqual(saved.map(\.reason), [nil, "clean", "readable", nil])
    }

    func testBadLabelWithoutReasonShowsWhyPrompt() async {
        let labels = LabelsViewModel(client: StubLabelsClient())
        XCTAssertFalse(labels.asksWhy(for: key), "no label yet")
        await labels.tap(.good, for: key)
        XCTAssertFalse(labels.asksWhy(for: key), "good needs no reason")
        await labels.tap(.bad, for: key)
        XCTAssertTrue(labels.asksWhy(for: key), "a bad label with no reason asks why")
        await labels.tapReason("clean", for: key)
        XCTAssertFalse(labels.asksWhy(for: key), "a reason answers it")
        await labels.tapReason("clean", for: key)
        XCTAssertTrue(labels.asksWhy(for: key), "clearing the reason asks again")
        let noReasons = LabelKey.brainPage(module: .wiki, id: "x")
        await labels.tap(.bad, for: noReasons)
        XCTAssertFalse(labels.asksWhy(for: noReasons), "a label with no chips has nothing to ask")
    }

    func testAReasonNeedsAConfirmedBadLabel() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)

        await labels.tapReason("clean", for: key)
        await labels.tap(.good, for: key)
        await labels.tapReason("clean", for: key)

        let saved = await client.saved
        XCTAssertEqual(saved.map(\.verdict), [.good], "no reason on an unlabeled or good label")
        XCTAssertNil(labels.reason(for: key))
    }

    func testAFailedReasonSaveKeepsTheLastReasonWithAnInlineError() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)
        await labels.tap(.bad, for: key)
        await labels.tapReason("clean", for: key)
        await client.fail(with: APIError.http(statusCode: 500, body: nil))

        await labels.tapReason("grounded", for: key)

        XCTAssertEqual(labels.reason(for: key), "clean")
        XCTAssertEqual(labels.verdict(for: key), .bad)
        XCTAssertNotNil(labels.error(for: key))
        XCTAssertFalse(labels.isPending(key))
    }

    func testANewVerdictStartsWithoutAReason() async {
        let client = StubLabelsClient()
        let labels = LabelsViewModel(client: client)
        await labels.tap(.bad, for: key)
        await labels.tapReason("clean", for: key)

        await labels.tap(.good, for: key)
        XCTAssertNil(labels.reason(for: key))
        await labels.tap(.bad, for: key)
        XCTAssertNil(labels.reason(for: key), "a fresh ✗ has no reason until one is tapped")
    }

    func testLoadReadsReasonsAndNotesOnBadLabelsOnly() async throws {
        let client = StubLabelsClient()
        let question = LabelKey.deckQuestion(date: "2026-10-12", kind: "morning", cardID: "quote-3")
        await client.setRecords([
            record(key, "bad", note: "Thin", reason: "substantive"),
            record(question, "good", reason: "on_idea")
        ])
        let labels = LabelsViewModel(client: client)

        try await labels.load(feature: "daily_deck")

        XCTAssertEqual(labels.reason(for: key), "substantive")
        XCTAssertNil(labels.reason(for: question), "a reason only stands on a bad label")

        await labels.tapReason("clean", for: key)
        let saved = await client.saved
        XCTAssertEqual(saved, [LabelCreate(key: key, verdict: .bad, note: "Thin", reason: "clean")],
                       "a loaded label's note goes along with a new reason")

        await client.setRecords([record(key, "clear")])
        try await labels.load(feature: "daily_deck")
        XCTAssertNil(labels.reason(for: key))
    }

    func testLoadReplacesTheFeaturesLabelsAndDropsCleared() async throws {
        let client = StubLabelsClient()
        let other = LabelKey.brainPage(module: .wiki, id: "a")
        await client.setRecords([
            record(key, "good"),
            record(.deckQuestion(date: "2026-10-12", kind: "morning", cardID: "quote-3"), "clear"),
            record(other, "bad")
        ])
        let labels = LabelsViewModel(client: client)

        try await labels.load(feature: "daily_deck")

        XCTAssertEqual(labels.verdict(for: key), .good)
        XCTAssertNil(labels.verdict(for: .deckQuestion(date: "2026-10-12", kind: "morning", cardID: "quote-3")))
        XCTAssertNil(labels.verdict(for: other), "another feature's labels stay out")
        XCTAssertTrue(labels.isLoaded(feature: "daily_deck", item: "anything"), "a feature-wide read covers every item")
        XCTAssertFalse(labels.isLoaded(feature: "brain", item: "wiki/a"))
    }

    func testAFailedLoadLeavesTheScopeUnloadedSoRowsStayHidden() async throws {
        let client = StubLabelsClient()
        await client.failLists()
        let labels = LabelsViewModel(client: client)

        try? await labels.load(feature: "brain", item: "wiki/a")
        XCTAssertFalse(labels.isLoaded(feature: "brain", item: "wiki/a"))

        await client.failLists(false)
        try await labels.load(feature: "brain", item: "wiki/a")
        XCTAssertTrue(labels.isLoaded(feature: "brain", item: "wiki/a"))
        XCTAssertFalse(labels.isLoaded(feature: "brain", item: "wiki/b"), "one page's read covers only that page")
    }

    func testUnavailableLabelsHideTheControls() async {
        let feedback = StubFeedbackOnlyClient()
        let labelsClient = StubLabelsClient()
        await labelsClient.setAvailable(false)
        let availability = FeedbackAvailability(client: feedback, labels: labelsClient)

        await availability.check()

        XCTAssertTrue(availability.isAvailable)
        XCTAssertFalse(availability.labelsAvailable, "a 404 on /api/labels hides every Rate control")

        await labelsClient.setAvailable(true)
        await availability.check()
        XCTAssertTrue(availability.labelsAvailable, "checked again until the server says yes")
        await availability.check()
        let checks = await labelsClient.availabilityChecks
        XCTAssertEqual(checks, 2)
    }

    func testWithoutALabelsClientLabelsStayHidden() async {
        let availability = FeedbackAvailability(client: StubFeedbackOnlyClient())
        await availability.check()
        XCTAssertFalse(availability.labelsAvailable)
    }

    private func record(_ key: LabelKey, _ verdict: String, note: String? = nil, reason: String? = nil) -> LabelRecord {
        var object: [String: Any] = ["feature": key.feature, "item": key.item, "part": key.part, "verdict": verdict]
        object["note"] = note
        object["reason"] = reason
        let data = try! JSONSerialization.data(withJSONObject: object)
        return try! FeedbackDecoding.decode(LabelRecord.self, from: data)
    }
}

@MainActor
final class LabelQueueViewModelTests: XCTestCase {
    private let server = URL(string: "https://brain.example.test")!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "LabelQueueTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// 2026-10-13 09:00 in the device's calendar.
    private var now: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 13, hour: 9))!
    }

    private var store: DailyDeckStore { DailyDeckStore(defaults: defaults) }

    /// A store the Daily Deck has used: its workspace and a day's session.
    private func openedBrief(session: String = "s-today", on date: String = "2026-10-13") {
        store.setWorkspace("/brain", for: server)
        store.setSession(session, for: server, date: date)
    }

    private func makeQueue(_ client: any DailyDeckDataClient, labels: StubLabelsClient = StubLabelsClient()) -> LabelQueueViewModel {
        LabelQueueViewModel(server: server, deckClient: client, labels: LabelsViewModel(client: labels),
                            store: store, now: { self.now })
    }

    func testWindowIsTheLastFourteenDaysNewestFirst() {
        let dates = ["2026-09-28", "2026-09-29", "2026-10-13", "2026-10-01", "2026-10-14", "2026-09-30"]
        XCTAssertEqual(LabelQueueViewModel.windowDates(dates, now: now),
                       ["2026-10-13", "2026-10-01", "2026-09-30"],
                       "today and the 13 days before it; nothing older or in the future")
    }

    func testQueueKeepsReflectCardsInOrderAndSkipsLabeledOnes() throws {
        let newer = try DailyDeck.decode(Self.deck(date: "2026-10-13", cards: [
            #"{"id":"head","type":"headline"}"#,
            #"{"id":"q1","type":"reflect","kind":"quote","body":"A","question":"Why?"}"#,
            #"{"id":"p1","type":"prompt","question":"Plan?"}"#,
            #"{"id":"b1","type":"reflect","kind":"book","body":"B","question":"How?"}"#,
            #"{"id":"w1","type":"reflect","kind":"wiki","body":"C"}"#
        ]))
        let older = try DailyDeck.decode(Self.deck(date: "2026-10-12", cards: [
            #"{"id":"q1","type":"reflect","kind":"quote","body":"D","question":"Who?"}"#
        ]))
        let labeled: Set<LabelKey> = [
            .deckCard(date: "2026-10-13", kind: "morning", cardID: "q1"),
            .deckQuestion(date: "2026-10-13", kind: "morning", cardID: "q1"),
            .deckCard(date: "2026-10-13", kind: "morning", cardID: "b1"),
            .deckCard(date: "2026-10-13", kind: "morning", cardID: "w1")
        ]

        let items = LabelQueueViewModel.items(
            decks: [(date: "2026-10-13", kind: "morning", deck: newer), (date: "2026-10-12", kind: "morning", deck: older)],
            isLabeled: { labeled.contains($0) })

        XCTAssertEqual(items.map(\.id), ["2026-10-12|morning|q1"],
                       "a label on the card or the question is enough: b1 is done though its question isn't labeled")
    }

    func testQueueSkipsCardsThatLandedAndHoldsAtMostABatch() throws {
        let cards = (1...8).map { #"{"id":"r\#($0)","type":"reflect","kind":"wiki","body":"B"}"# }
        let deck = try DailyDeck.decode(Self.deck(date: "2026-10-13", cards: cards))

        let items = LabelQueueViewModel.items(
            decks: [(date: "2026-10-13", kind: "morning", deck: deck)], limit: 5,
            isLabeled: { _ in false },
            landed: { date, id in date == "2026-10-13" && ["r1", "r3"].contains(id) })

        XCTAssertEqual(items.map(\.card.id), ["r2", "r4", "r5", "r6", "r7"], "answered cards skipped; five at most")
    }

    func testCardsTheJudgeDoubtedComeFirstKeptThenRegenerated() throws {
        let newer = try DailyDeck.decode(#"""
        {"date":"2026-10-13","kind":"morning","cards":[
          {"id":"a","type":"reflect","kind":"wiki","body":"A"},
          {"id":"b","type":"reflect","kind":"wiki","body":"B","question":"B?"},
          {"id":"c","type":"reflect","kind":"wiki","body":"C","question":"C?"},
          {"id":"d","type":"reflect","kind":"wiki","body":"D"},
          {"id":"x","type":"reflect","kind":"wiki","body":"X"}
        ],"checks":[
          {"card":"b","part":"question","defect":"judge:on_idea","action":"regenerated"},
          {"card":"c","part":"card","defect":"judge:clean","action":"kept"},
          {"card":"d","part":"card","defect":"empty","action":"kept"},
          {"card":"a","part":"card","defect":"judge:clean","action":"ok"},
          {"card":"x","part":"card","defect":"judge:clean","action":"kept"}
        ]}
        """#)
        let older = try DailyDeck.decode(#"""
        {"date":"2026-10-12","kind":"morning","cards":[
          {"id":"e","type":"reflect","kind":"wiki","body":"E"},
          {"id":"f","type":"reflect","kind":"wiki","body":"F"}
        ],"checks":[{"card":"f","part":"question","defect":"judge:answerable","action":"kept"}]}
        """#)
        let decks = [(date: "2026-10-13", kind: "morning", deck: newer), (date: "2026-10-12", kind: "morning", deck: older)]
        let labeled: Set<LabelKey> = [.deckCard(date: "2026-10-13", kind: "morning", cardID: "x")]
        func ids(limit: Int = .max) -> [String] {
            LabelQueueViewModel.items(decks: decks, limit: limit, isLabeled: { labeled.contains($0) }).map(\.id)
        }

        XCTAssertEqual(ids(), ["2026-10-13|morning|c", "2026-10-12|morning|f", "2026-10-13|morning|b",
                               "2026-10-13|morning|a", "2026-10-13|morning|d", "2026-10-12|morning|e"],
                       "kept judge failures, then regenerated ones, then the rest, each newest first in deck order; a labeled card stays out")
        XCTAssertEqual(ids(limit: 2), ["2026-10-13|morning|c", "2026-10-12|morning|f"], "ordered before the day's limit")
    }

    private static let weekCards = [
        #"{"id":"q1","type":"reflect","kind":"quote","body":"A"}"#,
        #"{"id":"week","type":"section","question":"Q0?","alt_questions":["Q1?","Q2?"],"week":{"variant":0}}"#,
        #"{"id":"week-0-1","type":"reflect","kind":"journal","body":"B","week":{"variant":0}}"#,
        #"{"id":"week-0-2","type":"reflect","kind":"crm","body":"C","week":{"variant":0}}"#,
        #"{"id":"week-1-1","type":"reflect","kind":"journal","body":"D","week":{"variant":1}}"#,
        #"{"id":"week-2-1","type":"reflect","kind":"journal","body":"E","week":{"variant":2}}"#
    ]

    func testOnlyTheShownQuestionsWeekCardsAreQueued() throws {
        let deck = try DailyDeck.decode(Self.deck(date: "2026-10-13", cards: Self.weekCards))
        let entry = [(date: "2026-10-13", kind: "morning", deck: deck)]
        func ids(_ answers: [String: DeckAnswer]) -> [String] {
            LabelQueueViewModel.items(decks: entry, isLabeled: { _ in false }, answers: { _ in answers }).map(\.card.id)
        }
        XCTAssertEqual(ids([:]), ["q1", "week-0-1", "week-0-2"], "no answer on the divider: the original question")
        XCTAssertEqual(ids(["week": DeckAnswer(card: "week", text: "Why not.", question: "Q2?")]), ["q1", "week-2-1"])
        XCTAssertEqual(ids(["week": DeckAnswer(card: "week", question: "Not one of them?")]), ["q1", "week-0-1", "week-0-2"])
        let noDivider = try DailyDeck.decode(Self.deck(date: "2026-10-13", cards: Self.weekCards.filter { !$0.contains(#""type":"section""#) }))
        XCTAssertEqual(LabelQueueViewModel.items(decks: [(date: "2026-10-13", kind: "morning", deck: noDivider)],
                                                 isLabeled: { _ in false }).map(\.card.id),
                       ["q1", "week-0-1", "week-0-2", "week-1-1", "week-2-1"], "with no divider every week card showed")
    }

    func testBuildReadsTheShownQuestionFromUnsentElseFiledAnswers() async throws {
        openedBrief()
        let names = ["2026-10-13.morning.json", "2026-10-13.morning.answers.json", "2026-10-10.morning.json",
                     "2026-10-12.morning.json", "2026-10-12.morning.answers.json"]
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: names, deck: "{}")
        client.files = [
            DailyDeckPaths.deck(date: "2026-10-13", kind: "morning"): Self.deck(date: "2026-10-13", cards: Self.weekCards),
            DailyDeckPaths.answers(date: "2026-10-13", kind: "morning"): #"{"answers":[{"card":"week","question":"Q2?"}]}"#,
            DailyDeckPaths.deck(date: "2026-10-12", kind: "morning"): Self.deck(date: "2026-10-12", cards: Self.weekCards),
            DailyDeckPaths.answers(date: "2026-10-12", kind: "morning"): #"{"answers":[{"card":"week","question":"Q2?"}]}"#,
            DailyDeckPaths.deck(date: "2026-10-10", kind: "morning"): Self.deck(date: "2026-10-10", cards: Self.weekCards)
        ]
        store.setAnswers(["week": DeckAnswer(card: "week", question: "Q1?")], for: server, date: "2026-10-12", kind: "morning")
        store.setAnswers(["week": DeckAnswer(card: "week", question: "Q1?")], for: server, date: "2026-10-10", kind: "morning")
        let labelsClient = StubLabelsClient()
        await labelsClient.setRecords(try ["q1", "week-2-1"].map { id in
            try FeedbackDecoding.decode(LabelRecord.self, from: Data(
                #"{"ts":"2026-10-01T08:00:00-04:00","feature":"daily_deck","item":"2026-10-13|morning|\#(id)","part":"card","verdict":"good"}"#.utf8))
        })
        let queue = makeQueue(client, labels: labelsClient)

        await queue.build()

        XCTAssertEqual(queue.items.map(\.id), [
            "2026-10-12|morning|q1", "2026-10-12|morning|week-1-1", "2026-10-10|morning|q1"
        ], "the 13th's cards were labeled on an earlier day; the unsent step on the 12th wins over the filed one")
    }

    func testAnswersAndNotForMeSayHowACardLanded() throws {
        let filed = DeckAnswersFile.decodeAnswers(#"""
        {"answers":[{"card":"a","text":"  "},{"card":"b","text":"It stuck."},
                    {"card":"c","feedback":{"verdict":"skip","reasons":[]}},{"card":"d","action":"save"}]}
        """#)
        XCTAssertEqual(["a", "b", "c", "d"].map { filed[$0]?.saysHowItLanded == true }, [false, true, true, false],
                       "words or Not for Me count; a blank answer or an action alone doesn't")
    }

    func testBuildSkipsFiledAndUnsentAnswers() async throws {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files.merging([
            DailyDeckPaths.answers(date: "2026-10-13", kind: "morning"): #"{"answers":[{"card":"q1","text":"Because."}]}"#
        ]) { $1 }
        store.setAnswers(["w2": DeckAnswer(card: "w2", text: "Unsent, still counts.")], for: server, date: "2026-10-10", kind: "morning")
        let queue = makeQueue(client)

        await queue.build()

        XCTAssertEqual(queue.items.map(\.id), ["2026-10-10|morning|w1"])
        XCTAssertFalse(client.readPaths.contains(DailyDeckPaths.answers(date: "2026-10-10", kind: "morning")),
                       "only days with a filed answers file are read")
    }

    func testTheClosingCardAsksUntilTheQuestionJudgeIsCalibrated() async throws {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files.merging([
            "evals/deck/calibration.json": #"{"agreement": 0.62, "n": 30, "calibrated": false}"#
        ]) { $1 }
        let asking = makeQueue(client)
        await asking.build()
        XCTAssertTrue(asking.evalsWantLabels, "the judge is not calibrated yet")
        XCTAssertFalse(asking.items.isEmpty)

        client.files["evals/deck/calibration.json"] = #"{"agreement": 0.88, "n": 24, "calibrated": true}"#
        let done = makeQueue(client)
        await done.build()
        XCTAssertFalse(done.evalsWantLabels)
        XCTAssertEqual(done.items, [], "a calibrated judge needs no more cards")

        XCTAssertFalse(LabelQueueViewModel.isCalibrated(#"{"calibrated": false}"#))
        XCTAssertFalse(LabelQueueViewModel.isCalibrated("not json"))
    }

    func testCardsLabeledTodayCountAgainstTheDaysThree() async throws {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files
        let labelsClient = StubLabelsClient()
        let json = { (item: String, part: String, ts: String) in
            #"{"ts":"\#(ts)","feature":"daily_deck","item":"\#(item)","part":"\#(part)","verdict":"good"}"#
        }
        await labelsClient.setRecords(try [
            json("2026-10-01|morning|a", "card", "2026-10-13T08:10:00-04:00"),
            json("2026-10-01|morning|a", "question", "2026-10-13T08:10:05-04:00"),
            json("2026-10-01|morning|b", "card", "2026-10-12T21:00:00-04:00")
        ].map { try FeedbackDecoding.decode(LabelRecord.self, from: Data($0.utf8)) })
        let queue = makeQueue(client, labels: labelsClient)

        await queue.build()

        XCTAssertEqual(queue.labels.tappedItemCount(feature: "daily_deck", on: "2026-10-13"), 1,
                       "a card and its question are one card; yesterday's doesn't count")
        XCTAssertEqual(queue.items.map(\.id), ["2026-10-13|morning|q1", "2026-10-10|morning|w1"], "two left today")
    }

    func testBuildReadsTheWindowsDecksAndCountsDownAsCardsAreLabeled() async throws {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files
        let labelsClient = StubLabelsClient()
        let labeledJSON = #"{"feature":"daily_deck","item":"2026-10-10|morning|w2","part":"card","verdict":"good"}"#
        await labelsClient.setRecords([try FeedbackDecoding.decode(LabelRecord.self, from: Data(labeledJSON.utf8))])
        let queue = makeQueue(client, labels: labelsClient)

        await queue.build()

        XCTAssertEqual(queue.state, .ready)
        XCTAssertEqual(queue.items.map(\.id), ["2026-10-13|morning|q1", "2026-10-10|morning|w1"],
                       "w2's card label covers it, though its question isn't labeled")
        XCTAssertEqual(client.listedSessions, ["s-today"], "reads through the Daily Deck's stored session")
        XCTAssertFalse(client.readPaths.contains(DailyDeckPaths.deck(date: "2026-09-20", kind: "morning")),
                       "decks outside the window are never read")
        XCTAssertEqual(queue.unlabeledCount, 2)

        await queue.labels.tap(.good, for: .deckCard(date: "2026-10-10", kind: "morning", cardID: "w1"))
        XCTAssertEqual(queue.unlabeledCount, 1, "a card is done once it has a label")
        XCTAssertEqual(queue.items.count, 2, "the queue holds still while you label, so N of M stays put")

        XCTAssertEqual(queue.current?.id, "2026-10-13|morning|q1")
        queue.next()
        queue.next()
        queue.next()
        XCTAssertNil(queue.current, "past the last card the queue is done")
    }

    func testBuildIsReadOnly() async {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files

        await makeQueue(client).build()

        XCTAssertEqual(client.createdWorkspaces, [], "never creates a session")
        XCTAssertTrue(client.renamed.isEmpty, "never renames one")
        XCTAssertTrue(client.sent.isEmpty)
        XCTAssertTrue(client.sent.isEmpty, "never files answers")
        XCTAssertEqual(store.workspace(for: server), "/brain")
        XCTAssertEqual(store.session(for: server, date: "2026-10-13"), "s-today")
    }

    func testWithAnEmptyStoreItAsksToOpenTheBriefAndTouchesNothing() async {
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        let queue = makeQueue(client)

        await queue.build()

        XCTAssertEqual(queue.state, .needsBrief)
        XCTAssertEqual(queue.items, [])
        XCTAssertEqual(client.createdWorkspaces, [])
        XCTAssertTrue(client.renamed.isEmpty)
        XCTAssertTrue(client.listedSessions.isEmpty)
        XCTAssertNil(store.workspace(for: server), "never persists a workspace, even when the server has only one")
    }

    func testFallsBackToTheNewestStoredSessionInTheWindow() async {
        openedBrief(session: "s-oct10", on: "2026-10-10")
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files
        let queue = makeQueue(client)

        await queue.build()

        XCTAssertEqual(queue.state, .ready)
        XCTAssertEqual(client.listedSessions, ["s-oct10"])
    }

    /// The Brief reuses one reading session day after day, so an old one still reads; a vanished one doesn't.
    func testAnOldSessionStillReadsButAVanishedOneAsksToOpenTheBrief() async {
        openedBrief(session: "s-old", on: "2026-09-01")
        let old = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        old.files = Self.files
        let oldQueue = makeQueue(old)
        await oldQueue.build()
        XCTAssertEqual(oldQueue.state, .ready)
        XCTAssertEqual(old.listedSessions, ["s-old"])

        openedBrief(session: "s-gone")
        let vanished = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        vanished.vanished = ["s-gone"]
        let vanishedQueue = makeQueue(vanished)
        await vanishedQueue.build()
        XCTAssertEqual(vanishedQueue.state, .needsBrief)
        XCTAssertEqual(vanished.createdWorkspaces, [], "a vanished session is never replaced from here")
    }

    func testAMissingBriefsFolderIsAnEmptyQueue() async {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: nil, deck: "{}")
        let queue = makeQueue(client)

        await queue.build()

        XCTAssertEqual(queue.state, .ready)
        XCTAssertEqual(queue.items, [])
    }

    func testAnUndecodableDeckIsSkippedButATransportFailureFailsTheBuild() async {
        openedBrief()
        let client = QueueDeckClient(names: ["2026-10-13.morning.json", "2026-10-12.morning.json"])
        client.files = [
            DailyDeckPaths.deck(date: "2026-10-13", kind: "morning"): .success("not json"),
            DailyDeckPaths.deck(date: "2026-10-12", kind: "morning"): .success(Self.deck(date: "2026-10-12", cards: [
                #"{"id":"q1","type":"reflect","kind":"quote","body":"A"}"#
            ]))
        ]
        let skipping = makeQueue(client)
        await skipping.build()
        XCTAssertEqual(skipping.state, .ready)
        XCTAssertEqual(skipping.items.map(\.id), ["2026-10-12|morning|q1"])

        client.files[DailyDeckPaths.deck(date: "2026-10-13", kind: "morning")] = .failure(URLError(.timedOut))
        let failing = makeQueue(client)
        await failing.build()
        guard case .failed = failing.state else { return XCTFail("expected failed, got \(failing.state)") }
        XCTAssertEqual(failing.items, [])

        client.files[DailyDeckPaths.deck(date: "2026-10-13", kind: "morning")] = .success("not json")
        await failing.build()
        XCTAssertEqual(failing.state, .ready, "a failed build can run again")
    }

    func testCancellingMidBuildIsARetryableFailureNotAnEmptyQueue() async {
        openedBrief()
        let client = QueueDeckClient(names: ["2026-10-13.morning.json"])
        client.files = [DailyDeckPaths.deck(date: "2026-10-13", kind: "morning"): .success(Self.deck(date: "2026-10-13", cards: [
            #"{"id":"q1","type":"reflect","kind":"quote","body":"A"}"#
        ]))]
        let reading = expectation(description: "deck read started")
        client.onRead = { reading.fulfill() }
        client.holdsReads = true
        let queue = makeQueue(client)

        queue.start()
        await fulfillment(of: [reading], timeout: 5)
        queue.cancelBuild()
        client.releaseReads()
        await queue.build()

        guard case .failed = queue.state else { return XCTFail("expected failed, got \(queue.state)") }
        XCTAssertEqual(queue.items, [])
    }

    func testStartingTwiceRunsOneBuild() async {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: Self.names, deck: "{}")
        client.files = Self.files
        let queue = makeQueue(client)

        queue.start()
        queue.start()
        await queue.build()

        XCTAssertEqual(client.listedSessions.count, 1, "the row and the screen share one build")
        XCTAssertEqual(queue.state, .ready)
    }

    func testFailedLabelsLoadFailsTheQueueRatherThanShowingLabeledCards() async {
        openedBrief()
        let client = ScriptedDailyDeckClient(workspaces: ["/brain"], names: [], deck: "{}")
        let labelsClient = StubLabelsClient()
        await labelsClient.failLists()
        let queue = makeQueue(client, labels: labelsClient)

        await queue.build()

        guard case .failed = queue.state else { return XCTFail("expected failed, got \(queue.state)") }
    }

    private static let names = ["2026-10-13.morning.json", "2026-10-13.morning.answers.json", "2026-10-10.morning.json",
                                "2026-09-20.morning.json", "2026-10-12.weekly.json"]

    private static var files: [String: String] {
        [
            DailyDeckPaths.deck(date: "2026-10-13", kind: "morning"): deck(date: "2026-10-13", cards: [
                #"{"id":"q1","type":"reflect","kind":"quote","body":"A","question":"Why?"}"#
            ]),
            DailyDeckPaths.deck(date: "2026-10-10", kind: "morning"): deck(date: "2026-10-10", cards: [
                #"{"id":"w1","type":"reflect","kind":"wiki","body":"C"}"#,
                #"{"id":"w2","type":"reflect","kind":"wiki","body":"E","question":"So?"}"#
            ]),
            DailyDeckPaths.deck(date: "2026-09-20", kind: "morning"): deck(date: "2026-09-20", cards: [
                #"{"id":"old","type":"reflect","kind":"wiki","body":"F"}"#
            ])
        ]
    }

    private static func deck(date: String, cards: [String]) -> String {
        #"{"date":"\#(date)","kind":"morning","cards":[\#(cards.joined(separator: ","))]}"#
    }
}

/// Deck reads that can fail or wait. Never creates or renames a session.
private final class QueueDeckClient: DailyDeckDataClient, @unchecked Sendable {
    let names: [String]
    var files: [String: Result<String, Error>] = [:]
    var holdsReads = false
    var onRead: (() -> Void)?
    private var held: [CheckedContinuation<Void, Never>] = []
    private let lock = NSLock()

    init(names: [String]) { self.names = names }

    func releaseReads() {
        lock.lock()
        holdsReads = false
        let waiting = held
        held = []
        lock.unlock()
        waiting.forEach { $0.resume() }
    }

    func workspacePaths() async throws -> [String] { ["/brain"] }
    func createSession(workspace: String) async throws -> String { XCTFail("createSession"); return "x" }
    func renameSession(id: String, title: String) async throws { XCTFail("renameSession") }
    func entryNames(sessionID: String, path: String) async throws -> [String] { names }
    func startChat(sessionID: String, message: String, workspace: String) async throws { XCTFail("startChat") }
    func fileBrief(_ request: BriefFileRequest) async throws -> BriefFileResponse? { XCTFail("fileBrief"); return nil }
    func rawFile(sessionID: String, path: String) async throws -> Data { XCTFail("rawFile"); return Data() }
    func uploadWeekPhoto(weekEnding: String, jpeg: Data) async throws { XCTFail("uploadWeekPhoto") }
    func deleteWeekPhoto(weekEnding: String) async throws { XCTFail("deleteWeekPhoto") }
    func draftIntention(date: String, answers: DeckAnswersPayload) async throws -> WeekIntentionDraft {
        XCTFail("draftIntention"); return WeekIntentionDraft()
    }
    func goalsToday() async throws -> (day: String, isHerPaused: Bool) { XCTFail("goalsToday"); return ("", false) }
    func confirmWeek(_ request: GoalWeekRequest) async throws { XCTFail("confirmWeek") }

    func fileContent(sessionID: String, path: String) async throws -> String {
        onRead?()
        // Checked and parked under one lock, so a release can't slip between them.
        await withCheckedContinuation { continuation in
            lock.lock()
            if holdsReads {
                held.append(continuation)
                lock.unlock()
            } else {
                lock.unlock()
                continuation.resume()
            }
        }
        return try (files[path] ?? .failure(URLError(.fileDoesNotExist))).get()
    }
}

actor StubLabelsClient: LabelsDataClient {
    private(set) var saved: [LabelCreate] = []
    private(set) var availabilityChecks = 0
    private var records: [LabelRecord] = []
    private var available = true
    private var saveError: Error?
    private var listFails = false
    private var holdsSaves = false
    private var heldSave: CheckedContinuation<Void, Never>?
    private var saveWaiter: CheckedContinuation<Void, Never>?

    func setRecords(_ records: [LabelRecord]) { self.records = records }
    func setAvailable(_ value: Bool) { available = value }
    func fail(with error: Error?) { saveError = error }
    func failLists(_ fails: Bool = true) { listFails = fails }
    func holdSaves() { holdsSaves = true }

    func releaseSaves() {
        holdsSaves = false
        heldSave?.resume()
        heldSave = nil
    }

    /// Waits until `count` saves have arrived.
    func waitForSave(count: Int = 1) async {
        guard saved.count < count else { return }
        await withCheckedContinuation { saveWaiter = $0 }
    }

    func labels(feature: String, item: String?) async throws -> [LabelRecord] {
        if listFails { throw APIError.http(statusCode: 500, body: nil) }
        return records.filter { $0.feature == feature && (item == nil || $0.item == item) }
    }

    func save(_ body: LabelCreate) async throws -> LabelRecord {
        saved.append(body)
        saveWaiter?.resume()
        saveWaiter = nil
        if holdsSaves { await withCheckedContinuation { heldSave = $0 } }
        if let saveError { throw saveError }
        // Echoes the saved body, as the server does.
        var object: [String: Any] = ["feature": body.feature, "item": body.item, "part": body.part, "verdict": body.verdict.rawValue]
        object["note"] = body.note
        object["reason"] = body.reason
        return try FeedbackDecoding.decode(LabelRecord.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func isAvailable() async -> Bool {
        availabilityChecks += 1
        return available
    }
}

private actor StubFeedbackOnlyClient: FeedbackDataClient {
    func list() async throws -> [FeedbackEntry] { [] }
    func plan(id: String) async throws -> FeedbackPlan { FeedbackPlan(markdown: "") }
    func create(_ body: FeedbackCreate) async throws -> FeedbackEntry {
        try FeedbackDecoding.decode(FeedbackEntry.self, from: Data(#"{"id":"x"}"#.utf8))
    }
    func decide(id: String, _ decision: FeedbackDecision) async throws -> FeedbackEntry {
        try FeedbackDecoding.decode(FeedbackEntry.self, from: Data(#"{"id":"x"}"#.utf8))
    }
    func isAvailable() async -> Bool { true }
}
