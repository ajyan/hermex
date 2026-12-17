import Foundation
import XCTest
@testable import HermesMobile

/// The Us card (a private daily question about Alex and the two of them) and Brain › Us:
/// the deck contract, the card's paper, its feedback sheet's reasons and More like this vote,
/// and the `us` Brain module's list.
final class DeckUsCardTests: XCTestCase {
    private let server = URL(string: "https://brain.example.test")!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "DeckUsCardTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    static let deckJSON = #"""
    {"date": "2026-12-16", "kind": "morning", "cards": [
      {"id": "us", "type": "prompt", "kind": "us", "title": "Seeing her",
       "question": "What did Alex carry this week that you didn't see until later?",
       "alt_questions": ["When did she light up this week?", "What is she quietly worried about?"],
       "reason": "Us · Seeing her", "files_to": "us",
       "ref": {"topic": "seeing_her", "subject": "", "source": "model"}},
      {"id": "past", "type": "prompt", "kind": "past", "title": "Stony Brook", "question": "Who were you there?"},
      {"id": "close", "type": "close"}
    ]}
    """#

    static let threadJSON = #"""
    {"date": "2026-12-16", "kind": "morning", "cards": [
      {"id": "us", "type": "prompt", "kind": "us", "title": "Our story",
       "question": "What would you tell her about that night now?",
       "reason": "Us · Our story", "files_to": "us",
       "ref": {"topic": "our_story", "subject": "", "source": "bank"},
       "thread": {"label": "From a retro", "quote": "“I needed you to ask first.”", "at": "Nov 29, 2026 · Alex"}}
    ]}
    """#

    // MARK: - The card

    func testUsCardDecodesAsAPromptLikeLookingBack() throws {
        let cards = try DailyDeck.decode(Self.deckJSON).cards
        XCTAssertEqual(cards.map(\.id), ["us", "past", "close"])
        let us = cards[0]
        XCTAssertTrue(us.isUs)
        XCTAssertFalse(us.isPast || us.isFuture || us.isLetter)
        XCTAssertFalse(cards[1].isUs, "a Looking back card is not an Us card")
        XCTAssertTrue(us.takesText, "answered in the card's answer box")
        XCTAssertEqual(us.question, "What did Alex carry this week that you didn't see until later?")
        XCTAssertEqual(us.altQuestions.count, 2, "Regenerate swaps through the alternates")
        XCTAssertNil(us.thread)
        XCTAssertEqual(us.kindLabel(.of(us), advisor: "Coach"), "Us · Seeing her", "the theme, not the day's advisor")
        XCTAssertEqual(DeckCopy.invitation(for: us), "Write it down")
        XCTAssertEqual(DeckPage.card(us).isUs, true)
        XCTAssertEqual(DeckPage.card(cards[1]).isUs, false)
    }

    func testUsCardCarriesARetroQuoteAsItsThread() throws {
        let us = try DailyDeck.decode(Self.threadJSON).cards[0]
        XCTAssertTrue(us.isUs)
        XCTAssertEqual(us.thread?.label, "From a retro")
        XCTAssertEqual(us.thread?.quote, "“I needed you to ask first.”")
        XCTAssertEqual(us.thread?.at, "Nov 29, 2026 · Alex")
        XCTAssertEqual(DeckCopy.invitation(for: us), "Write it down", "a thread doesn't change the way in")
    }

    func testUsCardWearsItsOwnPaper() throws {
        let us = try DailyDeck.decode(Self.deckJSON).cards[0]
        let palette = DeckPalette.of(us)
        XCTAssertEqual(palette, .us)
        XCTAssertEqual(palette.colors, HermexPaper.us)
        XCTAssertEqual(palette.colors, .rose)
        XCTAssertNotEqual(palette.colors, DeckPalette.letter.colors, "not Letters' paper")
        XCTAssertNotEqual(palette.colors, DeckPalette.lookingBack.colors, "not Looking back's paper")
        XCTAssertNotEqual(palette.symbol, DeckPalette.letter.symbol, "a heart mark distinct from Letters'")
        XCTAssertEqual(palette.symbol, BrainModuleID.us.symbolName, "one mark for the card and Brain › Us")
        XCTAssertFalse(palette.isNeutralCard)
    }

    // MARK: - Feedback

    func testUsReasonsReplaceTheDefaultsOnlyOnTheUsCard() throws {
        let cards = try DailyDeck.decode(Self.deckJSON).cards
        XCTAssertEqual(DeckFeedback.reasons(for: cards[0]).map(\.id), ["wording", "not_now", "heavy", "covered"])
        XCTAssertEqual(DeckFeedback.reasons(for: cards[0]).map(\.label),
                       ["Wording's off", "Not now", "Too heavy", "Covered it"])
        XCTAssertEqual(DeckFeedback.reasons(for: cards[1]).map(\.id), ["topic", "question", "repeat", "length"],
                       "other cards keep theirs")
    }

    func testMoreVerdictEncodesAsMoreAndKeepsTheCard() throws {
        let more = DeckFeedback(verdict: .more)
        let json = String(decoding: try JSONEncoder().encode(more), as: UTF8.self)
        XCTAssertTrue(json.contains(#""verdict":"more""#), json)
        XCTAssertFalse(more.dismissesCard)
        XCTAssertTrue(DeckFeedback(verdict: .less).dismissesCard)
        XCTAssertTrue(DeckFeedback(verdict: .skip).dismissesCard)
        XCTAssertEqual(try JSONDecoder().decode(DeckFeedback.self, from: Data(json.utf8)), more)
    }

    func testAnUnknownVerdictDropsOnlyItsAnswerAndNeverTheDeck() throws {
        XCTAssertEqual(try DailyDeck.decode(Self.deckJSON).cards.count, 3, "the deck carries no verdicts")
        let answers = DeckAnswersFile.decodeAnswers(#"""
        {"answers": [
          {"card": "us", "text": "She carried the night feeds.", "feedback": {"verdict": "more"}},
          {"card": "past", "feedback": {"verdict": "love"}},
          {"card": "x", "text": "kept", "feedback": {"verdict": "less", "reasons": ["heavy"]}}
        ]}
        """#)
        XCTAssertEqual(answers.keys.sorted(), ["us", "x"])
        XCTAssertEqual(answers["us"]?.feedback, DeckFeedback(verdict: .more))
        XCTAssertEqual(answers["us"]?.text, "She carried the night feeds.")
        XCTAssertEqual(answers["x"]?.feedback?.reasons, ["heavy"])
    }

    @MainActor
    func testMoreLikeThisRecordsTheVoteAndTheCardStaysToAnswer() async throws {
        let viewModel = try await loadedViewModel()
        let us = viewModel.cards[0]
        viewModel.vote(us, feedback: DeckFeedback(verdict: .more, note: "  more like this  "))

        XCTAssertEqual(viewModel.visiblePages.map(\.id), ["us", "past", "close"], "the card stays in the deck")
        XCTAssertEqual(viewModel.skippedCount, 0)
        XCTAssertNil(viewModel.lastDismissal, "no Skipped toast")
        XCTAssertEqual(viewModel.answer(for: us)?.feedback, DeckFeedback(verdict: .more, note: "more like this"))

        viewModel.setText("She carried the night feeds.", for: us)
        XCTAssertEqual(viewModel.answeredCount, 1, "still answerable after the vote")
        let payload = DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers, completedAt: Date())
        XCTAssertEqual(payload.answers.first?.feedback?.verdict, .more, "the vote is filed with the answer")

        viewModel.restoreSkipped()
        XCTAssertEqual(viewModel.answer(for: us)?.feedback?.verdict, .more, "Restore Skipped leaves a vote alone")

        viewModel.vote(us, feedback: nil)
        XCTAssertNil(viewModel.answer(for: us)?.feedback, "tapped again, the vote is taken back")
        XCTAssertEqual(viewModel.answer(for: us)?.text, "She carried the night feeds.")
    }

    @MainActor
    func testAVoteAfterASwapNamesTheSwappedQuestionInTheFiledAnswer() async throws {
        let viewModel = try await loadedViewModel()
        let us = viewModel.cards[0]
        viewModel.regenerateQuestion(for: us)
        let shown = try XCTUnwrap(viewModel.question(for: us))
        XCTAssertEqual(shown, "When did she light up this week?")
        XCTAssertEqual(viewModel.answer(for: us)?.question, shown, "the answer files the swapped-in question")

        // What the sheet sends on a 👎 after the swap.
        viewModel.dismiss(us, feedback: DeckFeedback(verdict: .less, reasons: ["not_now"], question: shown))
        let message = try DeckAnswersPayload(deck: try XCTUnwrap(viewModel.deck), answers: viewModel.answers,
                                             completedAt: Date()).message()
        XCTAssertTrue(message.contains(#""verdict" : "less""#), message)
        XCTAssertTrue(message.contains(#""reasons" : ["#), message)
        XCTAssertTrue(message.contains(#""not_now""#), message)
        XCTAssertTrue(message.contains(#""question" : "When did she light up this week?""#), message)

        let roundTrip = try JSONDecoder().decode(DeckFeedback.self, from: JSONEncoder().encode(
            DeckFeedback(verdict: .more, question: shown)))
        XCTAssertEqual(roundTrip.question, shown)
        XCTAssertNil(try JSONDecoder().decode(DeckFeedback.self, from: Data(#"{"verdict":"skip"}"#.utf8)).question,
                     "older feedback without a question still decodes")
    }

    @MainActor
    func testLessLikeThisStillDropsTheUsCard() async throws {
        let viewModel = try await loadedViewModel()
        viewModel.dismiss(viewModel.cards[0], feedback: DeckFeedback(verdict: .less, reasons: ["heavy"]))
        XCTAssertEqual(viewModel.visiblePages.map(\.id), ["past", "close"])
        XCTAssertEqual(viewModel.skippedCount, 1)
    }

    // MARK: - Brain › Us

    func testUsModuleDecodesFromTheModulesList() throws {
        let response = try JSONDecoder().decode(BrainModulesResponse.self, from: Data(#"""
        {"modules": [{"id": "letters", "title": "Letters", "count": 12, "subtitle": "To her"},
                     {"id": "us", "title": "Us", "count": 56, "subtitle": "The Us page and 55 retros"},
                     {"id": "someday", "title": "Skipped"}]}
        """#.utf8))
        XCTAssertEqual(response.modules.map(\.id), [.letters, .us])
        XCTAssertEqual(response.modules[1].count, 56)
        XCTAssertEqual(BrainHomeLayout.ordered(Array(response.modules.reversed())).map(\.id), [.letters, .us])
        XCTAssertEqual(BrainModuleID.us.defaultTitle, "Us")
        XCTAssertEqual(BrainModuleID.us.kindName, "Retro")
        XCTAssertEqual(BrainModuleID.us.paper, .us, "Brain › Us wears the Us card's paper")
    }

    func testUsListDecodesTheUsPageAndRetros() throws {
        let list = try JSONDecoder().decode(BrainList.self, from: Data(#"""
        {"items": [
          {"module": "us", "id": "us/us.md", "title": "Us page", "kind": "us_page"},
          {"module": "us", "id": "us/retros/2026-11-29.md", "title": "November 29, 2026", "date": "2026-11-29",
           "subtitle": "9 questions", "preview": "What went well? · What was hard?", "kind": "retro"}],
         "groups": [{"title": "", "ids": ["us/us.md"]},
                    {"title": "November 2026", "ids": ["us/retros/2026-11-29.md"]}]}
        """#.utf8))
        XCTAssertEqual(list.items.map(\.module), [.us, .us])
        XCTAssertEqual(list.items.map(\.kind), ["us_page", "retro"])
        XCTAssertEqual(list.items[1].subtitle, "9 questions")
        XCTAssertEqual(list.items[1].preview, "What went well? · What was hard?")
        XCTAssertEqual(list.groups.map(\.title), ["", "November 2026"])
        XCTAssertEqual(DeckCard.brainRoute(forLink: "us/retros/2026-11-29.md"), .page(.us, "us/retros/2026-11-29.md"))
    }

    // MARK: - Helpers

    @MainActor
    private func loadedViewModel() async throws -> DailyDeckViewModel {
        let store = DailyDeckStore(defaults: defaults)
        store.setWorkspace("/vault", for: server)
        let client = ScriptedDailyDeckClient(workspaces: [], names: ["2026-12-16.morning.json"], deck: Self.deckJSON)
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
        let viewModel = DailyDeckViewModel(server: server, client: client, store: store, now: { now })
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .ready)
        return viewModel
    }
}
