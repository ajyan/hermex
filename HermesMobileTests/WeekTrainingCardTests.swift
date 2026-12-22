import SwiftUI
import XCTest
@testable import HermesMobile

private final class FakeTrainingClient: BodyDataClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _log: [String] = []
    var fails = false
    var failure: Error = URLError(.badServerResponse)
    var homeProposals: [BodyProposal]?
    var log: [String] { lock.withLock { _log } }

    func decide(proposalID: String, accept: Bool) async throws -> BodyProposal {
        lock.withLock { _log.append("decide:\(proposalID):\(accept ? "accept" : "skip")") }
        if fails { throw failure }
        return try WeekTrainingCardTests.proposal(id: proposalID, status: accept ? "accepted" : "skipped")
    }

    func home() async throws -> BodyHome {
        guard let homeProposals else { throw URLError(.notConnectedToInternet) }
        let base = try PrepDecoding.decode(BodyHome.self, from: BodyModelsTests.fixture("home.json"))
        return base.with(proposals: homeProposals)
    }
    func prescription(day: String?) async throws -> BodyPrescription { throw URLError(.unsupportedURL) }
    func save(_ session: BodySession) async throws -> BodySession { throw URLError(.unsupportedURL) }
    func finish(id: String, check: BodyCheck) async throws -> BodyFinishResult { throw URLError(.unsupportedURL) }
    func session(id: String) async throws -> BodySession { throw URLError(.unsupportedURL) }
    func sessions(before: String?) async throws -> [BodySessionSummary] { throw URLError(.unsupportedURL) }
    func lift(id: String) async throws -> BodyLift { throw URLError(.unsupportedURL) }
    func plan() async throws -> BodyPlan { throw URLError(.unsupportedURL) }
    func savePlan(_ plan: BodyPlan) async throws -> BodyPlan { throw URLError(.unsupportedURL) }
    func sleepHistory() async throws -> SleepHistory? { throw URLError(.unsupportedURL) }
    func logActivity(kind: String, minutes: Int) async throws -> BodyHome { throw URLError(.unsupportedURL) }
    func removeActivity(id: String) async throws -> BodyHome { throw URLError(.unsupportedURL) }
    func pickCue(lift: String, index: Int) async throws -> BodyForm { throw URLError(.unsupportedURL) }
}

@MainActor
final class WeekTrainingCardTests: XCTestCase {
    nonisolated static func proposal(id: String, status: String = "pending") throws -> BodyProposal {
        let json = """
        {"id": "\(id)", "kind": "reset", "lift": "strict-press", "title": "Strict press: 70 lb for 3 x 8",
         "why": ["Missed reps twice", "Slept 5.4 h Thu"], "rule": "Two misses in a row", "status": "\(status)"}
        """
        return try PrepDecoding.decode(BodyProposal.self, from: Data(json.utf8))
    }

    private static let deckJSON = """
    {"version": 3, "date": "2026-11-01", "kind": "weekly", "generated_at": "2026-11-01T05:30:00-04:00",
     "cards": [
      {"id": "training", "type": "training", "headline": "Three sessions, press stalled",
       "bullets": ["Push, legs, pull all done", "Press missed reps twice", 7, "Sleep ran short Thursday"],
       "proposals": [
         {"id": "p1", "kind": "reset", "lift": "strict-press", "title": "Strict press: 70 lb for 3 x 8",
          "why": ["Missed reps twice"], "rule": "Two misses in a row", "status": "pending"},
         {"nope": true},
         {"id": "p2", "kind": "deload", "title": "Deload next week", "why": [], "rule": "", "status": "skipped"}],
       "chapter": "steer"},
      {"id": "close", "type": "close"}
     ]}
    """

    func testTrainingCardTypeDecodes() throws {
        let deck = try DailyDeck.decode(Self.deckJSON)
        XCTAssertEqual(deck.cards.map(\.type), [.training, .close])
        let card = deck.cards[0]
        XCTAssertEqual(card.headline, "Three sessions, press stalled")
        XCTAssertEqual(card.bullets, ["Push, legs, pull all done", "Press missed reps twice", "Sleep ran short Thursday"],
                       "a bullet that isn't text is dropped alone")
        XCTAssertEqual(card.proposals.map(\.id), ["p1", "p2"], "a proposal that fails to decode is dropped alone")
        XCTAssertEqual(card.proposals[0].why, ["Missed reps twice"])
        XCTAssertEqual(card.chapter, "steer")
        XCTAssertFalse(card.takesFeedback)
        XCTAssertFalse(card.takesText)
        XCTAssertEqual(DeckPalette.of(card).name, "Training")
    }

    /// The week in numbers decodes with the card; a part that fails is left off alone (e28ba62e11a9).
    func testTrainingStatsDecode() throws {
        let json = """
        {"version": 1, "date": "2026-11-22", "kind": "weekly", "cards": [
          {"id": "training", "type": "training", "headline": "Solid pull with tight back",
           "bullets": ["Pull leads Monday."], "proposals": [],
           "stats": {"tiles": [{"label": "Lifted", "value": "16,534 lb", "note": "+76% on last week"},
                               {"label": "Time"}],
                     "improved": [{"name": "Goblet squat", "value": "45 lb", "note": "from 36 lb"}, {"name": "Row"}]}}
        ]}
        """
        let card = try XCTUnwrap(DailyDeck.decode(json).cards.first)
        let stats = try XCTUnwrap(card.trainingStats)
        XCTAssertEqual(stats.tiles.map(\.value), ["16,534 lb"], "a tile without a value is dropped alone")
        XCTAssertEqual(stats.improved.map(\.tile.label), ["Goblet squat"], "a lift without a value is dropped alone")
        XCTAssertEqual(stats.improved.first?.tile.note, "from 36 lb")
        XCTAssertEqual(card.bullets, ["Pull leads Monday."])
        XCTAssertNil(try DailyDeck.decode(Self.deckJSON).cards[0].trainingStats, "an older card has no numbers")
    }

    /// The thread card's answers fold under the questions they answered, his words opening as the quote.
    func testThreadAnswersFoldUnderTheirQuestions() throws {
        let json = """
        {"day": "Nov 17", "text": "Draw a line.", "asked": "Where does your influence end?"}
        """
        let asked = try JSONDecoder().decode(DeckMonth.Snippet.self, from: Data(json.utf8))
        let bare = try JSONDecoder().decode(DeckMonth.Snippet.self, from: Data(#"{"day": "Nov 21", "text": "Listen."}"#.utf8))
        let rows = MonthQuestionCard.folded([asked, bare])
        XCTAssertEqual(rows.map(\.label), ["Where does your influence end?", "Nov 21"])
        XCTAssertEqual(rows.map(\.text), ["", ""])
        XCTAssertEqual(rows.map(\.quote), ["Draw a line.", "Listen."])
    }

    /// Body home, the finish screen and this card all draw `CoachProposalCard`, so they share one
    /// vocabulary: Use (primary), Not now, and Ask only where a chat can open.
    func testEveryProposalSaysUseNotNowAndAsk() throws {
        typealias Card = CoachProposalCard
        XCTAssertEqual(Card.actions(canDecide: true, canAsk: true), [.use, .notNow, .ask])
        XCTAssertEqual(Card.actions(canDecide: true, canAsk: false), [.use, .notNow])
        XCTAssertEqual(Card.actions(canDecide: false, canAsk: false), [], "a review without the Body API is read-only")
        XCTAssertEqual(Card.actions(canDecide: true, canAsk: true).map(\.label), ["Use", "Not now", "Ask"])
        XCTAssertEqual(Card.Action.notNow.accessibilityLabel("Deload"), "Not now: Deload")
        XCTAssertEqual(Card.Action.ask.accessibilityLabel("Deload"), "Ask Hulcher about: Deload")
    }

    /// The card's buttons call the actions it was given, as VoiceOver would press them.
    func testTheCardsButtonsCallTheirActions() async throws {
        var calls: [String] = []
        let proposal = try Self.proposal(id: "p1")
        let window = try HostedWindow.show(VStack {
            Button("Hosted probe") {}
            CoachProposalCard(proposal: proposal, style: .compact, use: { calls.append("use") },
                              notNow: { calls.append("notNow") }, ask: { calls.append("ask") })
        })
        defer { HostedWindow.close(window) }
        await settle(window)
        try XCTSkipUnless(HostedWindow.element("Hosted probe", in: window) != nil,
                          "This toolchain does not expose the SwiftUI accessibility tree")
        for label in ["Use: \(proposal.title)", "Not now: \(proposal.title)", "Ask Hulcher about: \(proposal.title)"] {
            XCTAssertTrue(try XCTUnwrap(HostedWindow.element(label, in: window), label).accessibilityActivate())
        }
        XCTAssertEqual(calls, ["use", "notNow", "ask"])
    }

    func testPendingProposalsOnly() throws {
        let card = try DailyDeck.decode(Self.deckJSON).cards[0]
        let model = WeekTrainingModel(client: FakeTrainingClient())
        XCTAssertEqual(model.visible(card.proposals).map(\.id), ["p1"])
    }

    func testUseHidesTheProposalAndSendsAccept() async throws {
        let client = FakeTrainingClient()
        let model = WeekTrainingModel(client: client)
        let proposal = try Self.proposal(id: "p1")
        await model.decide(proposal, accept: true)
        XCTAssertEqual(client.log, ["decide:p1:accept"])
        XCTAssertTrue(model.visible([proposal]).isEmpty)
        XCTAssertNil(model.error)
    }

    func testFailedDecisionRollsBack() async throws {
        let client = FakeTrainingClient()
        client.fails = true
        let model = WeekTrainingModel(client: client)
        let proposal = try Self.proposal(id: "p1")
        await model.decide(proposal, accept: false)
        XCTAssertEqual(model.visible([proposal]).map(\.id), ["p1"], "the proposal comes back when the server says no")
        XCTAssertNotNil(model.error)
        XCTAssertTrue(model.deciding.isEmpty)
    }

    func testWithoutAClientNothingIsDecided() async throws {
        let model = WeekTrainingModel(client: nil)
        let proposal = try Self.proposal(id: "p1")
        XCTAssertFalse(model.canDecide)
        await model.decide(proposal, accept: true)
        XCTAssertEqual(model.visible([proposal]).map(\.id), ["p1"])
    }

    func testReconcileHidesProposalsNoLongerPendingOnServer() async throws {
        let client = FakeTrainingClient()
        client.homeProposals = [try Self.proposal(id: "p2")]
        let model = WeekTrainingModel(client: client)
        let p1 = try Self.proposal(id: "p1"), p2 = try Self.proposal(id: "p2")
        XCTAssertEqual(model.visible([p1, p2]).map(\.id), ["p1", "p2"], "before the read, the deck's own list shows")
        await model.reconcile()
        XCTAssertEqual(model.visible([p1, p2]).map(\.id), ["p2"])
    }

    func testFailedReconcileLeavesTheDeckList() async throws {
        let model = WeekTrainingModel(client: FakeTrainingClient())
        let p1 = try Self.proposal(id: "p1")
        await model.reconcile()
        XCTAssertEqual(model.visible([p1]).map(\.id), ["p1"])
    }

    func testAlreadyDecidedStaysHiddenWithoutAnError() async throws {
        for status in [404, 409] {
            let client = FakeTrainingClient()
            client.fails = true
            client.failure = APIError.http(statusCode: status, body: nil)
            let model = WeekTrainingModel(client: client)
            let proposal = try Self.proposal(id: "p1")
            await model.decide(proposal, accept: true)
            XCTAssertTrue(model.visible([proposal]).isEmpty, "HTTP \(status)")
            XCTAssertNil(model.error, "HTTP \(status)")
        }
    }
}

/// A SwiftUI view hosted in a real window, driven through its accessibility elements as VoiceOver
/// would (the the hosted view tests pattern). Pair with `XCTestCase.settle(_:)`.
@MainActor
enum HostedWindow {
    static func show<V: View>(_ view: V) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIHostingController(rootView: view.transaction { $0.disablesAnimations = true })
        window.makeKeyAndVisible()
        return window
    }

    static func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// The first accessibility element under `root` with exactly this label.
    static func element(_ label: String, in root: UIView) -> NSObject? {
        var pending: [NSObject] = [root]
        var seen: Set<ObjectIdentifier> = []
        while let node = pending.popLast() {
            guard seen.insert(ObjectIdentifier(node)).inserted else { continue }
            if node.accessibilityLabel == label { return node }
            pending += (node as? UIView)?.subviews ?? []
            pending += (node.accessibilityElements ?? []).compactMap { $0 as? NSObject }
            let count = node.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                pending += (0..<count).compactMap { node.accessibilityElement(at: $0) as? NSObject }
            }
        }
        return nil
    }
}
