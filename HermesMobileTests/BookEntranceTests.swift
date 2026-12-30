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
        XCTAssertTrue(model.hasEntered(.letter), "the mobile doesn't stir after it")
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
        XCTAssertGreaterThan(hard.veil(at: 0), 0, "and the light comes up")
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
}
