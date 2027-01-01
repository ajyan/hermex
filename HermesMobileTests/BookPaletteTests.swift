import XCTest
@testable import HermesMobile

final class BookPaletteTests: XCTestCase {
    private var palettes: [(String, BookPalette)] {
        [("night", .night), ("her room", .room)] + BookLand.allCases.map { ($0.rawValue, .day($0)) }
    }

    func testTextIsReadableOnEveryGround() {
        for (name, palette) in palettes {
            for (word, tint) in [("text", palette.text), ("quiet", palette.quiet), ("question", palette.question)] {
                XCTAssertGreaterThanOrEqual(contrast(tint, palette.ground), 4.5, "\(name): \(word) on the ground")
                XCTAssertGreaterThanOrEqual(contrast(tint, palette.field), 4.5, "\(name): \(word) on a field")
            }
            XCTAssertGreaterThanOrEqual(contrast(palette.onAction, palette.action), 4.5, "\(name): the main action")
            XCTAssertGreaterThanOrEqual(contrast(palette.action, palette.field), 4.5, "\(name): the quiet capsule")
        }
    }

    func testWeatherMarksAreVisibleOnEveryGround() {
        for (name, palette) in palettes {
            for (mark, tint) in [("cloud", palette.cloud), ("sun", palette.sun), ("drop", palette.drop)] {
                XCTAssertGreaterThanOrEqual(contrast(tint, palette.ground), 3, "\(name): \(mark) on the ground")
                XCTAssertGreaterThanOrEqual(contrast(tint, palette.field), 3, "\(name): \(mark) on a field")
            }
        }
    }

    func testALabelIsReadableOverTheBrightestPicture() {
        let pill = BookTint(255, 255, 255).mixed(with: BookPalette.pill, BookPalette.pillOpacity)
        XCTAssertGreaterThanOrEqual(contrast(BookPalette.onPill, pill), 4.5)
    }

    func testThePageFollowsTheLightInItsPicture() {
        for hour in stride(from: 0.0, to: 24, by: 0.25) {
            let light = BookLight.typical(at: Date(timeIntervalSince1970: hour * 3600), timeZone: .gmt)
            XCTAssertEqual(BookPalette(light: light, land: .winterBare), light.isDay ? .day(.winterBare) : .night, "\(hour)")
        }
    }

    func testHerRoomIsWarmByDayWhateverTheSeason() {
        let noon = BookLight.typical(at: Date(timeIntervalSince1970: 12 * 3600), timeZone: .gmt)
        for land in BookLand.allCases { XCTAssertEqual(BookPalette(light: noon, land: land, isIndoors: true), .room) }
        XCTAssertGreaterThan(BookPalette.room.ground.red, BookPalette.room.ground.blue + 15)
        let midnight = BookLight.typical(at: Date(timeIntervalSince1970: 0), timeZone: .gmt)
        XCTAssertEqual(BookPalette(light: midnight, land: .spring, isIndoors: true), .night)
    }

    private func contrast(_ a: BookTint, _ b: BookTint) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private func luminance(_ tint: BookTint) -> Double {
        func linear(_ value: Double) -> Double {
            let share = value / 255
            return share <= 0.04045 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(tint.red) + 0.7152 * linear(tint.green) + 0.0722 * linear(tint.blue)
    }
}
