import SwiftUI
import XCTest
@testable import HermesMobile

/// The episode/event display strings are locale-aware. Pin the display locale
/// to `en_US` so the expected strings (and time formats) are deterministic
/// regardless of the developer's machine.
final class ActivityPresentationTests: XCTestCase {
    /// A UTC calendar pinned to `en_US` so the expected strings (12-hour
    /// clock, no leading zero) are deterministic regardless of the
    /// developer's machine.
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    override func setUp() {
        super.setUp()
        ActivityPresentation.localeForDisplay = Locale(identifier: "en_US")
    }

    override func tearDown() {
        ActivityPresentation.localeForDisplay = Locale.autoupdatingCurrent
        super.tearDown()
    }

    // MARK: - episodeSubtitle

    func testOutcomeColorsAreStatusColorsNeverAccent() {
        XCTAssertEqual(ActivityPresentation.outcomeStyle(.approved), .hxSuccess)
        XCTAssertEqual(ActivityPresentation.outcomeStyle(.denied), .hxWarning)
        XCTAssertEqual(ActivityPresentation.outcomeStyle(.error), .hxDanger)
        for outcome in [AtlasOutcome.ok, .approved, .denied, .blocked, .error, .unknown] {
            XCTAssertNotEqual(ActivityPresentation.outcomeStyle(outcome), Color.accentColor)
        }
    }

    func testPrimaryButtonIsNousBlueWithoutAPaperAndTheGlowOnOne() {
        let plain = ChatDecisionButtonStyle.primaryColors(on: nil)
        XCTAssertEqual(plain.fill, Color.accentColor)
        XCTAssertEqual(plain.text, .hxOnAccent)

        let request = ChatDecisionButtonStyle.primaryColors(on: .request)
        XCTAssertEqual(request.fill, HermexPaper.request.glow)
        XCTAssertEqual(request.text, HermexPaper.request.onGlow)
    }

    func testEpisodeSubtitleSpan() throws {
        let first = try date("2026-10-02T17:12:00Z")
        let last = try date("2026-10-02T17:14:00Z")
        let subtitle = ActivityPresentation.episodeSubtitle(
            count: 6, first: first, last: last, calendar: Self.utcCalendar
        )
        // en_US + UTC: 12-hour clock, no leading zero, en dash between times.
        XCTAssertEqual(subtitle, "6 events · 5:12–5:14 PM")
    }

    func testEpisodeSubtitleSingleEvent() throws {
        let ts = try date("2026-10-02T17:12:00Z")
        let subtitle = ActivityPresentation.episodeSubtitle(
            count: 1, first: ts, last: ts, calendar: Self.utcCalendar
        )
        XCTAssertEqual(subtitle, "1 event · at 5:12 PM")
    }

    func testEpisodeSubtitleTwoEvents() throws {
        let first = try date("2026-10-02T00:05:00Z")
        let last = try date("2026-10-02T00:06:00Z")
        let subtitle = ActivityPresentation.episodeSubtitle(
            count: 2, first: first, last: last, calendar: Self.utcCalendar
        )
        XCTAssertEqual(subtitle, "2 events · 12:05–12:06 AM")
    }

    // MARK: - episodeTitle

    func testEpisodeTitleUsesRulePlain() {
        XCTAssertEqual(
            ActivityPresentation.episodeTitle(rulePlain: "Do not read secret files"),
            "Do not read secret files"
        )
    }

    func testEpisodeTitleNilRulePlainFallsBack() {
        XCTAssertEqual(ActivityPresentation.episodeTitle(rulePlain: nil), "Unclassified event")
    }

    func testEpisodeTitleEmptyRulePlainFallsBack() {
        XCTAssertEqual(ActivityPresentation.episodeTitle(rulePlain: ""), "Unclassified event")
    }

    // MARK: - episodeHighlightOutcome (most severe present)

    func testEpisodeHighlightOutcomePicksMostSevere() {
        XCTAssertEqual(
            ActivityPresentation.episodeHighlightOutcome([.ok, .blocked, .ok]),
            .blocked
        )
        XCTAssertEqual(
            ActivityPresentation.episodeHighlightOutcome([.ok, .denied]),
            .denied
        )
        XCTAssertEqual(
            ActivityPresentation.episodeHighlightOutcome([.unknown, .error]),
            .error
        )
        // `denied` is the most severe outcome present, so it wins regardless
        // of order.
        XCTAssertEqual(
            ActivityPresentation.episodeHighlightOutcome([.error, .blocked, .denied]),
            .denied
        )
    }

    func testEpisodeHighlightOutcomeNoneWhenAllOk() {
        XCTAssertNil(ActivityPresentation.episodeHighlightOutcome([.ok, .approved, .unknown]))
        XCTAssertNil(ActivityPresentation.episodeHighlightOutcome([]))
    }

    // MARK: - showsRulePlain (event-row display selection)

    func testShowsRulePlainWhenBlockedWithRule() {
        XCTAssertTrue(ActivityPresentation.showsRulePlain(
            "Do not read secret files",
            outcome: .blocked,
            actionNeeded: ""
        ))
    }

    func testShowsRulePlainWhenDeniedWithRule() {
        XCTAssertTrue(ActivityPresentation.showsRulePlain(
            "No secret files",
            outcome: .denied,
            actionNeeded: ""
        ))
    }

    func testShowsRulePlainWhenActionNeededEvenIfOutcomeOk() {
        XCTAssertTrue(ActivityPresentation.showsRulePlain(
            "Check the path",
            outcome: .ok,
            actionNeeded: "Remove the .env path"
        ))
    }

    func testShowsRulePlainFalseForPlainOkEvent() {
        XCTAssertFalse(ActivityPresentation.showsRulePlain(
            "Some sentence",
            outcome: .ok,
            actionNeeded: ""
        ))
    }

    func testShowsRulePlainFalseWhenRulePlainNil() {
        XCTAssertFalse(ActivityPresentation.showsRulePlain(nil, outcome: .blocked, actionNeeded: ""))
    }

    func testShowsRulePlainFalseWhenRulePlainEmpty() {
        XCTAssertFalse(ActivityPresentation.showsRulePlain("", outcome: .blocked, actionNeeded: ""))
    }

    // MARK: - Helpers

    private func date(_ iso: String) throws -> Date {
        try AtlasActivityTimestampFormatter.decoder.decode(
            Date.self,
            from: Data("\"\(iso)\"".utf8)
        )
    }

    func testSummaryReadsWhatTheCallWasAbout() {
        XCTAssertEqual(ActivityPresentation.summary(#"{"path": "notes/a.md"}"#), "notes/a.md")
        XCTAssertEqual(ActivityPresentation.summary(#"{"limit": 8, "query": "say \"hi\" now"}"#), #"say "hi" now"#)
        // The server cuts long arguments short, so the JSON often never closes.
        XCTAssertEqual(ActivityPresentation.summary(#"{"command": "git status --sho"#), "git status --sho")
        XCTAssertEqual(ActivityPresentation.summary("git status"), "git status")
        XCTAssertEqual(ActivityPresentation.summary(#"{"path": ".", "pattern": "TODO"}"#), "TODO")
        XCTAssertEqual(ActivityPresentation.summary(#"{"action": "add", "content": "Likes tea"}"#), "Likes tea")
        XCTAssertEqual(ActivityPresentation.summary(#"{"urls": ["https://a.example"]}"#), "https://a.example")
        XCTAssertEqual(ActivityPresentation.summary(#"{"full": true, "ref": "e12"}"#), "e12")
        XCTAssertNil(ActivityPresentation.summary(#"{"limit": 8}"#), "Raw JSON never reaches the row")
    }
}
