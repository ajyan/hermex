import SwiftUI
import UIKit
import XCTest
@testable import HermesMobile

final class DesignSystemTests: XCTestCase {
    func testACardsHeadlineLeavesItsHueOnceItRunsLong() {
        XCTAssertFalse(DeckPalette.isLongHeadline("How did you sleep?"))
        XCTAssertFalse(DeckPalette.isLongHeadline("Good work stays invisible until you surface it"))
        XCTAssertTrue(DeckPalette.isLongHeadline("Walk me through the last time you felt a hard hour coming on."))
        let long = "Walk me through the last time you felt a hard hour coming on."
        XCTAssertEqual(DeckPalette.advisor.headline(for: "How did you sleep?"), HermexPaper.advisor.glow)
        XCTAssertEqual(DeckPalette.advisor.headline(for: long), Color.hxTextPrimary)
        XCTAssertEqual(DeckPalette.tracker.headline(for: "This week"), Color.hxTextPrimary, "a neutral card's title is ink")
    }

    private func entries(_ calls: [(String, [String: JSONValue])], isLive: Bool = false) -> [ToolCallLogEntry] {
        let toolCalls = calls.enumerated().map { index, call in
            ToolCall(id: "call-\(index)", name: call.0, preview: nil, args: call.1, isCompleted: !isLive)
        }
        return ToolCallSummaryFormatter.entries(for: toolCalls, isLive: isLive)
    }

    func testToolKindsWearTheirObjectPaper() {
        XCTAssertEqual(HermexPaper.forTool(.read), .tool)
        XCTAssertEqual(HermexPaper.forTool(.write), .tool)
        XCTAssertEqual(HermexPaper.forTool(.list), .tool)
        XCTAssertEqual(HermexPaper.forTool(.search), .tool, "every tool step is Atlas's machinery: one paper")
        XCTAssertEqual(HermexPaper.forTool(.web), .tool)
        XCTAssertEqual(HermexPaper.forTool(.memory), .tool)
        XCTAssertEqual(HermexPaper.forTool(.skill), .tool)
        XCTAssertEqual(HermexPaper.forTool(.shell), .tool)
        XCTAssertEqual(HermexPaper.forTool(.unknown), .tool)
        XCTAssertEqual(HermexPaper.request, .opener, "requests share the Brief's opener paper")
    }

    func testCardRolesDrawTheirFillAndCorners() {
        XCTAssertEqual(HXCardRole.glow(.book).fill, HermexPaper.book.card)
        XCTAssertEqual(HXCardRole.glow(.book).radius, HXRadius.xl)
        XCTAssertEqual(HXCardRole.wash(.knowledge).fill, HermexPaper.knowledge.wash)
        XCTAssertEqual(HXCardRole.summary.fill, Color.hxSurface)
        XCTAssertEqual(HXCardRole.summary.radius, HXRadius.xl, "a summary sits in a stack of glow cards")
        XCTAssertEqual(HXCardRole.neutral.radius, HXRadius.lg)
        XCTAssertEqual(HXCardRole.neutral.titleColor, Color.hxTextPrimary)
        XCTAssertEqual(HXCardRole.glow(.wiki).titleColor, HermexPaper.wiki.glow)
    }

    func testDeckOpenerIsASummaryCardAndOtherKindsGlow() {
        guard case .summary = DeckPalette.opener.cardRole else { return XCTFail("the opener summarizes the day") }
        guard case .glow(let paper) = DeckPalette.quote.cardRole else { return XCTFail("a quote is one kind of thing") }
        XCTAssertEqual(paper, .knowledge)
    }

    func testLiveChipsKeepTheNewestCallsAndCountTheRest() {
        let all = entries((0..<6).map { ("terminal", ["command": .string("echo \($0)")]) }, isLive: true)
        let chips = ToolActivityPresentation.chips(all)

        XCTAssertEqual(chips.shown.map(\.id), ["call-2", "call-3", "call-4", "call-5"])
        XCTAssertEqual(chips.hiddenCount, 2)
    }

    func testChipLabelPrefersTheTargetAndCutsLongOnes() {
        let row = entries([("read_file", ["path": .string("/vault/interview-prep/stripe.md")])])[0].row
        XCTAssertEqual(ToolActivityPresentation.chipLabel(row), "stripe.md")

        let long = entries([("terminal", ["command": .string("qmd query --collection vault 'stripe ledger design'")])])[0].row
        let label = ToolActivityPresentation.chipLabel(long)
        XCTAssertEqual(label.count, ToolActivityPresentation.chipLabelLimit)
        XCTAssertTrue(label.hasSuffix("…"))
    }

    func testSettledRunCountsEachKindInFirstRunOrderWithFailures() {
        var all = entries([
            ("terminal", ["command": .string("bin/brain search creativity")]),
            ("search_files", ["query": .string("stripe")]),
            ("terminal", ["command": .string("ls")]),
            ("search_files", ["query": .string("ledger")]),
            ("web_search", ["query": .string("ledger")]),
        ])
        let failed = ToolCall(id: "call-5", name: "terminal", preview: "boom", args: ["command": .string("false")],
                              isError: true, isCompleted: true)
        all += ToolCallSummaryFormatter.entries(for: [failed], isLive: false)

        let counts = ToolActivityPresentation.kindCounts(all)
        XCTAssertEqual(counts.map(\.label), ["3 commands", "2 searches", "1 web lookup"])
        XCTAssertEqual(counts.map(\.failures), [1, 0, 0])
        XCTAssertEqual(counts.map(\.paper), [.tool, .tool, .tool])
    }

    func testBrainCitationsAreDistinctLinkedPagesInOrder() {
        let text = """
        See [Stripe ledger](brain://wiki/stripe-ledger) and [Idempotency](brain://wiki/idempotency).
        Again: [Stripe ledger](brain://wiki/stripe-ledger). A web link [docs](https://stripe.com).
        """
        let citations = BrainCitation.citations(in: text)

        XCTAssertEqual(citations.map(\.title), ["Stripe ledger", "Idempotency"])
        XCTAssertEqual(citations.first?.module, .wiki)
    }

    func testBrainCitationsCapAndSkipUnknownModules() {
        XCTAssertTrue(BrainCitation.citations(in: "[x](brain://nowhere/id)").isEmpty)
        XCTAssertTrue(BrainCitation.citations(in: "plain text").isEmpty)

        let five = (1...5).map { "[P\($0)](brain://people/p\($0))" }.joined(separator: " ")
        XCTAssertEqual(BrainCitation.citations(in: five).count, BrainCitation.limit)
    }

    func testATrailingLineOfChippedLinksIsDropped() {
        let text = """
        Two pieces fit.

        [7 Keys](brain://articles/7-keys)
        [No Easy Secret](brain://articles/no-easy-secret)
        """
        let citations = BrainCitation.citations(in: text)
        XCTAssertEqual(BrainCitation.withoutChippedLinkLine(text, citations: citations), "Two pieces fit.")

        let prose = "Logged to [Yale](brain://people/yale)."
        XCTAssertEqual(BrainCitation.withoutChippedLinkLine(prose, citations: BrainCitation.citations(in: prose)), prose,
                       "a sentence that links a page keeps its words")
        let four = "Read these.\n\n" + (1...4).map { "[P\($0)](brain://people/p\($0))" }.joined(separator: " · ")
        XCTAssertEqual(BrainCitation.withoutChippedLinkLine(four, citations: BrainCitation.citations(in: four)), four,
                       "a link past the chip limit keeps the line")
    }

    func testGlowTextClearsAAOnItsWashInBothAppearances() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let canvas = UIColor(Color.hxCanvas).resolvedColor(with: traits)
            for paper in HermexPaper.all {
                let text = UIColor(paper.glow).resolvedColor(with: traits)
                let wash = Self.composite(UIColor(paper.wash).resolvedColor(with: traits), over: canvas)
                XCTAssertGreaterThanOrEqual(Self.contrast(text, wash), 4.5, "\(style.rawValue) glow on wash")
                let card = UIColor(paper.card).resolvedColor(with: traits)
                XCTAssertGreaterThanOrEqual(Self.contrast(text, card), 4.5, "\(style.rawValue) glow on a whole card")
            }
        }
    }

    func testSecondaryInkClearsAAOnCardAndWashInBothAppearances() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let canvas = UIColor(Color.hxCanvas).resolvedColor(with: traits)
            for paper in HermexPaper.all {
                let ink = UIColor(paper.secondaryInk).resolvedColor(with: traits)
                let name = String(paper.values.paper, radix: 16)
                let wash = Self.composite(UIColor(paper.wash).resolvedColor(with: traits), over: canvas)
                XCTAssertGreaterThanOrEqual(Self.contrast(Self.composite(ink, over: wash), wash), 4.5,
                                            "\(style.rawValue) \(name) secondary ink on wash")
                let card = UIColor(paper.card).resolvedColor(with: traits)
                XCTAssertGreaterThanOrEqual(Self.contrast(Self.composite(ink, over: card), card), 4.5,
                                            "\(style.rawValue) \(name) secondary ink on a whole card")
            }
        }
    }

    private static func composite(_ top: UIColor, over bottom: UIColor) -> UIColor {
        var (tr, tg, tb, ta): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (br, bg, bb, ba): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        top.getRed(&tr, green: &tg, blue: &tb, alpha: &ta)
        bottom.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(red: tr * ta + br * (1 - ta), green: tg * ta + bg * (1 - ta), blue: tb * ta + bb * (1 - ta), alpha: 1)
    }

    private static func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        func luminance(_ color: UIColor) -> Double {
            var (r, g, b, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            color.getRed(&r, green: &g, blue: &b, alpha: &alpha)
            func channel(_ c: CGFloat) -> Double {
                let c = Double(c)
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
        }
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    // MARK: Controls (DESIGN.md § Space, § Controls, § States)

    func testTheSpacingScaleStepsUpAndTheGutterIsSixteen() {
        let scale = [HXSpace.xxs, HXSpace.xs, HXSpace.sm, HXSpace.md, HXSpace.lg, HXSpace.xl, HXSpace.xxl]
        XCTAssertEqual(scale, scale.sorted())
        XCTAssertEqual(Set(scale).count, scale.count)
        XCTAssertEqual(HXSpace.gutter, 16)
        XCTAssertGreaterThanOrEqual(HXSpace.rowCompact, 44, "the smallest row is still a touch target")
    }

    func testARowDimsWithoutMovingAndEveryOtherPressGives() {
        XCTAssertEqual(HXPressStyle.Variant.row.pressedScale, 1)
        XCTAssertLessThan(HXPressStyle.Variant.row.pressedOpacity, 0.7)
        for variant in [HXPressStyle.Variant.icon, .capsule, .card, .thumbnail] {
            XCTAssertLessThan(variant.pressedScale, 1)
        }
    }

    func testTheMainActionIsTallerThanARegularButton() {
        XCTAssertEqual(HXButtonStyle.Size.regular.minHeight, 40)
        XCTAssertEqual(HXButtonStyle.Size.large.minHeight, 50)
    }

    func testSendWearsTheControlColorUnlessStoppedOrDisabled() {
        func appearance(stop: Bool = false, disabled: Bool = false) -> ChatComposerActionAppearance {
            ChatComposerActionAppearance(isStop: stop, isDisabled: disabled, colorScheme: .light,
                                         tintsPrimaryActions: false, themeHex: HeaderLogoColor.defaultHex)
        }
        XCTAssertEqual(appearance().background, Color.accentColor)
        XCTAssertEqual(appearance().foreground, Color.hxOnAccent)
        XCTAssertNotEqual(appearance(disabled: true).background, Color.accentColor)
        XCTAssertEqual(appearance(stop: true).foreground, Color.hxDanger)
    }

    func testSendingDropsTheKeyboardUnlessTurnedOff() {
        XCTAssertTrue(SessionChatPreferences.dismissKeyboardDefault)
        XCTAssertEqual(ChatSendFocusPolicy.focusAfterSubmission(
            succeeded: true, dismissKeyboard: SessionChatPreferences.dismissKeyboardDefault, wasFocused: true,
            submittedRevision: 1, currentRevision: 1, hasNewDraft: false), false)
    }

    func testANewChatGreetsForTheTimeOfDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func title(hour: Int) -> String {
            ChatGreeting.title(at: Date(timeIntervalSince1970: TimeInterval(hour * 3600)), calendar: calendar)
        }
        XCTAssertEqual(title(hour: 7), "Good morning")
        XCTAssertEqual(title(hour: 13), "Good afternoon")
        XCTAssertEqual(title(hour: 21), "Good evening")
        XCTAssertEqual(title(hour: 2), "Good evening")
    }

    // MARK: Review drawers (DESIGN.md § Screens, The deck)

    func testALeadKeepsWholeSentencesWithinTheLimit() {
        let text = "You wrote that the marathon could not be faked. I want to pause on that word. "
            + "We spend so much time worrying about whether our efforts are real enough, or if we are just performing consistency."
        let lead = ReviewText.lead(text, maxWords: 25)
        XCTAssertEqual(lead, "You wrote that the marathon could not be faked. I want to pause on that word.")
        XCTAssertTrue(ReviewText.hasMore(text, than: lead))
    }

    func testALeadNeverCutsALongFirstSentenceAndLeavesShortTextWhole() {
        let long = "Showing up daily, whether for sleep, work, or relationships, matters more to you than sporadic bursts of effort in any one of them. Second."
        XCTAssertTrue(ReviewText.lead(long, maxWords: 10).hasSuffix("any one of them."))
        let short = "One line."
        XCTAssertEqual(ReviewText.lead(short), short)
        XCTAssertFalse(ReviewText.hasMore(short, than: ReviewText.lead(short)))
        XCTAssertEqual(ReviewText.lead("  no full stop here  "), "no full stop here")
        // A paragraph break is not "more": the lead is a slice of the text itself.
        let twoParagraphs = "First thought.\n\nSecond thought."
        XCTAssertEqual(ReviewText.lead(twoParagraphs), twoParagraphs)
        XCTAssertFalse(ReviewText.hasMore(twoParagraphs, than: ReviewText.lead(twoParagraphs)))
    }

    func testOnlyTwoOfHisWordsShowBeforeShowMore() {
        XCTAssertEqual(MonthSnippets.shownFirst, 2)
    }

    func testASavedQuoteOpensOnOneMarkWhateverItAlreadyHas() {
        XCTAssertEqual(MonthLibrary.quoted("plain words"), "\u{201C}plain words\u{201D}")
        XCTAssertEqual(MonthLibrary.quoted("  \u{201C}already wrapped\u{201D} "), "\u{201C}already wrapped\u{201D}")
        XCTAssertEqual(MonthLibrary.quoted("\"straight marks\""), "\u{201C}straight marks\u{201D}")
        XCTAssertEqual(MonthLibrary.quoted("\u{2018}single marks\u{2019}"), "\u{201C}single marks\u{201D}")
        XCTAssertEqual(MonthLibrary.quoted("\u{201C}opened and never closed"), "\u{201C}opened and never closed\u{201D}")
        // The 12-13 weekly review: a quote that opens on a quote of its own keeps it, as single marks.
        XCTAssertEqual(MonthLibrary.quoted("\u{201C}a thousand people on the other side of the screen\u{201D} paid to keep you there"),
                       "\u{201C}\u{2018}a thousand people on the other side of the screen\u{2019} paid to keep you there\u{201D}")
        // Two quotes side by side are not one wrapped quote.
        XCTAssertEqual(MonthLibrary.quoted("\u{201C}one\u{201D} and \u{201C}two\u{201D}"),
                       "\u{201C}\u{2018}one\u{2019} and \u{2018}two\u{2019}\u{201D}")
        XCTAssertEqual(MonthLibrary.quoted("don't stop"), "\u{201C}don't stop\u{201D}")
        XCTAssertEqual(MonthLibrary.quoted("   "), "\u{201C}\u{201D}")
    }

    func testAFixedSectionAlwaysShowsItsContent() {
        typealias Drawer = ReviewDrawer<EmptyView, EmptyView, EmptyView>
        XCTAssertTrue(Drawer.showsContent(collapsible: false, chosen: nil, startsOpen: false))
        XCTAssertTrue(Drawer.showsContent(collapsible: false, chosen: false, startsOpen: false))
        XCTAssertFalse(Drawer.showsContent(collapsible: true, chosen: nil, startsOpen: false))
        XCTAssertTrue(Drawer.showsContent(collapsible: true, chosen: nil, startsOpen: true))
        XCTAssertFalse(Drawer.showsContent(collapsible: true, chosen: false, startsOpen: true))
    }
}
