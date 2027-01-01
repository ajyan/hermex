import Foundation
import Observation
import SwiftUI

/// What an hour's weather is called and drawn as, mildest first.
enum BookSkyKind: Int, Comparable {
    case clear, someCloud, cloudy, windy, fog, rain, snow, storm

    init(_ air: BookAir) {
        self = if air.storm > 0.4 { .storm }
        else if air.snow > 0.1 { .snow }
        else if air.rain > 0.1 { .rain }
        else if air.fog > 0.35 { .fog }
        else if air.wind >= 0.6 { .windy }
        else if air.cloud > 0.65 { .cloudy }
        else if air.cloud > 0.28 { .someCloud }
        else { .clear }
    }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var words: String {
        switch self {
        case .clear: "clear"
        case .someCloud: "some cloud"
        case .cloudy: "cloudy"
        case .windy: "windy"
        case .fog: "fog"
        case .rain: "rain"
        case .snow: "snow"
        case .storm: "thunderstorm"
        }
    }
}

private extension BookSkyKind {
    /// As the start of a picture's sentence.
    var scene: String {
        switch self {
        case .clear: "A clear sky"
        case .someCloud: "Some cloud"
        case .cloudy: "A cloudy sky"
        case .windy: "Wind"
        case .fog: "Fog"
        case .rain: "Rain"
        case .snow: "Snow"
        case .storm: "A thunderstorm"
        }
    }
}

/// The day the opening page shows: the light, the weather and the words for each of its hours.
///
/// Hours run along the sun's path from 6 to 23 (`BookLight.sunPosition`). An hour here is a place on that path.
/// Earlier or later than its ends, now stands at the nearer end.
struct BookDay: Equatable {
    let now: Date
    /// Nil shows the season and the time of day alone.
    let forecast: BookForecast?
    var hemisphere = BookLand.Hemisphere.northern
    /// The phone's own zone, for when there is no forecast to say the place's.
    var phoneZone = TimeZone.current
    var locale = Locale.current

    static let path = 6.0...23.0

    var timeZone: TimeZone { forecast?.timeZone ?? phoneZone }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private var clockNow: Double {
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        return Double(clock.hour ?? 0) + Double(clock.minute ?? 0) / 60
    }

    /// Where now stands on the path.
    var nowHour: Double { min(Self.path.upperBound, max(Self.path.lowerBound, clockNow)) }

    func isNow(_ hour: Double) -> Bool { abs(hour - nowHour) < 0.13 }

    var land: BookLand {
        BookLand.for(date: now, hemisphere: hemisphere, snowOnGround: forecast?.snowOnGround ?? false, calendar: calendar)
    }

    // MARK: Hours

    /// Six hours: now, and whole hours three apart around it, far enough from now to stand beside it.
    /// Hours still ahead are kept before hours already past.
    var stops: [Double] {
        let now = nowHour
        let past = stride(from: (now - 2.5).rounded(.down), through: Self.path.lowerBound, by: -3)
        let ahead = Array(stride(from: (now + 2.5).rounded(.up), through: Self.path.upperBound, by: 3).prefix(5))
        return past.prefix(5 - ahead.count).reversed() + [now] + ahead
    }

    /// The moment an hour on the path stands for.
    func date(at hour: Double) -> Date {
        if hour == nowHour { return now }
        // Before 6 and after 11 PM, now is off the end of the path, so the clock runs faster on the way back to it.
        var clock = hour
        if clockNow < Self.path.lowerBound, hour < 8 {
            clock = clockNow + (8 - clockNow) * (hour - 6) / 2
        } else if clockNow > Self.path.upperBound, hour > 21 {
            clock = 21 + (clockNow - 21) * (hour - 21) / 2
        }
        let minutes = Int((clock * 60).rounded())
        return calendar.date(bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: now) ?? now
    }

    /// To the quarter hour, as the words give it.
    private func spokenDate(at hour: Double) -> Date {
        isNow(hour) ? now : date(at: (hour * 4).rounded() / 4)
    }

    func light(at hour: Double) -> BookLight {
        let date = date(at: hour)
        guard let forecast else { return .typical(at: date, hemisphere: hemisphere, timeZone: timeZone) }
        return BookLight(at: date, sunrise: forecast.sunrise, sunset: forecast.sunset, timeZone: timeZone)
    }

    // MARK: Weather

    /// The sky to draw. It turns from each hour into the next over the whole of it, so that it changes as his finger goes.
    func air(at hour: Double) -> BookAir {
        let date = date(at: hour)
        guard let current = forecast?.hour(covering: date) else { return BookAir() }
        guard let next = forecast?.hour(covering: current.date + 3600) else { return current.air }
        // Now shows its own hour alone, and the next one's sky comes in on the way from it.
        let amount = BookLight.eased(date.timeIntervalSince(current.date) / 3600) * min(1, abs(hour - nowHour) * 2)
        return current.air.mixed(with: next.air, amount)
    }

    func kind(at hour: Double) -> BookSkyKind? {
        forecast?.hour(covering: spokenDate(at: hour)).map { BookSkyKind($0.air) }
    }

    /// The mark over a stop. Rain, snow or a storm between two stops shows on both, but never one already over.
    func mark(at stop: Double) -> BookSkyKind? {
        guard let kind = kind(at: stop) else { return nil }
        guard !isNow(stop) else { return kind }
        let nearby = [-1.4, -0.7, 0.7, 1.4].map { stop + $0 }
            .filter { Self.path.contains($0) && (stop < nowHour) == ($0 < nowHour) }
            .compactMap { self.kind(at: $0) }
        return nearby.filter { $0 >= .rain }.reduce(kind, max)
    }

    /// "32°", between the two hours either side. Nil without a forecast for that hour.
    func temperature(at hour: Double) -> String? {
        let date = spokenDate(at: hour)
        guard let current = forecast?.hour(covering: date) else { return nil }
        let next = forecast?.hour(covering: current.date + 3600) ?? current
        let share = date.timeIntervalSince(current.date) / 3600
        let celsius = current.celsius + (next.celsius - current.celsius) * share
        return BookHour(date: date, celsius: celsius, air: current.air).temperature(locale: locale, width: .narrow)
    }

    // MARK: Words

    /// "4 PM", "4:15 PM", or "Now".
    func clock(at hour: Double) -> String { isNow(hour) ? "Now" : time(at: hour) }

    private func time(at hour: Double) -> String {
        let date = spokenDate(at: hour)
        var style = Date.FormatStyle.dateTime.hour()
        if calendar.component(.minute, from: date) != 0 { style = style.minute() }
        style.timeZone = timeZone
        return date.formatted(style.locale(locale))
    }

    /// "4 PM: snow, 32°", or the hour alone when its weather isn't known.
    func reading(at hour: Double) -> String {
        let weather = [kind(at: hour)?.words, temperature(at: hour)].compactMap { $0 }.joined(separator: ", ")
        return weather.isEmpty ? clock(at: hour) : "\(clock(at: hour)): \(weather)"
    }

    /// "4 PM, snow, 32 degrees", for VoiceOver.
    func spoken(at hour: Double) -> String {
        [clock(at: hour), kind(at: hour)?.words, temperature(at: hour)?.replacingOccurrences(of: "°", with: " degrees")]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// The picture in one sentence for VoiceOver: the weather, the hour, and what is new in it.
    func picture(of scene: BookScene = .wide, at hour: Double, isTodayLit: Bool, hasTraces: Bool = false) -> String {
        let place = switch scene {
        case .wide, .far: "the house and the tree"
        case .tree: "the tree"
        case .door: "the door and the path"
        case .yard: "the yard"
        }
        let time = time(at: hour)
        var picture = kind(at: hour).map { "\($0.scene) over \(place) at \(time)" } ?? "T\(place.dropFirst()) at \(time)"
        if hasTraces {
            switch BookTraces(on: land) {
            case .footprints: picture += ", with two sets of footprints in the snow"
            case .shoes: picture += ", with two pairs of shoes by the door"
            }
        } else if isTodayLit, scene != .door {
            picture += ", with today's lantern lit"
        }
        return picture + "."
    }

    var greeting: String {
        switch clockNow {
        case 4..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    /// The line that matters today. Without weather it names the season and the time of day.
    var advice: String {
        if let forecast {
            let line = BookAdvice.line(for: forecast, now: now, locale: locale)
            if !line.isEmpty { return line }
        }
        let time = switch clockNow {
        case 4..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<21: "evening"
        default: "night"
        }
        return switch land {
        case .winterBare, .winterSnow: "A winter \(time)."
        case .spring: "A spring \(time)."
        case .summer: "A summer \(time)."
        case .autumn: "An autumn \(time)."
        }
    }

    /// "December 29"
    var dateLine: String {
        var style = Date.FormatStyle.dateTime.month(.wide).day()
        style.timeZone = timeZone
        return now.formatted(style.locale(locale))
    }
}

private extension BookAir {
    func mixed(with other: BookAir, _ amount: Double) -> BookAir {
        func mix(_ value: KeyPath<BookAir, Double>) -> Double {
            self[keyPath: value] + (other[keyPath: value] - self[keyPath: value]) * amount
        }
        return BookAir(
            cloud: mix(\.cloud), rain: mix(\.rain), snow: mix(\.snow), fog: mix(\.fog), wind: mix(\.wind), storm: mix(\.storm)
        )
    }
}

/// What a day says whatever hour the page shows, worked out once so that a drag only draws.
struct BookDayWords {
    /// One of the strip's hours.
    struct Stop: Identifiable {
        let hour: Double
        let name: String
        let temperature: String?
        let mark: BookSkyKind?
        let isSunUp: Bool

        var id: Double { hour }
    }

    let nowHour: Double
    let land: BookLand
    let greeting, advice, dateLine: String
    /// "January 14. Now, clear, 30 degrees", for VoiceOver.
    let spokenNow: String
    let stops: [Stop]

    /// Now and the two hours after it, or the last three of the day: what large text has room for.
    var nearStops: [Stop] {
        let now = stops.firstIndex { $0.hour == nowHour } ?? 0
        return Array(stops.dropFirst(max(0, min(now, stops.count - 3))).prefix(3))
    }

    init(_ day: BookDay) {
        nowHour = day.nowHour
        land = day.land
        greeting = day.greeting
        advice = day.advice
        dateLine = day.dateLine
        spokenNow = "\(day.dateLine). \(day.spoken(at: day.nowHour))"
        stops = day.stops.map {
            Stop(
                hour: $0, name: day.clock(at: $0), temperature: day.temperature(at: $0), mark: day.mark(at: $0),
                isSunUp: day.light(at: $0).isSunUp
            )
        }
    }
}

/// The time now, and the hour the page shows. The strip and the sun move the same one. Let go, and 1.6 s
/// later it goes back to now.
@MainActor @Observable
final class BookClock {
    static let restBeforeReturn = Duration.seconds(1.6)
    /// How long the air stirs for a VoiceOver step, before it settles.
    static let stirForStep = Duration.milliseconds(300)
    /// A touch brings `now` up to date once it is this old. Nothing ticks between touches.
    static let staleAfter: TimeInterval = 60

    private(set) var now: Date
    /// The hour he chose. Nil is now.
    private(set) var chosen: Double?
    /// From the first move until the page is back at now, for the sun's label.
    private(set) var isAway = false
    /// The hour is moving: under his finger, on its way back, or just stepped.
    private(set) var isStirring = false
    /// The wait and return under way, or a step settling.
    @ObservationIgnored private(set) var pending: Task<Void, Never>?

    private let time: () -> Date
    private let wait: (Duration) async throws -> Void
    /// Under his finger, so there is something to let go of.
    @ObservationIgnored private var isHeld = false
    /// Counts his moves, so a return he interrupts doesn't finish.
    @ObservationIgnored private var moves = 0

    init(
        time: @escaping () -> Date = { Date() },
        wait: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.time = time
        self.wait = wait
        now = time()
    }

    /// The page was touched, anywhere.
    func touch() {
        if abs(time().timeIntervalSince(now)) >= Self.staleAfter { now = time() }
    }

    /// Under his finger.
    func slide(to hour: Double) {
        if !isHeld { touch() }
        hold(at: hour)
        isHeld = true
        isStirring = true
    }

    /// Shows an hour until something else moves it.
    func hold(at hour: Double) {
        stop()
        chosen = min(BookDay.path.upperBound, max(BookDay.path.lowerBound, hour))
        isAway = true
    }

    /// He let go. Without a slide before it, this does nothing.
    func release(reduceMotion: Bool) {
        guard isHeld else { return }
        isHeld = false
        isStirring = false
        pending = Task { [wait] in
            guard (try? await wait(Self.restBeforeReturn)) != nil, !Task.isCancelled else { return }
            let move = moves
            isStirring = true
            withAnimation(HXMotion.drift(reduceMotion: reduceMotion)) {
                chosen = nil
            } completion: {
                if move == self.moves { self.reset() }
            }
        }
    }

    /// One stop later or earlier, for VoiceOver. It stays there: speech outlasts the wait, and stepping back to
    /// now is one of the stops.
    func step(_ direction: Int, in day: BookDayWords) {
        let hours = day.stops.map(\.hour), current = chosen ?? day.nowHour
        let index = hours.indices.min { abs(hours[$0] - current) < abs(hours[$1] - current) } ?? 0
        let next = hours[min(hours.count - 1, max(0, index + direction))]
        next == day.nowHour ? reset() : hold(at: next)
        isStirring = true
        pending = Task { [wait] in
            guard (try? await wait(Self.stirForStep)) != nil, !Task.isCancelled else { return }
            isStirring = false
        }
    }

    /// Back to now at once.
    func reset() {
        stop()
        chosen = nil
        isAway = false
        now = time()
    }

    private func stop() {
        pending?.cancel()
        pending = nil
        moves += 1
        isHeld = false
        isStirring = false
    }
}
