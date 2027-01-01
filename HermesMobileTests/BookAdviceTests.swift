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
    }

    func testFogIsNamed() {
        XCTAssertTrue(line([3: BookAir(fog: 0.8)]).hasPrefix("Fog"), line([3: BookAir(fog: 0.8)]))
        XCTAssertTrue(line([3: BookAir(fog: 0.8)]).hasSuffix("Take it slow."))
    }

    func testOnlyTheHoursStillAheadTodayCount() {
        // Two hours ago, and 1 AM tomorrow.
        XCTAssertEqual(line([-2: BookAir(rain: 1), 16: BookAir(snow: 1)]), "Dry for the rest of the day.")
        XCTAssertEqual(line([16: BookAir(snow: 1)]), "Clear all day.")
    }

    func testAllDayCountsTheHoursAlreadyPast() {
        XCTAssertEqual(line([-2: BookAir(cloud: 0.9)]), "Dry all day.")
        XCTAssertEqual(line([-3: BookAir(snow: 0.5)]), "Dry for the rest of the day.")
        XCTAssertEqual(line([:], wet: [-2: 0.1]), "Dry for the rest of the day.")
    }

    func testALittlePrecipitationIsNeverCalledDry() {
        XCTAssertEqual(line([:], wet: [3: 0.1]), "Maybe a few drops today.")
        XCTAssertEqual(line([:], celsius: -1, wet: [3: 0.4]), "Maybe a few flakes today.")
        XCTAssertEqual(line([:], wet: [3: 0.09]), "Clear all day.")
    }

    func testAForecastThatStopsBeforeMidnightPromisesOnlyForNow() {
        // From 9 AM: 14 more hours reach 11 PM, whose hour ends at midnight.
        XCTAssertEqual(line([:], through: 14), "Clear all day.")
        XCTAssertEqual(line([:], through: 13), "Clear for now.")
        XCTAssertEqual(line([3: BookAir(cloud: 0.9)], through: 13), "Dry for now.")
        XCTAssertEqual(line([-2: BookAir(rain: 1)], through: 13), "Dry for now.")
        XCTAssertEqual(line([:], missing: 8), "Clear for now.")
        XCTAssertEqual(line([4: BookAir(rain: 1)], through: 5), "Take an umbrella.")
    }

    func testAnEveningIsNotAllDay() {
        // 12 hours on from 9 AM is 9 PM.
        XCTAssertEqual(line([:], hoursOn: 12), "Clear tonight.")
        XCTAssertEqual(line([14: BookAir(cloud: 0.9)], hoursOn: 12), "Dry tonight.")
        XCTAssertEqual(line([:], through: 13, hoursOn: 12), "Clear for now.")
    }

    func testSleetIsNotCalledSnow() {
        let sleet = BookAir(rain: 0.4, snow: 0.3)
        XCTAssertEqual(line([6: sleet]), "Sleet from 3\u{202F}PM. Watch your step.")
        XCTAssertEqual(line([0: sleet]), "Sleet today. Watch your step.")
    }

    func testNoHoursAheadSaysNothing() {
        let forecast = BookForecast(hours: [], sunrise: now, sunset: now, fetchedAt: now,
                                    timeZoneID: "Asia/Tokyo", snowOnGround: false)
        XCTAssertEqual(BookAdvice.line(for: forecast, now: now, locale: locale), "")
    }

    /// Hours from 3 before now to `through` after, but `missing`, clear and mild but for those named by their distance from now.
    private func line(_ airs: [Int: BookAir], celsius: Double = 10, wet: [Int: Double] = [:],
                      through last: Int = 30, missing: Int? = nil, hoursOn: Int = 0) -> String {
        let forecast = BookForecast(
            hours: (-3...last).filter { $0 != missing }.map {
                BookHour(date: now + Double($0) * 3600, celsius: celsius, air: airs[$0] ?? BookAir(),
                         precipitationMM: wet[$0] ?? 0)
            },
            sunrise: now, sunset: now, fetchedAt: now, timeZoneID: "Asia/Tokyo", snowOnGround: false
        )
        return BookAdvice.line(for: forecast, now: now + 600 + Double(hoursOn) * 3600, locale: locale)
    }
}
