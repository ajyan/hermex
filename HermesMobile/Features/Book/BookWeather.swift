import CoreLocation
import Foundation
import Observation
import WeatherKit

/// One hour of the forecast. `date` is when it starts.
struct BookHour: Codable, Equatable {
    let date: Date
    let celsius: Double
    let air: BookAir
    /// What the hour brings down, whatever its condition calls it.
    var precipitationMM = 0.0

    /// The temperature in the reader's own unit, such as "32°F", or "32°" when `width` is narrow.
    func temperature(
        locale: Locale = .current, width: Measurement<UnitTemperature>.FormatStyle.UnitWidth = .abbreviated
    ) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(
            .measurement(width: width, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0)))
                .locale(locale)
        )
    }
}

/// The weather where the reader is: from earlier in their day to a day and a half ahead.
struct BookForecast: Codable, Equatable {
    let hours: [BookHour]
    let sunrise, sunset, fetchedAt: Date
    /// The place's time zone, for every hour and day shown.
    let timeZoneID: String
    let snowOnGround: Bool

    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    /// The hour that `date` falls in.
    func hour(covering date: Date) -> BookHour? {
        hours.last { $0.date <= date && date < $0.date + 3600 }
    }

    /// When this was fetched, on the place's clock, such as "3:00 PM", or "Fri 11:00 PM" from an earlier day.
    func fetchedTime(now: Date, locale: Locale = .current) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        if !isFetched(onTheDayOf: now) { style = style.weekday(.abbreviated) }
        style.timeZone = timeZone
        return fetchedAt.formatted(style.locale(locale))
    }

    /// Whether `date` is on the day this was fetched, where it was fetched.
    func isFetched(onTheDayOf date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(fetchedAt, inSameDayAs: date)
    }
}

extension BookForecast {
    /// One hour as the weather service gave it.
    struct Sample {
        let date: Date
        let celsius: Double
        let air: BookAir
        let snowfallCentimeters: Double
        var precipitationMM = 0.0
    }

    /// Snow is judged by this much of the past.
    static let past: TimeInterval = 48 * 3600
    static let ahead: TimeInterval = 36 * 3600

    /// `samples` run oldest first. `suns` has each day's sunrise and sunset.
    init(samples: [Sample], suns: [(sunrise: Date?, sunset: Date?)], now: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // The whole of the place's day, and some hours back when it has only just begun.
        let first = min(calendar.startOfDay(for: now), now - 6 * 3600)
        func today(_ times: [Date?], else hour: Int) -> Date {
            times.compactMap { $0 }.first { calendar.isDate($0, inSameDayAs: now) }
                // No sunrise or sunset near the poles for part of the year.
                ?? calendar.date(bySettingHour: hour, minute: 30, second: 0, of: now) ?? now
        }
        self.init(
            hours: samples.filter { $0.date >= first && $0.date <= now + Self.ahead }
                .map {
                    BookHour(date: $0.date, celsius: $0.celsius, air: $0.air, precipitationMM: $0.precipitationMM)
                },
            sunrise: today(suns.map(\.sunrise), else: 6),
            sunset: today(suns.map(\.sunset), else: 18),
            fetchedAt: now,
            timeZoneID: timeZone.identifier,
            snowOnGround: Self.snowLies(samples, now: now)
        )
    }

    /// Whether the latest centimetre of snow in the past two days has had fewer than 12 hours above 4 °C since.
    private static func snowLies(_ samples: [Sample], now: Date) -> Bool {
        var fallen = 0.0, warmHours = 0
        for sample in samples.reversed() where sample.date < now && sample.date >= now - past {
            fallen += sample.snowfallCentimeters
            if fallen >= 1 { return warmHours < 12 }
            if sample.celsius > 4 { warmHours += 1 }
        }
        return false
    }
}

extension BookAir {
    /// The sky for one hour. The condition says what is falling or blowing and the amounts how hard, but
    /// half a millimetre or more falls as rain or snow whatever the condition calls it.
    init(
        condition: WeatherCondition, cloudCover: Double, precipitationMM: Double, windKmh: Double,
        visibilityMeters: Double, celsius: Double = 10, snowfallCentimeters: Double = 0
    ) {
        var rain = 0.0, snow = 0.0, fog = 0.0, wind = 0.0, storm = 0.0
        switch condition {
        case .clear, .mostlyClear, .partlyCloudy, .mostlyCloudy, .cloudy, .hot, .frigid: break
        case .drizzle, .freezingDrizzle: rain = 0.25
        case .sunShowers: rain = 0.35
        case .rain, .freezingRain, .hail: rain = 0.6
        case .heavyRain: rain = 1
        case .isolatedThunderstorms: (rain, storm) = (0.5, 0.5)
        case .scatteredThunderstorms: (rain, storm) = (0.6, 0.6)
        case .thunderstorms: (rain, storm) = (0.7, 0.8)
        case .strongStorms: (rain, storm) = (0.9, 1)
        case .tropicalStorm: (rain, storm, wind) = (0.9, 0.9, 0.9)
        case .hurricane: (rain, storm, wind) = (1, 1, 1)
        case .sunFlurries: snow = 0.2
        case .flurries: snow = 0.25
        case .snow: snow = 0.6
        case .heavySnow: snow = 1
        case .blowingSnow: (snow, wind) = (0.5, 0.6)
        case .blizzard: (snow, wind) = (1, 0.8)
        case .sleet: (rain, snow) = (0.4, 0.3)
        case .wintryMix: (rain, snow) = (0.4, 0.4)
        case .foggy: fog = 0.8
        case .haze: fog = 0.35
        case .smoky: fog = 0.45
        case .blowingDust: (fog, wind) = (0.5, 0.6)
        case .breezy: wind = 0.4
        case .windy: wind = 0.7
        // A condition added later shows only what was measured.
        @unknown default: break
        }
        func clamped(_ value: Double) -> Double { min(1, max(0, value)) }
        if rain > 0 { rain = max(rain, precipitationMM / 8) }
        if snow > 0 { snow = max(snow, precipitationMM / 4) }
        if rain == 0, snow == 0, precipitationMM >= 0.5 {
            if celsius < 0 || snowfallCentimeters > 0 {
                snow = max(0.25, precipitationMM / 4)
            } else {
                rain = max(0.25, precipitationMM / 8)
            }
        }
        self.init(
            cloud: clamped(cloudCover),
            rain: clamped(rain),
            snow: clamped(snow),
            fog: clamped(max(fog, 1 - visibilityMeters / 10_000)),
            wind: clamped(max(wind, windKmh / 60)),
            storm: storm
        )
    }
}

/// Apple's weather credit, which must show wherever its weather does.
struct BookAttribution: Codable, Equatable {
    let serviceName: String
    /// The other data sources.
    let legalPageURL: URL
    /// The combined Apple Weather mark for a light ground, and for a dark one. Nil until WeatherKit has answered once.
    let lightMarkURL, darkMarkURL: URL?

    /// What to credit when WeatherKit has not said.
    static let appleWeather = BookAttribution(
        serviceName: "Apple Weather",
        legalPageURL: URL(string: "https://weatherkit.apple.com/legal-attribution.html")!,
        lightMarkURL: nil,
        darkMarkURL: nil
    )
}

@MainActor protocol BookForecasting {
    func today(at place: PhonePlace) async throws -> BookForecast
    func attribution() async throws -> BookAttribution
}

struct WeatherKitForecaster: BookForecasting {
    func today(at place: PhonePlace) async throws -> BookForecast {
        let now = Date()
        let timeZone = place.timeZoneID.flatMap { TimeZone(identifier: $0) } ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayStart = calendar.startOfDay(for: now)
        let (hourly, daily) = try await WeatherService.shared.weather(
            for: CLLocation(latitude: place.roundedLatitude, longitude: place.roundedLongitude),
            including: .hourly(startDate: now - BookForecast.past, endDate: now + BookForecast.ahead),
            .daily(startDate: dayStart, endDate: dayStart + 2 * 86_400)
        )
        let samples = hourly.map { hour in
            let celsius = hour.temperature.converted(to: .celsius).value
            let precipitation = hour.precipitationAmount.converted(to: .millimeters).value
            let snowfall = hour.snowfallAmount.converted(to: .centimeters).value
            return BookForecast.Sample(
                date: hour.date,
                celsius: celsius,
                air: BookAir(
                    condition: hour.condition,
                    cloudCover: hour.cloudCover,
                    precipitationMM: precipitation,
                    windKmh: hour.wind.speed.converted(to: .kilometersPerHour).value,
                    visibilityMeters: hour.visibility.converted(to: .meters).value,
                    celsius: celsius,
                    snowfallCentimeters: snowfall
                ),
                snowfallCentimeters: snowfall,
                precipitationMM: precipitation
            )
        }
        return BookForecast(
            samples: samples, suns: daily.map { ($0.sun.sunrise, $0.sun.sunset) }, now: now, timeZone: timeZone
        )
    }

    func attribution() async throws -> BookAttribution {
        let credit = try await WeatherService.shared.attribution
        return BookAttribution(
            serviceName: credit.serviceName,
            legalPageURL: credit.legalPageURL,
            lightMarkURL: credit.combinedMarkLightURL,
            darkMarkURL: credit.combinedMarkDarkURL
        )
    }
}

/// The weather for one server's book. The last forecast is kept, so the page has weather without a connection.
@MainActor @Observable
final class BookWeatherModel: Identifiable {
    enum State: Equatable {
        case none
        case live(BookForecast)
        /// Fetched over 2 hours ago or on an earlier day, or the latest try failed. The page says its
        /// time, `BookForecast.fetchedTime(now:locale:)`.
        case old(BookForecast)
    }

    private(set) var state = State.none
    /// Location was never asked for. The page offers one button, which calls `allowLocation()`.
    private(set) var needsPermission = false
    /// The first answer is in, whatever it is, or he has waited long enough for it. The scene shows once this is true.
    private(set) var isKnown = false {
        didSet { if isKnown { limit?.cancel() } }
    }
    private(set) var attribution = BookAttribution.appleWeather
    /// Which half of the earth the forecast is for, so its season is right. Northern until a place is known.
    private(set) var hemisphere = BookLand.Hemisphere.northern

    var outlook: BookOutlook {
        let forecast: BookForecast? = switch state {
        case .none: nil
        case .live(let forecast), .old(let forecast): forecast
        }
        return BookOutlook(isKnown: isKnown, forecast: forecast?.fetchedAt)
    }

    private let key: String
    private let forecaster: any BookForecasting
    private let location: any PhoneLocating
    private let defaults: UserDefaults
    private let now: () -> Date
    private let wait: (Duration) async throws -> Void
    private var lastRefresh: Task<Void, Never>?
    /// Two seconds from the first ask, however many pages ask.
    @ObservationIgnored private var limit: Task<Void, Never>?

    private struct Saved: Codable {
        let forecast: BookForecast
        let latitude, longitude: Double
        let attribution: BookAttribution

        func meters(to place: PhonePlace) -> Double {
            CLLocation(latitude: latitude, longitude: longitude)
                .distance(from: CLLocation(latitude: place.roundedLatitude, longitude: place.roundedLongitude))
        }
    }

    static func savedKey(for server: URL) -> String { "book.weather|\(server.absoluteString)" }

    /// Drops the server's saved forecast and the place it was for.
    static func forget(server: URL, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: savedKey(for: server))
    }

    /// What was kept is there from the start, so a page has it in its first frame.
    init(
        server: URL,
        forecaster: (any BookForecasting)? = nil,
        location: (any PhoneLocating)? = nil,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { Date() },
        wait: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.wait = wait
        key = Self.savedKey(for: server)
        self.forecaster = forecaster ?? WeatherKitForecaster()
        self.location = location ?? PhoneLocation()
        self.defaults = defaults
        self.now = now
        let permission = self.location.permission
        if permission != .allowed {
            needsPermission = permission == .notAsked
            isKnown = true
        } else if let kept = kept(saved()) {
            show(kept)
        }
    }

    private func saved() -> Saved? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } }
    private func kept(_ saved: Saved?) -> Saved? { saved.flatMap { isStillToday($0.forecast) ? $0 : nil } }

    /// Asks iOS for the location, then reads the weather.
    func allowLocation() async {
        // A refusal shows as `.denied` in `refresh()`.
        try? await location.requestAccess()
        await refresh()
    }

    /// Never shows a permission prompt. Fetches at most every 30 minutes, unless the place moved 5 km.
    /// A call made while another is running reads after it. A cancelled call changes and saves nothing.
    func refresh() async {
        if !isKnown, limit == nil {
            limit = Task { [weak self, wait] in
                guard (try? await wait(.seconds(2))) != nil else { return }
                self?.isKnown = true
            }
        }
        let previous = lastRefresh
        let task = Task {
            await previous?.value
            await read()
        }
        lastRefresh = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if !Task.isCancelled { isKnown = true }
    }

    private func read() async {
        guard !Task.isCancelled else { return }
        let permission = location.permission
        needsPermission = permission == .notAsked
        guard permission == .allowed else {
            state = .none
            return
        }

        let saved = saved(), kept = kept(saved)
        if let kept { show(kept) }
        var found: PhonePlace?
        do {
            var place = try await location.current()
            guard !Task.isCancelled else { return }
            found = place
            // Without a geocoder, the zone last used nearby beats the device's.
            if place.timeZoneID == nil, let saved, saved.meters(to: place) <= 50_000 {
                place.timeZoneID = saved.forecast.timeZoneID
            }
            if let kept, (0..<30 * 60).contains(age(of: kept.forecast)), kept.meters(to: place) <= 5_000 {
                return
            }
            let forecast = try await forecaster.today(at: place)
            let credit = (try? await forecaster.attribution()) ?? saved?.attribution ?? .appleWeather
            guard !Task.isCancelled else { return }
            let fresh = Saved(
                forecast: forecast, latitude: place.roundedLatitude, longitude: place.roundedLongitude,
                attribution: credit
            )
            if let data = try? JSONEncoder().encode(fresh) { defaults.set(data, forKey: key) }
            show(fresh)
        } catch {
            guard !Task.isCancelled else { return }
            // Another town's weather is worse than none.
            if let kept, found.map({ kept.meters(to: $0) <= 50_000 }) ?? true {
                state = .old(kept.forecast)
            } else {
                state = .none
            }
        }
    }

    private func show(_ saved: Saved) {
        attribution = saved.attribution
        hemisphere = saved.latitude < 0 ? .southern : .northern
        let age = age(of: saved.forecast)
        // A negative age means the clock moved back, so nothing says how old this is.
        let isFresh = age >= 0 && age <= 2 * 3600 && saved.forecast.isFetched(onTheDayOf: now())
        state = isFresh ? .live(saved.forecast) : .old(saved.forecast)
        isKnown = true
    }

    private func age(of forecast: BookForecast) -> TimeInterval {
        now().timeIntervalSince(forecast.fetchedAt)
    }

    /// Fetched today where it was fetched, or still covering this hour.
    private func isStillToday(_ forecast: BookForecast) -> Bool {
        forecast.isFetched(onTheDayOf: now()) || forecast.hour(covering: now()) != nil
    }
}
