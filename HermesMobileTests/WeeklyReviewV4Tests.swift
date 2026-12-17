import XCTest
@testable import HermesMobile

final class WeeklyReviewV4Tests: XCTestCase {
    /// A trimmed v4 weekly review as the vault's `build_weekly` writes it: one card of each weekly kind.
    private static let deckJSON = """
    {"version": 4, "date": "2026-11-01", "kind": "weekly", "wrapped": true,
     "cards": [
      {"id": "cover", "type": "month_cover", "title": "Bib in hand", "range": "Oct 26 – Nov 1", "color": "dusk",
       "note_from_past": {"week_ending": "2025-11-02", "text": "Hi from last year."},
       "month": {"name": "Week 44", "totals": [],
                 "day_lines": [{"day": "Mon", "line": "Warm while tired", "value": "present"}, {"line": "no day"}]}},
      {"id": "held", "type": "week_held", "color": "notes",
       "month": {"held": {"intention": "Get my sleep in a good place", "reasons": ["Tired", "Late screens"]},
                 "tiles": [{"text": "4 of 5", "label": "nights over 7 h"}]}},
      {"id": "numbers", "type": "month_sleep", "title": "Your week in numbers", "color": "notes",
       "month": {"days_in_month": 7, "first_weekday": 0, "labels": ["M", "T", "W", "T", "F", "S", "S"],
                 "rows": [{"id": "prep", "label": "Prep", "days": [1, 3]}],
                 "pips": [{"id": "apps", "label": "Applications", "count": 4}],
                 "sleep": {"score": 82, "delta": 5, "nights": [], "hrv": [], "tiles": []}}},
      {"id": "value-dad", "type": "value", "value": "dad", "name": "Becoming a dad", "color": "advisor",
       "month": {"scored": true, "input_first": true, "stat": {"value": 6, "label": "letters to her this week"},
                 "days": [1, 2, 3, 4, 5, 6], "days_in_month": 7}},
      {"id": "proud", "type": "month_question", "question": "What are you proudest of?", "color": "past",
       "month": {"input_first": true,
                 "body_week": {"lifted": ["done", "done", "off", "off", "off", "off", "ahead"],
                               "ran": ["off", "off", "off", "off", "off", "done", "ahead"],
                               "walked": ["off", "off", "off", "done", "done", "off", "ahead"],
                               "yoga": ["off", "off", "off", "off", "off", "off", "ahead"],
                               "lifted_label": "Push, Legs · 1 h", "ran_label": "Treadmill · 58 min", "yoga_label": null,
                               "active": {"minutes": 116, "goal": 150, "pip": 15}, "enough": false}}},
      {"id": "plan", "type": "week_plan", "color": "dusk",
       "month": {"proposal": {"intention": "One story a day", "obstacle": "Tired", "if_then": "If wiped, one story"}}},
      {"id": "keepsakes", "type": "week_letter", "range": "Nov 1, 2027", "color": "dusk",
       "month": {"themes": [{"title": "The night before the race", "line": "At peace."}]}},
      {"id": "close", "type": "close", "color": "dusk", "month": {"name": "Week 44", "year": 2026,
       "months": [{"month": "Jan"}, {"month": "", "title": "Bib in hand"}]}}
     ]}
    """

    private func deck() throws -> DailyDeck { try DailyDeck.decode(Self.deckJSON) }

    func testDecodesEveryWeeklyCardKind() throws {
        XCTAssertEqual(try deck().cards.map(\.type),
                       [.monthCover, .weekHeld, .monthSleep, .value, .monthQuestion, .weekPlan, .weekLetter, .close])
    }

    func testCoverCarriesDaysToStarAndLastYearsLetter() throws {
        let cover = try deck().cards[0]
        XCTAssertEqual(cover.month?.dayLines.map(\.day), ["Mon"])
        XCTAssertEqual(cover.month?.dayLines.first?.value, "present")
        XCTAssertEqual(cover.noteFromPast?.text, "Hi from last year.")
    }

    func testHeldPlanAndLetterDecode() throws {
        let cards = try deck().cards
        XCTAssertEqual(cards[1].month?.held?.intention, "Get my sleep in a good place")
        XCTAssertEqual(cards[1].month?.held?.reasons, ["Tired", "Late screens"])
        XCTAssertEqual(cards[5].month?.proposal?.ifThen, "If wiped, one story")
        XCTAssertEqual(cards[6].range, "Nov 1, 2027")
        XCTAssertEqual(cards[6].month?.themes.first?.title, "The night before the race")
    }

    func testACardCarriesBodysWeekWithItsSnakeCaseLines() throws {
        let week = try XCTUnwrap(deck().cards[4].month?.bodyWeek)
        XCTAssertEqual(week.lifted, [.done, .done, .off, .off, .off, .off, .ahead])
        XCTAssertEqual(week.walked.filter { $0 == .done }.count, 2)
        XCTAssertEqual(week.liftedLabel, "Push, Legs · 1 h", "the deck's decoder turns lifted_label into liftedLabel")
        XCTAssertEqual(week.ranLabel, "Treadmill · 58 min")
        XCTAssertNil(week.yogaLabel)
        XCTAssertEqual(week.active?.minutes, 116)
        XCTAssertEqual(week.active?.goal, 150)
        XCTAssertFalse(week.enough)
        XCTAssertNil(try deck().cards[3].month?.bodyWeek)
    }

    func testWeekScaleNumbersAndInputFirstCards() throws {
        let cards = try deck().cards
        XCTAssertEqual(cards[2].month?.daysInMonth, 7)
        XCTAssertEqual(cards[2].month?.labels.count, 7)
        XCTAssertEqual(cards[2].month?.pips.first?.count, 4)
        XCTAssertEqual(cards[3].month?.scored, true)
        XCTAssertEqual(cards[3].month?.inputFirst, true)
        XCTAssertEqual(cards[3].month?.stat?.value, 6)
        XCTAssertEqual(cards[4].month?.inputFirst, true)
    }

    func testWeeklyCardsWearTheirPapersAndShowNoChapterLine() throws {
        let cards = try deck().cards
        XCTAssertEqual(DeckPalette.of(cards[1]).colors, .dusk)
        XCTAssertEqual(DeckPalette.of(cards[3]).colors, .dusk)
        XCTAssertEqual(DeckPalette.of(cards[5]).colors, .dusk)
        XCTAssertEqual(DeckPalette.of(cards[6]).colors, .advisor, "the letter is to a person")
        XCTAssertTrue(cards.allSatisfy { $0.chapterLabel == nil })
    }

    // MARK: v5

    /// The v5 review's own shapes: a pattern card and the one values card.
    private static let v5JSON = """
    {"version": 5, "date": "2026-12-13", "kind": "weekly", "wrapped": true,
     "cards": [
      {"id": "pattern-1", "type": "month_question", "title": "Slowing down to prepare", "color": "dusk",
       "lines": ["Pattern 1 of 2"], "body": "You kept choosing a few small things.", "question": "What comes first next week?",
       "month": {"snippets": [{"day": "Dec 9", "text": "One thing at a time."}]}},
      {"id": "values", "type": "week_values", "title": "How you lived them", "color": "dusk", "lines": ["Your values"],
       "month": {"days_in_month": 7, "values": [
         {"id": "present", "name": "Was present", "read": "Calm at dinner.", "snippets": []},
         {"id": "dad", "name": "Becoming a dad", "read": "Six letters.", "days": [1, 2, 4], "stat_label": "letters to her",
          "snippets": [{"day": "Dec 10", "text": "I love you already."}]},
         {"name": "no id"}]}}
     ]}
    """

    func testV5PatternAndValuesDecode() throws {
        let cards = try DailyDeck.decode(Self.v5JSON).cards
        XCTAssertEqual(cards.map(\.type), [.monthQuestion, .weekValues])
        XCTAssertEqual(cards[0].lines, ["Pattern 1 of 2"])
        XCTAssertEqual(cards[0].body, "You kept choosing a few small things.")
        let rows = try XCTUnwrap(cards[1].month?.values)
        XCTAssertEqual(rows.map(\.id), ["present", "dad"], "a row without an id is dropped")
        XCTAssertEqual(rows[1].days, [1, 2, 4])
        XCTAssertEqual(rows[1].statLabel, "letters to her")
        XCTAssertEqual(rows[1].snippets.first?.text, "I love you already.")
        XCTAssertTrue(rows[0].snippets.isEmpty)
        XCTAssertEqual(DeckPalette.of(cards[1]).colors, HermexPaper.dusk)
        XCTAssertFalse(cards[1].takesFeedback)
    }
}
