import XCTest
@testable import HermesMobile

@MainActor
final class BookHoursTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let locale = Locale(identifier: "en_US")

    // MARK: Stops

    func testAMorningHasNowAndFiveHoursAhead() {
        XCTAssertEqual(day(now: 7.4).stops, [7.4, 10, 13, 16, 19, 22])
    }

    func testThereAreAlwaysSixHoursWithRoomBetweenThem() {
        for minute in 0..<(24 * 60) {
            let day = day(now: Double(minute) / 60)
            XCTAssertEqual(day.stops.count, 6, "minute \(minute)")
            XCTAssertTrue(day.stops.contains(day.nowHour))
            XCTAssertTrue(day.stops.allSatisfy(BookDay.path.contains), "minute \(minute)")
            for (a, b) in zip(day.stops, day.stops.dropFirst()) { XCTAssertGreaterThan(b - a, 2.49, "minute \(minute)") }
        }
    }

    func testTheStripAndTheSunShareOnePath() {
        for hour in stride(from: 6.0, through: 23, by: 0.5) {
            XCTAssertEqual(BookHoursStrip.hour(at: BookHoursStrip.x(of: hour)), hour, accuracy: 0.0001)
        }
        XCTAssertEqual(BookHoursStrip.hour(at: -50), 6)
        XCTAssertEqual(BookHoursStrip.hour(at: 900), 23)
    }

    func testTheClockRunsWithoutAJumpFromNowInTheNight() {
        for now in [2.0, 23.6] {
            let day = day(now: now)
            var last = day.date(at: 6)
            for hour in stride(from: 6.05, through: 23, by: 0.05) {
                let next = day.date(at: hour)
                XCTAssertGreaterThanOrEqual(next, last, "now \(now), hour \(hour)")
                XCTAssertLessThan(next.timeIntervalSince(last), 1500, "now \(now), hour \(hour)")
                last = next
            }
            XCTAssertEqual(day.date(at: day.nowHour), day.now)
        }
    }

    // MARK: Words

    func testAnHourIsSpokenWithItsWeather() {
        let day = day(now: 7.4, airs: [16: BookAir(cloud: 1, snow: 0.6)])
        XCTAssertEqual(day.spoken(at: 16), "4\u{202F}PM, snow, 32 degrees")
        XCTAssertEqual(day.reading(at: 16), "4\u{202F}PM: snow, 32°")
        XCTAssertEqual(day.spoken(at: day.nowHour), "Now, clear, 32 degrees")
        XCTAssertEqual(day.clock(at: 16.26), "4:15\u{202F}PM")
        XCTAssertEqual(day.reading(at: 15.95), "4\u{202F}PM: snow, 32°", "the weather is the hour's that is named")
    }

    func testNoForecastMeansNoWeatherAnywhere() {
        let day = BookDay(now: date(7.4), forecast: nil, phoneZone: tokyo, locale: locale)
        XCTAssertEqual(day.spoken(at: 16), "4\u{202F}PM")
        XCTAssertEqual(day.reading(at: 16), "4\u{202F}PM")
        for stop in day.stops {
            XCTAssertNil(day.temperature(at: stop))
            XCTAssertNil(day.mark(at: stop))
        }
        XCTAssertEqual(day.air(at: 16), BookAir())
        XCTAssertEqual(day.advice, "A winter morning.")
        XCTAssertEqual(day.light(at: 13), .typical(at: date(13), timeZone: tokyo))
    }

    func testHoursPastTheForecastHaveNoWeather() {
        let day = day(now: 7.4, lastHour: 12)
        XCTAssertNotNil(day.temperature(at: 10))
        XCTAssertNil(day.temperature(at: 16))
        XCTAssertEqual(day.spoken(at: 16), "4\u{202F}PM")
    }

    func testAStopShowsRainBesideItButNotRainThatIsOver() {
        let day = day(now: 14, airs: [12: BookAir(rain: 1), 17: BookAir(storm: 1)])
        XCTAssertEqual(day.stops, [8, 11, 14, 17, 20, 23])
        XCTAssertEqual(day.mark(at: 11), .rain)
        XCTAssertEqual(day.mark(at: 14), .clear)
        XCTAssertEqual(day.mark(at: 17), .storm)
        XCTAssertEqual(day.mark(at: 20), .clear)
    }

    func testAnHourKeepsItsSkyUntilTheNextIsNear() {
        let day = day(now: 7.4, airs: [16: BookAir(snow: 0.6)])
        XCTAssertEqual(day.air(at: 15.5).snow, 0)
        XCTAssertGreaterThan(day.air(at: 15.9).snow, 0)
        XCTAssertLessThan(day.air(at: 15.9).snow, 0.6)
        XCTAssertEqual(day.air(at: 16.1).snow, 0.6)

        let lateInTheHour = self.day(now: 15.95, airs: [16: BookAir(snow: 0.6)])
        XCTAssertEqual(lateInTheHour.air(at: lateInTheHour.nowHour).snow, 0, "now is drawn as it is named")
    }

    func testTheSouthHasItsOwnSeason() {
        XCTAssertEqual(BookDay(now: date(9), forecast: nil, hemisphere: .southern, phoneZone: tokyo).land, .summer)
        XCTAssertEqual(BookDay(now: date(9), forecast: nil, phoneZone: tokyo).land, .winterBare)
    }

    // MARK: The clock

    func testLettingGoReturnsToNowAfterTheWait() async {
        let gate = WaitGate()
        let clock = BookClock(wait: gate.wait)
        clock.slide(to: 16)
        XCTAssertEqual(clock.chosen, 16)
        XCTAssertTrue(clock.isAway)

        clock.release(reduceMotion: true)
        let waited = await gate.started()
        XCTAssertEqual(waited, .seconds(1.6))
        XCTAssertEqual(clock.chosen, 16, "it stays while he looks")

        gate.finish()
        await change(of: { clock.chosen })
        XCTAssertNil(clock.chosen)
    }

    func testTouchingAgainKeepsTheHour() async {
        let gate = WaitGate()
        let clock = BookClock(wait: gate.wait)
        clock.slide(to: 16)
        clock.release(reduceMotion: true)
        _ = await gate.started()
        clock.slide(to: 19)
        gate.finish()
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(clock.chosen, 19)
    }

    func testVoiceOverStepsThroughTheHoursAndStays() {
        let clock = BookClock(wait: { _ in XCTFail("a step must not go back by itself") })
        let day = day(now: 7.4)
        clock.step(1, on: day)
        XCTAssertEqual(clock.chosen, 10)
        clock.step(1, on: day)
        XCTAssertEqual(clock.chosen, 13)
        clock.step(-1, on: day)
        clock.step(-1, on: day)
        XCTAssertNil(clock.chosen, "the first stop is now")
        clock.step(-1, on: day)
        XCTAssertNil(clock.chosen)
    }

    func testAnHourStaysOnThePath() {
        let clock = BookClock()
        clock.slide(to: 2)
        XCTAssertEqual(clock.chosen, 6)
        clock.slide(to: 30)
        XCTAssertEqual(clock.chosen, 23)
        clock.reset()
        XCTAssertNil(clock.chosen)
        XCTAssertFalse(clock.isAway)
    }

    // MARK: Helpers

    /// February 1, 2030 in Tokyo.
    private func date(_ hour: Double) -> Date {
        ISO8601DateFormatter().date(from: "2030-02-01T00:00:00+09:00")! + hour * 3600
    }

    private func day(now: Double, airs: [Int: BookAir] = [:], lastHour: Int = 35) -> BookDay {
        BookDay(
            now: date(now),
            forecast: BookForecast(
                hours: (0...lastHour).map { BookHour(date: date(Double($0)), celsius: 0, air: airs[$0] ?? BookAir()) },
                sunrise: date(6.5), sunset: date(17), fetchedAt: date(now), timeZoneID: tokyo.identifier, snowOnGround: false
            ),
            phoneZone: .gmt, locale: locale
        )
    }

    /// Returns once an observed value changes.
    private func change(of value: @escaping () -> some Any) async {
        await withCheckedContinuation { continuation in
            withObservationTracking { _ = value() } onChange: { Task { @MainActor in continuation.resume() } }
        }
    }
}

/// Stands in for the 1.6 s: it says how long was asked for, and ends when the test says.
@MainActor
private final class WaitGate {
    private var asked: Duration?
    private var onAsk: CheckedContinuation<Duration, Never>?
    private var onFinish: CheckedContinuation<Void, Never>?

    func wait(_ duration: Duration) async throws {
        asked = duration
        onAsk?.resume(returning: duration)
        onAsk = nil
        await withCheckedContinuation { onFinish = $0 }
    }

    func started() async -> Duration {
        if let asked { return asked }
        return await withCheckedContinuation { onAsk = $0 }
    }

    func finish() {
        onFinish?.resume()
        onFinish = nil
    }
}
