import XCTest
@testable import HermesMobile

/// A second look (`DeckLook`, `DeckLookStep`): the wire contract, and which of its three steps waits for him.
final class DeckLookCardTests: XCTestCase {
    private func card(look: String) throws -> DeckCard {
        try XCTUnwrap(DailyDeck.decode(#"""
        {"date": "2026-12-25", "kind": "morning", "cards": [
          {"id": "past", "type": "prompt", "kind": "past", "title": "A second look", "act": "writing",
           "question": "What are you leaving out?", "alt_questions": ["How would they tell it?"], "files_to": "past",
           "look": \#(look)}
        ]}
        """#).cards.first)
    }

    func testDecodesHisLinesAndDropsABrokenOne() throws {
        let look = try XCTUnwrap(card(look: #"""
        {"ask": "What's on your mind?", "retell": "How would you tell it now?",
         "lines": [{"quote": "I snapped at him.", "at": "Monday"}, {"at": "Sunday"}, {"quote": "  "}]}
        """#).look)
        XCTAssertEqual(look.lines.map(\.quote), ["I snapped at him."])
        XCTAssertEqual(look.lines.first?.at, "Monday")
        XCTAssertEqual(look.retell, "How would you tell it now?")
    }

    func testAnEmptyLookStillAsksAndACardWithoutOneIsPlainLookingBack() throws {
        XCTAssertEqual(try card(look: "{}").look?.ask, "What's on your mind?")
        XCTAssertEqual(try card(look: #"{"ask": " ", "retell": ""}"#).look?.retell, "How would you tell it now?")
        XCTAssertNil(try card(look: "null").look)
    }

    @MainActor
    func testAStepWaitsForTheSheetToCloseThenLandsWithNoLookup() throws {
        let card = try card(look: "{}")
        let suite = "DeckLookCardTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = DailyDeckViewModel(server: try XCTUnwrap(URL(string: "https://brain.example.test")),
                                       client: ScriptedDailyDeckClient(workspaces: [], names: [], deck: "{}"),
                                       store: DailyDeckStore(defaults: defaults))
        model.beginWriting(card)
        model.setNote(DeckLookStep.situationKey, "I snapped at him.", for: card)
        XCTAssertEqual(DeckLookStep.current(model.shownAnswer(for: card)), .situation, "nothing moves behind the sheet")
        XCTAssertTrue(model.endWriting(card))
        XCTAssertEqual(DeckLookStep.current(model.shownAnswer(for: card)), .question)
        XCTAssertNil(model.connections[card.id])
        model.beginWriting(card)
        XCTAssertFalse(model.endWriting(card), "unchanged words land nothing")
    }

    func testTheStepsComeOneAtATimeAndAClearedOneAsksAgain() throws {
        XCTAssertEqual(DeckLookStep.current(nil), .situation)
        var answer = DeckAnswer(card: "past")
        answer.notes = [DeckLookStep.situationKey: "I snapped at him."]
        XCTAssertEqual(DeckLookStep.current(answer), .question)
        XCTAssertTrue(answer.isAnswer(for: try card(look: "{}")), "the situation alone files")
        answer.text = "That I started it."
        XCTAssertEqual(DeckLookStep.current(answer), .retelling)
        answer.notes?[DeckLookStep.retellingKey] = "We were both tired."
        XCTAssertNil(DeckLookStep.current(answer))
        answer.text = "  "
        XCTAssertEqual(DeckLookStep.current(answer), .question)
        XCTAssertEqual(DeckLookStep.retelling.words(in: answer), "We were both tired.")
    }
}
