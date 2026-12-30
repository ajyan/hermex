#if DEBUG
import Foundation

/// A made-up day for looking at the book, from launch arguments (DEVELOPMENT.md § Launch arguments):
/// `--book-day <season>:<sky>` with `--book-now <hour>` and `--book-hour <hour>`. It asks for no location,
/// calls no weather service and saves nothing.
@MainActor
struct BookSample {
    let weather: BookWeatherModel
    let time: () -> Date
    /// An hour other than now to hold the page on.
    let startingHour: Double?

    static let launch = BookSample(arguments: ProcessInfo.processInfo.arguments)

    init?(arguments: [String]) {
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        guard let day = value("--book-day")?.split(separator: ":").map(String.init), day.count == 2,
              let season = Season(rawValue: day[0]) else { return nil }
        let sky = day[1]
        let hour = value("--book-now").flatMap(Double.init) ?? 7.4
        let calendar = Calendar(identifier: .gregorian)
        var date = DateComponents(year: 2030, hour: Int(hour), minute: Int((hour * 60).rounded()) % 60)
        (date.month, date.day) = season.date
        guard let now = calendar.date(from: date) else { return nil }

        let source = Source(season: season, sky: sky, now: now)
        time = { now }
        startingHour = value("--book-hour").flatMap(Double.init)
        let suite = "book-sample", defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        weather = BookWeatherModel(
            server: URL(filePath: "/sample"), forecaster: source, location: source, defaults: defaults, now: { now }
        )
    }

    private enum Season: String {
        case winter, spring, summer, autumn

        var date: (Int, Int) {
            switch self {
            case .winter: (1, 14)
            case .spring: (4, 14)
            case .summer: (7, 21)
            case .autumn: (10, 20)
            }
        }

        var sun: (rise: Double, set: Double) {
            switch self {
            case .winter: (7.3, 16.6)
            case .spring: (6.3, 19.6)
            case .summer: (5.6, 20.4)
            case .autumn: (7.1, 18.1)
            }
        }

        /// Hour, °F, then the sky. The same days as the approved pages.
        var day: [(hour: Double, fahrenheit: Double, air: BookAir)] {
            switch self {
            case .winter:
                [(0, 27, BookAir(cloud: 0.25)), (6, 29, BookAir(cloud: 0.25)), (10, 33, BookAir(cloud: 0.45)),
                 (14, 34, BookAir(cloud: 0.9)), (15, 32, BookAir(cloud: 1, snow: 0.5)),
                 (19, 30, BookAir(cloud: 1, snow: 1)), (23, 28, BookAir(cloud: 0.7, snow: 0.3))]
            case .spring:
                [(0, 46, BookAir(cloud: 0.4)), (6, 48, BookAir(cloud: 0.4, fog: 0.5)), (9, 54, BookAir(cloud: 0.15)),
                 (13, 63, BookAir(cloud: 0.4)), (15, 60, BookAir(cloud: 0.95, rain: 0.75)),
                 (17, 58, BookAir(cloud: 0.6)), (19, 57, BookAir(cloud: 0.25)), (23, 51, BookAir(cloud: 0.1))]
            case .summer:
                [(0, 70, BookAir()), (6, 71, BookAir(cloud: 0.1)), (12, 86, BookAir(cloud: 0.15)),
                 (16, 91, BookAir(cloud: 0.55)), (17, 82, BookAir(cloud: 1, rain: 0.95, wind: 0.5, storm: 1)),
                 (18, 78, BookAir(cloud: 0.7, rain: 0.2)), (20, 76, BookAir(cloud: 0.25)), (23, 73, BookAir())]
            case .autumn:
                [(0, 45, BookAir(cloud: 0.5)), (6, 46, BookAir(cloud: 0.6, fog: 0.9)),
                 (9, 51, BookAir(cloud: 0.4, fog: 0.3)), (13, 60, BookAir(cloud: 0.2, wind: 0.4)),
                 (16, 58, BookAir(cloud: 0.35, wind: 0.95)), (20, 52, BookAir(cloud: 0.2, wind: 0.4)),
                 (23, 48, BookAir(cloud: 0.1))]
            }
        }
    }

    private static func air(named sky: String) -> BookAir? {
        switch sky {
        case "clear": BookAir(cloud: 0.05)
        case "cloudy": BookAir(cloud: 0.85)
        case "rain": BookAir(cloud: 0.95, rain: 0.75)
        case "storm": BookAir(cloud: 1, rain: 1, wind: 0.5, storm: 1)
        case "snow": BookAir(cloud: 0.95, snow: 0.9)
        case "fog": BookAir(cloud: 0.5, fog: 1)
        case "windy": BookAir(cloud: 0.3, wind: 1)
        default: nil
        }
    }

    /// The place and the forecast at once. `ask` was never asked for the location, `none` was refused it, and
    /// `old` has a forecast from three hours ago.
    private final class Source: BookForecasting, PhoneLocating {
        let season: Season
        let sky: String
        let now: Date

        init(season: Season, sky: String, now: Date) {
            (self.season, self.sky, self.now) = (season, sky, now)
        }

        var permission: PhonePermission {
            switch sky {
            case "ask": .notAsked
            case "none": .denied
            default: .allowed
            }
        }

        func requestAccess() async throws {}

        func current() async throws -> PhonePlace {
            PhonePlace(name: nil, latitude: 40, longitude: -100, accuracyMeters: 100, timeZoneID: TimeZone.current.identifier)
        }

        func attribution() async throws -> BookAttribution { .appleWeather }

        func today(at place: PhonePlace) async throws -> BookForecast {
            let start = Calendar.current.startOfDay(for: now), day = season.day
            let air = BookSample.air(named: sky)
            let isWetWinter = season == .winter && (sky == "rain" || sky == "storm")
            return BookForecast(
                hours: (0..<36).compactMap { hour in
                    let clock = Double(hour % 24)
                    guard let after = day.firstIndex(where: { $0.hour > clock }) ?? Optional(day.count - 1) else { return nil }
                    let a = day[max(0, after - 1)], b = day[after]
                    let share = b.hour > a.hour ? min(1, (clock - a.hour) / (b.hour - a.hour)) : 0
                    let fahrenheit = a.fahrenheit + (b.fahrenheit - a.fahrenheit) * share
                    return BookHour(
                        date: start + Double(hour) * 3600,
                        celsius: ((isWetWinter ? max(38, fahrenheit) : fahrenheit) - 32) / 1.8,
                        air: air ?? (clock >= b.hour ? b : a).air
                    )
                },
                sunrise: start + season.sun.rise * 3600,
                sunset: start + season.sun.set * 3600,
                fetchedAt: sky == "old" ? now - 3 * 3600 : now,
                timeZoneID: TimeZone.current.identifier,
                snowOnGround: season == .winter && !isWetWinter
            )
        }
    }
}
#endif
