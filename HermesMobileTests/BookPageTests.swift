import SwiftUI
import XCTest
@testable import HermesMobile

/// Where a page's parts stand, and what its clock is drawn in.
@MainActor
final class BookPageTests: XCTestCase {
    private func plan(words: CGFloat, foot: CGFloat = 128, height: CGFloat = 852, labels: CGFloat = 107, fills: Bool = false) -> BookPagePlan {
        let room = BookPagePlan.room(height: height, labels: labels, foot: foot)
        return BookPagePlan(height: height, labels: labels, pictureFoot: 560, natural: min(words, room), foot: foot, wordsFillPage: fills)
    }

    func testShortWordsStartUnderThePictureAndTheFootStays() {
        for words in [40.0, 90, 160] {
            XCTAssertEqual(plan(words: words).words.lowerBound, 560)
            XCTAssertEqual(plan(words: words).foot, 724)
        }
    }

    /// Longer words scroll under the least of the picture, and only the keyboard or a short phone takes more of it.
    func testThePictureKeepsItsLeast() {
        XCTAssertEqual(BookPagePlan.room(height: 852, labels: 107, foot: 228, least: 200), 424)
        XCTAssertEqual(BookPagePlan.room(height: 852, labels: 107, foot: 228, least: 0), 501)
        XCTAssertEqual(BookPagePlan.room(height: 560, labels: 107, foot: 228, least: 200), 200, "the words' floor")
        XCTAssertEqual(BookPagePlan.room(height: 400, labels: 107, foot: 228, least: 200), 49, "never over the labels")
    }

    /// The words that don't fit end in the gap above his field, never through it.
    func testNoControlIsHalfHidden() {
        XCTAssertEqual(BookPagePlan.window(of: 300, room: 400, control: 250...300), 300, "all of it fits")
        XCTAssertEqual(BookPagePlan.window(of: 500, room: 400, control: 360...440), 360)
        XCTAssertEqual(BookPagePlan.window(of: 500, room: 400, control: 420...500), 400, "the field is out of sight")
        XCTAssertEqual(BookPagePlan.window(of: 500, room: 400, control: 200...300), 400, "the field is whole")
        XCTAssertEqual(BookPagePlan.window(of: 500, room: 120, control: 40...160), 120, "hardly a word without it")
        XCTAssertEqual(BookPagePlan.window(of: 500, room: 400, control: nil), 400)
    }

    func testLongWordsClimbOverThePictureUpToTheLabels() {
        XCTAssertEqual(plan(words: 300).words, 424...724)
        XCTAssertEqual(plan(words: 300).fade, 84)
        let full = plan(words: 2000)
        XCTAssertEqual(full.words, 123...724)
        XCTAssertEqual(full.fade, 28, "less, right under the labels")
    }

    func testWordsWithoutAFootFillThePageAndKeepTheirLeast() {
        XCTAssertEqual(plan(words: 80, foot: 34, fills: true).words, 560...818)
        XCTAssertEqual(plan(words: 80, foot: 16, height: 667, fills: true).words, 491...651)
    }

    func testTheClockIsDrawnInWhatReadsBetter() {
        XCTAssertEqual(BookClockInk(on: BookTint(200, 225, 245)), .dark)
        XCTAssertEqual(BookClockInk(on: BookTint(40, 40, 90)), .light)
        XCTAssertEqual(BookClockInk(on: BookRoomLook.wall(day: 1)), .dark)
        XCTAssertEqual(BookClockInk(on: BookRoomLook.wall(day: 0)), .light)
    }

    /// The system asks the last controller in the screen. If it stops being ours, the clock is left to the system's guess.
    func testTheBookChoosesTheClocksInk() async throws {
        let host = UIHostingController(rootView: NavigationStack {
            Text("A page").bookBehindClock(BookTint(20, 20, 60)).bookClock(of: nil)
        })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        var last: UIViewController = host
        while let next = last.childForStatusBarStyle { last = next }
        XCTAssertTrue(last is BookStatusBar.Controller, "\(type(of: last))")
        XCTAssertEqual(last.preferredStatusBarStyle, .lightContent)
    }

    /// Her room opens over the letter's page and is told of that page's arrival.
    func testHerRoomChoosesTheClocksInkFromEitherWayIn() throws {
        let store = BookStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        let server = URL(string: "https://home.test")!
        let noon = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now))
        for page in [nil, BookPageKind.letter] {
            let host = UIHostingController(rootView: BookRoomView(
                model: BookModel(server: server, client: FakeServer(), store: store), weather: BookWeatherModel(server: server), time: { noon }
            ).environment(\.bookArrival, BookArrival(page: page)))
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            host.view.layoutIfNeeded()
            var last: UIViewController = host
            while let next = last.childForStatusBarStyle { last = next }
            XCTAssertEqual(last.preferredStatusBarStyle, .darkContent, "\(String(describing: page))")
        }
    }
}
