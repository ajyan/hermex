import SwiftUI
import XCTest
@testable import HermesMobile

/// The card light's promises (DESIGN.md § Light): a card keeps its own stars, light draws only
/// while it plays, and the stack's turn never jumps.
final class HermexLightTests: XCTestCase {
    func testACardKeepsItsOwnStars() {
        let first = HXStarField(seed: "card-1"), again = HXStarField(seed: "card-1"), other = HXStarField(seed: "card-2")
        XCTAssertEqual(first.stars.count, 56)
        XCTAssertEqual(first.stars.map(\.x), again.stars.map(\.x))
        XCTAssertEqual(first.stars.map(\.y), again.stars.map(\.y))
        XCTAssertNotEqual(first.stars.map(\.x), other.stars.map(\.x))
        for star in first.stars {
            XCTAssertTrue((0...1).contains(star.x) && (0...1).contains(star.y), "every star is on the card")
        }
    }

    func testAWakeLightsNothingBeforeItStartsOrAfterItEnds() {
        for distance in [CGFloat(0), 120, 400] {
            XCTAssertEqual(HXStarField.brightness(distance: distance, progress: 0, reach: 600), 0)
            XCTAssertEqual(HXStarField.brightness(distance: distance, progress: 1, reach: 600), 0)
        }
    }

    func testAWakeIsBrightestWhereItsShellIs() {
        // Halfway through, the shell is about half the reach out: a star there outshines one it hasn't reached.
        let reach: CGFloat = 600
        let atShell = HXStarField.brightness(distance: 328, progress: 0.5, reach: reach)
        let ahead = HXStarField.brightness(distance: 580, progress: 0.5, reach: reach)
        let behind = HXStarField.brightness(distance: 20, progress: 0.5, reach: reach)
        XCTAssertGreaterThan(atShell, 0.3)
        XCTAssertLessThan(ahead, 0.01)
        XCTAssertLessThan(behind, atShell, "what the shell has passed fades behind it")
    }

    func testLightCurvesPlayNothingUnderReduceMotion() {
        XCTAssertNil(HXMotion.wake(reduceMotion: true))
        XCTAssertNil(HXMotion.spark(reduceMotion: true))
        XCTAssertNil(HXMotion.breathe(reduceMotion: true, step: 2, of: 3))
        XCTAssertNotNil(HXMotion.wake(reduceMotion: false))
    }
}

final class CardDealTests: XCTestCase {
    private let size = CGSize(width: 360, height: 620)
    private let fly: CGFloat = 1.4

    private func seats(index: Int, leaving: Int? = nil, dragX: CGFloat, count: Int = 6) -> [CardDeal.Seat] {
        CardDeal.seats(count: count, index: index, leaving: leaving, dragX: dragX, width: size.width,
                       isDropping: false, fly: fly)
    }

    private func gathering(index: Int, leaving: Int? = nil, dragX: CGFloat, count: Int = 6) -> CardDeal.Gathering? {
        CardDeal.gathering(count: count, index: index, leaving: leaving, dragX: dragX, size: size,
                           mark: CGPoint(x: size.width - 29, y: 41), fly: fly, peek: 8)
    }

    func testEveryPageHasASeatSoEveryCardTravelsIntoTheFan() {
        for index in 0..<6 {
            XCTAssertEqual(seats(index: index, dragX: 0).map(\.position), Array(0..<6))
        }
        let resting = seats(index: 2, dragX: 0)
        XCTAssertEqual(resting.filter(\.isAway).map(\.position), [0, 1], "cards already swiped wait off the left edge")
        XCTAssertEqual(resting[2].depth, 0)
        XCTAssertEqual(resting[4].depth, 2)
    }

    func testTurningThePageAtReleaseMovesNoCard() {
        // The page turns while the old card is still in the air: the frame after matches the frame before.
        for dragX in [CGFloat(-40), -150, -300] {
            XCTAssertEqual(seats(index: 2, dragX: dragX), seats(index: 3, leaving: 2, dragX: dragX))
        }
    }

    func testPullingBackBringsThePreviousCardInOverTheCurrentOne() {
        let pulled = seats(index: 2, dragX: 300)
        XCTAssertEqual(pulled[1].depth, 0)
        XCTAssertFalse(pulled[1].isAway)
        XCTAssertLessThan(pulled[1].x, 0, "it comes in from the left")
        XCTAssertGreaterThan(pulled[2].depth, 0, "the current card sinks under it as it nears")
        XCTAssertEqual(seats(index: 2, dragX: 40)[2].depth, 0, "and stays on top while it is still far off")
    }

    func testLightGathersOnTheCardComingToTheTop() {
        let near = gathering(index: 2, dragX: -40), far = gathering(index: 2, dragX: -160)
        XCTAssertEqual(near?.position, 3)
        XCTAssertGreaterThan(far?.strength ?? 0, near?.strength ?? 1, "it gathers as the card nears")
        XCTAssertEqual(gathering(index: 2, dragX: -400)?.strength, 1)
        let back = gathering(index: 2, dragX: 120)
        XCTAssertEqual(back?.position, 1, "pulling back lights the previous card")
        XCTAssertGreaterThan(back?.strength ?? 0, 0.3, "and by the time the pull would commit, it shows")
        XCTAssertGreaterThan(gathering(index: 2, dragX: 200)?.strength ?? 0, back?.strength ?? 1)
    }

    func testUnderReduceMotionAnAwayCardWaitsInPlaceSoATurnIsACrossfade() {
        let seats = CardDeal.seats(count: 6, index: 2, leaving: nil, dragX: 0, width: size.width, isDropping: false, fly: 0)
        XCTAssertEqual(seats.filter(\.isAway).map(\.x), [0, 0])
    }

    func testNoLightAtRestAtReleaseOrWithNoCardToCome() {
        XCTAssertNil(gathering(index: 2, dragX: 0), "nothing at rest")
        XCTAssertNil(gathering(index: 3, leaving: 2, dragX: -200), "gone at release, when the wake takes over")
        XCTAssertNil(gathering(index: 5, dragX: -120), "the last card has none under it")
        XCTAssertNil(gathering(index: 0, dragX: 120), "the first card has none before it")
    }

    func testAFannedCardsLightSitsAboveItAndRisesWithThePick() {
        let count = 7, stackHeight: CGFloat = 640
        func mark(_ position: Int, picked: Int) -> CGPoint {
            CardFan.mark(of: CardFan.spot(of: position, count: count, width: size.width, picked: picked),
                         size: size, stackHeight: stackHeight)
        }
        let xs = (0..<count).map { mark($0, picked: 0).x }
        XCTAssertEqual(xs, xs.sorted(), "the lights run left to right with their cards")
        XCTAssertLessThan(mark(3, picked: 3).y, mark(3, picked: 0).y, "the pick's light rises with its card")
        // The middle card stands upright: its top edge is its scaled height above its bottom edge.
        let middle = CardFan.spot(of: 3, count: count, width: size.width, picked: 0)
        let top = size.height * (1 - middle.scale) + middle.y - stackHeight * CardFan.rise
        XCTAssertLessThan(mark(3, picked: 0).y, top, "the light sits above the card's top edge")
        XCTAssertEqual(mark(3, picked: 0).x, size.width / 2, accuracy: 0.001)
    }
}
