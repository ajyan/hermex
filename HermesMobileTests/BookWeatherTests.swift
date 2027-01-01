import WeatherKit
import XCTest
@testable import HermesMobile

@MainActor
final class BookWeatherTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""
    private let server = URL(string: "https://one.example.test")!
    private let forecaster = FakeForecaster()
    private let location = FakeBookLocation()
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private var clock = Date(timeIntervalSince1970: 0)

    override func setUp() {
        super.setUp()
        suite = "BookWeatherTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        clock = date("2030-02-01T12:00:00+09:00")
        forecaster.now = { [unowned self] in clock }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    // MARK: Location

    func testNoLocationMeansNoTemperature() async {
        location.failure = PhoneAccessError("no fix")
        let model = model()
        await model.refresh()
        XCTAssertEqual(model.state, .none)
        XCTAssertFalse(model.needsPermission)
        XCTAssertEqual(forecaster.places.count, 0)
    }

    func testPermissionNeverAskedShowsNoPrompt() async {
        location.permission = .notAsked
        let model = model()
        await model.refresh()
        XCTAssertEqual(model.state, .none)
        XCTAssertTrue(model.needsPermission)
        XCTAssertEqual(location.asks, 0)
        XCTAssertEqual(location.readings, 0)
    }

    func testAllowingLocationAsksOnceAndFetches() async {
        location.permission = .notAsked
        let model = model()
        await model.allowLocation()
        XCTAssertEqual(location.asks, 1)
        XCTAssertFalse(model.needsPermission)
        XCTAssertEqual(model.state, .live(forecaster.forecast(clock)))
    }

    func testDeniedLocationIsNoneWithoutNagging() async {
        await model().refresh()
        location.permission = .denied
        let model = model()
        await model.refresh()
        XCTAssertEqual(model.state, .none)
        XCTAssertFalse(model.needsPermission)
        XCTAssertEqual(location.asks, 0)
    }

    // MARK: Saved forecasts

    func testOldForecastSaysItsTime() async {
        let fetched = clock
        await model().refresh()
        clock += 3 * 3600
        forecaster.failure = PhoneAccessError("offline")
        let model = model()
        await model.refresh()
        guard case .old(let forecast) = model.state else { return XCTFail("\(model.state)") }
        XCTAssertEqual(forecast.fetchedAt, fetched)
    }

    func testAnyFailureShowsTheSavedForecastAsOld() async {
        await model().refresh()
        clock += 3600
        location.failure = PhoneAccessError("no fix")
        let model = model()
        await model.refresh()
        guard case .old = model.state else { return XCTFail("\(model.state)") }
    }

    func testFailureWithNothingSavedIsNone() async {
        forecaster.failure = PhoneAccessError("not entitled")
        let model = model()
        await model.refresh()
        XCTAssertEqual(model.state, .none)
    }

    func testYesterdaysForecastCountsOnlyWhileItCoversNow() async {
        clock = date("2030-02-01T23:00:00+09:00")
        await model().refresh()
        forecaster.failure = PhoneAccessError("offline")

        clock = date("2030-02-02T02:00:00+09:00")
        let covering = model()
        await covering.refresh()
        guard case .old = covering.state else { return XCTFail("\(covering.state)") }

        clock = date("2030-02-03T12:00:00+09:00")
        let stale = model()
        await stale.refresh()
        XCTAssertEqual(stale.state, .none)
    }

    func testForecastIsKeptPerServer() async {
        await model().refresh()
        forecaster.failure = PhoneAccessError("offline")

        let other = model(URL(string: "https://two.example.test")!)
        await other.refresh()
        XCTAssertEqual(other.state, .none)

        let same = model()
        await same.refresh()
        XCTAssertNotEqual(same.state, .none)
    }

    // MARK: Refetching

    func testNoSecondFetchWithinHalfAnHour() async {
        let model = model()
        await model.refresh()
        clock += 29 * 60
        location.latitude += 0.02 // about 2 km
        await model.refresh()
        XCTAssertEqual(forecaster.places.count, 1)
        guard case .live = model.state else { return XCTFail("\(model.state)") }

        clock += 2 * 60
        await model.refresh()
        XCTAssertEqual(forecaster.places.count, 2)
    }

    func testMovingFiveKilometresFetchesAgain() async {
        let model = model()
        await model.refresh()
        location.latitude += 0.06 // about 6.7 km
        await model.refresh()
        XCTAssertEqual(forecaster.places.count, 2)
    }

    // MARK: Credit

    func testCreditIsKeptWithTheForecast() async {
        let model = model()
        await model.refresh()
        XCTAssertEqual(model.attribution, forecaster.credit)

        forecaster.failure = PhoneAccessError("offline")
        XCTAssertEqual(self.model().attribution, forecaster.credit, "it came with what was kept")
        let offline = self.model()
        await offline.refresh()
        XCTAssertEqual(offline.attribution, forecaster.credit)
    }

    // MARK: Building a forecast

    func testHoursUseThePlacesTimeZone() throws {
        // 1 AM on 2 Feb in Tokyo is still 1 Feb in UTC and in the Americas.
        let now = date("2030-02-02T01:00:00+09:00")
        let samples = (-60...60).map { sample(now + Double($0) * 3600) }
        let suns = ["2030-02-01", "2030-02-02"].map {
            (sunrise: date("\($0)T06:40:00+09:00") as Date?, sunset: date("\($0)T17:10:00+09:00") as Date?)
        }
        let forecast = BookForecast(samples: samples, suns: suns, now: now, timeZone: tokyo)
        XCTAssertEqual(forecast.timeZoneID, "Asia/Tokyo")
        XCTAssertEqual(forecast.sunrise, date("2030-02-02T06:40:00+09:00"))
        XCTAssertEqual(forecast.sunset, date("2030-02-02T17:10:00+09:00"))
        // Six hours back, because the place's day began only an hour ago, and a day and a half ahead.
        XCTAssertEqual(forecast.hours.first?.date, now - 6 * 3600)
        XCTAssertEqual(forecast.hours.last?.date, now + 36 * 3600)

        let noon = date("2030-02-02T12:00:00+09:00")
        let later = BookForecast(samples: (-60...60).map { sample(noon + Double($0) * 3600) }, suns: suns, now: noon, timeZone: tokyo)
        XCTAssertEqual(later.hours.first?.date, date("2030-02-02T00:00:00+09:00"))
    }

    func testMissingSunTimesFallBackToTypicalOnes() {
        let forecast = BookForecast(samples: [], suns: [(nil, nil)], now: clock, timeZone: tokyo)
        XCTAssertEqual(forecast.sunrise, date("2030-02-01T06:30:00+09:00"))
        XCTAssertEqual(forecast.sunset, date("2030-02-01T18:30:00+09:00"))
    }

    func testSnowMelts() {
        func onGround(snow: Double, hoursAgo: Int, warmSince: Int, later: Double = 0) -> Bool {
            let samples = (1...60).reversed().map { ago in
                sample(clock - Double(ago) * 3600,
                       celsius: ago < hoursAgo && ago <= warmSince ? 5 : 4,
                       snow: ago == hoursAgo ? snow : ago == 1 ? later : 0)
            }
            return BookForecast(samples: samples, suns: [], now: clock, timeZone: tokyo).snowOnGround
        }
        XCTAssertTrue(onGround(snow: 1, hoursAgo: 30, warmSince: 11))
        XCTAssertFalse(onGround(snow: 1, hoursAgo: 30, warmSince: 12))
        XCTAssertFalse(onGround(snow: 0.9, hoursAgo: 30, warmSince: 0))
        XCTAssertFalse(onGround(snow: 5, hoursAgo: 49, warmSince: 0))
        // A dusting after the thaw does not bring the old snow back.
        XCTAssertFalse(onGround(snow: 5, hoursAgo: 30, warmSince: 29, later: 0.1))
        // Snow still to come is not on the ground.
        let ahead = [sample(clock + 3600, snow: 9)]
        XCTAssertFalse(BookForecast(samples: ahead, suns: [], now: clock, timeZone: tokyo).snowOnGround)
    }

    func testCoordinatesAreRounded() {
        let place = PhonePlace(name: nil, latitude: 35.123456, longitude: -139.987654, accuracyMeters: 5)
        XCTAssertEqual(place.roundedLatitude, 35.123)
        XCTAssertEqual(place.roundedLongitude, -139.988)
    }

    func testTemperatureFollowsTheLocale() {
        let hour = BookHour(date: clock, celsius: 0, air: BookAir())
        XCTAssertEqual(hour.temperature(locale: Locale(identifier: "en_US")), "32°F")
        // French puts a space before the unit.
        XCTAssertEqual(hour.temperature(locale: Locale(identifier: "fr_FR")).filter { !$0.isWhitespace }, "0°C")
    }

    // MARK: Air

    func testEveryConditionMapsIntoRange() {
        for condition in WeatherCondition.allCases {
            let air = BookAir(condition: condition, cloudCover: 1.4, precipitationMM: 40, windKmh: 200, visibilityMeters: 0)
            for value in [air.cloud, air.rain, air.snow, air.fog, air.wind, air.storm] {
                XCTAssertTrue((0...1).contains(value), "\(condition)")
            }
        }
    }

    func testConditionsBringTheirWeather() {
        func air(_ condition: WeatherCondition) -> BookAir {
            BookAir(condition: condition, cloudCover: 0, precipitationMM: 0, windKmh: 0, visibilityMeters: 20_000)
        }
        let rain: Set<WeatherCondition> = [
            .drizzle, .freezingDrizzle, .freezingRain, .hail, .heavyRain, .hurricane, .isolatedThunderstorms, .rain,
            .scatteredThunderstorms, .sleet, .strongStorms, .sunShowers, .thunderstorms, .tropicalStorm, .wintryMix
        ]
        let snow: Set<WeatherCondition> = [
            .blizzard, .blowingSnow, .flurries, .heavySnow, .sleet, .snow, .sunFlurries, .wintryMix
        ]
        let storm: Set<WeatherCondition> = [
            .hurricane, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms, .thunderstorms, .tropicalStorm
        ]
        let fog: Set<WeatherCondition> = [.blowingDust, .foggy, .haze, .smoky]
        let wind: Set<WeatherCondition> = [
            .blizzard, .blowingDust, .blowingSnow, .breezy, .hurricane, .tropicalStorm, .windy
        ]
        for condition in WeatherCondition.allCases {
            XCTAssertEqual(air(condition).rain > 0, rain.contains(condition), "\(condition) rain")
            XCTAssertEqual(air(condition).snow > 0, snow.contains(condition), "\(condition) snow")
            XCTAssertEqual(air(condition).storm > 0, storm.contains(condition), "\(condition) storm")
            XCTAssertEqual(air(condition).fog > 0, fog.contains(condition), "\(condition) fog")
            XCTAssertEqual(air(condition).wind > 0, wind.contains(condition), "\(condition) wind")
        }
    }

    func testMeasurementsShapeTheAir() {
        let air = BookAir(condition: .rain, cloudCover: 0.4, precipitationMM: 8, windKmh: 30, visibilityMeters: 5_000)
        XCTAssertEqual(air, BookAir(cloud: 0.4, rain: 1, snow: 0, fog: 0.5, wind: 0.5, storm: 0))
    }

    func testHalfAMillimetreFallsWhateverTheConditionSays() {
        func air(_ mm: Double, celsius: Double = 5, snowfall: Double = 0) -> BookAir {
            BookAir(condition: .cloudy, cloudCover: 1, precipitationMM: mm, windKmh: 0, visibilityMeters: 20_000,
                    celsius: celsius, snowfallCentimeters: snowfall)
        }
        XCTAssertEqual(air(0.4), BookAir(cloud: 1))
        XCTAssertEqual(air(0.5), BookAir(cloud: 1, rain: 0.25))
        XCTAssertEqual(air(0.5, celsius: -1), BookAir(cloud: 1, snow: 0.25))
        XCTAssertEqual(air(0.5, snowfall: 0.3), BookAir(cloud: 1, snow: 0.25))
    }

    func testHoursKeepTheirPrecipitation() {
        let wet = BookForecast.Sample(date: clock, celsius: 3, air: BookAir(), snowfallCentimeters: 0, precipitationMM: 0.2)
        let forecast = BookForecast(samples: [wet], suns: [], now: clock, timeZone: tokyo)
        XCTAssertEqual(forecast.hours.map(\.precipitationMM), [0.2])
    }

    // MARK: Staleness

    func testAnEarlierDaysForecastIsNeverLive() async {
        clock = date("2030-02-01T23:50:00+09:00")
        let model = model()
        await model.refresh()
        clock += 20 * 60
        await model.refresh()
        XCTAssertEqual(forecaster.places.count, 1)
        guard case .old(let forecast) = model.state else { return XCTFail("\(model.state)") }
        let text = forecast.fetchedTime(now: clock, locale: Locale(identifier: "en_US"))
        XCTAssertTrue(text.contains("Fri") && text.contains("11:50"), text)
    }

    func testTodaysFetchTimeHasNoWeekday() {
        let forecast = forecaster.forecast(date("2030-02-01T15:00:00+09:00"))
        let text = forecast.fetchedTime(now: date("2030-02-01T18:00:00+09:00"), locale: Locale(identifier: "en_US"))
        XCTAssertEqual(text, "3:00\u{202F}PM")
    }

    func testAClockMovedBackMakesTheForecastStale() async {
        await model().refresh()
        clock -= 600
        forecaster.failure = PhoneAccessError("offline")
        let offline = model()
        await offline.refresh()
        guard case .old = offline.state else { return XCTFail("\(offline.state)") }

        forecaster.failure = nil
        await offline.refresh()
        XCTAssertEqual(forecaster.places.count, 2, "a forecast from the future is not a recent one")
    }

    func testAFarAwayForecastIsDroppedWhenTheFetchFails() async {
        await model().refresh()
        forecaster.failure = PhoneAccessError("offline")
        location.latitude += 0.4 // about 44 km
        let near = model()
        clock += 3600
        await near.refresh()
        guard case .old = near.state else { return XCTFail("\(near.state)") }

        location.latitude += 0.1 // about 56 km
        let far = model()
        await far.refresh()
        XCTAssertEqual(far.state, .none)
    }

    func testAMissingTimeZoneUsesTheSavedOneNearby() async {
        await model().refresh()
        clock += 3600
        location.latitude += 0.4
        await model().refresh()
        XCTAssertEqual(forecaster.places.last?.timeZoneID, "Asia/Tokyo")

        clock += 3600
        location.latitude += 1
        await model().refresh()
        XCTAssertNil(forecaster.places.last?.timeZoneID, "too far: the forecaster takes the device's")
    }

    // MARK: Cancellation

    func testACancelledRefreshIsNotAFailure() async {
        let model = model()
        await model.refresh()
        let before = model.state
        clock += 3600
        let first = await heldRefresh(model)
        first.cancel()
        location.failure = CancellationError()
        location.release()
        await first.value
        XCTAssertEqual(model.state, before)
    }

    func testACancelledRefreshSavesNothing() async {
        let model = model()
        let first = await heldRefresh(model)
        first.cancel()
        location.release()
        await first.value
        XCTAssertEqual(model.state, .none)
        XCTAssertNil(defaults.data(forKey: BookWeatherModel.savedKey(for: server)))
    }

    func testACallerDuringACancelledRefreshStillGetsAResult() async {
        let model = model()
        let first = await heldRefresh(model)
        first.cancel()
        let second = await startedRefresh(model)
        location.release()
        await second.value
        XCTAssertEqual(model.state, .live(forecaster.forecast(clock)))
        XCTAssertEqual(forecaster.places.count, 1)
    }

    func testACallerDuringARunningRefreshWaitsForIt() async {
        let model = model()
        let first = await heldRefresh(model)
        let second = await startedRefresh(model)
        location.release()
        await second.value
        XCTAssertEqual(model.state, .live(forecaster.forecast(clock)))
        XCTAssertEqual(forecaster.places.count, 1)
        await first.value
    }

    // MARK: Helpers

    /// A refresh stopped while it waits for the location, until `location.release()`.
    private func heldRefresh(_ model: BookWeatherModel) async -> Task<Void, Never> {
        let held = expectation(description: "waiting for the location")
        location.onHold = { held.fulfill() }
        let task = Task { await model.refresh() }
        await fulfillment(of: [held], timeout: 5)
        return task
    }

    // MARK: When the scene may show

    func testTheSceneWaitsForTheFirstAnswerWhateverItIs() async {
        let answered = model()
        XCTAssertEqual(answered.outlook, BookOutlook(isKnown: false, forecast: nil))
        await answered.refresh()
        XCTAssertEqual(answered.outlook, BookOutlook(isKnown: true, forecast: clock))
        defaults.removeObject(forKey: BookWeatherModel.savedKey(for: server))
        forecaster.failure = URLError(.notConnectedToInternet)
        let failed = model()
        await failed.refresh()
        XCTAssertEqual(failed.outlook, BookOutlook(isKnown: true, forecast: nil))
    }

    func testWhatWasKeptIsThereFromTheFirstFrame() async {
        let first = model()
        await first.refresh()
        let next = model()
        XCTAssertEqual(next.state, first.state)
        XCTAssertEqual(next.outlook, first.outlook)
        XCTAssertEqual(next.attribution, first.attribution)
        XCTAssertEqual(model(URL(string: "https://another.test")!).state, .none)

        clock += 3 * 3600
        guard case .old = model().state else { return XCTFail("not as if it were new") }
        clock += 3 * 86400
        XCTAssertEqual(model().outlook, BookOutlook(isKnown: false, forecast: nil), "another day's")
    }

    func testWhatWasKeptStaysHiddenOnceLocationIsOff() async {
        await model().refresh()
        location.permission = .denied
        XCTAssertEqual(model().state, .none)
        XCTAssertTrue(model().isKnown, "there is nothing to wait for")
        XCTAssertFalse(model().needsPermission)
        location.permission = .notAsked
        XCTAssertTrue(model().needsPermission)
    }

    func testTurningPagesDoesNotStartTheWaitAgain() async {
        var waits = 0, finish: CheckedContinuation<Void, Never>?
        let waiting = expectation(description: "waiting")
        let model = BookWeatherModel(
            server: server, forecaster: forecaster, location: location, defaults: defaults, now: { [unowned self] in clock },
            wait: { _ in
                waits += 1
                await withCheckedContinuation { finish = $0; waiting.fulfill() }
                try Task.checkCancellation()
            }
        )
        let first = await heldRefresh(model)
        await fulfillment(of: [waiting], timeout: 5)
        first.cancel()
        let second = await startedRefresh(model)
        XCTAssertEqual(waits, 1)
        let known = expectation(description: "known")
        withObservationTracking { _ = model.isKnown } onChange: { known.fulfill() }
        finish?.resume()
        await fulfillment(of: [known], timeout: 5)
        location.release()
        await first.value
        await second.value
    }

    func testTheSceneDoesNotWaitForeverForTheWeather() async {
        let waited = expectation(description: "waited")
        let model = BookWeatherModel(
            server: server, forecaster: SlowForecaster(), location: location, defaults: defaults, now: { [unowned self] in clock },
            wait: { _ in waited.fulfill() }
        )
        let refresh = Task { await model.refresh() }
        await fulfillment(of: [waited], timeout: 5)
        for _ in 0..<20 where !model.isKnown { await Task.yield() }
        XCTAssertEqual(model.outlook, BookOutlook(isKnown: true, forecast: nil))
        refresh.cancel()
        await refresh.value
    }

    /// A refresh that has been called, though not necessarily finished.
    private func startedRefresh(_ model: BookWeatherModel) async -> Task<Void, Never> {
        let started = expectation(description: "called")
        let task = Task {
            started.fulfill()
            await model.refresh()
        }
        await fulfillment(of: [started], timeout: 5)
        return task
    }

    private func model(_ server: URL? = nil) -> BookWeatherModel {
        BookWeatherModel(
            server: server ?? self.server, forecaster: forecaster, location: location,
            defaults: defaults, now: { [unowned self] in clock }, wait: { _ in throw CancellationError() }
        )
    }

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private func sample(_ date: Date, celsius: Double = 0, snow: Double = 0) -> BookForecast.Sample {
        BookForecast.Sample(date: date, celsius: celsius, air: BookAir(), snowfallCentimeters: snow)
    }
}

@MainActor
private final class FakeForecaster: BookForecasting {
    var failure: (any Error)?
    var places: [PhonePlace] = []
    var now: () -> Date = { Date(timeIntervalSince1970: 0) }
    let credit = BookAttribution(
        serviceName: "Weather", legalPageURL: URL(string: "https://legal.example.test")!,
        lightMarkURL: URL(string: "https://light.example.test"), darkMarkURL: URL(string: "https://dark.example.test")
    )

    func forecast(_ fetched: Date) -> BookForecast {
        BookForecast(
            hours: (-6...36).map { BookHour(date: fetched + Double($0) * 3600, celsius: 3, air: BookAir()) },
            sunrise: fetched - 5 * 3600, sunset: fetched + 5 * 3600, fetchedAt: fetched,
            timeZoneID: "Asia/Tokyo", snowOnGround: false
        )
    }

    func today(at place: PhonePlace) async throws -> BookForecast {
        if let failure { throw failure }
        places.append(place)
        return forecast(now())
    }

    func attribution() async throws -> BookAttribution {
        if let failure { throw failure }
        return credit
    }
}

@MainActor
private final class FakeBookLocation: PhoneLocating {
    var permission = PhonePermission.allowed
    var failure: (any Error)?
    var latitude = 35.0
    var asks = 0
    var readings = 0

    /// When set, the next reading waits for `release()`.
    var onHold: (() -> Void)?
    private var held: CheckedContinuation<Void, Never>?

    func release() {
        held?.resume()
        held = nil
    }

    func requestAccess() async throws {
        asks += 1
        permission = .allowed
    }

    func current() async throws -> PhonePlace {
        readings += 1
        if let onHold {
            self.onHold = nil
            await withCheckedContinuation {
                held = $0
                onHold()
            }
        }
        if let failure { throw failure }
        return PhonePlace(name: nil, latitude: latitude, longitude: 139, accuracyMeters: 50)
    }
}

private struct SlowForecaster: BookForecasting {
    func today(at place: PhonePlace) async throws -> BookForecast {
        try await Task.sleep(for: .seconds(60))
        throw CancellationError()
    }
    func attribution() async throws -> BookAttribution { throw CancellationError() }
}
