import XCTest
@testable import HermesMobile

final class BookAdviceTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    /// 9 AM in Tokyo.
    private let now = ISO8601DateFormatter().date(from: "2030-02-01T09:00:00+09:00")!

    func testSnowSaysWhenItStarts() {
        // The system puts a narrow no-break space before PM.
        XCTAssertEqual(line([6: BookAir(snow: 0.6)]), "Snow from 3\u{202F}PM. Wear your boots.")
        XCTAssertEqual(line([0: BookAir(snow: 0.6)]), "Snow today. Wear your boots.")
    }

    func testRainMeansAnUmbrella() {
        XCTAssertEqual(line([4: BookAir(rain: 0.25)]), "Take an umbrella.")
    }

    func testWindMeansAJacket() {
        XCTAssertEqual(line([4: BookAir(wind: 0.7)]), "Take a jacket.")
        XCTAssertEqual(line([4: BookAir(wind: 0.4)]), "Clear all day.")
    }

    func testAStormComesFirst() {
        XCTAssertEqual(line([2: BookAir(snow: 1), 5: BookAir(storm: 0.8)]), "Storms today. Stay in if you can.")
    }

    func testTheOneThatMattersMost() {
        XCTAssertEqual(line([1: BookAir(rain: 1), 6: BookAir(snow: 1)]), "Snow from 3\u{202F}PM. Wear your boots.")
        XCTAssertEqual(line([1: BookAir(wind: 1), 6: BookAir(rain: 1)]), "Take an umbrella.")
        XCTAssertEqual(line([1: BookAir(wind: 1)], celsius: 35), "Take a jacket.")
    }

    func testHeatAndCold() {
        XCTAssertEqual(line([:], celsius: 32), "Very hot today. Drink water.")
        XCTAssertEqual(line([:], celsius: -10), "Very cold today. Wear your warm coat.")
    }

    func testAClearMildDay() {
        XCTAssertEqual(line([:]), "Clear all day.")
    }

    func testAGreyDryDayIsNotCalledClear() {
        XCTAssertEqual(line([3: BookAir(cloud: 0.9)]), "Dry all day.")
        XCTAssertEqual(line([3: BookAir(fog: 0.8)]), "Dry all day.")
    }

    func testOnlyTheHoursStillAheadTodayCount() {
        // Two hours ago, and 1 AM tomorrow.
        XCTAssertEqual(line([-2: BookAir(rain: 1), 16: BookAir(snow: 1)]), "Clear all day.")
    }

    func testNoHoursAheadSaysNothing() {
        let forecast = BookForecast(hours: [], sunrise: now, sunset: now, fetchedAt: now,
                                    timeZoneID: "Asia/Tokyo", snowOnGround: false)
        XCTAssertEqual(BookAdvice.line(for: forecast, now: now, locale: locale), "")
    }

    /// Hours from 3 before now to 30 after, clear and mild but for those named by their distance from now.
    private func line(_ airs: [Int: BookAir], celsius: Double = 10) -> String {
        let forecast = BookForecast(
            hours: (-3...30).map {
                BookHour(date: now + Double($0) * 3600, celsius: celsius, air: airs[$0] ?? BookAir())
            },
            sunrise: now, sunset: now, fetchedAt: now, timeZoneID: "Asia/Tokyo", snowOnGround: false
        )
        return BookAdvice.line(for: forecast, now: now + 600, locale: locale)
    }
}
