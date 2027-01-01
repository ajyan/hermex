import SwiftUI
import XCTest
@testable import HermesMobile

/// How each page arrives: its own way, once a day, then still.
@MainActor
final class BookEntranceTests: XCTestCase {
    private let pages: [BookPageKind] = [.opening, .oneLine, .question, .us, .letter, .close]
    private let home = URL(string: "https://home.test")!
    private let away = URL(string: "https://away.test")!
    private var store: BookStore!
    private var now = Date(timeIntervalSince1970: 1_894_600_000)

    override func setUp() async throws {
        store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: store.root) }

    private func launch(at url: URL? = nil) -> BookModel {
        let defaults = UserDefaults(suiteName: "BookEntranceTests")!
        defaults.removePersistentDomain(forName: "BookEntranceTests")
        let model = BookModel(
            server: url ?? home, client: FakeServer(), store: store, settings: BookSettings(defaults: defaults), now: { self.now },
            wait: { _ in throw CancellationError() }
        )
        model.open()
        return model
    }

    func testNoTwoPagesArriveAlike() {
        let entrances = pages.compactMap(BookEntrance.init(of:))
        XCTAssertEqual(entrances.count, pages.count)
        XCTAssertEqual(Set(entrances).count, pages.count)
        XCTAssertEqual(Set(entrances), Set(BookEntrance.allCases))
        XCTAssertNil(BookEntrance(of: .followUp), "not a page")
    }

    func testAnEntrancePlaysOnceADayOnEachServer() {
        let model = launch()
        XCTAssertFalse(model.hasEntered(.question))
        model.entered(.question)
        XCTAssertTrue(model.hasEntered(.question))
        XCTAssertFalse(model.hasEntered(.us))
        XCTAssertTrue(launch().hasEntered(.question), "also after a relaunch")
        XCTAssertFalse(launch(at: away).hasEntered(.question))

        // His words, and what the server says, don't bring it back.
        model.write(on: .close)
        model.reachedClose()
        XCTAssertTrue(launch().hasEntered(.question))

        now += 86400
        model.open()
        XCTAssertFalse(model.hasEntered(.question))
        XCTAssertFalse(launch().hasEntered(.question))
    }

    func testANewObjectInHerRoomIsThePagesEntrance() {
        let model = launch()
        model.arrivingLetter = "2030-01-01"
        model.letterArrived()
        XCTAssertNil(model.arrivingLetter)
        XCTAssertTrue(model.hasEntered(.letter))
        func mobile() -> Double {
            BookView.arrival(on: .letter, model, BookTouch(), isUp: true, reduceMotion: false).share(of: .mobile)
        }
        XCTAssertEqual(mobile(), 1, "the mobile hangs still after it")
        let before = launch(at: away)
        before.arrivingLetter = "2030-01-01"
        XCTAssertEqual(BookView.arrival(on: .letter, before, BookTouch(), isUp: true, reduceMotion: false).share(of: .mobile), 1, "and while it comes")
    }

    func testTodaysLanternHangsOnTheOtherPagesOnceItHasBeenLitOnTheLast() async {
        let model = launch()
        await model.addLine("Snow.")
        XCTAssertTrue(model.isLit)
        XCTAssertEqual(model.lanterns, 1)
        XCTAssertFalse(model.hangsTodaysLantern)
        XCTAssertEqual(model.lanternsHung, 0)
        model.entered(.close)
        XCTAssertTrue(model.hangsTodaysLantern)
        XCTAssertEqual(model.lanternsHung, 1)
    }

    func testAnEntranceIsNothingToSend() {
        launch().entered(.opening)
        XCTAssertEqual(store.unsent(for: home), [])
    }

    func testItWaitsForTheTurnAndForWhatItIsAbout() {
        let there = BookEntrance.Subject(hasTraces: true, isTodayLit: true, hasArrivingLetter: false)
        let none = BookEntrance.Subject(hasTraces: false, isTodayLit: false, hasArrivingLetter: false)
        for page in pages {
            XCTAssertTrue(BookEntrance.plays(on: page, isUp: true, hasPlayed: false, there), "\(page)")
            XCTAssertFalse(BookEntrance.plays(on: page, isUp: false, hasPlayed: false, there), "\(page): still turning")
            XCTAssertFalse(BookEntrance.plays(on: page, isUp: true, hasPlayed: true, there), "\(page): played today")
        }
        XCTAssertFalse(BookEntrance.plays(on: .us, isUp: true, hasPlayed: false, none))
        XCTAssertFalse(BookEntrance.plays(on: .close, isUp: true, hasPlayed: false, none))
        XCTAssertTrue(BookEntrance.plays(on: .letter, isUp: true, hasPlayed: false, none))
        let arriving = BookEntrance.Subject(hasTraces: false, isTodayLit: false, hasArrivingLetter: true)
        XCTAssertFalse(BookEntrance.plays(on: .letter, isUp: true, hasPlayed: false, arriving), "the new object is what arrives")
        XCTAssertTrue(BookEntrance.plays(on: .us, isUp: true, hasPlayed: false, isQuiet: true, none), "the light needs nothing else")
    }

    func testReduceMotionFindsItFinishedAndAHardMorningOnlyLight() {
        let still = BookArrival(page: .us, hasPlayed: false, reduceMotion: true)
        XCTAssertEqual(still.share(of: .footprints), 1)
        XCTAssertEqual(still.veil(at: 1), 0)

        let hard = BookArrival(page: .us, isQuiet: true)
        XCTAssertEqual(hard.share(of: .footprints), 1, "they are simply there")
        XCTAssertEqual(hard.veil(at: 0), 0)
        XCTAssertGreaterThan(BookArrival(page: .opening, isQuiet: true).veil(at: 0), 0, "the light comes up once, on the opening page")
        XCTAssertFalse(BookArrival(page: .opening, isQuiet: true).stirsAir)

        let usual = BookArrival(page: .us)
        XCTAssertEqual(usual.share(of: .footprints), 0)
        XCTAssertEqual(usual.share(of: .lanterns), 1, "another page's")
        XCTAssertEqual(usual.veil(at: 0), 0)
        XCTAssertGreaterThan(BookArrival(page: .opening).veil(at: 0), 0)
        XCTAssertEqual(BookArrival(page: .opening).veil(at: 1), 0)
        XCTAssertEqual(BookArrival(), BookArrival(page: nil, hasPlayed: true), "a view outside the book is at rest")
    }

    func testTheAirStirsAsAnyPageLands() {
        for page in [BookPageKind.opening, .oneLine, .question, .us, .letter, .close] {
            XCTAssertTrue(BookArrival(page: page, hasPlayed: true).stirsAir)
            XCTAssertFalse(BookArrival(page: page, isUp: false).stirsAir, "still turning")
            XCTAssertFalse(BookArrival(page: page, isQuiet: true).stirsAir, "a hard morning")
        }
        XCTAssertFalse(BookArrival().stirsAir, "a view outside the book")
    }

    func testATurnHoldsAnEntranceAndLetsItGoOn() {
        let store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let server = URL(string: "https://home.test")!, touch = BookTouch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let model = BookModel(server: server, client: FakeServer(), store: store)
        func held(isUp: Bool) -> Double? { BookView.arrival(on: .opening, model, touch, isUp: isUp, reduceMotion: false).held }
        touch.shares[.opening] = 0.4
        XCTAssertNil(held(isUp: false), "it hasn't begun")
        model.entered(.opening)
        XCTAssertEqual(held(isUp: false), 0.4, "as the leaf shows it")
        XCTAssertNil(held(isUp: true), "and on it goes")
        touch.shares[.opening] = 1
        XCTAssertNil(held(isUp: false))
    }

    func testTodaysLanternFlaresAndTheFlareGoes() {
        XCTAssertEqual(BookEntrance.flare(0), 0)
        XCTAssertGreaterThan(BookEntrance.flare(0.4), 0.99)
        XCTAssertEqual(BookEntrance.flare(1), 0, accuracy: 0.0001)
    }

    func testTheMobileGathersAndWhatHangsFromItFollows() {
        let first = abs(BookEntrance.swing(1.0 / 72))
        XCTAssertLessThan(first, 0.001, "it doesn't start at full speed")
        func peak(_ lean: (Double) -> Double) -> Double { (0...50).map { Double($0) / 100 }.max { abs(lean($0)) < abs(lean($1)) } ?? 0 }
        XCTAssertGreaterThan(peak(BookEntrance.swingBelow), peak(BookEntrance.swing))
        XCTAssertEqual(BookEntrance.swingBelow(0), 0, accuracy: 0.0001)
        XCTAssertEqual(BookEntrance.swingBelow(1), 0, accuracy: 0.0001)
    }

    func testTheGlowComesBeforeTheFace() {
        XCTAssertGreaterThan(BookEntrance.sunGlow(0.4), 0.5)
        XCTAssertEqual(BookEntrance.sunFace(0.4), 0)
        XCTAssertEqual(BookEntrance.sunGlow(1) + BookEntrance.sunFace(1), 2)
    }

    func testFootprintsComeInAnEasedRun() {
        for along in [0.0, 0.3, 0.7, 1] {
            XCTAssertEqual(BookEntrance.printed(along: along, at: 0), 0)
            XCTAssertEqual(BookEntrance.printed(along: along, at: 1), 1, accuracy: 0.0001)
        }
        /// When half of a print is there.
        func time(_ along: Double) -> Double { (0...1000).map { Double($0) / 1000 }.first { BookEntrance.printed(along: along, at: $0) >= 0.5 } ?? 1 }
        XCTAssertGreaterThan(time(0.1) - time(0), time(0.55) - time(0.45), "slow to start")
        XCTAssertGreaterThan(time(1) - time(0.9), time(0.55) - time(0.45), "and at the door")
        XCTAssertTrue((0...60).contains { (0.1...0.9).contains(BookEntrance.printed(along: 0.5, at: Double($0) / 60)) }, "none pops")
    }

    func testTheAirKeepsItsPaceUntilTheLightIsUp() {
        XCTAssertGreaterThan(BookArrival(page: .opening).airHolds, 0.3)
        XCTAssertEqual(BookArrival(page: .opening, hasPlayed: true).airHolds, 0)
        XCTAssertEqual(BookArrival(page: .question).airHolds, 0)
        XCTAssertLessThan(BookArrival(page: .opening).airHolds + BookAirView.settleTime, 2.7)
    }

    func testTheBookOpensWithoutWaitingForATurn() {
        var arrival = BookArrival(page: .opening)
        XCTAssertTrue(arrival.isOpening)
        XCTAssertLessThan(arrival.settle + HXMotion.daylightDuration, 0.75, "the light is soon up")
        arrival.hasTurned = true
        XCTAssertFalse(arrival.isOpening)
        XCTAssertEqual(arrival.settle, HXMotion.settle)
        XCTAssertFalse(BookArrival().isOpening, "a view outside the book")
    }

    func testATurnHoldsWhatStirsOnALanding() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), page = Page()
        page.isUp = true
        window.rootViewController = UIHostingController(rootView: LandingView(page: page))
        window.isHidden = false
        defer { window.isHidden = true }
        let begun = expectation(description: "begun")
        begun.assertForOverFulfill = false
        page.reached = { if (0.1..<0.8).contains($0) { begun.fulfill() } }
        await fulfillment(of: [begun], timeout: 10)
        page.isUp = false
        let held = expectation(description: "held")
        held.isInverted = true
        page.reached = { _ in }
        await fulfillment(of: [held], timeout: 0.2)
        let count = page.shares.count, share = try XCTUnwrap(page.shares.last)
        XCTAssertLessThan(share, 1)
        let still = expectation(description: "still")
        still.isInverted = true
        page.reached = { _ in still.fulfill() }
        await fulfillment(of: [still], timeout: 0.3)
        XCTAssertEqual(page.shares.count, count)

        // It falls back, and goes on.
        let done = expectation(description: "done")
        done.assertForOverFulfill = false
        page.reached = { if $0 == 1 { done.fulfill() } }
        page.isUp = true
        await fulfillment(of: [done], timeout: 10)
        XCTAssertFalse(page.shares.dropFirst(count).contains { $0 < share - 0.001 }, "not from the start")
    }

    private struct LandingView: View {
        let page: Page

        var body: some View {
            BookLanding { share in
                let _ = (page.shares.append(share), page.reached(share))
                Color.clear
            }
            .environment(\.bookArrival, BookArrival(page: .us, isUp: page.isUp, hasPlayed: true))
        }
    }

    func testWhatStirsOnALandingEndsWhereItWas() {
        for turn in [0.1, 0.4, 0.9] {
            let start = BookFireflies.drift(turn: turn, at: 0), end = BookFireflies.drift(turn: turn, at: 1)
            XCTAssertEqual(start.offset.width, end.offset.width, accuracy: 0.001)
            XCTAssertEqual(start.offset.height, end.offset.height, accuracy: 0.001)
            XCTAssertEqual(start.glow, 1, accuracy: 0.001)
            XCTAssertEqual(end.glow, 1, accuracy: 0.001)
            XCTAssertGreaterThan(hypot(BookFireflies.drift(turn: turn, at: 0.5).offset.height, BookFireflies.drift(turn: turn, at: 0.25).offset.width), 2)
        }
        XCTAssertEqual([0, 0.25, 1, 2.5, 3].map(BookArrival.landed), [1, 0.25, 1, 0.5, 1])
        XCTAssertEqual(BookSky.lightning(storm: 1, at: 0), BookSky.lightning(storm: 1, at: 1), accuracy: 0.001)
        XCTAssertGreaterThan(BookSky.lightning(storm: 1, at: 0.06), 0.99)
        XCTAssertLessThan(BookSky.lightning(storm: 1, at: 1), 0.4, "only a trace stays")
    }

    func testEachEndsAtRestAndSoon() {
        XCTAssertLessThan(HXMotion.settle + HXMotion.arrivalDuration, 1.5)
        XCTAssertNil(HXMotion.arrive(reduceMotion: true))
        XCTAssertEqual(BookEntrance.swing(0), 0, accuracy: 0.0001)
        XCTAssertEqual(BookEntrance.swing(1), 0, accuracy: 0.0001)
        XCTAssertGreaterThan((0...100).map { abs(BookEntrance.swing(Double($0) / 100)) }.max() ?? 0, 0.03)
        for index in 0..<29 {
            XCTAssertEqual(BookEntrance.lit(lantern: index, of: 29, at: 0), 0, accuracy: 0.0001)
            XCTAssertEqual(BookEntrance.lit(lantern: index, of: 29, at: 1), 1, accuracy: 0.0001)
        }
        XCTAssertGreaterThan(BookEntrance.lit(lantern: 0, of: 29, at: 0.4), BookEntrance.lit(lantern: 28, of: 29, at: 0.4))
        XCTAssertEqual(BookEntrance.lit(lantern: 0, of: 1, at: 1), 1)
        XCTAssertEqual(BookEntrance.setDown(boot: 3, at: 1), 1)
        XCTAssertEqual(BookEntrance.setDown(boot: 0, at: 0), 0)
        XCTAssertEqual(BookEntrance.setDown(boot: 3, at: 0.5), 0, "one after another")
    }

    func testTheAirHoldsStillWhileAPageTurns() {
        XCTAssertTrue(BookAirView.isPaused(isStirring: true, isSettling: true, reduceMotion: false, hasAir: true, isHeld: true))
        XCTAssertFalse(BookAirView.isPaused(isStirring: true, isSettling: false, reduceMotion: false, hasAir: true, isHeld: false))
    }

    func testAnEntranceDrawsUntilItIsDoneAndThenNoMore() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), page = Page()
        window.rootViewController = UIHostingController(rootView: PageView(page: page))
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        XCTAssertEqual(page.shares, [0])
        let done = expectation(description: "done")
        page.reached = { if $0 == 1 { done.fulfill() } }
        done.assertForOverFulfill = false
        page.hasPlayed = true
        await fulfillment(of: [done], timeout: 10)
        XCTAssertGreaterThan(page.shares.count, 5, "drawn on its way")
        let more = expectation(description: "more")
        more.isInverted = true
        page.reached = { if $0 < 1 { more.fulfill() } }
        await fulfillment(of: [more], timeout: 0.3)
        let count = page.shares.count
        let still = expectation(description: "still")
        still.isInverted = true
        page.reached = { _ in still.fulfill() }
        await fulfillment(of: [still], timeout: 0.3)
        XCTAssertEqual(page.shares.count, count)
    }

    @Observable
    final class Page {
        var hasPlayed = false
        var isUp = false
        @ObservationIgnored var shares: [Double] = []
        @ObservationIgnored var reached: (Double) -> Void = { _ in }
    }

    private struct PageView: View {
        let page: Page

        var body: some View {
            BookArriving(entrance: .footprints) { share in
                let _ = (page.shares.append(share), page.reached(share))
                Color.clear
            }
            .environment(\.bookArrival, BookArrival(page: .us, hasPlayed: page.hasPlayed))
        }
    }

    // MARK: Her room

    func testANewKeepsakeArrivesOnlyWhereHeCanSeeIt() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        defer { window.isHidden = true }
        var count = 0
        let early = expectation(description: "arrived unseen")
        early.isInverted = true
        var arrived = { count += 1; early.fulfill() }
        func show(isUp: Bool) {
            window.rootViewController = UIHostingController(rootView:
                BookKeepsakeView(keepsake: .star, day: 1, foot: 0.86, isArriving: true, arrived: { arrived() })
                    .environment(\.bookArrival, BookArrival(page: .letter, isUp: isUp))
            )
            window.layoutIfNeeded()
        }
        show(isUp: false)
        await fulfillment(of: [early], timeout: 1.2)
        // The turn fell back, and the room went without his having seen it.
        window.rootViewController = nil
        window.layoutIfNeeded()
        await Task.yield()
        XCTAssertEqual(count, 0)
        let seen = expectation(description: "seen")
        seen.assertForOverFulfill = false
        arrived = { count += 1; seen.fulfill() }
        show(isUp: true)
        await fulfillment(of: [seen], timeout: 10)
    }

    /// A page the app has no time to draw finds its entrance where it left it.
    func testAStallDoesNotCarryAnEntranceAway() {
        var clock = HXSteady.Clock()
        for frame in 0...6 { clock.frame(at: Double(frame) / 60) }
        XCTAssertEqual(clock.gone, 0.1, accuracy: 0.0001)
        clock.frame(at: 0.9)
        XCTAssertEqual(clock.gone, 0.1 + HXSteady.longestFrame, accuracy: 0.0001)
        clock.frame(at: 0.9 + 1.0 / 60)
        XCTAssertEqual(clock.gone, 0.1 + HXSteady.longestFrame + 1.0 / 60, accuracy: 0.0001)
    }
}
