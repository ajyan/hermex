import SwiftUI
import XCTest
@testable import HermesMobile

@MainActor
final class BookLightTests: XCTestCase {
    private let utc = TimeZone(secondsFromGMT: 0)!

    // MARK: Light

    func testNoonIsFullDay() {
        XCTAssertEqual(light(at: 12).day, 1)
        XCTAssertTrue(light(at: 12).isDay)
        XCTAssertTrue(light(at: 12).isSunUp)
    }

    func testMidnightIsNight() {
        for hour in [0.0, 23.99] {
            XCTAssertEqual(light(at: hour).day, 0)
            XCTAssertFalse(light(at: hour).isDay)
            XCTAssertFalse(light(at: hour).isSunUp)
        }
    }

    func testLightFollowsSunriseNotTheClock() {
        XCTAssertTrue(light(at: 7, sunrise: 5.5).isDay)
        XCTAssertFalse(light(at: 7, sunrise: 7.3).isDay)
    }

    func testSunriseAndSunsetAreWarm() {
        for hour in [7.3, 16.6] { XCTAssertGreaterThan(light(at: hour).gold, 0.9) }
        for hour in [0.0, 12] { XCTAssertLessThan(light(at: hour).gold, 0.01) }
    }

    func testAnotherDaysSunTimesGiveTheSameLight() {
        for hour in stride(from: 0.0, to: 24, by: 0.5) {
            let expected = light(at: hour)
            for days in [-2.0, -1, 1] {
                let moved = BookLight(at: date(hour), sunrise: date(7.3 + 24 * days), sunset: date(16.6 + 24 * days), timeZone: utc)
                XCTAssertEqual(moved.day, expected.day, accuracy: 0.0001, "hour \(hour), \(days) days off")
                XCTAssertEqual(moved.gold, expected.gold, accuracy: 0.0001, "hour \(hour), \(days) days off")
                XCTAssertEqual(moved.isSunUp, expected.isSunUp)
            }
        }
    }

    func testSunTimesMoveByTheReadersDayNotUTCs() throws {
        // 7 AM and 5 PM in Tokyo fall on two UTC days. The next local noon is full day.
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let noonTomorrow = BookLight(at: date(27), sunrise: date(-2), sunset: date(8), timeZone: tokyo)
        XCTAssertEqual(noonTomorrow.day, 1)
        XCTAssertEqual(noonTomorrow.hour, 12, accuracy: 0.001)
    }

    func testLightHasNoJumpAtMidnight() {
        // An ordinary night, a far-north summer night, and one where the sun sets after midnight.
        for (sunrise, sunset) in [(7.3, 16.6), (2.9, 22.6), (2.5, 24.5)] {
            var last = light(at: 20, sunrise: sunrise, sunset: sunset)
            for minute in 1...600 {
                let next = light(at: 20 + Double(minute) / 60, sunrise: sunrise, sunset: sunset)
                XCTAssertEqual(next.day, last.day, accuracy: 0.03, "sunset \(sunset), minute \(minute)")
                XCTAssertEqual(next.gold, last.gold, accuracy: 0.04, "sunset \(sunset), minute \(minute)")
                last = next
            }
        }
        XCTAssertTrue(light(at: 0.25, sunrise: 2.5, sunset: 24.5).isSunUp)
    }

    func testSunTimesKeepTheirClockAcrossDaylightSaving() throws {
        // Clocks go forward on 10 March 2030 in New York: that day is 23 hours long.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2030, month: 3, day: day, hour: hour, minute: minute)))
        }
        for (hour, minute) in [(6, 20), (7, 0), (12, 0), (18, 0), (21, 0)] {
            let own = BookLight(at: try at(10, hour, minute), sunrise: try at(10, 6, 20), sunset: try at(10, 18), timeZone: calendar.timeZone)
            let saved = BookLight(at: try at(10, hour, minute), sunrise: try at(9, 6, 20), sunset: try at(9, 18), timeZone: calendar.timeZone)
            XCTAssertEqual(saved, own, "\(hour):\(minute)")
            XCTAssertEqual(saved.hour, Double(hour) + Double(minute) / 60, accuracy: 0.001)
        }
    }

    func testTypicalLightFollowsTheSeason() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        // Month, day, then sunrise and sunset in the north and in the south. 10 March changes the clocks.
        let rows: [(Int, Int, (Double, Double), (Double, Double))] = [
            (1, 15, (7, 17), (5.5, 20.5)), (3, 10, (6.5, 18.5), (6.5, 18.5)),
            (7, 15, (5.5, 20.5), (7, 17)), (10, 15, (6.5, 18.5), (6.5, 18.5)),
        ]
        for (month, day, north, south) in rows {
            for (hemisphere, sun) in [(BookLand.Hemisphere.northern, north), (.southern, south)] {
                func at(_ hour: Double) throws -> Date {
                    try XCTUnwrap(calendar.date(from: DateComponents(
                        year: 2030, month: month, day: day, hour: Int(hour), minute: Int(hour * 60) % 60
                    )))
                }
                for hour in [0, 5, 6, 7, 12, 17, 18, 20, 23.5] {
                    let typical = BookLight.typical(at: try at(hour), hemisphere: hemisphere, timeZone: calendar.timeZone)
                    let known = BookLight(at: try at(hour), sunrise: try at(sun.0), sunset: try at(sun.1), timeZone: calendar.timeZone)
                    XCTAssertEqual(typical, known, "month \(month), \(hemisphere), hour \(hour)")
                }
                XCTAssertEqual(BookLight.typical(at: try at(12), hemisphere: hemisphere, timeZone: calendar.timeZone).day, 1)
            }
        }
    }

    func testSunStandsOnTheReadersClock() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let light = BookLight(at: date(3.5), sunrise: date(-2), sunset: date(9), timeZone: tokyo)
        XCTAssertEqual(light.hour, 12.5, accuracy: 0.001)
    }

    func testSunFollowsTheHoursStrip() {
        let start = BookLight.sunPosition(hourFraction: 6), top = BookLight.sunPosition(hourFraction: 14.5)
        XCTAssertEqual(start, CGPoint(x: 34, y: 168))
        XCTAssertEqual(top.x, 195, accuracy: 0.001)
        XCTAssertEqual(top.y, 108, accuracy: 0.001)
        XCTAssertEqual(BookLight.sunPosition(hourFraction: 3), start)
        XCTAssertEqual(BookLight.sunPosition(hourFraction: 23.9), BookLight.sunPosition(hourFraction: 23))
    }

    // MARK: Land

    func testSeasonsSwapInTheSouth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let expected: [(Int, BookLand, BookLand)] = [
            (1, .winterBare, .summer), (2, .winterBare, .summer), (3, .spring, .autumn), (5, .spring, .autumn),
            (6, .summer, .winterBare), (8, .summer, .winterBare), (9, .autumn, .spring), (11, .autumn, .spring),
            (12, .winterBare, .summer),
        ]
        for (month, north, south) in expected {
            let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2030, month: month, day: 15)))
            XCTAssertEqual(BookLand.for(date: date, hemisphere: .northern, snowOnGround: false, calendar: calendar), north)
            XCTAssertEqual(BookLand.for(date: date, hemisphere: .southern, snowOnGround: false, calendar: calendar), south)
            XCTAssertEqual(BookLand.for(date: date, hemisphere: .northern, snowOnGround: true, calendar: calendar), .winterSnow)
        }
    }

    // MARK: Pictures

    func testOnlyAPictureOfThisSceneIsDrawn() async throws {
        func loaded(_ scene: BookScene, _ land: BookLand) async throws -> BookWorldView.Loaded {
            let pictures = await BookArt.pictures(scene, land)
            return BookWorldView.Loaded(scene: scene, land: land, pictures: try XCTUnwrap(pictures))
        }
        let summer = try await loaded(.wide, .summer), autumn = try await loaded(.wide, .autumn), tree = try await loaded(.tree, .summer)
        func drawn(held: BookPictures?, loaded: BookWorldView.Loaded?) -> BookPictures? {
            BookWorldView.pictures(for: .wide, .summer, held: held, loaded: loaded)
        }
        XCTAssertNil(drawn(held: nil, loaded: nil))
        XCTAssertTrue(drawn(held: nil, loaded: summer) === summer.pictures)
        XCTAssertTrue(drawn(held: nil, loaded: autumn) === autumn.pictures, "The old season stays until the new one loads")
        XCTAssertTrue(drawn(held: summer.pictures, loaded: autumn) === summer.pictures)
        XCTAssertNil(drawn(held: nil, loaded: tree), "Another scene never shows")
        XCTAssertTrue(drawn(held: summer.pictures, loaded: tree) === summer.pictures)
    }

    func testLanternsGlowLessOnAFullTree() {
        XCTAssertEqual(BookWorldView.lanternGlowRadius(count: 60), 15)
        XCTAssertEqual(BookWorldView.lanternGlowRadius(count: 61), 12)
    }

    // MARK: Air

    func testSkyRestsWhenNotStirring() {
        func paused(stirring: Bool, settling: Bool = false, reduceMotion: Bool = false, air: BookAir = BookAir(snow: 1)) -> Bool {
            BookAirView.isPaused(
                isStirring: stirring, isSettling: settling, reduceMotion: reduceMotion,
                hasAir: BookAirField.hasAir(air, over: .winterSnow)
            )
        }
        XCTAssertTrue(paused(stirring: false))
        XCTAssertFalse(paused(stirring: true))
        XCTAssertFalse(paused(stirring: false, settling: true))
        XCTAssertTrue(paused(stirring: true, reduceMotion: true))
        XCTAssertTrue(paused(stirring: true, air: BookAir(cloud: 1, fog: 1)), "Nothing falls, so nothing redraws")
    }

    func testAirSettlesWithinTwoSeconds() {
        XCTAssertEqual(BookAirView.pace(afterRelease: 0), 1)
        XCTAssertEqual(BookAirView.pace(afterRelease: BookAirView.settleTime), 0.03, accuracy: 0.0001)
        XCTAssertLessThan(BookAirView.settleTime, 2)
    }

    func testAirMovesByTimeAndStaysInThePicture() {
        let snow = BookAir(snow: 1), start = Date(timeIntervalSinceReferenceDate: 0)
        let field = BookAirField(), slower = BookAirField()
        let before = field.particles
        field.advance(to: start, pace: 1, air: snow)
        XCTAssertEqual(field.particles, before, "The first frame only starts the clock")
        field.advance(to: start + 1.0 / 30, pace: 1, air: snow)
        slower.advance(to: start, pace: 1, air: snow)
        slower.advance(to: start + 1.0 / 30, pace: 0.5, air: snow)
        let moved = field.particles[0].y - before[0].y
        XCTAssertGreaterThan(moved, 0)
        XCTAssertEqual(slower.particles[0].y - before[0].y, moved / 2, accuracy: 0.0001)

        for frame in 2...600 {
            field.advance(to: start + Double(frame) / 30, pace: 1, air: BookAir(rain: 1, storm: 1))
        }
        for particle in field.particles {
            XCTAssertTrue((-12...402).contains(particle.x) && (-12...560).contains(particle.y), "\(particle)")
        }
    }

    func testARestIsNotCaughtUpInOneFrame() {
        let field = BookAirField(), start = Date(timeIntervalSinceReferenceDate: 0)
        field.advance(to: start, pace: 1, air: BookAir(rain: 1))
        let before = field.particles[0]
        field.advance(to: start + 60, pace: 1, air: BookAir(rain: 1))
        XCTAssertEqual(field.particles[0].y - before.y, 9 + before.nearness * 9, accuracy: 0.0001)
    }

    func testTheSkyFillsBitByBit() {
        XCTAssertEqual(BookSky.lightning(storm: 0.5, at: 1), 0)
        var before = BookSky.lightning(storm: 0.5, at: 1)
        for step in 0...1000 {
            let share = Double(step) / 1000
            let now = BookSky.lightning(storm: 0.5 + share / 2, at: 1)
            XCTAssertLessThan(abs(now - before), 0.01)
            before = now
            for cloud in 0..<9 {
                XCTAssertLessThan(abs(BookSky.cloudStrength(cloud, at: share) - BookSky.cloudStrength(cloud, at: share + 0.001)), 0.01)
            }
        }
        XCTAssertEqual((0..<9).map { BookSky.cloudStrength($0, at: 0) }, [1, 1, 1, 1, 0, 0, 0, 0, 0])
        XCTAssertEqual((0..<9).map { BookSky.cloudStrength($0, at: 1) }, Array(repeating: 1, count: 9))
        XCTAssertEqual([1, 2, 3].map { BookAirField.presence($0, of: 2.25) }, [1, 0.25, 0])
    }

    // MARK: Pictures for review

    /// Writes `<name>.png` for every season and weather, only when `BOOK_RENDERS` names a folder
    /// (`TEST_RUNNER_BOOK_RENDERS=<folder>`). The hours are the prototype's, for side by side.
    func testRenderScenesForReview() async throws {
        guard let folder = ProcessInfo.processInfo.environment["BOOK_RENDERS"] else {
            throw XCTSkip("Set TEST_RUNNER_BOOK_RENDERS to write review renders")
        }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let windowScene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let suns: [BookLand: (Double, Double)] = [
            .winterBare: (7.3, 16.6), .winterSnow: (7.3, 16.6), .spring: (6.3, 19.5), .summer: (5.5, 20.4), .autumn: (7, 18.3),
        ]
        let clear = BookAir(cloud: 0.05), rain = BookAir(cloud: 0.95, rain: 0.75), snow = BookAir(cloud: 0.95, snow: 0.9)
        let storm = BookAir(cloud: 1, rain: 1, wind: 0.5, storm: 1), fog = BookAir(cloud: 0.5, fog: 1)
        let windy = BookAir(cloud: 0.3, wind: 1), overcast = BookAir(cloud: 0.85)
        var shots: [(String, BookScene, BookLand, Double, BookAir, Int)] = []
        for land in BookLand.allCases {
            let sunset = suns[land]!.1
            for (time, hour) in [("noon", 12), ("sunset", sunset), ("midnight", 0)] {
                shots.append(("\(land.rawValue)-\(time)", .wide, land, hour, clear, 29))
            }
        }
        shots += [
            ("rain-day", .wide, .spring, 14, rain, 29), ("rain-night", .wide, .winterBare, 22, rain, 29),
            ("snow-day", .wide, .winterSnow, 13, snow, 29), ("snow-night", .wide, .winterSnow, 21, snow, 29),
            ("fog-day", .wide, .autumn, 9, fog, 29), ("fog-night", .wide, .spring, 23, fog, 29),
            ("storm-day", .wide, .summer, 17, storm, 29), ("storm-night", .wide, .summer, 23, storm, 29),
            ("overcast-day", .wide, .autumn, 9, overcast, 29), ("windy-day", .wide, .autumn, 15, windy, 29),
            ("tree-year", .tree, .winterSnow, 21.6, clear, 365), ("tree-dawn", .tree, .spring, 6.3, clear, 29),
            ("door-night", .door, .winterSnow, 20, clear, 29), ("door-day", .door, .summer, 10, clear, 29),
            ("yard-night", .yard, .winterSnow, 21, clear, 29), ("partly-day", .wide, .summer, 14, BookAir(cloud: 0.4), 0),
        ]
        for (name, scene, land, hour, air, lanterns) in shots {
            let (sunrise, sunset) = suns[land]!
            // Held here so the land is in the first frame.
            let pictures = await BookArt.pictures(scene, land)
            XCTAssertNotNil(pictures, name)
            let window = UIWindow(windowScene: windowScene)
            window.frame = CGRect(origin: .zero, size: BookArt.size)
            let host = UIHostingController(rootView:
                BookWorldView(
                    scene: scene, land: land,
                    light: BookLight(at: date(hour), sunrise: date(sunrise), sunset: date(sunset), timeZone: utc),
                    air: air, lanterns: lanterns, isStirring: false
                ))
            host.safeAreaRegions = []
            window.rootViewController = host
            window.isHidden = false
            window.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try XCTUnwrap(image.pngData()).write(to: directory.appendingPathComponent("\(name).png"))
            window.isHidden = true
            window.rootViewController = nil
            withExtendedLifetime(pictures) {}
        }
    }

    // MARK: Helpers

    /// An hour of one invented day in UTC, such as 7.4.
    private func date(_ hour: Double) -> Date { Date(timeIntervalSince1970: 1_900_022_400 + hour * 3600) }

    private func light(at hour: Double, sunrise: Double = 7.3, sunset: Double = 16.6) -> BookLight {
        BookLight(at: date(hour), sunrise: date(sunrise), sunset: date(sunset), timeZone: utc)
    }
}
