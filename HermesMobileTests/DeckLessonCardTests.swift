import XCTest
@testable import HermesMobile

/// A lesson card's wire shape, its clip's addresses, and where its picture's boxes and arrows go.
final class DeckLessonCardTests: XCTestCase {
    private func card(_ lesson: String) throws -> DeckCard {
        try JSONDecoder().decode(DeckCard.self, from: Data("""
        {"id": "lesson", "type": "lesson", "act": "ideas", "title": "T", "body": "B", "lesson": \(lesson)}
        """.utf8))
    }

    private let picture = """
    {"topic": "Agent memory", "part": 2, "of": 4, "here": "So.",
     "picture": {"nodes": [{"id": "work", "label": "Working memory", "row": 0, "col": 0, "span": 3},
                           {"id": "how", "label": "How-to", "row": 1, "col": 0}, {"id": "log", "label": "Log", "row": 1, "col": 2},
                           {"label": "no id"}],
                 "edges": [["how", "work"], ["how", "log"], ["log", "gone"]]},
     "steps": [{"title": "One", "text": "A.", "show": ["work"], "focus": ["work"]}, {"text": "no title"}]}
    """

    func testAPictureLessonDecodesAndDropsWhatItCannotDraw() throws {
        let card = try card(picture)
        let lesson = try XCTUnwrap(card.lesson)
        XCTAssertEqual(card.type, .lesson)
        XCTAssertFalse(card.isIdea, "it has no question, so it isn't drawn or learned from as an idea")
        XCTAssertEqual([lesson.part, lesson.of], [2, 4])
        XCTAssertEqual(lesson.picture?.nodes.map(\.id), ["work", "how", "log"])
        XCTAssertEqual(lesson.picture?.edges.count, 2)
        XCTAssertEqual(lesson.steps.map(\.title), ["One"])
    }

    func testAClipStartsAndEndsWhereTheLessonSays() throws {
        let clip = try XCTUnwrap(card(#"{"part": 1, "of": 4, "clip": {"video": "aYfZN8t6AQs", "start": 58, "end": 185}}"#).lesson?.clip)
        XCTAssertEqual(clip.playerURL?.path(), "/embed/aYfZN8t6AQs")
        XCTAssertTrue(clip.playerURL?.query()?.contains("start=58&end=185") == true)
        XCTAssertEqual(clip.watchURL?.absoluteString, "https://www.youtube.com/watch?v=aYfZN8t6AQs&t=58s")
        XCTAssertEqual(clip.length, "2 min")
    }

    func testABadClipIsLeftOutAndTheCardStays() throws {
        for bad in [#"{"video": "a/../../../b", "start": 1, "end": 9}"#, #"{"video": "aYfZN8t6AQs", "start": 9, "end": 9}"#] {
            let lesson = try XCTUnwrap(card(#"{"part": 1, "of": 1, "clip": \#(bad)}"#).lesson)
            XCTAssertNil(lesson.clip)
        }
    }

    func testArrowsRunBetweenBoxesWithoutCrossingThem() throws {
        let picture = try XCTUnwrap(card(picture).lesson?.picture)
        let layout = LessonLayout(width: 340, boxHeight: 60, rowGap: 30)
        let work = try XCTUnwrap(picture.node("work")), how = try XCTUnwrap(picture.node("how")), log = try XCTUnwrap(picture.node("log"))
        XCTAssertEqual(layout.frame(work).width, 340, accuracy: 0.01)
        XCTAssertEqual(layout.frame(log).maxX, 340, accuracy: 0.01)
        let up = layout.line(from: how, to: work)
        XCTAssertEqual(up.0.x, layout.frame(how).midX, accuracy: 0.01)
        XCTAssertEqual(up.1.x, up.0.x, accuracy: 0.01, "straight up, not toward the wide box's middle")
        XCTAssertGreaterThan(up.1.y, layout.frame(work).maxY)
        XCTAssertLessThan(up.0.y, layout.frame(how).minY)
        let across = layout.line(from: how, to: log)
        XCTAssertEqual(across.0.y, across.1.y)
        XCTAssertLessThan(across.0.x, across.1.x)
    }

    func testThePictureIsSpokenWithWhatLeadsToWhat() throws {
        let lesson = try XCTUnwrap(card(picture.replacingOccurrences(of: #""show": ["work"]"#, with: #""show": ["work", "how"]"#)).lesson)
        XCTAssertEqual(LessonPictureView.spoken(try XCTUnwrap(lesson.picture), step: lesson.steps[0]),
                       "Picture. Working memory. How-to. How-to leads to Working memory")
    }

    func testOnlyLinksOutOfThePlayerLeaveIt() throws {
        let opens = { (url: String, main: Bool) in
            YouTubeWebView.Coordinator.opensOutside(URL(string: url)!, isMainFrame: main)
        }
        XCTAssertFalse(opens("https://www.youtube.com/embed/aYfZN8t6AQs?start=58", true))
        XCTAssertFalse(opens("https://googleads.example/frame", false))
        XCTAssertTrue(opens("https://www.youtube.com/watch?v=aYfZN8t6AQs", true))
        XCTAssertTrue(opens("https://www.youtube.com.evil.example/embed/x", true))
    }
}
