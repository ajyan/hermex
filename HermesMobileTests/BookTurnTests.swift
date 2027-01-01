import SwiftUI
import XCTest
@testable import HermesMobile

/// How a page turns: what a drag asks for, how the paper bends, and where a turn lands whatever happens meanwhile.
@MainActor
final class BookTurnTests: XCTestCase {
    private let morning: [BookPageKind] = [.opening, .question, .us, .letter, .close]

    // MARK: Rules

    func testPastAThirdOrAFastFlickFinishes() {
        XCTAssertTrue(BookTurnRule.finishes(done: 0.31, speed: 0))
        XCTAssertFalse(BookTurnRule.finishes(done: 0.3, speed: 0))
        XCTAssertFalse(BookTurnRule.finishes(done: 0.05, speed: 500))
        XCTAssertTrue(BookTurnRule.finishes(done: 0.05, speed: 700))
        XCTAssertFalse(BookTurnRule.finishes(done: 0.8, speed: -700), "flicked back")
    }

    func testOnlyAClearlySidewaysDragThatNothingOwnsTurns() {
        func takes(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat = 0, isOwned: Bool = false) -> Bool {
            BookTurnRule.takes(start: x, moved: CGSize(width: width, height: height), isOwned: isOwned)
        }
        XCTAssertTrue(takes(200, -10))
        XCTAssertTrue(takes(25, 10))
        XCTAssertFalse(takes(24, 10), "the menu's")
        XCTAssertFalse(takes(24, -10))
        XCTAssertFalse(takes(200, -10, 8), "a scroll")
        XCTAssertFalse(takes(200, 0))
        XCTAssertFalse(takes(200, -10, isOwned: true))
    }

    func testTheEndsGiveALittleAndNoMore() {
        XCTAssertEqual(BookTurnRule.stretch(0), 0)
        XCTAssertGreaterThan(BookTurnRule.stretch(0.2), 0)
        XCTAssertLessThan(BookTurnRule.stretch(0.2), BookTurnRule.stretch(0.6))
        XCTAssertLessThan(BookTurnRule.stretch(5), 0.05)
        XCTAssertEqual(BookTurnRule.stretch(-0.4), -BookTurnRule.stretch(0.4), accuracy: 0.0001)
    }

    // MARK: The paper

    func testAPageThatHasNotTurnedIsFlatAndOneThatHasIsGone() {
        let flat = BookCurl(turned: 0)
        for (index, strip) in flat.strips.enumerated() {
            XCTAssertEqual(strip.angle, 0, accuracy: 0.0001)
            XCTAssertEqual(strip.x, Double(index) / 13, accuracy: 0.0001)
            XCTAssertEqual(strip.z, 0, accuracy: 0.0001)
            XCTAssertEqual(strip.shade.leading + strip.shade.trailing, 0, accuracy: 0.0001)
        }
        XCTAssertEqual(flat.cast, 0)
        XCTAssertEqual(flat.strips.count, 13)

        let gone = BookCurl(turned: 1)
        XCTAssertLessThanOrEqual(edge(1), 0.0001)
        XCTAssertEqual(gone.cast, 0)
    }

    func testThePaperCurlsFromItsOuterEdgeAndHoldsTogether() {
        for step in 1..<20 {
            let strips = BookCurl(turned: Double(step) / 20).strips
            for (strip, next) in zip(strips, strips.dropFirst()) {
                XCTAssertLessThanOrEqual(next.angle, strip.angle, "the outer edge leads")
                XCTAssertEqual(next.x, strip.x + cos(strip.angle) / 13, accuracy: 0.0001)
                XCTAssertEqual(next.z, strip.z - sin(strip.angle) / 13, accuracy: 0.0001)
                XCTAssertEqual(next.shade.leading, strip.shade.trailing, accuracy: 0.0001, "one shade, with no step in it")
            }
            XCTAssertGreaterThan(BookCurl(turned: Double(step) / 20).cast, 0)
        }
        // Nothing jumps as it follows the finger.
        for step in 0..<200 {
            let a = BookCurl(turned: Double(step) / 200).strips, b = BookCurl(turned: Double(step + 1) / 200).strips
            for (a, b) in zip(a, b) { XCTAssertLessThan(abs(a.angle - b.angle), 0.1) }
        }
    }

    /// Where the paper's outermost point is on screen, as a share of the page.
    private func edge(_ turned: Double) -> Double {
        let curl = BookCurl(turned: turned), eye = 1500.0 / 390
        let last = curl.strips[12]
        let points = curl.strips.dropFirst().map { ($0.x, $0.z) } + [(last.x + cos(last.angle) / 13, last.z - sin(last.angle) / 13)]
        return points.map { 0.5 + ($0.0 - 0.5) / (1 - $0.1 / eye) }.max() ?? 0
    }

    func testAShareOfTheTurnLooksLikeThatShare() {
        XCTAssertEqual(edge(0.3), 0.7, accuracy: 0.05)
        XCTAssertEqual(edge(0.5), 0.5, accuracy: 0.05)
        XCTAssertEqual(edge(0.7), 0.3, accuracy: 0.05)
        // Going back, the leaf comes in with the finger. Going forward, the turn is over when it is gone, not later.
        XCTAssertGreaterThan(edge(0.9), 0.03)
        XCTAssertGreaterThan(edge(0.94), 0.002)
        XCTAssertLessThanOrEqual(edge(0.96), 0.0001)
    }

    func testTheShadowFollowsTheLeafsEdge() {
        XCTAssertEqual(BookCurl(turned: 0).edge, 1, accuracy: 0.0001)
        for step in 1..<20 {
            let turned = Double(step) / 20
            XCTAssertEqual(BookCurl(turned: turned).edge, edge(turned), accuracy: 0.0001)
        }
        let view = BookLeafView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        view.show(BookLeaf(picture: UIImage(), back: BookPalette.night.leaf), turned: 0.5)
        view.layoutIfNeeded()
        XCTAssertEqual(view.fall.frame.minX, edge(0.5) * 400, accuracy: 1)
        XCTAssertEqual(view.fall.frame.width, 100, accuracy: 0.1, "gone within a quarter of the page")
        XCTAssertLessThan(view.fall.opacity, 1)
        view.show(BookLeaf(picture: UIImage(), back: BookPalette.night.leaf), turned: 1)
        XCTAssertEqual(view.fall.opacity, 0)
    }

    func testBackIsTheSameMovementReversed() {
        let forward = BookTurn(from: .us, to: .letter, isForward: true, leaf: nil)
        let back = BookTurn(from: .letter, to: .us, isForward: false, leaf: nil)
        XCTAssertEqual(forward.turned(at: 0.3), 0.3, accuracy: 0.0001)
        XCTAssertEqual(back.turned(at: 0.7), 0.3, accuracy: 0.0001)
    }

    // MARK: Turning

    /// A page 400 points wide. No view shows it, so an unattended move lands at once.
    private func turner(on page: BookPageKind, in pages: [BookPageKind]? = nil, reduceMotion: Bool = false) -> BookTurner {
        let turner = BookTurner(on: page)
        turner.pages = pages ?? morning
        turner.reduceMotion = reduceMotion
        turner.width = 400
        turner.leaf = { [weak self] page in
            self?.pictured.append(page)
            let leaf = BookLeaf(picture: UIImage(), back: BookPalette.night.leaf)
            self?.lastLeaf = leaf
            return leaf
        }
        return turner
    }
    /// The pages a picture was taken of.
    private var pictured: [BookPageKind] = []
    private weak var lastLeaf: BookLeaf?

    func testADragFollowsTheFingerBothWaysAndOnePictureServes() throws {
        let turner = turner(on: .question), pager = turner.pager
        turner.dragBegan(-10)
        XCTAssertEqual(pager.turn?.to, .us)
        XCTAssertEqual(pager.progress, 0, "nothing jumps under the finger")
        turner.dragMoved(-210)
        XCTAssertEqual(pager.progress, 0.575, accuracy: 0.001)
        turner.dragMoved(-110)
        XCTAssertEqual(pager.progress, 0.2875, accuracy: 0.001)
        turner.dragMoved(150)
        XCTAssertEqual(pager.progress, 0, "never the page before it")
        XCTAssertEqual(pager.turn?.to, .us)
        turner.dragMoved(-900)
        XCTAssertEqual(pager.progress, 1, "never the page after it")
        XCTAssertEqual(pager.current, .question)
        turner.dragEnded(-900, speed: 0)
        XCTAssertEqual(pager.current, .us)
        XCTAssertNil(pager.turn)
        XCTAssertEqual(pictured, [.question])
    }

    func testAShortDragFallsBackAndBackwardShowsThePageBefore() {
        let turner = turner(on: .us), pager = turner.pager
        turner.dragBegan(10)
        XCTAssertEqual(pager.turn?.to, .question)
        turner.dragMoved(90)
        turner.dragEnded(90, speed: 0)
        XCTAssertEqual(pager.current, .us)
        XCTAssertEqual(pictured, [.question], "the page before comes back over this one")
        turner.dragBegan(10)
        turner.dragEnded(30, speed: 900)
        XCTAssertEqual(pager.current, .question)
    }

    func testThePictureIsFreedAsTheTurnEnds() {
        let turner = turner(on: .us)
        autoreleasepool {
            turner.dragBegan(-10)
            turner.dragMoved(-200)
            XCTAssertNotNil(lastLeaf)
            turner.dragEnded(-200, speed: 0)
        }
        XCTAssertNil(lastLeaf)
    }

    func testTheEndsOnlyGive() {
        let turner = turner(on: .close), pager = turner.pager
        turner.dragBegan(-10)
        turner.dragMoved(-210)
        XCTAssertNil(pager.turn)
        XCTAssertLessThan(pager.stretch, 0)
        turner.dragMoved(200)
        XCTAssertEqual(pager.stretch, 0, "and don't turn back in the same drag")
        turner.dragMoved(-300)
        turner.dragEnded(-300, speed: -2000)
        XCTAssertEqual(pager.stretch, 0)
        XCTAssertEqual(pager.current, .close)
        XCTAssertFalse(turner.turn(1))
    }

    func testAButtonPlaysTheSameTurn() {
        let turner = turner(on: .opening)
        XCTAssertTrue(turner.turn(1))
        XCTAssertEqual(turner.pager.current, .question)
        XCTAssertTrue(turner.turn(-1))
        XCTAssertEqual(turner.pager.current, .opening)
        XCTAssertFalse(turner.turn(-1))
        XCTAssertEqual(pictured, [.opening, .opening])
    }

    func testReduceMotionCrossfadesAndNothingFollowsTheFinger() {
        let turner = turner(on: .opening, reduceMotion: true), pager = turner.pager
        turner.dragBegan(-10)
        turner.dragMoved(-300)
        XCTAssertNil(pager.turn)
        turner.dragEnded(-300, speed: 0)
        XCTAssertEqual(pager.current, .question)
        turner.dragBegan(-10)
        turner.dragEnded(-40, speed: 0)
        XCTAssertEqual(pager.current, .question)
        XCTAssertTrue(turner.turn(1))
        XCTAssertEqual(pictured, [], "a crossfade needs no picture")
    }

    // MARK: Caught

    /// Leaves a turn on its way, as it is while it is drawn.
    private func settling(_ turner: BookTurner, at shown: Double, finishes: Bool = true) {
        turner.dragBegan(-10)
        turner.pager.hold(headedFor: finishes, shown: shown)
        turner.dragLost()
    }

    func testATurnCanBeCaughtAndGoesOnFromThere() {
        let turner = turner(on: .question), pager = turner.pager
        settling(turner, at: 0.4)
        XCTAssertTrue(turner.canCatch)
        turner.dragBegan(0)
        XCTAssertEqual(pager.progress, 0.4, accuracy: 0.001, "it stops where it is")
        turner.dragMoved(100)
        XCTAssertEqual(pager.progress, 0.1125, accuracy: 0.001)
        turner.dragEnded(100, speed: 0)
        XCTAssertEqual(pager.current, .question)
        XCTAssertEqual(pictured, [.question], "the same leaf")
    }

    func testATapOnATurningPageLetsItGoOn() {
        let turner = turner(on: .question)
        settling(turner, at: 0.1)
        turner.dragBegan(0)
        turner.dragEnded(2, speed: 0)
        XCTAssertEqual(turner.pager.current, .us)

        settling(turner, at: 0.6, finishes: false)
        turner.dragBegan(0)
        turner.dragEnded(0, speed: 0)
        XCTAssertEqual(turner.pager.current, .us, "it was falling back")
    }

    func testTwoQuickSwipesTurnTwoPages() async {
        let turner = turner(on: .opening)
        settling(turner, at: 0.6)
        // The second finds the first page still on its way.
        turner.dragBegan(0)
        turner.dragEnded(-60, speed: -1500)
        XCTAssertEqual(turner.pager.current, .question)
        await turner.waiting?.value
        XCTAssertEqual(turner.pager.current, .us)
        // A flick back only takes that page back.
        settling(turner, at: 0.6)
        turner.dragBegan(0)
        turner.dragEnded(60, speed: 1500)
        XCTAssertEqual(turner.pager.current, .us)
    }

    func testTheMenusEdgeNeverCatchesAPage() {
        XCTAssertFalse(BookTurnRule.catches(start: 0))
        XCTAssertFalse(BookTurnRule.catches(start: 24))
        XCTAssertTrue(BookTurnRule.catches(start: 25))
    }

    func testRapidSwipesNeverSkipAPage() async {
        let turner = turner(on: .opening)
        for expected in [BookPageKind.question, .us, .letter, .close, .close] {
            turner.dragBegan(-12)
            turner.dragEnded(-40, speed: -1500)
            XCTAssertEqual(turner.pager.current, expected)
        }
        // A swipe on a turn still under way lands that page before it turns the next.
        turner.pager.show(.opening)
        settling(turner, at: 0.5)
        turner.dragBegan(0)
        turner.dragEnded(-60, speed: -1500)
        XCTAssertEqual(turner.pager.current, .question)
        await turner.waiting?.value
        XCTAssertEqual(turner.pager.current, .us)
    }

    // MARK: What can happen meanwhile

    func testTheTurnFinishesAtOnceAsTheAppLeaves() {
        let turner = turner(on: .us), pager = turner.pager
        settling(turner, at: 0.1)
        turner.finishNow()
        XCTAssertEqual(pager.current, .letter, "where it was going")
        XCTAssertNil(pager.turn)
        XCTAssertNil(lastLeaf)

        turner.dragBegan(10)
        turner.dragMoved(60)
        turner.finishNow()
        XCTAssertEqual(pager.current, .letter, "barely lifted")
        // The finger is still down. It has nothing left to move.
        turner.dragMoved(300)
        turner.dragEnded(300, speed: 2000)
        XCTAssertEqual(pager.current, .letter)
        XCTAssertNil(pager.turn)
    }

    func testNoPictureIsTakenWhileTheAppIsNotInFront() {
        let turner = turner(on: .us)
        turner.leaf = { _ in nil }
        XCTAssertTrue(turner.turn(1))
        XCTAssertEqual(turner.pager.current, .letter, "it still turns")
    }

    func testAPageThatGoesMidTurnIsNeverLandedOn() {
        let turner = turner(on: .us), pager = turner.pager
        turner.dragBegan(-10)
        turner.dragMoved(-300)
        turner.pagesChanged(to: [.opening, .question, .us, .close])
        XCTAssertEqual(pager.current, .us, "the letter was paused away")
        XCTAssertNil(pager.turn)
        turner.dragEnded(-300, speed: -2000)
        XCTAssertEqual(pager.current, .us)

        pager.show(.letter)
        turner.pages = morning
        turner.dragBegan(-10)
        turner.pagesChanged(to: [.opening, .question, .us, .close])
        XCTAssertEqual(pager.current, .close, "the one being left has gone")

        turner.dragBegan(10)
        turner.pagesChanged(to: [.oneLine])
        XCTAssertEqual(pager.current, .oneLine)
        XCTAssertNil(pager.turn)
    }

    func testAPageThatComesBetweenIsNotSkipped() {
        let turner = turner(on: .opening, in: [.opening, .close]), pager = turner.pager
        turner.dragBegan(-10)
        turner.dragMoved(-300)
        XCTAssertEqual(pager.turn?.to, .close)
        turner.pagesChanged(to: morning)
        XCTAssertNil(pager.turn)
        XCTAssertEqual(pager.current, .opening)
        turner.dragEnded(-300, speed: -2000)
        XCTAssertEqual(pager.current, .opening)
        XCTAssertTrue(turner.turn(1))
        XCTAssertEqual(pager.current, .question)
    }

    func testAPageElsewhereDoesNotDisturbATurn() {
        let turner = turner(on: .opening, in: [.opening, .question, .close])
        turner.dragBegan(-10)
        turner.dragMoved(-300)
        turner.pagesChanged(to: morning)
        XCTAssertEqual(turner.pager.turn?.to, .question)
        turner.dragEnded(-300, speed: 0)
        XCTAssertEqual(turner.pager.current, .question)
    }

    // MARK: The keyboard

    func testTheKeyboardGoesFirst() async {
        let center = NotificationCenter(), turner = BookTurner(on: .question, keyboard: BookKeyboard(center: center))
        turner.pages = morning
        turner.width = 400
        var wasUp: [Bool] = []
        turner.leaf = { _ in
            wasUp.append(turner.keyboard.isUp)
            return BookLeaf(picture: UIImage(), back: BookPalette.night.leaf)
        }
        center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        XCTAssertTrue(turner.turn(1))
        XCTAssertNil(turner.pager.turn, "not before it is gone")
        XCTAssertFalse(turner.turn(1), "asked twice")
        let button = turner.waiting
        await Task.yield()
        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        await button?.value
        XCTAssertEqual(turner.pager.current, .us)

        // Under a finger: the page follows it from where it is once the keyboard is gone.
        center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        turner.dragBegan(-10)
        turner.dragMoved(-100)
        let drag = turner.waiting
        await Task.yield()
        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        await drag?.value
        XCTAssertEqual(turner.pager.turn?.to, .letter)
        XCTAssertEqual(turner.pager.progress, 0)
        turner.dragMoved(-300)
        turner.dragEnded(-300, speed: 0)
        XCTAssertEqual(turner.pager.current, .letter)
        XCTAssertEqual(wasUp, [false, false])
    }

    func testAFlickThatEndsBeforeTheKeyboardIsGoneStillTurns() async {
        let center = NotificationCenter(), turner = BookTurner(on: .question, keyboard: BookKeyboard(center: center))
        turner.pages = morning
        turner.width = 400
        for (speed, expected) in [(-100.0, BookPageKind.question), (-900, .us)] {
            center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
            turner.dragBegan(-10)
            turner.dragEnded(-40, speed: speed)
            let drag = turner.waiting
            await Task.yield()
            center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
            await drag?.value
            XCTAssertEqual(turner.pager.current, expected)
        }
    }

    // MARK: On screen

    func testTheLeafIsThirteenPicturedStripsAndHoldsNothingAfterwards() throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 390, height: 844)).image { $0.fill(CGRect(x: 0, y: 0, width: 390, height: 844)) }
        let view = BookLeafView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        view.show(BookLeaf(picture: picture, back: BookPalette.night.leaf), turned: 0.5)
        view.layoutIfNeeded()
        XCTAssertEqual(view.fronts.count, 13)
        let first = try XCTUnwrap(view.fronts.first), last = try XCTUnwrap(view.fronts.last)
        XCTAssertEqual(first.contentsRect.minX, 0, accuracy: 0.0001)
        XCTAssertEqual(last.contentsRect.maxX, 1, accuracy: 0.0001)
        for (front, next) in zip(view.fronts, view.fronts.dropFirst()) {
            XCTAssertGreaterThan(front.contentsRect.maxX, next.contentsRect.minX, "they overlap, so no seam shows")
        }
        XCTAssertTrue(view.backs.allSatisfy { $0.contents == nil }, "plain paper, never his words mirrored")
        // A new size, mid-turn.
        view.frame.size = CGSize(width: 700, height: 500)
        view.layoutIfNeeded()
        XCTAssertEqual(view.fronts[0].bounds.height, 500)
        view.clear()
        XCTAssertTrue(view.fronts.allSatisfy { $0.contents == nil })
        XCTAssertTrue(view.layer.animationKeys()?.isEmpty != false)
    }

    /// A button's turn in a real window: it is drawn on its way, lands, and then nothing is left that draws.
    func testNothingIsLeftOfATurnThatLanded() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), turner = turner(on: .question), pager = turner.pager
        window.rootViewController = UIHostingController(rootView: BookTurnLayer(pager: pager))
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        turner.turn(1)
        XCTAssertEqual(pager.current, .question, "it takes its time")
        window.layoutIfNeeded()
        XCTAssertEqual(Self.leaves(in: window).count, 1)
        let landed = expectation(description: "landed")
        withObservationTracking { _ = pager.turn } onChange: { landed.fulfill() }
        await fulfillment(of: [landed], timeout: 10)
        await Task.yield()
        XCTAssertEqual(pager.current, .us)
        window.layoutIfNeeded()
        XCTAssertEqual(Self.leaves(in: window), [])
        XCTAssertNil(lastLeaf)
        pager.shown = -1
        let drawn = expectation(description: "drawn at rest")
        drawn.isInverted = true
        await fulfillment(of: [drawn], timeout: 0.3)
        XCTAssertEqual(pager.shown, -1, "nothing draws at rest")
    }

    /// An animation that starts in the pass that first draws a turn is sometimes dropped, and the page would jump.
    func testATurnIsOnScreenBeforeItMoves() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for reduceMotion in [false, true] {
            let window = UIWindow(windowScene: scene), turner = turner(on: .question, reduceMotion: reduceMotion), pager = turner.pager
            window.rootViewController = UIHostingController(rootView: BookTurnLayer(pager: pager))
            window.isHidden = false
            defer { window.isHidden = true }
            window.layoutIfNeeded()
            turner.turn(1)
            XCTAssertEqual(pager.turn?.to, .us)
            XCTAssertEqual(pager.progress, 0, "it lies there as it began")
            XCTAssertTrue(pager.isSettling, "and is on its way: a touch may take hold of it")
            let moves = expectation(description: "moves")
            withObservationTracking { _ = pager.progress } onChange: { moves.fulfill() }
            await fulfillment(of: [moves], timeout: 10)
            await Task.yield()
            XCTAssertEqual(pager.current, .question, "it takes its time")
            turner.finishNow()
            XCTAssertEqual(pager.current, .us)
        }
    }

    private static func leaves(in view: UIView) -> [BookLeafView] {
        (view as? BookLeafView).map { [$0] } ?? view.subviews.flatMap(leaves)
    }

    // MARK: The book in a window

    /// The whole book on an invented day.
    private func book(_ body: (UIWindow, BookTurner) async throws -> Void) async throws -> (turner: () -> BookTurner?, model: () -> BookModel?) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BookTurnTests"))
        defaults.removePersistentDomain(forName: "BookTurnTests")
        var window: UIWindow? = UIWindow(windowScene: scene)
        weak var turner: BookTurner?, model: BookModel?
        do {
            let server = URL(string: "https://home.test")!
            let made = BookModel(server: server, client: FakeServer(), store: store, settings: BookSettings(defaults: defaults))
            model = made
            // SwiftUI may make a view more than once. The turner that shows is the one that knows its page's width.
            var turners: [BookTurner] = []
            window?.rootViewController = UIHostingController(rootView: BookView(
                server: server, model: made, openMenu: {}, openBrief: {}, talk: { _ in },
                turner: {
                    let turner = BookTurner(on: $0)
                    turners.append(turner)
                    return turner
                }
            ))
            window?.isHidden = false
            window?.layoutIfNeeded()
            for _ in 0..<50 where turners.allSatisfy({ $0.width == 0 }) { try await Task.sleep(for: .milliseconds(20)) }
            let shown = try XCTUnwrap(turners.first { $0.width > 0 })
            turners = []
            turner = shown
            try await body(XCTUnwrap(window), shown)
        }
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        try? FileManager.default.removeItem(at: store.root)
        return ({ [weak turner] in turner }, { [weak model] in model })
    }

    /// His words must not stay in memory once he has signed out or gone to another server.
    func testTheBookGoesWithItsView() async throws {
        let left = try await book { _, turner in XCTAssertNotNil(turner.leaf(turner.pager.current)) }
        for _ in 0..<50 where left.turner() != nil || left.model() != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(left.turner())
        XCTAssertNil(left.model())
    }

    func testThePictureIsOfTheBookAndNotOfWhatLiesOverIt() async throws {
        _ = try await book { window, turner in
            let cover = UIView(frame: window.bounds)
            cover.backgroundColor = .red
            window.addSubview(cover)
            window.layoutIfNeeded()
            CATransaction.flush()
            let picture = try XCTUnwrap(turner.leaf(turner.pager.current)).picture
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            try context?.draw(XCTUnwrap(picture.cgImage), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            XCTAssertFalse(pixel[0] > 240 && pixel[1] < 40, "\(pixel)")
        }
    }

    func testAScreenOverTheBookCoversIt() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), root = UIViewController()
        window.rootViewController = root
        window.isHidden = false
        defer { window.isHidden = true }
        XCTAssertFalse(BookPageCapture.isCovered(window))
        root.present(UIViewController(), animated: false)
        XCTAssertTrue(BookPageCapture.isCovered(window))
    }
}
