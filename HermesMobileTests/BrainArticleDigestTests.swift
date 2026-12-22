import XCTest
@testable import HermesMobile

final class BrainArticleDigestTests: XCTestCase {
    private let article = """
    ## One-paragraph gist
    A guide to **gateways**: the [front desk](brain://wiki/wiki%2Fhotels.md) for services.

    ## Key ideas
    1. **Validate early** — reject bad requests at the edge.
    2. **Route by table**: the gateway maps paths to services.
       It stays stateless.
    3. **Cache sparingly**. Only for idempotent reads.
    4. Plain item without a bold lead

    ## Best quotes
    > "The front desk at a luxury hotel."

    > First line of a long quote
    > continues here.

    ## Connections
    - [[gone]] and [Systems](brain://wiki/wiki%2Fsystems.md)

    ## One takeaway for Andrew
    Start with the gateway when the interviewer says microservices.
    """

    func testRepeatedListNumbersCountByPosition() {
        typealias Idea = BrainArticleDigest.Idea
        let repeated = [Idea(number: 1, headline: "A", detail: ""), Idea(number: 1, headline: "B", detail: ""),
                        Idea(number: 1, headline: "C", detail: "")]
        XCTAssertEqual(BrainArticleDigest.numbered(repeated).map(\.number), [1, 2, 3])
        let written = [Idea(number: 1, headline: "A", detail: ""), Idea(number: 2, headline: "B", detail: ""),
                       Idea(number: 4, headline: "C", detail: "")]
        XCTAssertEqual(BrainArticleDigest.numbered(written).map(\.number), [1, 2, 4], "written numbers stay, so a bite can name one")
    }

    func testFocusIdeaStartsExpanded() throws {
        let digest = try XCTUnwrap(BrainArticleDigest.parse(article))
        XCTAssertEqual(BrainArticleDigestView.initiallyExpanded(2, in: digest), [2])
    }

    func testFocusIdeaWithoutDetailOrMissing() throws {
        let digest = try XCTUnwrap(BrainArticleDigest.parse(article))
        XCTAssertEqual(BrainArticleDigestView.initiallyExpanded(4, in: digest), [])
        XCTAssertEqual(BrainArticleDigestView.initiallyExpanded(99, in: digest), [])
        XCTAssertEqual(BrainArticleDigestView.initiallyExpanded(nil, in: digest), [])
    }

    func testParsesTheSummaryOutline() throws {
        let digest = try XCTUnwrap(BrainArticleDigest.parse(article))
        XCTAssertEqual(digest.gist, "A guide to **gateways**: the [front desk](brain://wiki/wiki%2Fhotels.md) for services.")
        XCTAssertEqual(digest.ideas.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(digest.ideas[0].headline, "Validate early")
        XCTAssertEqual(digest.ideas[0].detail, "reject bad requests at the edge.")
        XCTAssertEqual(digest.ideas[1].headline, "Route by table")
        XCTAssertEqual(digest.ideas[1].detail, "the gateway maps paths to services.\nIt stays stateless.")
        XCTAssertEqual(digest.ideas[2].detail, "Only for idempotent reads.")
        XCTAssertEqual(digest.ideas[3].headline, "Plain item without a bold lead")
        XCTAssertEqual(digest.ideas[3].detail, "")
        XCTAssertEqual(digest.quotes, ["The front desk at a luxury hotel.", "First line of a long quote continues here."])
        XCTAssertEqual(digest.takeaway, "Start with the gateway when the interviewer says microservices.")
        XCTAssertEqual(digest.otherSections.map(\.title), ["Connections"])
        XCTAssertNil(digest.ideasMarkdown)
    }

    func testUnnumberedKeyIdeasFallBackToMarkdown() throws {
        let page = "## One-paragraph gist\nGist.\n\n## Key ideas (deep)\n- a bullet\n- another\n"
        let digest = try XCTUnwrap(BrainArticleDigest.parse(page))
        XCTAssertTrue(digest.ideas.isEmpty)
        XCTAssertEqual(digest.ideasMarkdown, "- a bullet\n- another")
    }

    func testPagesOutsideTheOutlineStayPlain() {
        XCTAssertNil(BrainArticleDigest.parse("Just some notes.\n\n## Thoughts\nMore."))
        XCTAssertNil(BrainArticleDigest.parse("## One-paragraph gist\nOnly a gist."))
        XCTAssertNil(BrainArticleDigest.parse(""))
    }

    func testTakeawayVariantsAndExtraSectionsKeepOrder() throws {
        let page = "## The question\nWhy?\n\n## One-paragraph gist\nG.\n\n## Key ideas\n1. **A** — b\n\n## Takeaway for Andrew (interview prep)\nDo it.\n"
        let digest = try XCTUnwrap(BrainArticleDigest.parse(page))
        XCTAssertEqual(digest.takeaway, "Do it.")
        XCTAssertEqual(digest.otherSections.map(\.title), ["The question"])
    }

    func testPlainPreviewDropsMarkdown() {
        XCTAssertEqual(
            BrainArticleDigest.plainPreview("Use **bold**, *italic*, `code` and [a link](brain://wiki/x).\nNext line."),
            "Use bold, italic, code and a link. Next line."
        )
        XCTAssertEqual(BrainArticleDigest.plainPreview("snake_case_name stays"), "snake_case_name stays")
    }

    func testReaderUsesTheDigestOnlyForArticlesAndVideoNotes() {
        func page(_ module: BrainModuleID, kind: String) -> BrainPage {
            BrainPage(item: BrainItem(module: module, id: "x", title: "T", kind: kind),
                      content: article, links: [], backlinks: [], further: [], prev: nil, next: nil, highlights: [])
        }
        XCTAssertNotNil(BrainReaderLayout.digest(for: page(.articles, kind: "article")))
        XCTAssertNotNil(BrainReaderLayout.digest(for: page(.highlights, kind: "video")))
        XCTAssertNil(BrainReaderLayout.digest(for: page(.wiki, kind: "concept")))
        XCTAssertNil(BrainReaderLayout.digest(for: page(.journal, kind: "day")))
    }

    func testLongGistsFoldAndChannelTagsHide() {
        XCTAssertFalse(BrainArticleDigest.isLong("A short gist."))
        XCTAssertTrue(BrainArticleDigest.isLong(String(repeating: "word ", count: 61)))
        XCTAssertEqual(BrainReaderLayout.displayTags(["email", "system-design", "YouTube", "ai"]), ["system-design", "ai"])
    }

    func testEmptyTemplateSectionsAreLeftOut() {
        let day = "# Dec 20\n\n## Morning\n\nLegs today.\n\n## Meals\n\n## Evening\n\n### Mood\n\nGood.\n\n## Tomorrow\n"
        let shown = BrainReaderLayout.withoutEmptySections(day)
        XCTAssertTrue(shown.contains("## Morning"))
        XCTAssertTrue(shown.contains("## Evening"), "A heading over a filled subsection stays")
        XCTAssertFalse(shown.contains("## Meals"))
        XCTAssertFalse(shown.contains("## Tomorrow"))
    }

    func testTheVaultsJournalTemplateIsEmptyExceptWhatWasWritten() {
        let day = "# 2026-12-20\n\n## Morning Check-in\n\n---\n\n## Key Events\n\n## Notes\n\nSaw Sam."
        let shown = BrainReaderLayout.withoutEmptySections(day)
        XCTAssertFalse(shown.contains("Morning Check-in"))
        XCTAssertFalse(shown.contains("---"))
        XCTAssertTrue(shown.contains("## Notes\n\nSaw Sam."))
    }

    func testEmptySectionsLeaveCodeAndBareHeadingsAlone() {
        let code = "## Notes\n\n```\n# a\n# b\n```"
        XCTAssertEqual(BrainReaderLayout.withoutEmptySections(code), code)
        XCTAssertEqual(BrainReaderLayout.withoutEmptySections("# Day\n\n## Notes"), "# Day\n\n## Notes")
    }

    func testOnlySavedWordsReadInSerif() {
        XCTAssertTrue(BrainReaderLayout.isSavedWords(.letters))
        XCTAssertTrue(BrainReaderLayout.isSavedWords(.memories))
        XCTAssertFalse(BrainReaderLayout.isSavedWords(.wiki))
        XCTAssertFalse(BrainReaderLayout.isSavedWords(.journal))
    }
}
